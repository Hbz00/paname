// Folds of clothes. The maps are worked out in Folds.swift, one limb unrolled on each; here is where a place on the resting body finds its spot on them.

/// a place on a map of folds: `uv` once round and down the limb, the two directions of the map in the resting body, metres from the bone
struct FoldSpot { float2 uv; float3 across, along; float r; };
/// limb 1 arm, 2 leg, 3 trunk. The same as Folds.spot
static FoldSpot foldSpot(float3 o, uint limb, bool male) {
    FoldSpot f; if (limb == 3) { float n = male ? 1.522 : 1.454, z = (male ? -.010 : -.058) * smoothstep(n - .38, n, o.y); float2 d = float2(o.x, o.z - z); f.r = length(d); f.uv = float2(atan2(d.x, d.y) / (2 * PI), (n - .045 - o.y) / .60); f.across = float3(d.y, 0, -d.x) / max(f.r, 1e-3); f.along = float3(0, -1, 0); return f; }
    float3 a, b, c; if (limb == 1) { a = male ? float3(.210, 1.429, -.025) : float3(.172, 1.380, -.061); b = male ? float3(.416, 1.231, -.019) : float3(.359, 1.210, -.063); c = male ? float3(.588, 1.046, .081) : float3(.524, 1.063, .031); } else { a = male ? float3(.088, .896, 0) : float3(.088, .924, 0); b = male ? float3(.109, .498, .016) : float3(.104, .499, -.032); c = male ? float3(.117, .103, -.015) : float3(.118, .100, -.063); }
    float sd = o.x < 0 ? -1 : 1; float3 q = float3(o.x * sd, o.yz); float la = distance(a, b), lb = distance(b, c); float3 d1 = (b - a) / la, d2 = (c - b) / lb; float a1 = dot(q - a, d1), t = a1 < la ? a1 / la * .5 : .5 + max(dot(q - b, d2), 0.) / lb * .5; float3 m = t < .5 ? a + d1 * a1 : b + d2 * (max(t - .5, 0.) * 2 * lb), d = normalize(mix(d1, d2, smoothstep(.4, .6, t)));
    float3 ex = normalize(float3(0, 0, 1) - d * d.z), ey = cross(ex, d), r = q - m; float2 k = float2(dot(r, ex), dot(r, ey)); f.r = length(k); f.uv = float2(atan2(k.y, k.x) / (2 * PI), limb == 1 ? t : (t < .5 ? t * .98 : .49 + (t - .5) * .875)); float3 w = (ey * k.x - ex * k.y) / max(f.r, 1e-3); f.across = float3(w.x * sd, w.yz); f.along = float3(d.x * sd, d.yz); return f; }
/// number of a map among all of them: the same order as Folds.list. Behind the ones for hanging limbs come those for bent ones, then trunks, and one for raised arms
static uint foldMap(uint limb, bool firm, uint pair) { return limb == 1 ? (firm ? 2 : 0) + pair : (limb == 2 ? (firm ? 6 : 4) + pair : (firm ? 13 : 12)); }
/// slope of the cloth in the resting body, how much light gets in, how far it sticks out (.5: not at all)
struct Fold { float3 g; float open, out, fade; };       // fade: thighs, knees and elbows, where cloth loses its colour first
/// `code`: bits 0-1 which cut (1 soft top or jeans, 2 firm sleeve or pressed trousers), 2-4 how much, 5-7 how worn; `dx`, `dy`: the step to the next dot on the resting body
static Fold foldLimb(device const Tex& T, uint first, uint limb, uint code, uint who, float3 o, float3 dx, float3 dy, float bend, bool male) {
    FoldSpot s = foldSpot(o, limb, male); bool firm = (code & 3) == 2, flip = limb == 3 && (who & 1); uint pair = (who + (o.x < 0 ? 1 : 0)) & 1, map = first + foldMap(limb, firm, pair), other = first + (limb == 3 ? 14 : 6 + limb * 2 + (firm ? 1 : 0));
    // a trunk is the same left and right, and so are the folds that fall on it. Nobody stands like that: everybody's are pushed about by some centimetres, and gone here and there
    float much = 1; if (limb == 3) { float2 q = float2(sin(s.uv.x * 6.2832), cos(s.uv.x * 6.2832)) * 1.15 + who * .37; float3 k = float3(vnoise(q + s.uv.y * float2(3.1, 2.3)), vnoise(q * 1.3 + 9 - s.uv.y * 3.7), vnoise(q * 1.7 + 31 + s.uv.y * float2(-2.9, 4.1))); s.uv += (k.xy - .5) * float2(.13, .17); much = mix(.15, .85, smoothstep(.28, .66, k.z)); }
    float2 uv = float2(flip ? -s.uv.x : s.uv.x, clamp(s.uv.y, .003, .997)); float long_ = limb == 1 ? .52 : (limb == 2 ? .86 : .60), round_ = 1 / (2 * PI * max(s.r, .03)); float2 gx = float2(dot(dx, s.across) * round_, dot(dx, s.along) / long_), gy = float2(dot(dy, s.across) * round_, dot(dy, s.along) / long_);
    float4 a = T.t[map].sample(sRep, uv, gradient2d(gx, gy)); if (bend > .02) a = mix(a, T.t[other].sample(sRep, uv, gradient2d(gx, gy)), bend);
    float2 g = (a.xy - .502) * 4 * (limb == 3 ? smoothstep(.97, .72, s.uv.y) : 1.); if (flip) g.x = -g.x; g *= much; a.zw = mix(float2(1, .5), a.zw, much); Fold f; f.g = s.across * g.x + s.along * g.y; float end = limb == 3 ? smoothstep(.97, .72, s.uv.y) : 1.; f.open = mix(1., a.z, end); f.out = mix(.5, a.w, end); float c = cos(s.uv.x * 2 * PI), e = (s.uv.y - .50) / .075; f.fade = limb == 2 ? saturate(c * .8 + .1) * smoothstep(.06, .22, s.uv.y) * smoothstep(.66, .46, s.uv.y) : (limb == 1 ? saturate(-c) * exp(-e * e) : 0.); return f; }
