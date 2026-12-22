// The leaf of CurlTrajectory: wrapped around a cone, a cylinder or a mix of the two, then turned
// about the spine and seen in perspective. Source: Hong, Card, Chen, "Deforming Pages of 3D
// Electronic Books" (2004), and Austin's page_curl::curlPage.
//
// Modes: spread (the leaf is half the screen, its axis at the spine, its back is the opposite half
// of the target snapshot) and single page (the leaf is the whole screen, its axis at the left edge,
// its back is a translucent mirror of the leaf itself, like thin paper).
let pageCurlShaderSource = curlSharedShaders + """
struct CurlUniforms {
    float theta;
    float apexY;
    float rotation;
    float conic;
    float cylinderRadius;
    float width;
    float height;
    float eyeDistance;
    float direction;
    float originX;
    float halfWidth;
    float isSingle;
    float backMix;
    float paperR;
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

static LeafStage stageOf(constant CurlUniforms &u) {
    LeafStage s;
    s.width = u.width;
    s.height = u.height;
    s.eyeDistance = u.eyeDistance;
    s.direction = u.direction;
    s.originX = u.originX;
    s.halfWidth = u.halfWidth;
    s.isSingle = u.isSingle;
    s.backMix = u.backMix;
    s.paperR = u.paperR;
    s.paperG = u.paperG;
    s.paperB = u.paperB;
    s.shadowStrength = u.shadowStrength;
    s.shadowShiftX = u.shadowShiftX;
    s.shadowShiftY = u.shadowShiftY;
    s.shadowSoftening = u.shadowSoftening;
    s.shadowMaxWidth = u.shadowMaxWidth;
    s.shadowMinimumWidth = u.shadowMinimumWidth;
    s.shadowTopLevel = u.shadowTopLevel;
    s.lampX = u.lampX;
    s.lampY = u.lampY;
    s.lampZ = u.lampZ;
    s.leafTone = u.leafTone;
    s.gutterHalfWidth = u.gutterHalfWidth;
    return s;
}

// Sheet point (x from the spine, y from the top edge) to the leaf in space: x across the screen
// away from the spine, y down, z toward the reader.
static float3 curlPoint(float x, float y, constant CurlUniforms &u) {
    // Precise functions and 2·sin²(a/2) in place of 1 − cos(a): near a flat leaf the angles are
    // tiny and the radius huge, and the fast ones give a lift of tens of points out of nothing.
    // The cone tight at the bottom is the top one with the sheet turned upside down.
    bool bottom = u.conic < 0.0;
    float yc = bottom ? u.height - y : y;
    float sinT = precise::sin(u.theta);
    float R = length(float2(x, yc - u.apexY));
    float r = R * sinT;
    float beta = precise::asin(min(x / R, 1.0)) / sinT;
    float halfBeta = precise::sin(0.5 * beta);
    float sag = 2.0 * r * halfBeta * halfBeta;
    float3 cone = float3(
        r * precise::sin(beta),
        R + u.apexY - sag * sinT,
        sag * precise::cos(u.theta)
    );
    if (bottom) {
        cone.y = u.height - cone.y;
    }

    float b = x / u.cylinderRadius;
    float halfB = precise::sin(0.5 * b);
    float3 cylinder = float3(
        u.cylinderRadius * precise::sin(b),
        y,
        2.0 * u.cylinderRadius * halfB * halfB
    );

    float3 t = mix(cylinder, cone, abs(u.conic));
    float sinR = precise::sin(u.rotation);
    float cosR = precise::cos(u.rotation);
    return float3(t.x * cosR - t.z * sinR, t.y, t.x * sinR + t.z * cosR);
}

vertex LeafVaryings leaf_vertex(
    const device float4 *vertices [[buffer(0)]],
    constant CurlUniforms &u [[buffer(1)]],
    uint vid [[vertex_id]]
) {
    float4 v = vertices[vid];
    float3 p = curlPoint(v.x, v.y, u);
    // The surface's slope from the leaf's own shape, 2 pt apart along the sheet.
    float3 alongX = curlPoint(v.x + 2.0, v.y, u) - p;
    float3 alongY = curlPoint(v.x, v.y + 2.0, u) - p;
    alongX.x *= u.direction;
    alongY.x *= u.direction;
    return leafVaryings(v, p, normalize(cross(alongX, alongY)) * u.direction, stageOf(u));
}

fragment float4 leaf_fragment(
    LeafVaryings in [[stage_in]],
    bool isFront [[front_facing]],
    constant CurlUniforms &u [[buffer(1)]],
    texture2d<float> faceTex [[texture(0)]],
    texture2d<float> backTex [[texture(1)]],
    constant float *table [[buffer(2)]],
    constant float2 &spineBand [[buffer(3)]]
) {
    LeafStage s = stageOf(u);
    float4 c = leafColor(in.faceUV, in.backUV, isFront, s, faceTex, backTex);
    float tone = leafTone(in.normal, isFront, s, table)
        * leafBand(in.sheet.x, isFront, s, table, spineBand);
    return toned(c, tone, in.position.xy);
}

// The leaf moved along the lamp's ray onto the page: red — covered, green — the leaf's height.
struct ShadowVaryings {
    float4 position [[position]];
    float height;
};

vertex ShadowVaryings shadow_vertex(
    const device float4 *vertices [[buffer(0)]],
    constant CurlUniforms &u [[buffer(1)]],
    uint vid [[vertex_id]]
) {
    float4 v = vertices[vid];
    float3 p = curlPoint(v.x, v.y, u);
    LeafStage s = stageOf(u);
    ShadowVaryings out;
    out.position = onPage(lampPlace(p, s), s);
    out.height = max(p.z, 0.0);
    return out;
}

fragment float2 shadow_fragment(ShadowVaryings in [[stage_in]]) {
    return float2(1.0, in.height);
}

fragment float4 background_fragment(
    BackgroundVaryings in [[stage_in]],
    constant CurlUniforms &u [[buffer(1)]],
    texture2d<float> tex [[texture(0)]],
    array<texture2d<float>, shadowLevelCount> shadowLevels [[texture(1)]],
    constant float *table [[buffer(2)]],
    constant float &spineBand [[buffer(3)]]
) {
    LeafStage s = stageOf(u);
    // Where the spine's band and the leaf's shadow meet, the darker of the two: both are the same
    // shadow, so the spine does not jump when the leaf lifts.
    float tone = min(
        pageBand(in.uv, s, table, spineBand),
        shadowTone(in.uv, float2(1.0, 0.0), s, shadowLevels)
    );
    return toned(tex.sample(snapshotSampler, in.uv), tone, in.position.xy);
}
"""
