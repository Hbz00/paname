// ---- cut paper in the picture (see Words.swift and Card.swift)
struct PaperU { float4 paper, how; };   // paper: inverse white balance or the green key ; how: depth of the paper, light that is left behind it, 1 = letters or 0 = the whole picture, 1 = only people stand in front
vertex QO vsPaper(uint i [[vertex_id]], constant PaperU& U [[buffer(0)]]) { QO o; o.uv = float2((i << 1) & 2, i & 2); o.pos = float4(o.uv.x * 2 - 1, 1 - o.uv.y * 2, 0, 1); return o; }
struct PaperF { float4 c [[color(0)]]; float4 m [[color(1)]]; float z [[depth(any)]]; };
/// Does anything stand in front of the paper? Straps and buttons are no skin, hair or cloth: 35_people.metal marks them with a coat of 1 / 255.
static bool covered(uint2 g, texture2d<float> dep, texture2d<float> misc, float4 how) {
    float4 what = misc.read(g); int ty = int(what.a * 255 / 8); return dep.read(g).r > how.x && (how.w < .5 || (ty >= 10 && ty <= 13) || (ty == 0 && what.r > .002 && what.r < .006));
}
/// Paper at a given distance, laid under the upscaler, which makes its edges smooth where a roof or a shoulder is nearer. It stands still on the screen, so it has no motion, and it writes its depth, or the upscaler would move its edges along with the wall behind; well in front of a wall, so that what comes out from under a letter counts as new.
fragment PaperF fsPaper(QO in [[stage_in]], float4 way [[color(1)]], texture2d<float> mask [[texture(0)]], texture2d<float> dep [[texture(1)]], texture2d<float> misc [[texture(2)]], constant PaperU& U [[buffer(0)]], constant Frame& F [[buffer(2)]]) {
    uint2 g = uint2(in.pos.xy); float z = dep.read(g).r; if (covered(g, dep, misc, U.how)) discard_fragment();
    float2 uv = (in.pos.xy - F.jitter.xy) * F.res.zw, c = (uv - .5) * float2(1.15, 1);
    float4 ink = U.how.z > .5 ? mask.sample(sLin, uv) : float4(1);
    float a = ink.a; PaperF o;
    // the lens darkens the corners later
    o.c = float4(U.paper.rgb * ink.rgb / mix(1., smoothstep(1.05, .10, dot(c, c)), .22), (1 - a) * U.how.y); o.m = float4(0, 0, 0, a > .5 ? 0 : 1);
    // what was under a letter one picture ago has no past worth keeping: its way leads out of the picture, and the upscaler begins anew
    if (U.how.z > .5 && a <= .5 && max(mask.sample(sLin, uv + way.xy).a, mask.sample(sLin, uv + way.xy * .5).a) > .02 && dot(way.xy, way.xy) > 1e-7) o.m = float4(2, 2, 0, 0);
    o.z = U.how.z > .5 && a > .5 ? max(U.how.w > .5 ? z * 2 : z * 1.02, U.how.x) : z; return o;
}

/// After the upscaler: a motion of 2 tells the film pass that nothing is blurred here, neither the letters nor the wall that rushes past beside them.
fragment float4 fsStill(QO in [[stage_in]], texture2d<float> mask [[texture(0)]], texture2d<float> dep [[texture(1)]], texture2d<float> misc [[texture(2)]], constant PaperU& U [[buffer(0)]], constant Frame& F [[buffer(2)]]) {
    if (mask.sample(sLin, (in.pos.xy - F.jitter.xy) * F.res.zw).a < .02 || covered(uint2(in.pos.xy), dep, misc, U.how)) discard_fragment(); return 2;
}

