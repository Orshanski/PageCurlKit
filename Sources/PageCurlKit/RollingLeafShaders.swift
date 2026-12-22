/// The strips of the leaf's border line: three edges of the sheet and the fold.
enum LeafEdgeStrips {
    static let count = 4
    static let rows = 512
    static let vertexCount = 2 * (rows + 1)
}

// The leaf of RollingLeafTrajectory: a cone whose cross-section is the fold of a paper sheet.
let rollingLeafShaders = curlSharedShaders + """
constant int rollSteps = \(RollingLeafSurface.steps);

// Laid out by RollingLeafTrajectory and RollingLeafSurface.
struct RollingLeaf {
    LeafStage stage;
    float edgeWidth;     // pt
    float edgeDarkness;
    float foldX;         // the fold line's x at the bottom edge
    float apexDistance;  // from the bottom edge along the fold line
    float tangent;       // of the cone's half-opening
    float span;          // the bend still ahead, in bend radii
    float alongX;        // along the fold line, away from the apex
    float alongY;
    float acrossX;       // across it, away from the spine
    float acrossY;
    packed_float3 travelled[rollSteps + 1];
    packed_float3 directions[rollSteps + 1];
};

struct RollPoint {
    float3 place;
    float3 normal;
};

static RollPoint rollPoint(float2 sheet, constant RollingLeaf &r) {
    float height = r.stage.height;
    float3 along = float3(r.alongX, r.alongY, 0.0);
    float2 d = sheet - float2(r.foldX, height);
    float a = dot(d, along.xy);
    float b = dot(d, float2(r.acrossX, r.acrossY));
    // On the fold line itself the normal is the bend's: late in the turn the bend starts at the
    // spine already turned over.
    if (b < 0.0) {
        return { float3(sheet, 0.0), float3(0.0, 0.0, 1.0) };
    }
    // The apex can be 100,000 points away, where a float is only good to a hundredth of a point:
    // the distance to it is never subtracted from another one.
    float distance = precise::sqrt((r.apexDistance + a) * (r.apexDistance + a) + b * b);
    float beyond = (2.0 * r.apexDistance * a + a * a + b * b) / (distance + r.apexDistance);
    float angle = precise::atan2(b, r.apexDistance + a);
    float place = r.span > 1e-6
        ? min(angle / r.tangent / r.span, 1.0) * float(rollSteps)
        : 0.0;
    int i = min(int(place), rollSteps - 1);
    float f = place - float(i);
    float3 way = mix(float3(r.travelled[i]), float3(r.travelled[i + 1]), f);
    float3 direction = mix(float3(r.directions[i]), float3(r.directions[i + 1]), f);
    float3 ruling = along + r.tangent * way;
    float past = max(angle - r.span * r.tangent, 0.0);
    float sinPast = precise::sin(past);
    float cosPast = precise::cos(past);
    float halfPast = precise::sin(0.5 * past);
    RollPoint out;
    out.place = float3(r.foldX, height, 0.0) + beyond * along + distance * r.tangent * way
        + distance * (sinPast * direction - 2.0 * halfPast * halfPast * ruling);
    out.normal = cross(
        cosPast * direction - sinPast * ruling, cosPast * ruling + sinPast * direction
    );
    return out;
}

static float3 inScreenAxes(float3 normal, constant RollingLeaf &r) {
    return float3(normal.x * r.stage.direction, normal.y, normal.z);
}

struct RollVaryings {
    float4 position [[position]];
    float2 faceUV;
    float2 backUV;
    float2 sheet;
    float3 normal;
    // Where the lamp's ray through this point meets the page, as the page's uv.
    float2 lampUV;
};

vertex RollVaryings roll_leaf_vertex(
    const device float4 *vertices [[buffer(0)]],
    constant RollingLeaf &r [[buffer(1)]],
    uint vid [[vertex_id]]
) {
    LeafStage s = r.stage;
    float4 v = vertices[vid];
    RollPoint point = rollPoint(v.xy, r);
    LeafVaryings leaf = leafVaryings(v, point.place, inScreenAxes(point.normal, r), s);
    RollVaryings out;
    out.position = leaf.position;
    out.faceUV = leaf.faceUV;
    out.backUV = leaf.backUV;
    out.sheet = leaf.sheet;
    out.normal = leaf.normal;
    out.lampUV = lampPlace(point.place, s) / float2(2.0 * s.halfWidth, s.height);
    return out;
}

fragment float4 roll_leaf_fragment(
    RollVaryings in [[stage_in]],
    bool isFront [[front_facing]],
    constant RollingLeaf &r [[buffer(1)]],
    texture2d<float> faceTex [[texture(0)]],
    texture2d<float> backTex [[texture(1)]],
    array<texture2d<float>, shadowLevelCount> shadowLevels [[texture(2)]],
    constant float *table [[buffer(2)]],
    constant float2 &spineBand [[buffer(3)]]
) {
    LeafStage s = r.stage;
    float4 c = leafColor(in.faceUV, in.backUV, isFront, s, faceTex, backTex);
    float tone = leafBand(in.sheet.x, isFront, s, table, spineBand)
        * leafTone(in.normal, isFront, s, table);
    if (isFront) {
        tone *= shadowTone(in.lampUV, float2(0.0, 1.0), s, shadowLevels);
    }
    return toned(c, tone, in.position.xy);
}

fragment float4 roll_page_fragment(
    BackgroundVaryings in [[stage_in]],
    constant RollingLeaf &r [[buffer(1)]],
    texture2d<float> tex [[texture(0)]],
    array<texture2d<float>, shadowLevelCount> shadowLevels [[texture(1)]],
    constant float *table [[buffer(2)]],
    constant float &spineBand [[buffer(3)]]
) {
    LeafStage s = r.stage;
    // The shadow is wide and even here, so the spine shows in it only when it is darker still.
    float tone = pageBand(in.uv, s, table, spineBand)
        * shadowTone(in.uv, float2(1.0, 0.0), s, shadowLevels);
    return toned(tex.sample(snapshotSampler, in.uv), tone, in.position.xy);
}

// The leaf moved along the lamp's ray onto the page: red and green — covered and the leaf's height,
// blue and alpha — the same for the part whose face is turned away from the lamp.
struct RollShadowVaryings {
    float4 position [[position]];
    float height;
    float3 normal;
};

vertex RollShadowVaryings roll_shadow_vertex(
    const device float4 *vertices [[buffer(0)]],
    constant RollingLeaf &r [[buffer(1)]],
    uint vid [[vertex_id]]
) {
    LeafStage s = r.stage;
    RollPoint point = rollPoint(vertices[vid].xy, r);
    RollShadowVaryings out;
    out.position = onPage(lampPlace(point.place, s), s);
    out.height = point.place.z;
    out.normal = inScreenAxes(point.normal, r);
    return out;
}

fragment float4 roll_shadow_fragment(
    RollShadowVaryings in [[stage_in]], constant RollingLeaf &r [[buffer(1)]]
) {
    // The part lying on the page casts nothing.
    if (in.height <= 0.3) {
        discard_fragment();
    }
    float2 cover = float2(1.0, in.height);
    bool turnedAway = dot(in.normal, float3(r.stage.lampX, r.stage.lampY, r.stage.lampZ)) < 0.0;
    return float4(cover, turnedAway ? cover : float2(0.0));
}

// The line along the leaf's border: strips laid outside the top, outer and bottom edges and outside
// the fold, one instance each.
constant int edgeRows = \(LeafEdgeStrips.rows);

struct EdgeVaryings {
    float4 position [[position]];
    float drop;
};

// Whether the eye sees the leaf's face at this point.
static float facing(RollPoint point, thread const LeafStage &s) {
    float3 eye = float3(s.direction * (s.halfWidth - s.originX), 0.5 * s.height, s.eyeDistance);
    return dot(point.normal, eye - point.place);
}

// The fold as the eye sees it at this height of the sheet: x where the surface turns from its face
// to its back; the sheet's width when it does not.
static float foldAt(float y, constant RollingLeaf &r, thread const LeafStage &s) {
    if (facing(rollPoint(float2(s.width, y), r), s) >= 0.0) {
        return s.width;
    }
    float faces = 0.0;
    float turned = s.width;
    for (int i = 0; i < 16; i++) {
        float x = 0.5 * (faces + turned);
        if (facing(rollPoint(float2(x, y), r), s) > 0.0) {
            faces = x;
        } else {
            turned = x;
        }
    }
    return turned;
}

// How high the leaf's own face stands where the eye sees it at this place of the screen; 0 — the
// eye sees a page there.
static float faceHeightAt(float2 screen, constant RollingLeaf &r, thread const LeafStage &s) {
    float2 sheet = float2(0.0, screen.y);
    float height = 0.0;
    // The bend moves a point mostly along x, so y settles in a few rounds.
    for (int round = 0; round < 4; round++) {
        float near = 0.0;
        float far = foldAt(sheet.y, r, s);
        float target = s.direction * screen.x;
        if (s.direction * seenAt(rollPoint(float2(near, sheet.y), r).place, s).x > target) {
            return 0.0;
        }
        float3 fold = rollPoint(float2(far, sheet.y), r).place;
        if (s.direction * seenAt(fold, s).x < target) {
            // Past the fold the border is the fold's, and its own strip draws the line.
            return far < s.width ? fold.z : 0.0;
        }
        for (int i = 0; i < 16; i++) {
            float x = 0.5 * (near + far);
            if (s.direction * seenAt(rollPoint(float2(x, sheet.y), r).place, s).x < target) {
                near = x;
            } else {
                far = x;
            }
        }
        sheet.x = far;
        float3 place = rollPoint(sheet, r).place;
        height = place.z;
        sheet.y += screen.y - seenAt(place, s).y;
    }
    return sheet.y >= 0.0 && sheet.y <= s.height ? height : 0.0;
}

vertex EdgeVaryings roll_edge_vertex(
    constant RollingLeaf &r [[buffer(1)]],
    uint vid [[vertex_id]],
    uint edge [[instance_id]]
) {
    LeafStage s = r.stage;
    float share = float(vid / 2) / float(edgeRows);
    bool outer = (vid & 1) == 1;
    float3 place;
    float2 outward;
    bool exists = true;
    if (edge == 3) {
        float y = share * s.height;
        float x = foldAt(y, r, s);
        exists = x < s.width && facing(rollPoint(float2(0.0, y), r), s) > 0.0;
        RollPoint fold = rollPoint(float2(x, y), r);
        place = fold.place;
        // The face is on the inner side of the fold.
        outward = -inScreenAxes(fold.normal, r).xy;
    } else {
        float2 sheet, along, away;
        if (edge == 0) {
            sheet = float2(share * s.width, 0.0); along = float2(1.0, 0.0); away = float2(0.0, -1.0);
        } else if (edge == 1) {
            sheet = float2(s.width, share * s.height); along = float2(0.0, 1.0); away = float2(1.0, 0.0);
        } else {
            sheet = float2(share * s.width, s.height); along = float2(1.0, 0.0); away = float2(0.0, 1.0);
        }
        place = rollPoint(sheet, r).place;
        float2 run = seenAt(rollPoint(sheet + along, r).place, s)
            - seenAt(rollPoint(sheet - along, r).place, s);
        run /= max(length(run), 1e-4);
        outward = seenAt(place, s) - seenAt(rollPoint(sheet - away, r).place, s);
        outward -= dot(outward, run) * run;
    }
    outward /= max(length(outward), 1e-4);
    EdgeVaryings out;
    // The strip starts a little inside and just under the leaf, so no gap shows between them.
    out.position = onScreen(
        seenAt(place, s) + outward * (outer ? r.edgeWidth : -0.5), place.z, s
    );
    out.position.z -= 0.0005;
    // Nothing of the leaf is seen just outside the fold.
    float below = edge == 3 ? 0.0 : faceHeightAt(seenAt(place, s) + outward * r.edgeWidth, r, s);
    out.drop = exists ? place.z - below : 0.0;
    return out;
}

fragment float4 roll_edge_fragment(EdgeVaryings in [[stage_in]], constant RollingLeaf &r [[buffer(1)]]) {
    // A leaf that lies on the page has no line, so it does not flash at the ends of the turn.
    return float4(0.0, 0.0, 0.0, r.edgeDarkness * clamp((in.drop - 6.0) / 20.0, 0.0, 1.0));
}
"""
