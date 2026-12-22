/// What every leaf's shaders are built on: the page, the paper, the lamp, the soft shadow and the
/// blur. A leaf's own source is appended to this and compiled at runtime, so the package ships no
/// Metal library resource.
let curlSharedShaders = """
#include <metal_stdlib>
using namespace metal;

// StageUniforms, laid out by CurlStage.
struct LeafStage {
    float width;        // sheet width, pt
    float height;       // sheet and screen height, pt
    float eyeX;         // the eye's place on the screen, pt
    float eyeY;
    float eyeDistance;  // pt
    float direction;   // +1 — the leaf moves left of its edge; −1 — mirrored
    float originX;      // screen x of the leaf axis: spine (spread) or left edge
    float halfWidth;    // half the SCREEN width, pt
    float isSingle;
    float backMix;      // single: how much text shows through the back
    float paperR;       // single: paper color of the back
    float paperG;
    float paperB;
    float shadowStrength;
    float shadowShiftX;
    float shadowShiftY;
    float shadowSoftening;
    float shadowMaxWidth;
    float shadowMinimumWidth;
    float shadowTopLevel;
    float lampX;
    float lampY;
    float lampZ;
    float leafTone;
    float gutterHalfWidth;
};

// The table of PageLight.shaderTable, laid out by PageLight.
constant int toneSamples = \(PageLight.toneSamples);
constant float lowestCosine = \(PageLight.lowestCosine);
constant int gutterSamples = \(PageLight.bandSamples);
constant int gutterLeftStart = \(PageLight.leftBandStart);
constant int gutterRightStart = \(PageLight.rightBandStart);

// A share of an evenly sampled table falls `f` of the way from sample `i` to the next one.
struct TablePlace {
    int i;
    float f;
};

static TablePlace tablePlace(float share, int count) {
    float f = clamp(share, 0.0, 1.0) * float(count - 1);
    int i = min(int(f), count - 2);
    return { i, f - float(i) };
}

static float lookUp(constant float *table, int start, int count, float share) {
    TablePlace at = tablePlace(share, count);
    return mix(table[start + at.i], table[start + at.i + 1], at.f);
}

static float gutterAt(float d, int start, thread const LeafStage &s, constant float *table) {
    if (s.gutterHalfWidth <= 0.0 || d >= s.gutterHalfWidth) {
        return 1.0;
    }
    return lookUp(table, start, gutterSamples, d / s.gutterHalfWidth);
}

// The cosine between the normal and the way to the lamp, times the normal's length.
static float towardLamp(float3 normal, thread const LeafStage &s) {
    return dot(normal, float3(s.lampX, s.lampY, s.lampZ));
}

static float lampTone(float3 normal, thread const LeafStage &s, constant float *table) {
    return lookUp(
        table, 0, toneSamples, (towardLamp(normal, s) - lowestCosine) / (s.lampZ - lowestCosine)
    );
}

// Half a step of noise hides the steps of 8-bit output on smooth grey.
static float3 withNoise(float3 color, float2 pixel) {
    float noise = fract(sin(dot(pixel, float2(12.9898, 78.233))) * 43758.5453) - 0.5;
    return color + noise / 255.0;
}

static float4 toned(float4 color, float tone, float2 pixel) {
    if (tone >= 1.0) {
        return color;
    }
    return float4(withNoise(color.rgb * tone, pixel), color.a);
}

// A point of the leaf is given as x across the screen away from the spine, y down, z toward the
// reader.

// The place straight under the point, in screen points.
static float2 under(float3 p, thread const LeafStage &s) {
    return float2(s.originX + s.direction * p.x, p.y);
}

// Screen points to clip space.
static float2 inClip(float2 screen, thread const LeafStage &s) {
    return float2(screen.x / s.halfWidth - 1.0, 1.0 - 2.0 * (screen.y / s.height));
}

static float2 screenSize(thread const LeafStage &s) {
    return float2(2.0 * s.halfWidth, s.height);
}

// Where the lamp's ray through the point meets the page, in screen points.
static float2 lampPlace(float3 p, thread const LeafStage &s) {
    return under(p, s) + p.z * float2(s.shadowShiftX, s.shadowShiftY);
}

static float4 onPage(float2 page, thread const LeafStage &s) {
    return float4(inClip(page, s), 0.0, 1.0);
}

// Points on the screen plane stay where they are.
static float2 seenAt(float3 p, thread const LeafStage &s) {
    float2 eye = float2(s.eyeX, s.eyeY);
    return eye + (under(p, s) - eye) * (s.eyeDistance / (s.eyeDistance - p.z));
}

static float4 onScreen(float2 screen, float height, thread const LeafStage &s) {
    return float4(
        inClip(screen, s),
        // The flat leaf sits just above the background against z-fighting.
        clamp(height / (2.0 * s.width) + 0.002, 0.0, 0.999),
        1.0
    );
}

struct LeafVaryings {
    float4 position [[position]];
    float2 faceUV;
    float2 backUV;
    float2 sheet;
    // The face's normal in screen axes, not normalized: interpolated along the triangle and
    // normalized at each point.
    float3 normal;
};

// `v` is the grid's vertex: x, y in sheet points and u, v in the snapshot.
static LeafVaryings leafVaryings(float4 v, float3 p, float3 normal, thread const LeafStage &s) {
    LeafVaryings out;
    out.position = onScreen(seenAt(p, s), p.z, s);
    out.sheet = v.xy;
    out.normal = normal;
    // Snapshot rows are stored top-down: v=0 is the snapshot's top.
    if (s.isSingle > 0.5) {
        // The leaf is the whole snapshot; the back samples the same point:
        // the flipped geometry itself yields the mirrored look.
        out.faceUV = float2(v.z, v.w);
        out.backUV = float2(v.z, v.w);
    } else {
        // Face — the leaf's half of the current snapshot; back — the
        // opposite half of the target (lies mirrored across the spine).
        out.faceUV = float2(0.5 + s.direction * 0.5 * v.z, v.w);
        out.backUV = float2(0.5 - s.direction * 0.5 * v.z, v.w);
    }
    return out;
}

constexpr sampler snapshotSampler(
    mag_filter::linear, min_filter::linear, mip_filter::linear,
    max_anisotropy(8), address::clamp_to_edge
);

static float4 leafColor(
    float2 faceUV, float2 backUV, bool isFront, thread const LeafStage &s,
    texture2d<float> faceTex, texture2d<float> backTex
) {
    if (isFront) {
        return faceTex.sample(snapshotSampler, faceUV);
    }
    if (s.isSingle > 0.5) {
        // Translucent mirror: theme paper with a hint of the leaf's text.
        float4 ink = faceTex.sample(snapshotSampler, backUV);
        float3 paper = float3(s.paperR, s.paperG, s.paperB);
        return float4(mix(paper, ink.rgb, s.backMix), 1.0);
    }
    return backTex.sample(snapshotSampler, backUV);
}

static float leafTone(
    float3 faceNormal, bool isFront, thread const LeafStage &s, constant float *table
) {
    if (s.leafTone <= 0.0) {
        return 1.0;
    }
    float3 normal = normalize(faceNormal);
    return lampTone(isFront ? normal : -normal, s, table);
}

// The spine's band on the leaf, `x` points from the spine along the sheet.
static float leafBand(
    float x, bool isFront, thread const LeafStage &s, constant float *table, float2 spineBand
) {
    bool hasBand = (isFront ? spineBand.x : spineBand.y) > 0.5;
    // The spine's band goes with the side of the leaf: the face starts on its own page, the back
    // lands on the other one.
    bool onLeftPage = isFront == (s.direction < 0.0);
    int start = onLeftPage ? gutterLeftStart : gutterRightStart;
    return hasBand ? gutterAt(x, start, s, table) : 1.0;
}

struct BlurVaryings {
    float4 position [[position]];
    float2 uv;
};

// One triangle over the whole target.
vertex BlurVaryings fullscreen_vertex(uint vid [[vertex_id]]) {
    float2 p = float2((vid << 1) & 2, vid & 2);
    BlurVaryings out;
    out.position = float4(p * 2.0 - 1.0, 0.0, 1.0);
    out.uv = float2(p.x, 1.0 - p.y);
    return out;
}

struct BlurStep {
    float2 step;
    float sigma;
};

fragment float4 blur_fragment(
    BlurVaryings in [[stage_in]],
    constant BlurStep &b [[buffer(0)]],
    texture2d<float> source [[texture(0)]]
) {
    constexpr sampler smp(filter::linear, address::clamp_to_edge);
    float4 sum = 0.0;
    float total = 0.0;
    for (int i = -4; i <= 4; i++) {
        float w = exp(-0.5 * float(i * i) / (b.sigma * b.sigma));
        sum += w * source.sample(smp, in.uv + float(i) * b.step);
        total += w;
    }
    return sum / total;
}

constant int shadowLevelCount = \(CurlShadowLevels.count);
constant float sharpBlur = \(CurlShadowLevels.sharpBlur);
constant float firstBlur = \(CurlShadowLevels.firstBlur);
constant float growth = \(Float(CurlShadowLevels.growth));
constant int averagingLevel = \(CurlShadowLevels.averaging);

// The shadow's soft edge, by the height of what casts it. `uv` is a place on the page. `caster`
// picks the pair of the silhouette's channels: (1, 0) — red and green, (0, 1) — blue and alpha.
static float shadowAt(
    float2 uv, float2 caster, thread const LeafStage &s,
    array<texture2d<float>, shadowLevelCount> levels
) {
    constexpr sampler smp(filter::linear, address::clamp_to_edge);
    // The height over this place, averaged around it.
    float4 all = levels[averagingLevel].sample(smp, uv);
    float2 around = caster.x * all.rg + caster.y * all.ba;
    float height = around.g / max(around.r, 1e-4);
    float sigma = 0.5 * min(max(s.shadowSoftening * height, s.shadowMinimumWidth), s.shadowMaxWidth);
    float level = sigma < firstBlur
        ? max(sigma - sharpBlur, 0.0) / (firstBlur - sharpBlur)
        : 1.0 + log2(sigma / firstBlur) / log2(growth);
    level = clamp(level, 0.0, s.shadowTopLevel);
    int below = int(floor(level));
    int above = min(below + 1, int(s.shadowTopLevel));
    float2 cover = mix(
        levels[below].sample(smp, uv).rb, levels[above].sample(smp, uv).rb, level - float(below)
    );
    return s.shadowStrength * dot(caster, cover);
}

// What the shadow leaves of the paper's brightness.
static float shadowTone(
    float2 uv, float2 caster, thread const LeafStage &s,
    array<texture2d<float>, shadowLevelCount> levels
) {
    return s.shadowStrength > 0.0 ? 1.0 - shadowAt(uv, caster, s, levels) : 1.0;
}

struct BackgroundVaryings {
    float4 position [[position]];
    float2 uv;
};

vertex BackgroundVaryings background_vertex(
    const device float4 *vertices [[buffer(0)]],
    uint vid [[vertex_id]]
) {
    float4 v = vertices[vid];
    BackgroundVaryings out;
    out.position = float4(v.x, v.y, 0.0, 1.0);
    out.uv = float2(v.z, v.w);
    return out;
}

// The spine's band on a page lying under the leaf.
static float pageBand(
    float2 uv, thread const LeafStage &s, constant float *table, float spineBand
) {
    if (spineBand <= 0.5) {
        return 1.0;
    }
    float x = uv.x * screenSize(s).x;
    int start = x < s.halfWidth ? gutterLeftStart : gutterRightStart;
    return gutterAt(abs(x - s.halfWidth), start, s, table);
}

"""