/// The chapter card. The green key from fsPaper isolates the portrait.
struct CardU { float4 head, ink, paper, wb; };   // ink.w is one for a portrait
struct CardO { float4 pos [[position]]; float2 uv; float4 tone [[flat]]; };
static float figure(texture2d<float> up, float2 uv) { float3 c = up.sample(sLin, uv).rgb; return 1 - smoothstep(.62, .80, c.g / max(c.r + c.g + c.b, 1e-6)); }
static float tone(texture2d<float> up, float2 uv, float3 wb, float3 weights) { return dot(srgbE(film(max(up.sample(sLin, uv).rgb, 0.) * wb * 4, 1.1)), weights); }
constant float3 SKIN = float3(.12, .5, .38), COAT = float3(.06, .56, .38);
/// the middle and the spread of the light on the face and on the coat, to keep the same contrast at night and at noon
vertex CardO vsCard(uint i [[vertex_id]], texture2d<float> up [[texture(0)]], constant CardU& U [[buffer(0)]]) {
    CardO o; o.uv = float2((i << 1) & 2, i & 2); o.pos = float4(o.uv.x * 2 - 1, 1 - o.uv.y * 2, 0, 1); float4 a = 0; float2 n = 1e-4;
    if (U.ink.w > .5) for (int y = 0; y < 14; y++) for (int x = 0; x < 14; x++) { float2 p = (float2(x, y) + .5) / 14; float2 q = U.head.xy + (p * 2 - 1) * U.head.zw * .72; if (figure(up, q) > .5) { float l = tone(up, q, U.wb.rgb, SKIN); a.xy += float2(l, l * l); n.x++; } q = float2(p.x, mix(U.head.y + U.head.w * 1.3, 1., p.y)); if (figure(up, q) > .5) { float l = tone(up, q, U.wb.rgb, COAT); a.zw += float2(l, l * l); n.y++; } }
    a.xy /= n.x; a.zw /= n.y; o.tone = float4(a.x, sqrt(max(a.y - a.x * a.x, 1e-5)), a.z, sqrt(max(a.w - a.z * a.z, 1e-5))); return o;
}
fragment float4 fsCard(CardO in [[stage_in]], texture2d<float> up [[texture(0)]], texture2d<float> words [[texture(1)]], constant CardU& U [[buffer(0)]]) {
    float2 n = float2(up.get_width(), up.get_height()), uv = in.uv, px = n.y / 1080 / n;
    float3 c = words.sample(sLin, uv).rgb;
    if (U.ink.w < .5) return float4(c, 1);
    // Leave the left column clear, even if a passer-by crosses the lens.
    float m = uv.x < .45 ? 0 : figure(up, uv);
    if (m < .004) return float4(c, 1);
    float2 e = (uv - U.head.xy) / U.head.zw; float face = 1 - smoothstep(.92, 1.12, length(e)), l = 0, k = 1e-4; float3 weights = mix(COAT, SKIN, face);
    for (int i = 0; i < 9; i++) { float2 q = uv + float2(i % 3 - 1, i / 3 - 1) * px * 1.1; float a = figure(up, q) * (i == 4 ? 2 : 1); l += tone(up, q, U.wb.rgb, weights) * a; k += a; } l /= k;
    // the face gets its strength from its features and not from the side the lamp stands on: the slow part of the light is taken back
    float low = 0, q0 = 1e-4; if (face > 0) for (int i = 0; i < 20; i++) { float a = i * 2.39996, r = 46 * sqrt((i + .5) / 20); float2 q = uv + float2(cos(a), sin(a)) * r * px; float b = figure(up, q); low += tone(up, q, U.wb.rgb, SKIN) * b; q0 += b; } low = mix(in.tone.x, low / q0, .62);
    float skin = (l - low) / max(in.tone.y * .8, .03) + .38, coat = (l - in.tone.z) / max(in.tone.w, .05) - .15, v = saturate(mix(coat, skin, face) * 5 + .5);
    return float4(mix(c, mix(U.ink.rgb, U.paper.rgb, v), m), 1);
}
fragment float4 fsHeld(QO in [[stage_in]], texture2d<float> t [[texture(0)]]) { return float4(t.sample(sPt, in.uv).rgb, 1); }