/// the folds of a top (`leg` false) or of a pair of trousers at a place on the resting body
static Fold foldAt(device const Tex& T, uint first, bool leg, uint code, uint who, float3 o, float3 dx, float3 dy, float bend, bool male) {
    if (leg) return foldLimb(T, first, 2, code, who, o, dx, dy, bend, male); float x = abs(o.x) - (male ? .205 : .180) - max(0., 1.30 - o.y) * .6, w = smoothstep(-.012, .028, x);
    if (w >= 1) return foldLimb(T, first, 1, code, who, o, dx, dy, bend, male); Fold a = foldLimb(T, first, 3, code, who, o, dx, dy, w > 0 ? 0 : bend, male); if (w <= 0) return a; Fold b = foldLimb(T, first, 1, code, who, o, dx, dy, bend, male); a.g = mix(a.g, b.g, w); a.open = mix(a.open, b.open, w); a.out = mix(a.out, b.out, w); a.fade = b.fade * w; return a; }

/// a coat or a jacket falls from the hip to its hem in a few long, soft folds, five round the body and no two alike: the wrinkles of the trunk run out into them, or the lower half looks like another garment
static void longFolds(thread Fold& f, float3 o, uint who) {
    float t = atan2(o.x, o.z), s = who * 1.7, a = smoothstep(1.10, .74, o.y), ph = 5 * t + 1.25 * sin(2 * t + s) + s + o.y * 1.4, dp = 5 + 2.5 * cos(2 * t + s), m = a * (.62 + .38 * sin(3 * t + s * 2.3)), c = cos(ph);
    f.g -= float3(cos(t), 0, -sin(t)) * (sin(ph) * (1.25 + .5 * c) * dp * m * .0074 / max(length(o.xz), .12)); f.open *= 1 - .26 * m * sq(.5 - .5 * c); }
/// how much of a top belongs to the sleeve rather than to the trunk. The same as in foldAt and Folds.stand
static inline float sleeved(float3 o, bool male) { return smoothstep(-.012, .028, abs(o.x) - (male ? .205 : .180) - max(0., 1.30 - o.y) * .6); }
static inline float3 boneWay(Bone b, float3 d) { return float3(dot(float4(b.r0).xyz, d), dot(float4(b.r1).xyz, d), dot(float4(b.r2).xyz, d)); }
/// cosine of the angle between two bones' ways, and how far that is from `a` to `b` (cosines too)
static inline float bentBy(float3 p, float3 q, float a, float b) { float c = dot(p, q) * rsqrt(max(dot(p, p) * dot(q, q), 1e-12)), t = saturate((a - c) / (a - b)); return t * t * (3 - 2 * t); }
/// how far the joint is bent that moves the cloth at a place: elbow, raised arm or knee; 0 as people stand, 1 as the maps for bent limbs were made. By where the two bones point, so that a turned wrist does not count. The numbers of the bones are the same in every scan (see Fitting)
static float jointBend(float3 o, bool leg, bool male, device const Bone* B) {
    bool l = o.x > 0; float3 sd = float3(l ? 1 : -1, 1, 1); if (leg) { if (o.y > .86 || o.y < .10) return 0; float3 d = (male ? float3(0.0200, -0.9968, -0.0778) : float3(0.0350, -0.9964, -0.0770)) * sd; return bentBy(boneWay(B[l ? 73 : 77], d), boneWay(B[l ? 74 : 78], d), .94, .34); }
    float w = sleeved(o, male), up = 0, el = 0; if (w < 1 && abs(o.x) > .02) up = bentBy(boneWay(B[l ? 36 : 55], float3(.7071, -.7071, 0) * sd), boneWay(B[4], float3(0, -1, 0)), .95, .30) * smoothstep(.02, .12, abs(o.x));
    if (w > 0) { float3 d = (male ? float3(0.6331, -0.6810, 0.3681) : float3(0.6871, -0.6121, 0.3914)) * sd; el = bentBy(boneWay(B[l ? 36 : 55], d), boneWay(B[l ? 37 : 56], d), .98, .34); } return mix(up, el, w); }
/// how much further out cloth stands at a place because its joint is bent, in metres. The mesh has the folds of the hanging limb already; nothing sinks in deeper than they do. A trunk moves by a third only: aprons and straps lie on it
static float foldMove(texture2d_array<float> H, uint code, uint who, float3 o, bool leg, float bend, bool male) {
    bool firm = (code & 3) == 2; float much = float(code >> 2 & 7) / 5 * .016, w = leg ? 1 : sleeved(o, male); uint limb = leg ? 2 : (w > .5 ? 1 : 3); FoldSpot s = foldSpot(o, limb, male); float2 uv = float2(limb == 3 && (who & 1) ? -s.uv.x : s.uv.x, clamp(s.uv.y, .003, .997));
    float a = H.sample(sRep, uv, foldMap(limb, firm, (who + (o.x < 0 ? 1 : 0)) & 1), level(0)).r * much, b = H.sample(sRep, uv, limb == 3 ? 14 : 6 + limb * 2 + (firm ? 1 : 0), level(0)).r * much; float k = limb == 3 ? .35 * smoothstep(.97, .72, s.uv.y) * (1 - w) : (leg ? 1 - .7 * smoothstep(.86, .95, s.uv.y) : saturate(w * 2 - 1)); return (max(b, -.002) - max(a, -.002)) * bend * k; }
