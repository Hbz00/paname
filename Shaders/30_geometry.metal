constant bool FC_CUT [[function_constant(0)]];
constant bool FC_FADE [[function_constant(1)]];
constant bool FC_SHADOW [[function_constant(2)]];

struct VO { float4 pos [[position]]; float4 prv; float3 wp; float3 n; float2 uv; float4 col; float2 ex; float4 ob; float3 ax [[flat]]; uint mat [[flat]]; float seed [[flat]]; float fade [[flat]]; float part [[flat]]; };
/// what travels from corner to pixel: half as much as `VO`, which the pixel program puts together again
struct VT { float4 pos [[position]]; float3 prv; float3 wp; float3 n; float2 uv; float4 col; half2 ex; float4 ob; float3 ax [[flat]]; uint mat [[flat]]; float seed [[flat]]; half fade [[flat]]; float part [[flat]]; };
static inline VT thin(VO o) { VT q; q.pos = o.pos; q.prv = o.prv.xyw; q.wp = o.wp; q.n = o.n; q.uv = o.uv; q.col = o.col; q.ex = half2(o.ex); q.ob = o.ob; q.ax = o.ax; q.mat = o.mat; q.seed = o.seed; q.fade = half(o.fade); q.part = o.part; return q; }
static inline VO full(VT q, constant Frame& F) { VO o; o.pos = q.pos; o.prv = float4(q.prv.xy, 0, q.prv.z); o.wp = q.wp; o.n = q.n; o.uv = q.uv; o.col = q.col; o.ex = float2(q.ex); o.ob = q.ob; o.ax = q.ax; o.mat = q.mat; o.seed = q.seed; o.fade = q.fade; o.part = q.part; return o; }
struct Bone { packed_float4 r0, r1, r2; };

static inline float3 windAt(float3 p, float w, float t) { float g = .55 + .45 * sin(t * .7 + p.x * .05 + p.z * .04); return float3(sin(t * 1.7 + p.x * .9 + p.y * .6), sin(t * 2.3 + p.z * 1.1) * .5, cos(t * 1.9 + p.z * .8 + p.y * .5)) * w * .045 * g; }
static inline VO finish(PV v, float3 wp, float3 pp, float3 n, float4 tint, float fade, uint ov, constant Frame& F, constant Material* M) {
    VO o; uint m = v.aux & 255; float4 c = masonryColour(v, M); if (v.aux & 256) c.rgb *= tint.rgb; if (ov) { m = ov - 1; if (!(M[m].flags & F_TINTONLY)) c.rgb = tint.rgb; }
    o.wp = wp; o.n = n; o.uv = v.uv; o.col = float4(c.rgb, float((v.aux >> 16) & 255) / 255); o.ex = float2(1 - c.a, sq(float(v.aux >> 24) / 255) * 4); o.mat = m; o.seed = tint.w; o.fade = o.part = fade; o.ax = 0;
    o.ob = float4(float3(v.p), float((v.aux >> 9) & 127) / 127); o.prv = F.prevNJ * float4(pp, 1); o.pos = F.vp * float4(wp, 1); return o;
}
static inline float3 rowsMul(packed_float4 a, packed_float4 b, packed_float4 c, float4 p) { return float3(dot(float4(a), p), dot(float4(b), p), dot(float4(c), p)); }
static inline float3 rowsN(packed_float4 a, packed_float4 b, packed_float4 c, float3 n) {   // inverse transpose for a scaled rotation
    float3 A = float4(a).xyz, B = float4(b).xyz, C = float4(c).xyz; return normalize(float3(dot(cross(B, C), n), dot(cross(C, A), n), dot(cross(A, B), n))); }

vertex VO vsStatic(uint vid [[vertex_id]], uint iid [[instance_id]], device const PV* V [[buffer(0)]], device const SInst* I [[buffer(1)]], constant Frame& F [[buffer(2)]], constant Material* M [[buffer(3)]]) {
    PV v = V[vid]; SInst s = I[iid]; float4 p = float4(float3(v.p), 1); float3 wp = rowsMul(s.r0, s.r1, s.r2, p), pp = wp; float3 n = rowsN(s.r0, s.r1, s.r2, unpackN(v.n));
    float4 t = float4(s.tint); float fade = 1; if (t.w >= 2) { fade = floor(t.w * .5) / 64. - 1.; t.w = fmod(t.w, 2.); }
    uint fl = M[v.aux & 255].flags; if (fl & F_LEAF) { float w = float((v.aux >> 9) & 127) / 127 * 2; float3 wa = wp + F.org.xyz; pp = wp + windAt(wa, w, F.env.w - F.expo.w); wp += windAt(wa, w, F.env.w); }
    else if (fl & F_BARK) { float w = float((v.aux >> 9) & 127) / 127; float3 q = wp, r = float3(s.r0[3], s.r1[3], s.r2[3]); pp = q + treeWind(q, r, w, 0, F, F.env.w - F.expo.w); wp = q + treeWind(q, r, w, 0, F, F.env.w); }
    VO o = finish(v, wp, pp, n, t, fade, 0, F, M); o.ax = normalize(float3(s.r0[0], s.r1[0], s.r2[0])); return o;
}
/// goods in a shop: one model, many copies, each with its own place, dye and lamplight
struct Stand { packed_float4 r0, r1, r2; packed_float3 dye; uint light; };
vertex VO vsStand(uint vid [[vertex_id]], uint iid [[instance_id]], device const PV* V [[buffer(0)]], device const SInst& s [[buffer(1)]], constant Frame& F [[buffer(2)]], constant Material* M [[buffer(3)]], device const Stand* N [[buffer(6)]], device const ushort* L [[buffer(7)]]) {
    PV v = V[vid]; Stand k = N[iid]; v.aux = (v.aux & 0xffff) | uint(L[k.light + vid]) << 16; float3 p = rowsMul(k.r0, k.r1, k.r2, float4(float3(v.p), 1)), n = rowsN(k.r0, k.r1, k.r2, unpackN(v.n)), wp = rowsMul(s.r0, s.r1, s.r2, float4(p, 1));
    float seed = s.tint[3], fade = 1; if (seed >= 2) { fade = floor(seed * .5) / 64. - 1.; seed = fmod(seed, 2.); }
    VO o = finish(v, wp, wp, rowsN(s.r0, s.r1, s.r2, n), float4(float3(k.dye), seed), fade, 0, F, M); o.ax = normalize(float3(s.r0[0], s.r1[0], s.r2[0])); return o;
}
vertex VT vsStandT(uint vid [[vertex_id]], uint iid [[instance_id]], device const PV* V [[buffer(0)]], device const SInst& s [[buffer(1)]], constant Frame& F [[buffer(2)]], constant Material* M [[buffer(3)]], device const Stand* N [[buffer(6)]], device const ushort* L [[buffer(7)]]) {
    PV v = V[vid]; Stand k = N[iid]; v.aux = (v.aux & 0xffff) | uint(L[k.light + vid]) << 16; float3 p = rowsMul(k.r0, k.r1, k.r2, float4(float3(v.p), 1)), n = rowsN(k.r0, k.r1, k.r2, unpackN(v.n)), wp = rowsMul(s.r0, s.r1, s.r2, float4(p, 1));
    float seed = s.tint[3], fade = 1; if (seed >= 2) { fade = floor(seed * .5) / 64. - 1.; seed = fmod(seed, 2.); }
    VO o = finish(v, wp, wp, rowsN(s.r0, s.r1, s.r2, n), float4(float3(k.dye), seed), fade, 0, F, M); o.ax = normalize(float3(s.r0[0], s.r1[0], s.r2[0])); return thin(o);
}
// The clean entry points specialise away the dent reads. Rigid ids.w keeps lost history in bit 0,
// the origin (body, hinge, fork or mudguard) in bits 1 and 2, the row in 3..18 and ray ownership in bit 19.
// A buffer can be null at run time. Specialise here so the cached program contains no fold evaluator.
template<bool baked = false>
static inline __attribute__((always_inline)) VO rigidVertex(PV v, device const DInst& s, constant Frame& F, constant Material* M, bool halo, device const float4* rows = nullptr, device const uint2* cache = nullptr, uint vid = 0) {
    float3 p = float3(v.p), q = p, before = p, n = unpackN(v.n); uint id = 0, mask = 0;
    if (baked) {
        id = (s.ids.w >> 3) & 65535;
        if (s.ids.w & 6) q += dentOrigin(rows + id, (s.ids.w >> 1) & 3);
        uint at = dentIndex(cache[vid >> 5], vid);
        if (at) {
            uint2 w = cache[at]; mask = w.x >> 24;
            if ((w.x & 0xffffff) | (w.y & 2047)) { p += bakedMove(w); before = p; n = bakedNormal(w); }
        }
    } else if (rows) {
        id = (s.ids.w >> 3) & 65535; uint role = (s.ids.w >> 1) & 3; device const float4* D = rows + id;
        q += dentOrigin(D, role);
        float3 move = dentOffset(q, D, role, dentTag(v), false, mask);
        before += D[0].y < 0 ? move : dentOffset(q, D, role, dentTag(v), true);
        if (length_squared(move) > .000016) mask |= 64;
        p += move; n = dentNormal(q, n, move, D, role, dentTag(v));
    }
    VO o = finish(v, rowsMul(s.r0, s.r1, s.r2, float4(p, 1)), rowsMul(s.p0, s.p1, s.p2, float4(before, 1)),
                  rowsN(s.r0, s.r1, s.r2, n), float4(s.tint), 1, s.ids.z, F, M);
    if ((baked || rows) && !(s.ids.w & (1u << 19))) mask &= ~64u;
    if (mask == 128) o.pos = float4(0, 0, -1, 1);
    o.ob.xyz = o.ax = q; o.mat |= (id << 8) | (mask << 24); o.fade = as_type<float>(s.ids.y); if (s.ids.x) o.part = as_type<float>(s.ids.x);
    if (s.ids.w & 1) o.prv.w = -1;
    if (M[v.aux & 255].flags & F_PLATE) { float r = fract(s.tint[3] * 7.31); if (F.org.w > .5) { uint k = uint(r * 63.99); o.uv = o.uv * .5 + float2(k & 3, k >> 2) * float2(.25, .0625); } else { uint k = uint(r * 15.99); o.uv += float2(k & 1, k >> 1) * float2(.5, .125); } }      // every car its own number
    if (halo && (M[v.aux & 255].flags & F_DECAL) && o.ob.w > 0) {      // glare round a lamp: turned to the eye, clear of the bodywork, never smaller than a few pixels
        float3 d = o.wp - F.cam.xyz; float di = length(d), r = max(o.ob.w, di * .0036); float2 q = v.uv * 2 - 1; o.wp += (F.right.xyz * q.x + F.up.xyz * q.y) * r; o.ob.w /= r; o.wp = mix(o.wp, F.cam.xyz, min(.6 / di, .3)); o.pos = F.vp * float4(o.wp, 1); }
    return o;
}
vertex VO vsDyn(uint vid [[vertex_id]], device const PV* V [[buffer(0)]], device const DInst& s [[buffer(1)]], constant Frame& F [[buffer(2)]], constant Material* M [[buffer(3)]]) { return rigidVertex(V[vid], s, F, M, true); }
vertex VT vsDynT(uint vid [[vertex_id]], device const PV* V [[buffer(0)]], device const DInst& s [[buffer(1)]], constant Frame& F [[buffer(2)]], constant Material* M [[buffer(3)]]) { return thin(rigidVertex(V[vid], s, F, M, false)); }
vertex VO vsDent(uint vid [[vertex_id]], device const PV* V [[buffer(0)]], device const DInst& s [[buffer(1)]], constant Frame& F [[buffer(2)]], constant Material* M [[buffer(3)]], device const float4* rows [[buffer(13)]]) { return rigidVertex(V[vid], s, F, M, true, rows); }
vertex VO vsBaked(uint vid [[vertex_id]], device const PV* V [[buffer(0)]], device const DInst& s [[buffer(1)]], constant Frame& F [[buffer(2)]], constant Material* M [[buffer(3)]], device const float4* rows [[buffer(13)]], device const uint2* cache [[buffer(14)]]) { return rigidVertex<true>(V[vid], s, F, M, true, rows, cache, vid); }
vertex VT vsDentT(uint vid [[vertex_id]], device const PV* V [[buffer(0)]], device const DInst& s [[buffer(1)]], constant Frame& F [[buffer(2)]], constant Material* M [[buffer(3)]], device const float4* rows [[buffer(13)]]) { return thin(rigidVertex(V[vid], s, F, M, false, rows)); }
vertex VT vsBakedT(uint vid [[vertex_id]], device const PV* V [[buffer(0)]], device const DInst& s [[buffer(1)]], constant Frame& F [[buffer(2)]], constant Material* M [[buffer(3)]], device const float4* rows [[buffer(13)]], device const uint2* cache [[buffer(14)]]) { return thin(rigidVertex<true>(V[vid], s, F, M, false, rows, cache, vid)); }
vertex VT vsStaticT(uint vid [[vertex_id]], uint iid [[instance_id]], device const PV* V [[buffer(0)]], device const SInst* I [[buffer(1)]], constant Frame& F [[buffer(2)]], constant Material* M [[buffer(3)]]) {
    PV v = V[vid]; SInst s = I[iid]; float4 p = float4(float3(v.p), 1); float3 wp = rowsMul(s.r0, s.r1, s.r2, p), pp = wp; float3 n = rowsN(s.r0, s.r1, s.r2, unpackN(v.n));
    float4 t = float4(s.tint); float fade = 1; if (t.w >= 2) { fade = floor(t.w * .5) / 64. - 1.; t.w = fmod(t.w, 2.); }
    uint fl = M[v.aux & 255].flags; if (fl & F_LEAF) { float w = float((v.aux >> 9) & 127) / 127 * 2; pp = wp + windAt(wp + F.org.xyz, w, F.env.w - F.expo.w); wp += windAt(wp + F.org.xyz, w, F.env.w); }
    else if (fl & F_BARK) { float w = float((v.aux >> 9) & 127) / 127; float3 q = wp, r = float3(s.r0[3], s.r1[3], s.r2[3]); pp = q + treeWind(q, r, w, 0, F, F.env.w - F.expo.w); wp = q + treeWind(q, r, w, 0, F, F.env.w); }
    VO o = finish(v, wp, pp, n, t, fade, 0, F, M); o.ax = normalize(float3(s.r0[0], s.r1[0], s.r2[0])); return thin(o);
}
struct SkinV { uchar4 i; uchar4 w; };
vertex VO vsSkin(uint vid [[vertex_id]], device const PV* V [[buffer(0)]], device const DInst& s [[buffer(1)]], constant Frame& F [[buffer(2)]], constant Material* M [[buffer(3)]], device const SkinV* K [[buffer(4)]], device const Bone* B [[buffer(5)]]) {
    PV v = V[vid]; SkinV k = K[vid]; float4 p = float4(float3(v.p), 1); float3 n0 = unpackN(v.n), c = 0, q = 0, n = 0;
    for (int j = 0; j < 4; j++) { float w = k.w[j] / 255.; if (w <= 0) continue; Bone b = B[s.ids.x + k.i[j]], a = B[s.ids.y + k.i[j]]; c += w * rowsMul(b.r0, b.r1, b.r2, p); q += w * rowsMul(a.r0, a.r1, a.r2, p); n += w * float3(dot(float4(b.r0).xyz, n0), dot(float4(b.r1).xyz, n0), dot(float4(b.r2).xyz, n0)); }
    VO o = finish(v, c, q, normalize(n), float4(s.tint), 1, s.ids.z, F, M); o.ax = float3(v.p); if (s.ids.x == s.ids.y) o.prv.w = -1; return o;
}

struct GOut { float4 alb [[color(0)]]; float4 nrm [[color(1)]]; float2 mot [[color(2)]]; float4 emi [[color(3)]]; float4 misc [[color(4)]]; };

static inline float3x3 cotFrame(float3 n, float3 p, float2 uv) { float3 a = dfdx(p), b = dfdy(p); float2 c = dfdx(uv), d = dfdy(uv); float3 e = cross(b, n), f = cross(n, a); float3 T = e * c.x + f * d.x, B = e * c.y + f * d.y; float i = rsqrt(max(max(dot(T, T), dot(B, B)), 1e-16)); return float3x3(T * i, B * i, n); }

/// back wall of a room in a real town: a chimney piece with its mirror, books, a kitchen, a cupboard, pictures or a door to the next room. g: metres along and up
static float3 parlour(float2 g, float W, float H, float3 wall, float s, float s2, float s3) {
    float3 c = wall * (g.y > H - .16 ? 1.12 : 1.); if (abs(g.y - (H - .17)) < .012) c *= .6; float kind = fract(s * 7.3 + s3 * 3.1), x = g.x - W * (.34 + .32 * s3);
    if (g.y < .11) c = float3(.70, .68, .63); else if (s > .55 && g.y < .92) { float e = abs(fract(g.x / .9) - .5) * .9; c = wall * (e > .36 && e < .375 ? .7 : 1.05); if (g.y > .89) c *= 1.15; }
    if (kind < .27) {      // marble chimney piece, gilt mirror over it
        if (abs(x) < .70 && g.y < 1.10) { c = float3(.68, .66, .62) * (g.y > 1.04 ? 1.1 : (g.y > .99 ? .7 : 1.)); if (abs(x) < .44 && g.y < .82) c = float3(.035, .030, .028); }
        else if (abs(x) < .56 && g.y > 1.16 && g.y < 2.45 - .25 * sq(x / .56)) { float e = min(.56 - abs(x), g.y - 1.16); c = e < .06 ? float3(.44, .31, .11) : wall * .45 + float3(.16, .18, .20) * smoothstep(1.2, 2.4, g.y); }
        if (g.y > 1.10 && g.y < 1.36 && abs(abs(x) - .52) < .05) c = float3(.52, .47, .40); }
    else if (kind < .47) { if (abs(x) < .95 && g.y < 2.35) { float2 f = float2(fract((x + .95) / .63) * .63, fract(g.y / .335) * .335); float b = floor(g.x / .034), e = hash2(float2(b, floor(g.y / .335) + s * 40)); c = min(f.x, .63 - f.x) < .018 || f.y < .022 ? float3(.24, .15, .085) : (f.y < .17 + .11 * e && e > .10 ? ware(fract(e * 5.3 + s)) * (.8 + .4 * e) : float3(.055, .040, .030)); } }
    else if (kind < .62) { if (g.y < .92) c = (s2 > .5 ? float3(.62, .62, .60) : float3(.20, .30, .30)) * (abs(fract(g.x / .6) - .5) > .485 ? .6 : 1.); else if (g.y < .96) c = float3(.34, .25, .17); else if (g.y < 1.46) { float2 f = fract(g / .10); c = float3(.70, .70, .67) * (min(f.x, f.y) < .06 ? .8 : 1.); } else if (g.y < 2.2 && fract(g.x / 1.8 + s) > .33) c = (s2 > .5 ? float3(.66, .66, .64) : float3(.24, .34, .34)) * (abs(fract(g.x / .6) - .5) > .485 ? .6 : 1.); }
    else if (kind < .76) { if (abs(x) < .46 && g.y < 2.15) c = abs(x) > .39 || g.y > 2.08 ? float3(.72, .70, .66) : mix(float3(.52, .44, .32), float3(.30, .24, .17), smoothstep(2.0, .2, g.y)); }
    else if (kind < .88) { if (abs(x) < .72 && g.y < 2.05 && g.y > .08) { float e = abs(abs(x) - .36); c = float3(.23, .125, .060) * (e > .31 || g.y > 1.95 ? .75 : 1. + .2 * vnoise(g * float2(30, 3))); if (abs(x) < .006) c *= .4; } }
    if (kind > .47 && kind < .62) return c;
    float i = floor(g.x / 1.15 + s2 * 3), e0 = hash2(float2(i, s * 91)); if (e0 > .42 && kind > .47 && !(abs(x) < 1.0 && kind < .88)) { float2 z = float2(.17 + .16 * hash1(e0 * 31), .20 + .14 * hash1(e0 * 57)), a = float2((fract(g.x / 1.15 + s2 * 3) - .5) * 1.15, g.y - 1.62); float e = max(abs(a.x) - z.x, abs(a.y) - z.y); if (e < 0) c = e > -.022 ? (e0 > .7 ? float3(.42, .30, .11) : float3(.07, .055, .045)) : painting(a / (z - .022), fract(e0 * 17.3)); }
    if (g.y < .80 && g.x > W * .08 && g.x < W * (.40 + .2 * s2) && kind > .27 && kind < .47 ? false : (g.y < .78 && abs(g.x - W * (s3 > .5 ? .22 : .78)) < .62)) { float t = abs(g.x - W * (s3 > .5 ? .22 : .78)); float3 sofa = s2 < .3 ? float3(.34, .32, .28) : (s2 < .55 ? float3(.14, .20, .24) : (s2 < .8 ? float3(.42, .30, .17) : float3(.17, .22, .15))); c = sofa * (t > .50 ? .85 : (g.y > .42 ? 1. : .8)) * (t < .006 ? .6 : 1.); }
    return c; }

/// a furnished room behind every pane, found by intersecting the view ray with a box
/// emi: light that comes out of the room, cover: how much of the pane something hangs or stands behind, alb: the colour of that cloth or blind, which is lit by the street like any wall
struct Room { float3 emi; float cover; float3 alb; };
static Room room(float2 uv, float3 v, float3 n, float seed, bool shop, float night, float lights, float3 dayAmb, int kind = -1, bool close = false, bool town = false, float2 door = float2(-90, 0)) {
    float3 t = normalize(cross(float3(0, 1, 0), n)); float3 d = float3(dot(v, t), v.y, max(-dot(v, n), .02)); d.xy = select(d.xy, select(float2(-1e-4), float2(1e-4), d.xy > 0), abs(d.xy) < 1e-4);      /* never quite level, but on the right side: a wrong sign puts the wall behind the eye and lights up a row of points */ float W = shop ? 5.2 : 3.6, H = shop ? 3.3 : 2.9, D = shop ? 5.5 : 4.2;
    float3 p = float3(uv.x * W, uv.y * H, 0); float s = hash1(seed * 91.7 + 3), s2 = hash1(seed * 53.1 + 7), s3 = hash1(seed * 17.3 + 1);
    float tx = ((d.x > 0 ? W : 0) - p.x) / d.x, ty = ((d.y > 0 ? H : 0) - p.y) / d.y, tz = D / d.z; float k = min(min(tx, ty), tz); float3 h = p + d * k; float3 c;
    float3 wall = shop ? mix(float3(.55, .45, .32), float3(.75, .72, .66), s) : mix(mix(float3(.62, .58, .48), float3(.38, .46, .50), s), float3(.52, .30, .24), step(.8, s2));
    if (town && !shop) { const float3 paper[10] = { float3(.70, .68, .62), float3(.66, .60, .48), float3(.60, .62, .62), float3(.48, .54, .46), float3(.42, .50, .56), float3(.62, .50, .43), float3(.74, .73, .71), float3(.16, .24, .21), float3(.13, .18, .27), float3(.56, .47, .30) }; wall = paper[int(s2 * 9.99)]; }
    if (k == tz && town && !shop) c = parlour(float2(h.x, h.y), W, H, wall, s, s2, s3);
    else if (k == tz) { c = wall; float2 q = float2(h.x / W, h.y / H);
        if (shop) { float2 g = float2(q.x * 7, q.y * 5.0); float2 i = floor(g), f = fract(g); float sh = step(.09, f.y) * step(.03, f.x); float2 it = float2(f.x * 5, f.y); float hh = .35 + .5 * hash2(i * 7 + floor(it.x) + seed * 40); float id = hash2(i * float2(3, 11) + floor(it.x) * 1.7 + seed * 31), run = hash2(i + seed * 13); float3 gc = ware(run < .55 ? fract(run * 7.3) : id) * (.75 + .5 * id) * (.55 + .45 * smoothstep(0., .3, f.y)); float deep = mix(.45, 1., smoothstep(1.0, .55, f.y)); bool shelves = s2 > .30; c = shelves && g.y > .8 && g.y < 4.4 ? mix(float3(.16, .09, .05), mix(float3(.085, .058, .040) * deep, gc, step(f.y, hh) * step(.1, fract(it.x))), sh) : wall * (.72 + .18 * q.y);
            if (!shelves) { float2 a = abs(q - float2(.5, .60)); float fr = max(a.x / .30, a.y / .20); if (fr < 1) c = fr < .93 ? mix(float3(.26, .30, .32), wall, .35 + .4 * q.y) : float3(.30, .19, .07); if (q.y < .32) c = float3(.17, .095, .05) * (.8 + .25 * step(.06, fract(q.x * 6))); } }
        else { float2 a = abs(q - float2(.32 + .3 * s3, .56)); float fr = max(a.x / .13, a.y / .14); c = fr < 1 ? (fr < .86 ? mix(float3(.20, .28, .33), float3(.60, .42, .25), hash2(floor(q * 14) + s)) : float3(.42, .30, .12)) : c; if (q.x > .74 && q.y < .72) c = float3(.70, .67, .60) * (abs(fract((q.x - .74) * 7) - .5) > .44 ? .7 : 1.); if (q.y < .30 && q.x < .62) c = mix(float3(.25, .10, .08), float3(.12, .19, .25), s2) * (.7 + .4 * smoothstep(0., .3, q.y)); c *= q.y < .04 ? .5 : 1; }
    } else if (k == ty) { c = d.y > 0 ? float3(.80, .78, .73) : (shop ? float3(.30, .27, .23) : float3(.30, .17, .085)) * (.75 + .5 * step(.5, fract(h.x * 3.3 + floor(h.z * 1.4) * .5))); }
    else if (shop) { float2 w = float2(h.z, h.y); float id = floor(w.x / 1.5), u = fract(w.x / 1.5) - .5; c = w.y < 1.02 ? float3(.18, .10, .055) * (.72 + .3 * step(.07, fract(w.x * 2.4))) * (w.y > .97 ? 1.35 : 1.) : wall * (.70 + .10 * w.y); float2 a = abs(float2(u * 1.5, w.y - 1.78)); float fr = max(a.x / .36, a.y / .30); if (fr < 1 && hash2(float2(id, seed * 7)) > .3) c = fr < .88 ? mix(ware(hash2(float2(id + 3, seed))), float3(.50, .47, .40), .4 + .3 * sin(u * 9 + id) * sin(w.y * 7)) : float3(.14, .08, .04); }
    else c = wall * .82;
    if (shop && kind >= 0) c = interior(kind, k == tz ? 0 : (k == ty ? (d.y > 0 ? 3 : 2) : 1), h, W, H, s, s2, seed);
    // counter or table standing in the room
    if (shop && (kind < 0 || kind == 0 || kind == 1 || kind == 6 || kind == 7 || kind == 12 || kind == 15 || kind == 18 || kind == 19)) { float tc = 3.0 / d.z; float3 hc = p + d * tc; if (tc < k && hc.y < 1.05 && hc.x > .5 && hc.x < W - 1.4) { c = float3(.22, .12, .06) * (.8 + .4 * step(.5, fract(hc.x * 1.2))); h = hc; k = tc; } }
    float on = shop ? 1 : step(s3, .42) * mix(.14, .74, sq(hash1(seed * 37.7 + 2))); if (town && !shop) on = step(s3, .47) * mix(.26, .92, hash1(seed * 37.7 + 2)); float3 lc = shop ? shopTone(seed) : (hash1(seed * 13.1 + 9) > .93 ? float3(.34, .50, .95) : mix(float3(1, .54, .23), float3(1, .76, .47), s2));      // one lamp in a corner, a chandelier, a television
    float3 lp = float3(W * .5, H - .35, D * .55); float ld = length_squared(lp - h);
    float3 e = c * lc * on * lights * (shop ? 2.3 : 1.5) / (ld * .80 + .6); float lampd = length(cross(lp - p, d)) / length(d); e += lc * on * lights * smoothstep(.17, .10, lampd) * 7 * step(length(lp - p), k * length(d) + .3);
    e += c * dayAmb * exp(-h.z * (kind < 0 ? .55 : .62)) * (kind < 0 ? .20 : .17) + (shop ? c * float3(1, .84, .62) * .05 * (1 - night) : float3(0));
    if (kind >= 0 && close) { float t; float3 x = showcase(kind, p, d, seed, lc, lights, dayAmb, door, t); if (t >= 0) e = x; }
    Room r; r.emi = e; r.cover = 0; r.alb = 0;
    if (!shop) {     // what hangs or stands in the window: nothing, drapes, nets, a half curtain, a blind, plants and lamps on the sill
        float kd = hash1(seed * 71.3 + 11), kc = hash1(seed * 29.9 + 5); float2 q = uv + d.xy / d.z * float2(.12 / W, .12 / H); float e0 = abs(q.x - .5), sway = sin(q.y * 5 + s * 9) * .006;
        float fold = .5 + .5 * sin((q.x + sway) * 165 + s * 20 + 2. * sin(q.x * 37 + s * 7)); fold = .58 + .42 * fold; float3 white = float3(.80, .78, .72), cloth = kc < .45 ? white : (kc < .62 ? float3(.50, .44, .34) : (kc < .76 ? float3(.24, .30, .34) : (kc < .88 ? float3(.46, .20, .13) : float3(.30, .34, .22)))); float3 cl = cloth; float ins = 0, thin = .50;
        if (kd < .15) {}
        else if (kd < .40) { float tie = smoothstep(.0, .34, abs(q.y - .36)); ins = step(.24 + .10 * s - .17 * s * tie * step(.36, q.y) + .05 * (1 - tie), e0); thin = .38; ins = max(ins, step(.945, q.y)); }
        else if (kd < .66) { float gap = kc < .5 ? .0 : .05 + .10 * s3; ins = smoothstep(gap - .006, gap + .006, e0 + sway) * (.70 + .28 * fold); cl = white * float3(1, .99, .96); thin = .62; if (kd > .58) { float dr = step(.26 + .06 * s, e0); cl = mix(cl, cloth * .9, dr); ins = max(ins, dr * .97); } }
        else if (kd < .75) { float top = .40 + .08 * s; ins = step(q.y, top) * (.80 + .18 * fold); cl = white; thin = .60; ins = max(ins, step(abs(q.y - top - .006), .006)); }
        else if (kd < .87) { float low = .18 + .62 * s; float sl = fract(q.y * 62); ins = step(low, q.y); bool wood = kc > .6; cl = (wood ? float3(.42, .26, .13) : float3(.72, .70, .64)) * (kc < .3 ? 1. : .55 + .5 * smoothstep(.05, .5, sl)); fold = 1; thin = .46; if (abs(q.y - low) < .008) cl *= .6; }
        else { float x = q.x * 5.5 + s * 3, i = floor(x), f = fract(x) - .5, hh = hash1(i * 7.7 + seed * 61); float top = .06 + .16 * hh; float leaf = vnoise(float2(q.x * 46, q.y * 60) + s * 40); bool plant = hh > .35; float in0 = q.y < .055 ? step(abs(f), .20) : (plant ? step(.42, leaf) * step(length(float2(f * .9, (q.y - .055 - top * .55) * 6.)), .30 + .16 * hh) : step(abs(f), .16) * step(q.y, top)); ins = in0; cl = q.y < .055 ? float3(.36, .17, .09) : (plant ? float3(.07, .13, .035) * (.6 + leaf) : ware(hh * 1.7)); fold = 1; thin = .34;
            if (town && plant && q.y >= .055) { float2 lf = float2(q.x * 210, q.y * 170) + s * 40; float2 lc2 = floor(lf + float2(.5 * fmod(floor(lf.y), 2.), 0)); float sh = hash2(lc2), l2 = vnoise(lf * .45 + 3), h2 = (q.y - .055) / max(top, .05); ins = step(.36, l2 * .7 + leaf * .3) * step(length(float2(f * .9, (q.y - .055 - top * .55) * 6.)), .26 + .16 * hh + .08 * l2); cl = mix(float3(.030, .052, .020), float3(.085, .110, .050), sh * sh) * (.30 + .9 * saturate(h2 * .6 + (.5 - abs(f)) * .4)) * (hh > .8 ? float3(1.2, .9, .8) : float3(1)); } }
        float3 ce = cl * fold * lc * on * lights * .55; r.emi = mix(r.emi, ce, ins * .96); r.cover = ins; r.alb = cl * fold * thin * ins * (town ? .50 : .92);        /* daylight passes the pane twice, and the reveal keeps half the sky away: nets behind real windows are far darker than the wall */
    }
    return r;
}

struct Surf { float3 alb, n, emi; float rough, metal, ao, coat, sss; float type; float alpha; float shade = 0; };

/// Looks into the depth of a surface: moves the reading point to where the eye really meets the stone, and says how much sun the ridges around it block.
/// U and V are the directions in which the picture runs, per metre
static float reliefAt(thread float2& uv, thread float& hgt, float lod, texture2d<float> H, float deep, float3 U, float3 V, float3 n, float3 v, float3 l) {
    float c = max(-dot(v, n), .14); float3 t = (v - n * dot(v, n)) / c; float2 du = float2(dot(t, U), dot(t, V)) * deep; int N = clamp(int(mix(20., 7., saturate(c * 1.1))), 7, 20); float dl = 1. / N, L = 1, h0 = 1, h1 = 1; float2 u = uv;
    for (int i = 0; i < N; i++) { h1 = H.sample(sTri, u, level(lod)).a; if (h1 >= L) break; h0 = h1; L -= dl; u += du * dl; }
    float a = h1 - L, b = (L + dl) - h0, w = L >= 1 ? 0 : saturate(a / max(a + b, 1e-4)); u -= du * dl * w; L = min(L + dl * w, 1.); uv = u; hgt = L;
    float nl = dot(n, l); if (nl < .04) return 0; float3 s = (l - n * nl) / max(nl, .12); float2 su = float2(dot(s, U), dot(s, V)) * deep; float o = 0; for (int i = 1; i <= 6; i++) { float k = i / 6. ; float z = L + (1 - L) * k; o = max(o, (H.sample(sTri, u + su * (z - L), level(lod)).a - z) * (1.15 - k * .6)); } return saturate(o * 7);
}

/// lamplight baked into a shop, and its spotlights mirrored in whatever is glossy there
static void indoors(thread Surf& s, float got, float3 wp, float3 v, float seed, constant Frame& F) {
    s.emi *= mix(3.6, 2.2, F.expo.y); float3 lamp = shopLamp(seed, F.expo.y) * got, r = reflect(v, s.n); s.emi += s.alb * (1 - .7 * s.metal) * lamp;
    if (r.y > .12) { float t = max(3.15 - wp.y, .1) / r.y; float2 f = fract((wp.xz + r.xz * t) / 1.1) - .5; float a = .10 + s.rough * s.rough * 1.5; float3 f0 = mix(float3(.04 + .05 * s.coat), s.alb, s.metal); float nv = saturate(-dot(s.n, v)); s.emi += lamp * (f0 + (1 - f0) * pow(1 - nv, 5.) * (1 - s.rough)) * exp(-dot(f, f) / (a * a) - t * .12) * min(.055 / (a * a), 6.) * .8; }
}
/// the same in a real town: few streaks a hand wide and more, with soft edges, each as long as the water that made it; what stands out (a moulding) is only dull
static void stained(thread float3& alb, thread float& rough, float g, float3 wp, float up, float dist) {
    float along = dot(wp.xz, float2(.96, .8)), y = wp.y; float2 a = vnoise2(float2(along * .62 + 3, y * .17)); along += (a.x - .5) * .22; float broad = vnoise(float2(along * 1.9 + 11, y * .16)), run = vnoise(float2(along * 5.3, y * .23 + a.y * 2)), soft = vnoise(float2(along * 1.1, y * 1.3) + 31);
    float st = broad * .46 + run * .34 * (.35 + .65 * a.y) + soft * .20 * (1 - up), low = .80 - .52 * g, k = smoothstep(low, low + .46, st) * (.18 + .52 * g); if (dist < 30) k *= .82 + .36 * vnoise(float2(along * 17, y * 6)); if (k <= .002) return;
    float3 soot = mix(float3(.40, .385, .36), float3(.55, .49, .41), vnoise(wp.xz * .9 + wp.y * .7)); alb *= mix(float3(1), soot, saturate(k)); rough = mix(rough, .95, k * .5);
}
/// soot, rain streaks and splashes on a wall, strongest where the builder of the wall says water runs or never reaches (0...1)
static void weathered(thread float3& alb, thread float& rough, float g, float3 wp, float up, float dist) {
    float along = dot(wp.xz, float2(.96, .8)), y = wp.y; float2 a = vnoise2(float2(along * 1.45 + 3, y * .26));      // the streaks wander, stand close here and far apart there, and leave whole stretches clean
    along += (a.x - .5) * .34 + (a.y - .5) * .16; float2 c = vnoise2(float2(along * 3.1, y * 2.2)); float low = .92 - g * .95 - .28 * g, st = c.x * .25 + (a.x - .5) * .22 - smoothstep(.52, .84, a.y) * .26 + .04, wide = .55 * (.50 + a.x), fine = .28 * (1.55 - 1.1 * a.x);
    if (st + wide + fine <= low) return; along += (c.y - .5) * .030; st += vnoise(float2(along * 13, y * .55)) * wide; if (st + fine <= low) return; st += (dist < 40 ? vnoise(float2(along * 41, y * 1.3 + 7)) : .5) * fine; float k = smoothstep(low, low + .34 + .10 * g, st); if (k <= 0) return;
    float3 soot = mix(float3(.36, .345, .32), float3(.50, .44, .36), dist < 70 ? vnoise(wp.xz * 1.3 + wp.y) : .5); alb *= mix(float3(1), soot, saturate(k * (.42 + .80 * g))); rough = mix(rough, .95, k * .5);
}

// ---- streets and pavements. uv carries where on the street a point lies, in metres:
// road: across from the middle of the street, 512 * street class + distance along    pavement, kerb, gutter: along the kerb, across from it
constant uint G_ROAD = 1u << 26, G_FOOT = 1u << 27, G_SLAB = 1u << 28, G_SETT = 1u << 29, G_KERB = 1u << 30, G_PAINT = 1u << 31, G_ALL = 0x7C000000u;      // paint without road: a stain laid over the ground
/// distance to the nearest upright joint in a row of stones of uneven length. x: distance, y: number of the stone, z: side
static inline float3 stones(float x, float jit, float salt) { float c = floor(x); float a = c + (hash2(float2(c, salt)) - .5) * jit, b = c + 1 + (hash2(float2(c + 1, salt)) - .5) * jit; if (x < a) { b = a; c -= 1; a = c + (hash2(float2(c, salt)) - .5) * jit; } else if (x > b) { a = b; c += 1; b = c + 1 + (hash2(float2(c + 1, salt)) - .5) * jit; } return x - a < b - x ? float3(x - a, c, 1) : float3(b - x, c, -1); }
/// a groove of half width h seen through a footprint of width w: how much of the pixel it fills
static inline float groove(float d, float h, float w) { return smoothstep(h + w * .75, max(h - w * .75, 0.), d) * min(1., 2 * h / max(w, 1e-4) + .25 * step(w, h * 4)); }

constexpr sampler sNz(filter::linear, mip_filter::linear, address::repeat, max_anisotropy(2));
/// fine grain near by, its average far off, where no grain can be seen
static float4 grain(texture2d<float> t, float2 u, float2 gx, float2 gy, float dist) { return dist > 55 ? t.sample(sNz, u, level(9)) : t.sample(sRep, u, gradient2d(gx, gy)); }

/// plain roadway chooses its reading itself, once it knows which patch it is in
static bool lateRoad(Material m, constant Frame& F) { return (m.flags & (G_ROAD | G_PAINT | F_WORLD)) == (G_ROAD | F_WORLD) && (F.idx.w >> 24 & 1); }
static Surf groundOf(VO in, Material m, float4 a, float4 nm, float2 uv, float2 gx, float2 gy, float3x3 fr, float3 n, float3 v, float dist, float shade, constant Frame& F, device const Tex& T) {
    Surf s; s.emi = 0; s.metal = 0; s.coat = 0; s.sss = 0; s.type = 0; s.alpha = 1; s.shade = shade; float3 wp = in.wp; float2 w2 = wp.xz, og = F.org.xz, st = in.uv; float wet = F.env.y; s.ao = mix(1., nm.w, .8);
    float px = max(length(dfdx(wp)), length(dfdy(wp))) * F.out.z, close = 1 - smoothstep(8., 26., dist);          // size of a pixel on the ground
    texture2d<float> N = T.t[m.emi]; float4 n0 = N.sample(sNz, onWorld(float2(.8, .6) * w2.x / 41 + float2(-.6, .8) * w2.y / 41, float2(.8, .6) * og.x / 41 + float2(-.6, .8) * og.y / 41)), n1 = N.sample(sNz, onWorld(w2 / 7.3, og / 7.3) + n0.xy * .06);
    // the roadway is read in two directions, by patches, so that nothing repeats. Each point needs one of the two, and only the seams between the patches need both
    float again = 0; float4 a2 = 0, b2 = 0; if (m.flags & G_ROAD) { bool late = lateRoad(m, F); again = (late ? smoothstep(.44, .56, n1.x) : smoothstep(.40, .60, n1.x)) * close;
        if (again > .01) { float2 u2 = m.flags & F_WORLD ? onWorld(float2x2(.829, .559, -.559, .829) * (uv - fract(og * m.scale)) * .73, float2x2(.829, .559, -.559, .829) * og * m.scale * .73) + 3.7 : float2x2(.829, .559, -.559, .829) * uv * .73 + 3.7; a2 = T.t[m.alb].sample(sRep, u2, gradient2d(gx * .73, gy * .73)); b2 = T.t[m.nrm].sample(sRep, u2, gradient2d(gx * .73, gy * .73)); }
        if (late) { if (again > .97) { a = a2; nm = b2; again = 0; } else { a = grain(T.t[m.alb], uv, gx, gy, dist); nm = grain(T.t[m.nrm], uv, gx, gy, dist); } s.ao = mix(1., nm.w, .8); } }
    float3 alb = a.rgb, tint = in.col.rgb; float2 bump = (nm.xy * 2 - 1) * m.nstr; float rough = clamp(nm.z * m.rough * 2, .02, 1.), low = 0, soak = 1, film = 0;      // low: how much deeper than its surroundings, soak: how dark it gets when wet, film: water on a dry day
    float2 tilt = 0;            // extra slope along the uv axes, for joints and uneven stones

    if (m.flags & G_ROAD) {
        bool paint = m.flags & G_PAINT, plain = (m.flags & F_WORLD); float cls = floor(st.y / 512), o = abs(st.x), run = st.y - cls * 512, wear = plain ? in.col.a : 0;
        if (again > 0) { float k = again; if (!paint) alb = mix(alb, a2.rgb, k); bump = mix(bump, b2.xy * 2 - 1, k); rough = mix(rough, b2.z, k); a.a = mix(a.a, a2.a, k); }
        float body = paint ? .125 : 1, hgt = paint ? 1 - nm.w * .5 : a.a;
        // lanes: two polished bands under the wheels, a dark drip line between them, dust where nothing drives
        bool town = F.org.w > .5; float3 L = cls < .5 ? float3(1.9, 99, 99) : cls < 1.5 ? float3(2.3, 99, 99) : cls < 2.5 ? float3(2.1, 5.3, 99) : cls < 3.5 ? float3(2.1, 6.1, 10.1) : float3(3.1, 99, 99); float3 q = abs(o - L); float d = min3(q.x, q.y, q.z), wob = (n0.y - .5) * .5;
        float tyre = exp(-sq((d - .76 + wob * .3) / .27)) * wear * (.65 + .7 * n1.x), drip = exp(-sq((d + wob * .2) / .36)) * wear * (.5 + n1.y), hw = cls < .5 ? 5.25 : cls < 1.5 ? 6.25 : cls < 2.5 ? 8.5 : cls < 3.5 ? 12.5 : 8.5, edge = smoothstep(2.6, .2, hw - o) * step(.01, wear + step(o, hw - .01)); if (town) edge *= saturate(wear * 1.6) * smoothstep(-.9, -.1, hw - o);
        float3 base = paint ? (town ? float3(.0595) : float3(.058, .059, .062)) : town ? mix(float3(.085), alb, .60) * .5 : alb * float3(.48, .497, .523); base *= 1 + (town ? .20 : .30) * tyre - (town ? .30 : .30) * drip; rough -= (town ? .09 : .20) * tyre + (town ? .07 : .10) * drip; bump *= 1 - .45 * tyre;
        base *= .78 + .44 * n0.x; base *= .88 + .24 * n1.x; if (town) base *= 1.7;      /* streets worn grey for years, not new tar: measured against the kerbs and walls of 48 street photographs */ base = mix(base, base * float3(.84, .78, .70), edge * (.35 + .5 * n1.y));
        // oil under standing cars, thin cracks where the road is tired
        float mid = 1 - smoothstep(40., 62., dist); float4 n3 = mid > 0 ? N.sample(sNz, onWorld(w2 / 3.1, og / 3.1) + n1.xy * .05 + .37) : float4(.5); float oil = smoothstep(.50, 1.05, n3.w * .55 + n1.y * .55) * (.10 + .90 * edge); base *= 1 - .42 * oil; rough -= .20 * oil;
        float tired = town ? .6 * smoothstep(.70, .84, n0.y * .6 + n0.w * .1 + n0.x * .4) : smoothstep(.56, .72, n0.y * .6 + n0.w * .1 + n0.x * .4) /* a town mends its roads: one length in ten is cracked */, cr = mid > 0 ? N.sample(sNz, onWorld(float2(.94, .34) * w2.x / 11 + float2(-.34, .94) * w2.y / 11, float2(.94, .34) * og.x / 11 + float2(-.34, .94) * og.y / 11)).b : 0.; float cw = max(.035, px * 3.2), ck = smoothstep(1 - cw * 1.6, 1 - cw * .3, cr) * tired * saturate(.045 / cw + .15) * mid; base *= 1 - .72 * ck; low += ck * .1; bump *= 1 - ck * .5;
        base *= tint; low += .05 * tyre + .10 * edge + .10 * (1 - hgt) + .16 * (n1.x - .5); soak = .46; alb = base; if (town) low += .03 * tyre - .10 * edge - .03; (void)body; (void)run;
        if (paint) {        // paint sits in the pits and goes first from the stone tops, most of all under the wheels
            bool pic = !plain; float mask = pic ? a.a : 1; float lm = lum(tint); bool tar = !pic && lm < .1;
            if (pic) s.alpha = a.a;
            float4 n2 = N.sample(sNz, onWorld(w2 / 1.9, og / 1.9) + .3); float gone = (1 - in.col.a) + .28 * tyre, grit = mid > 0 ? mix(.5, N.sample(sNz, onWorld(w2 / .43, og / .43) + .7).w, mid) : .5, fine = close > 0 ? mix(.5, N.sample(sNz, onWorld(w2 / .137, og / .137) + .2).w, close) : .5, bite = n2.w * .16 + grit * .26 + fine * .20 * (.3 + .7 * close) + n1.y * .24 + (hgt - .4) * .55 * close; float keep = tar ? 1 : smoothstep(1.02, .72, bite + gone * .62); float3 c = tar ? tint : (pic ? a.rgb * tint : tint) * (.62 + .30 * n2.y + .14 * n0.x) * (1 - .30 * drip - .22 * tyre);
            alb = tar ? c : mix(base / max(tint, .05) * .9, c, keep * mask); rough = tar ? .34 + .2 * n1.y : mix(rough, .58, keep); bump *= tar ? .35 : mix(1., .55, keep); soak = mix(.46, .74, keep); low -= .05 * keep; }
    } else if ((m.flags & G_FOOT) && F.org.w > .5) {
        // a real town: every length of asphalt knows its own place, see TownPave. Seams, dirt at the kerb and at the foot of the houses, fine cracks, spills, chewing gum
        float x = abs(st.x), lq = floor(x / 32), wq = floor(st.y / 32), al = x - lq * 32 - 1, ac = st.y - wq * 32 - 1; bool laid = lq > 0 && wq > 0, mended = laid && st.x < 0, house = wq >= 128; float L = lq * .1, W = (house ? wq - 128 : wq) * .1, seam = laid ? min(al, L - al) : 9, kerb = laid && !mended ? ac : 9, wall = house ? W - ac : 9; if (laid && !house) seam = min(seam, W - ac); if (mended) seam = min(seam, ac);
        float4 n2 = N.sample(sNz, onWorld(float2(.6, .8) * w2.x / 17 + float2(-.8, .6) * w2.y / 17, float2(.6, .8) * og.x / 17 + float2(-.8, .6) * og.y / 17)); float mid = 1 - smoothstep(18., 30., dist), cr = mid > 0 ? N.sample(sNz, onWorld(float2(.94, .34) * w2.x / 9 + float2(-.34, .94) * w2.y / 9, float2(.94, .34) * og.x / 9 + float2(-.34, .94) * og.y / 9)).b : 0.;
        bool gutter = st.y < 0; alb *= float3(.90, .89, .875) * (.84 + .32 * n0.x) * (.86 + .28 * n1.x); float ln = groove(abs(seam + (n1.w - .5) * .012), mended ? .011 : .006, px), lip = laid ? smoothstep(.09, .0, seam) : 0.; alb *= 1 - .13 * lip * n1.y; alb = mix(alb, float3(.020, .020, .021), ln * .78); rough -= .30 * ln + .08 * lip * n1.y; low += .12 * ln;
        // grey dust and grit gather along the kerb, dirt and splashes at the foot of the houses
        float foot = smoothstep(.62, .02, wall + (n2.y - .5) * .75 + (n1.w - .5) * .22), hug = smoothstep(.09, .0, wall + (n1.x - .5) * .05); alb = mix(alb, alb * float3(.60, .57, .48), foot * .72); alb *= 1 - .42 * hug; float run = smoothstep(.55, .78, n1.y * .62 + n2.w * .38) * smoothstep(1.7, .15, wall); alb *= 1 - .34 * run; rough -= .10 * run; float grit = smoothstep(.75, .0, kerb + (n1.x - .5) * .5); alb = mix(alb, alb * float3(.80, .76, .69), grit * .75);
        float tired = smoothstep(.53, .72, n2.x * .55 + n0.w * .20 + n0.y * .25) * (mended ? .2 : 1.), cw = max(.017, px * 2.6), ck = smoothstep(1 - cw * 1.6, 1 - cw * .3, cr) * tired * saturate(.019 / cw + .08) * mid; alb *= 1 - .58 * ck; bump *= 1 - ck * .5; low += .08 * ck;
        float sp = smoothstep(.56, .86, n2.y * .40 + n1.y * .36 + n1.w * .24) * (.35 + .65 * smoothstep(.40, .62, n2.x)); alb *= 1 - .30 * sp; rough -= .10 * sp; alb *= .92 + .16 * smoothstep(.3, .7, n2.x); if (!laid) alb *= .92;
        if (dist < 11) { float2 q = (w2 + og) * 2.7, c = floor(q), h = hash22(c + 13); float k = 1 - smoothstep(7., 11., dist); if (h.x > .90 - .42 * smoothstep(.35, .75, n0.y)) { float2 e = fract(q) - .2 - .6 * hash22(c + 71); float r = .010 + .014 * h.y, d = length(e * float2(1, .8 + .5 * h.y)) / 2.7, g = smoothstep(r, r * .62, d) * k; alb = mix(alb, h.y > .72 ? alb * 1.35 + .02 : alb * .50, g * .85); rough = mix(rough, .55, g); } }      // chewing gum, pale while it is new and black later
        low += .34 * (n1.x - .5) + .20 * (n0.w - .5) + .22 * (n2.y - .5) - .015 + .07 * smoothstep(1.6, .2, kerb) + (mended ? .04 : 0.); soak = .36 + .10 * n1.y; alb *= tint;
        if (gutter) {       // the smooth strip along the kerb: in some streets paler than the road, in others hardly to be told from it; dirt and damp at the stone
            float far = -st.y, dirt = smoothstep(.13, .0, far + (n1.x - .5) * .10); alb *= mix(.64, .96, smoothstep(.40, .62, n2.x)); alb *= 1 - .50 * dirt; low += .20 + .14 * dirt;
            if (F.air.y > .01) { float4 wide = N.sample(sNz, onWorld(w2 / 173, og / 173) + .61); float t = F.env.w; float2 q = float2(st.x * .21 - t * .11, far * 1.7), r = float2(st.x * .83 - t * .34, far * 3.1); float run = N.sample(sNz, q).x * .6 + N.sample(sNz, r).y * .4; film = F.air.y * smoothstep(.56, .66, wide.z) * smoothstep(.24, .05, far + (run - .5) * .22) * smoothstep(.36, .56, run) * in.col.a; }       // early in the day, in a few streets, a thin stream along the kerb
        }
    } else if (m.flags & G_FOOT) {
        // poured in lengths, mended in squares
        float al = st.x, ac = st.y; alb *= .80 + .40 * n0.x; alb *= .88 + .24 * n1.x; float3 j = stones(al / 5.6, .5, 7); float sd = j.x * 5.6, sm = groove(sd, .004, px); alb *= .93 + .14 * hash2(float2(j.y, 3)); alb *= 1 - .55 * sm; low += sm * .2;
        float2 c = floor(float2(al / 3.4, ac / 1.75)), f = float2(al / 3.4, ac / 1.75) - c, r = hash22(c + 31), z = hash22(c + 77); if (r.x > .80) { float2 h = float2(.16 + .28 * r.y, .20 + .22 * z.x), k = (abs(f - .5 - (z - .5) * .1) - h) * float2(3.4, 1.75); float e = max(k.x, k.y), in1 = smoothstep(px * .7, -px * .7, e); alb *= mix(1., z.y > .5 ? .74 : 1.26, in1); rough += in1 * (z.y > .5 ? -.08 : .04); float ln = groove(abs(e), .007, px); alb *= 1 - .62 * ln; low += (z.y > .6 ? .10 : -.05) * in1; }
        // gum, spills, dirt along the kerb
        float sp = smoothstep(.58, .92, n1.y * .66 + n1.w * .22 + n0.y * .18); alb *= 1 - .40 * sp; rough -= .10 * sp; alb *= mix(.80, 1., smoothstep(.28, 1.0, ac));
        low += .30 * (n1.x - .5) + .16 * (n0.w - .5); soak = .44; alb *= tint;
    } else if (m.flags & G_SLAB) {
        // granite slabs in staggered rows along the kerb
        const float H = .45; float row = floor(st.y / H), len = .62 + .16 * hash1(row + 3); float3 j = stones(st.x / len + hash1(row + 11) * 7, .42, row); float dy = st.y - (row + .5) * H, ex = j.x * len, ey = H * .5 - abs(dy), id0 = hash2(float2(j.y, row)), id1 = hash2(float2(row + 5, j.y + 9)); float2 cell = float2(j.y, row);
        float2 u = st * 1.02 + hash22(cell + 3) * 17, ga = dfdx(st) * F.out.z, gb = dfdy(st) * F.out.z; float4 t0 = grain(T.t[m.alb], u, ga, gb, dist), t1 = grain(T.t[m.nrm], u, ga, gb, dist); alb = t0.rgb; bump = (t1.xy * 2 - 1) * m.nstr; rough = t1.z; s.ao = mix(1., t1.w, .8);
        float g = max(groove(ex, .0042, px), groove(ey, .0045, px)), wornE = smoothstep(.020, .004, min(ex, ey)) * close; float3 warm = mix(float3(1.03, .99, .94), float3(.95, .99, 1.04), id1); alb *= warm * (.52 + .28 * id0); alb *= .82 + .36 * n0.x; alb *= .90 + .20 * n1.x;
        alb = mix(alb, float3(.060, .055, .048) * (.7 + .8 * n1.w), g); alb *= 1 - .20 * wornE; rough = mix(rough, .95, g); float2 lean = (hash22(cell + 41) - .5) * .030; float e = min(ex, ey), bev = smoothstep(.012, .002, e) * close; tilt = lean + (ex < ey ? float2(-j.z, 0) : float2(0, sign(dy))) * bev * .55;
        float sp = smoothstep(.64, .80, n1.y * .60 + n1.w * .28 + n0.y * .2); alb *= 1 - .36 * sp * (1 - g * .5); rough -= .06 * sp; alb *= mix(.82, 1., smoothstep(.25, 1.0, st.y));
        if (id1 > .955) alb *= .72; low += .55 * g + (id0 > .82 ? .12 : 0.) + .26 * (n1.x - .5); soak = .60; if (F.org.w > .5) alb *= .78; alb *= tint;
    } else if (m.flags & G_KERB) {
        // granite kerbstones about a metre long; the face carries tyre rubber and gutter splash
        float3 j = stones(st.x / 1.02, .45, 21); float ex = j.x * 1.02, id0 = hash2(float2(j.y, 5)), id1 = hash2(float2(9, j.y)); float2 u = st * 1.05 + hash22(float2(j.y, 3)) * 13, ga = dfdx(st) * F.out.z, gb = dfdy(st) * F.out.z; float4 t0 = grain(T.t[m.alb], u, ga, gb, dist), t1 = grain(T.t[m.nrm], u, ga, gb, dist); alb = t0.rgb; bump = (t1.xy * 2 - 1) * m.nstr; rough = t1.z;
        float g = groove(ex, .0055, px), up = saturate(n.y); alb *= mix(float3(1.02, .99, .95), float3(.96, .99, 1.03), id1) * (.76 + .34 * id0) * (.84 + .32 * n0.x) * (.90 + .2 * n1.x); alb = mix(alb, float3(.055, .050, .044), g * .9);
        float bev = smoothstep(.016, .003, ex) * close; tilt = float2(-j.z * bev * .6 + (id0 - .5) * .02, (id1 - .5) * .02); float side = 1 - smoothstep(.2, .7, up); bool town = F.org.w > .5; float4 sc = N.sample(sNz, town ? float2(st.x * .46 + j.y * .37, st.y * .46 + j.y * .71) : float2(st.x * .16, st.y * 3.1 + j.y * .37)); if (town) { float4 s1 = N.sample(sNz, float2(st.x * 1.9 + j.y * .13, st.y * 2.3)); alb *= 1 - side * (.20 + .16 * smoothstep(.40, .75, sc.y) + .14 * smoothstep(.52, .80, s1.w) * smoothstep(.02, .12, st.y)); } else alb *= 1 - side * (.30 + .42 * smoothstep(.45, .75, sc.y));      /* in a town the face has stains, no grain that runs along it */ alb = mix(alb, alb * float3(.72, .70, .62), side * smoothstep(.10, .0, st.y) * .8);
        float edgeW = smoothstep(.10, .0, abs(st.y - .175)) * smoothstep(.45, .70, sc.w); alb *= 1 - .25 * edgeW; rough -= .10 * edgeW; float sp = smoothstep(.62, .80, n1.y * .60 + n1.w * .3 + n0.y * .2); alb *= 1 - .30 * sp * up; low += .5 * g; soak = .62; if (town) alb *= .60; alb *= tint;
    } else if (m.flags & G_SETT) {
        float j = 1 - smoothstep(.25, .55, a.a); alb *= .72 + .40 * n0.x; alb *= .84 + .32 * n1.x; float edgeK = smoothstep(.16, .0, st.y); alb = mix(alb, alb * float3(.70, .72, .55), j * .5 * n1.y); alb *= 1 - .35 * edgeK; low += .16 * j + .22 + .10 * edgeK + .24 * (n1.x - .5); soak = .55; alb *= tint;
        if (F.org.w > .5) { low += .16 * edgeK; if (F.air.y > .01) { float4 wide = N.sample(sNz, onWorld(w2 / 173, og / 173) + .61); float t = F.env.w; float2 q = float2(st.x * .21 - t * .11, st.y * 1.7), r = float2(st.x * .83 - t * .34, st.y * 3.1); float run = N.sample(sNz, q).x * .6 + N.sample(sNz, r).y * .4; film = F.air.y * smoothstep(.56, .66, wide.z) * smoothstep(.24, .05, st.y + (run - .5) * .22) * smoothstep(.36, .56, run) * in.col.a; } }      // early in the day, in a few streets, a thin stream along the kerb
        else film = smoothstep(.64, .80, n0.x * .62 + n0.y * .30 + .32 * smoothstep(.27, .02, st.y) + .30 * n1.x - .24) * in.col.a;        // street cleaners let water run along the kerb
    }
    s.ao *= m.flags & (G_ROAD | G_SETT) ? 1 : in.col.a;
    float2 b = bump * mix(1., .30, saturate(dist / 90)); float3 bn = fr * float3(b.x, -b.y, 1); n = normalize(all(isfinite(bn)) ? bn : n);
    if (any(tilt != 0)) { float3 ax = dfdx(wp), ay = dfdy(wp); float2 ux = dfdx(st), uy = dfdy(st); float det = ux.x * uy.y - ux.y * uy.x; if (abs(det) > 1e-12) { float3 X = (ax * uy.y - ay * ux.y) / det, Y = (ay * ux.x - ax * uy.x) / det; n = normalize(n + (normalize(X) * tilt.x + normalize(Y) * tilt.y) * (1 - smoothstep(14., 40., dist))); } }
    s.n = n; s.rough = clamp(rough, .05, 1.); s.alb = alb;
    float damp = max(wet, film * .85); if (damp > .01 && F.org.w > .5) {
        // in a town: soaked ground is dark and dull, water gathers slowly towards the low places and has a damp rim, and only the deepest of it is a mirror (type 8; 9: damp, see lightKernel)
        float up = saturate(in.n.y * 1.4 - .3), w = damp * mix(.6, 1., up), night = F.env.x; bool stream = film * .85 > wet; float pd = n0.x * .44 + n0.y * .18 + n1.x * .14 + n1.w * .05 + low, th = .88 - .25 * smoothstep(.3, 1., wet); float rim = stream ? film : smoothstep(th - .24, th + .02, pd) * up, depth = stream ? film * .55 : smoothstep(th, th + .17, pd) * up * smoothstep(.35, .9, wet);
        s.alb *= mix(1., soak, w); s.alb *= 1 - .24 * rim * w; s.rough = mix(s.rough, min(s.rough, mix(mix(.47, .37, rim) - (m.flags & G_FOOT ? .10 : 0.), mix(.35, .27, rim), night)), w * .9); float3 wn = float3(0, 1, 0);
        if (F.env.z > .02 && dist < 40 && depth > .02) { float2 rp = 0; for (int i = 0; i < 2; i++) { float2 q = (w2 + og) * (2.6 + i * 1.7) + i * 5.3, c = floor(q), f = fract(q) - .5; float2 h = hash22(c + 3) - .5; float ti = fract(F.env.w * 1.3 + hash2(c)); float2 e = f - h * .5; float l = length(e); rp += e / max(l, 1e-3) * sin(l * 60 - ti * 30) * smoothstep(.06, 0., abs(l - ti * .42)) * (1 - ti); } wn = normalize(float3(rp.x * .22 * F.env.z, 1, rp.y * .22 * F.env.z)); }
        s.n = normalize(mix(s.n, wn, max(depth, w * (.18 + .34 * rim)))); s.rough = mix(s.rough, stream ? .16 : .06, depth); s.alb *= mix(1., .60, depth); s.ao = mix(s.ao, 1, depth); s.type = depth > .55 ? 8 : 9; s.shade *= 1 - depth;
    } else if (damp > .01) {
        float up = saturate(in.n.y * 1.4 - .3), w = damp * mix(.6, 1., up); s.alb *= mix(1., soak, w); s.rough = mix(s.rough, min(s.rough, film > wet ? .46 : .30), w * .85);
        float pd = n0.x * .62 + n0.y * .22 + n1.x * .16 + low, th = film > wet ? .60 : .90 - .30 * smoothstep(.3, 1., wet), pu = smoothstep(th - .035, th + .045, pd) * up * smoothstep(.35, .9, damp); float3 wn = float3(0, 1, 0);
        if (F.env.z > .02 && dist < 40) { float2 rp = 0; for (int i = 0; i < 2; i++) { float2 q = (w2 + og) * (2.6 + i * 1.7) + i * 5.3, c = floor(q), f = fract(q) - .5; float2 h = hash22(c + 3) - .5; float ti = fract(F.env.w * 1.3 + hash2(c)); float2 e = f - h * .5; float l = length(e); rp += e / max(l, 1e-3) * sin(l * 60 - ti * 30) * smoothstep(.06, 0., abs(l - ti * .42)) * (1 - ti); } wn = normalize(float3(rp.x * .28 * F.env.z, 1, rp.y * .28 * F.env.z)); }
        float soft = w * (film > wet ? .15 : .45); s.n = normalize(mix(s.n, wn, max(pu, soft))); s.rough = mix(s.rough, film > wet ? .07 : .025, pu); s.alb *= mix(1., .62, pu); s.ao = mix(s.ao, 1, pu); s.type = pu > .5 ? 2 : 0; s.shade *= 1 - pu; }
    return s;
}

/// the outer face of a vehicle in the rain. `m`: how much water sits on this spot
static float3 rained(float3 o, float3 wp, float3 n, constant Frame& F, float k, thread float& m) {
    float3 a = dfdx(o), b = dfdy(o), c = dfdx(wp), d = dfdy(wp); float2 r = float2(dot(a.xz, c.xz) + dot(b.xz, d.xz), a.x * c.z - a.z * c.x + b.x * d.z - b.z * d.x); r = dot(r, r) > 1e-20 ? normalize(r) : float2(1, 0);      // which way it heads
    float3 no = float3(r.x * n.x + r.y * n.z, n.y, r.x * n.z - r.y * n.x); float4 w = beads(o, no, F.env.w, F.env.z); k *= smoothstep(.2, .7, F.env.y) * step(-.35, n.y); m = w.w * k; return normalize(n + float3(r.x * w.x - r.y * w.z, w.y, r.y * w.x + r.x * w.z) * .55 * k); }

// Palace glass uses the town rooms by day and the palace lighting circuit at night.
// At a distance integrate the painted bars across the pixel instead of drawing subpixel strips.
static inline float palacePane(thread Surf& s, VO in, float3 n, float3 v, float dist, constant Frame& F, constant float4* sh) {
    float storey = floor((in.uv.y + .2) * .5);
    float2 q = in.uv - float2(0, storey * 2), panes = float2(4, storey == 2 ? 5 : 9);
    float2 step = max(fwidth(in.uv), float2(.0001));
    float2 bar = abs(fract(q * panes + .5) - .5) / panes;
    float2 thick = float2(abs(q.x - .5) < .12 ? .042 : .021, .01);
    float2 cover = min(saturate((thick * .5 + step * .5 - bar) / step), thick / step);
    cover = mix(cover, thick * panes, smoothstep(.45, 1., step * panes));
    float2 edge = min(q, 1 - q);
    float2 border = saturate((float2(.049, .021) - edge) / step + .5);
    float paint = max(max(cover.x, cover.y), max(border.x, border.y));
    float seed = in.seed + storey * .317;
    float blind = hash1(seed * 71.3 + 11);
    float3 back = mix(float3(.016, .022, .025), float3(.107, .099, .082), smoothstep(.34, .69, blind));
    if (dist < 80.) {
        Room r = room(float2(.5 + (q.x - .5) * .65, .09 + q.y * .85), v, n, seed, false, F.env.x, 0., shIrr(sh, n), -1, false, true);
        float k = smoothstep(80., 46., dist);
        back = mix(back, .014 + r.alb * .64, k);
        s.emi += r.emi * (.53 * k * (1 - paint));
    }
    float shade = smoothstep(.0, .14, q.x) * smoothstep(.0, .12, edge.y);
    s.alb = mix(back, float3(.39, .36, .30), paint) * (.62 + .38 * shade);
    s.rough = mix(.103, .68, paint);
    s.coat = .28 * (1 - paint);
    s.metal = 0;
    s.ao *= .72 + .21 * shade;
    return 1 - paint;
}

// A few millimetres of relief on the sand. Lose the aggregate before it shimmers.
static inline void sandMarks(thread Surf& s, float2 p, float grain, float dist, float pixel) {
    float near = 1 - smoothstep(4.8, 7., dist);
    float2 c = p * 128, id = floor(c), rnd = hash22(id), v = fract(c) - (.4 + .2 * rnd);
    float r = .128 + .256 * rnd.x, aa = clamp(pixel * 64, .04, .39);
    float d = length(v * float2(1., 1.28 - .38 * rnd.y));
    float grit = (1 - smoothstep(r - aa, r + aa, d)) * near * (1 - smoothstep(.004, .013, pixel));
    s.alb *= 1 + grit * (.95 * rnd.y - .52);
    s.n = normalize(s.n + float3(v.x, 0, v.y) * (.81 * grit));
    float2 q = float2x2(.9989, -.047, .047, .9989) * p;
    float comb = sin(q.x * 189 + grain * 1.6 + 5 * sin(q.y * 1.81)) * smoothstep(.55, .77, vnoise(q * float2(2.6, .89)));
    s.alb *= 1 + .061 * comb * near;
    // Interrupted pairs of heel and toe impressions, with sand pushed up at the rim.
    float2 row = float2x2(.8, .6, -.6, .8) * p;
    float lane = floor(row.x);
    row.y += hash1(lane) * 14;
    float stepID = floor(row.y / .69), turn = hash2(float2(lane, stepID));
    float2 f = float2(fract(row.x) - .5 + .096 * sign(fract(stepID * .5) - .25), fract(row.y / .69) * .69 - .345);
    f.x += (turn - .5) * f.y * .61 + .043 * (grain - .5);
    float toe = length((f - float2(0, .047)) / float2(.051, .084)), heel = length((f + float2(0, .078)) / float2(.039, .048));
    float edge = min(toe, heel) + .24 * (rnd.x - .5);
    float worn = smoothstep(.52, .81, turn) * smoothstep(.44, .64, vnoise(row * .51)) * near;
    s.alb *= 1 + worn * (.061 * (1 - smoothstep(.0, .28, abs(edge - 1))) - .146 * (1 - smoothstep(.73, 1., edge)));
}

static Surf surfaceOf(VO in, bool front, constant Frame& F, constant Material* M, device const Tex& T, constant float4* sh) {
    Material m = M[in.mat]; Surf s; float3 n = normalize(in.n); if (!front && (m.flags & F_CUT) && !(m.flags & F_LEAF)) n = -n; float3 v = normalize(in.wp - F.cam.xyz); float dist = length(in.wp - F.cam.xyz); float2 uv = in.uv * m.scale, uo = 0; float3x3 fr; float3 wa = in.wp + F.org.xyz;
    if (m.flags & F_WORLD) { float3 a = abs(n); float3 q = in.wp, o = F.org.xyz; if (a.y > .62) { uv = q.xz * m.scale; uo = o.xz * m.scale; } else if (a.x > a.z) { uv = float2(q.z * -sign(n.x), -q.y) * m.scale; uo.x = o.z * -sign(n.x) * m.scale; } else { uv = float2(q.x * sign(n.z), -q.y) * m.scale; uo.x = o.x * sign(n.z) * m.scale; } uv = onWorld(uv, uo); }
    float2 gx = dfdx(uv) * F.out.z, gy = dfdy(uv) * F.out.z; if (m.flags & F_WORLD) { float l = max(length(dfdx(in.wp)), length(dfdy(in.wp))) * m.scale * F.out.z; float k = length(gx) > l * 1.8 || length(gy) > l * 1.8 ? 1 : 0; if (k > 0) { gx = float2(l, 0); gy = float2(0, l); } }
    fr = cotFrame(n, in.wp, uv);
    if (m.relief > 0 && dist < 15) {
        float3 U, V; if (m.flags & F_WORLD) { float3 e = abs(n); if (e.y > .62) { U = float3(m.scale, 0, 0); V = float3(0, 0, m.scale); } else { V = float3(0, -m.scale, 0); U = e.x > e.z ? float3(0, 0, -sign(n.x) * m.scale) : float3(sign(n.z) * m.scale, 0, 0); } }
        else { float3 px = dfdx(in.wp), py = dfdy(in.wp), e = cross(py, n), f = cross(n, px); float2 c = dfdx(uv), d = dfdy(uv); float det = dot(px, e); det = abs(det) < 1e-12 ? 1e-12 : det; U = (e * c.x + f * d.x) / det; V = (e * c.y + f * d.y) / det; }
        float2 sz = float2(T.t[m.alb].get_width(), T.t[m.alb].get_height()); float lod = max(0., .5 * log2(max(length(gx * sz), 1e-3) * max(length(gy * sz), 1e-3))); float k = 1 - smoothstep(9., 15., dist), hg = 1; float2 u = uv; float sd = reliefAt(u, hg, lod, T.t[m.alb], m.relief * k, U, V, n, v, F.sun.xyz); if (all(isfinite(u)) && length(u - uv) < .5) { uv = u; s.shade = sd * k; } }
    if (m.flags & G_ALL) { float4 a = 1, nm = float4(.5, .5, .5, 1); if (!(m.flags & (G_SLAB | G_KERB)) && !lateRoad(m, F)) { bool own = m.flags & (G_SETT | G_PAINT); a = own ? T.t[m.alb].sample(sRep, uv, gradient2d(gx, gy)) : grain(T.t[m.alb], uv, gx, gy, dist); nm = m.flags & F_WORLD ? grain(T.t[m.nrm], uv, gx, gy, dist) : T.t[m.nrm].sample(sRep, uv, gradient2d(gx, gy)); } return groundOf(in, m, a, nm, uv, gx, gy, fr, n, v, dist, s.shade, F, T); }
    float4 a = T.t[m.alb].sample(sRep, uv, gradient2d(gx, gy)); float4 nm = T.t[m.nrm].sample(sRep, uv, gradient2d(gx, gy));
    s.alpha = a.a; float2 bump = nm.xy * 2 - 1; s.rough = clamp(nm.z * m.rough * 2, .02, 1.); s.metal = m.flags & F_METALMAP ? a.a : m.metal; s.ao = mix(1., nm.w, .8) * in.col.a; s.coat = m.coat; s.sss = m.sss; s.type = 0; s.alb = a.rgb * in.col.rgb; s.emi = 0;
    if (m.flags == F_TINTONLY) {      // town enamel: one channel of white ink on the vertex colour
        float ink = saturate((a.r - .25) * 1.25 + .25); s.alb = mix(in.col.rgb, float3(.97, .97, .91), ink); }
    if ((m.flags & (F_CUT | G_PAINT)) == (F_CUT | G_PAINT)) {      // bars 18 mm thick, eight to the metre: how much of this pixel they fill, exactly, so that they never swim. uv: metres along, height
        float w = max(length(float2(dfdx(in.uv.x), dfdy(in.uv.x))) * F.out.z, 1e-4) * 1.2, x = abs(fract(in.uv.x * 8) - .5) / 8, r = .0095; float2 h = normalize(v.xz + 1e-5); float c = max(abs(dot(h, normalize(n.xz + 1e-5))), .04); r /= c; float hit = saturate((r + w * .5 - x) / w) * min(1., 2 * r / w) , all = min(16 * r, .93); s.alpha = mix(hit, all, smoothstep(.05, .11, w)) * smoothstep(1.52, 1.46, in.uv.y); }
    float night = F.env.x, wet = F.env.y, big = m.flags & (F_ROAD | F_STONE | F_FACADE) ? fbm(wa.xz * .13 + in.wp.y * .11) : 0; float nst = m.nstr;
    if (m.flags & F_ROAD) {          // break up the repeat with a second, rotated reading, then wear, patches and stains
        if (!(m.flags & F_PAVED)) { float2 u2 = onWorld(float2x2(.829, .559, -.559, .829) * (uv - fract(uo)) * .61, float2x2(.829, .559, -.559, .829) * uo * .61) + 3.7; float4 a2 = T.t[m.alb].sample(sRep, u2, gradient2d(gx * .61, gy * .61)), n2 = T.t[m.nrm].sample(sRep, u2, gradient2d(gx * .61, gy * .61)); float k = smoothstep(.38, .62, vnoise(wa.xz * .31)); s.alb = mix(s.alb, a2.rgb * in.col.rgb, k); bump = mix(bump, n2.xy * 2 - 1, k); s.rough = mix(s.rough, clamp(n2.z * m.rough * 2, .02, 1.), k); a.a = mix(a.a, a2.a, k); }
        if (m.flags & F_ASPHALT) { float2 c = floor(wa.xz / 7.3), f = fract(wa.xz / 7.3); float2 r = hash22(c + 4); if (r.x > .80) { float2 b = .16 + .24 * hash22(c + 9), o = f - .5 - (r - .5) * .1; float2 q = abs(o) - b; float d = max(q.x, q.y); float in1 = smoothstep(.004, -.004, d); s.alb = mix(s.alb, s.alb * (r.y > .5 ? .66 : 1.28), in1); float tar = smoothstep(.010, .003, abs(d)); s.alb = mix(s.alb, float3(.016), tar * .85); s.rough = mix(s.rough, .42, tar); }
            float oil = smoothstep(.60, .80, fbm(wa.xz * .55 + 31)); s.alb *= 1 - .34 * oil; s.rough -= .16 * oil; }
        if (F.org.w > .5 && (in.mat == 10 || in.mat == 11 || (m.flags & F_TINTONLY))) { bool green = in.mat == 10; float k = green ? smoothstep(4.5, 15., dist) * .96 : smoothstep(6., 24., dist) * .8; if (k > 0) { s.alb = mix(s.alb, T.t[m.alb].sample(sRep, uv, level(9)).rgb * in.col.rgb, k); bump *= 1 - k * (green ? .97 : .7); if (green) { s.shade *= 1 - k; s.ao = mix(s.ao, .82 * in.col.a, k); s.rough = mix(s.rough, .88, k); } } s.alb *= .90 + .20 * vnoise(wa.xz * float2(.62, .47) + big * 3); if (in.mat == 10) { float a0 = vnoise(wa.xz * 2.3 + 5), a1 = vnoise(wa.xz * .19 + 31), a2 = dist < 40 ? mix(vnoise(float2x2(.8, .6, -.6, .8) * wa.xz * float2(11.3, 7.9)), .5, smoothstep(22., 40., dist)) : .5, a3 = dist < 16 ? mix(vnoise(float2x2(.6, .8, -.8, .6) * wa.xz * float2(47., 29.)), .5, smoothstep(8., 16., dist)) : .5; s.alb *= .62 + .22 * a0 + .26 * a2 + .28 * a3; bump += (float2(a2, a3) - .5) * .5 * (1 - smoothstep(8., 30., dist)); s.alb = mix(s.alb, s.alb * float3(1.22, 1.04, .72), smoothstep(.48, .78, a1) * .75); s.alb = mix(s.alb, s.alb * float3(.72, .84, .80), smoothstep(.55, .25, a1) * .6); } }      // lawns and sand: blades and grains that repeat are only seen near by
        s.alb *= .76 + .46 * big; s.alb *= .88 + .22 * vnoise(wa.xz * .021 + 7);
    }
    if (m.flags & F_STONE) { float up = saturate(n.y); s.alb *= .82 + .34 * big; float drip = fbm(float2(dot(wa.xz, float2(.8, .6)) * 1.7, in.wp.y * .16)); s.alb = mix(s.alb, s.alb * float3(.62, .59, .55), smoothstep(.50, .80, drip) * .55 * (1 - up)); s.alb = mix(s.alb, s.alb * float3(.70, .71, .66), up * .4 * big); s.alb *= mix(.72, 1., smoothstep(-.2, 1.3, in.wp.y + big - .6)); if (in.ex.x > .01) { if (F.org.w > .5) stained(s.alb, s.rough, in.ex.x, wa, up, dist); else weathered(s.alb, s.rough, in.ex.x, wa, up, dist); } }
    if (F.org.w > .5 && (in.mat == 6 || in.mat == 7 || in.mat == 28)) {      // roofs of a real town: a hundred years of soot, lichen on tiles, white bloom and dark runs on zinc
        float cloud = fbm(wa.xz * .23 + wa.y * .31), fine = .5; if (dist < 240) { float2 f = length_squared(n.xz) > .005 ? normalize(n.xz) : float2(.9, .43); fine = mix(.5, vnoise(float2(dot(wa.xz, float2(-f.y, f.x)) * 2.1, dot(wa.xz, f) * .24 + wa.y * .2)), smoothstep(240., 120., dist)); } float k = cloud * .6 + fine * .4; s.alb *= .74 + .52 * cloud;
        if (in.mat == 28) { s.alb = mix(s.alb, float3(.098, .086, .060), smoothstep(.46, .74, k) * .66); s.alb = mix(s.alb, s.alb * float3(1.22, 1.06, .94), smoothstep(.52, .34, k) * .6); }
        else if (in.mat == 7) { s.alb = mix(s.alb, float3(.44, .45, .44), smoothstep(.56, .90, fine) * .14); s.alb = mix(s.alb, s.alb * float3(.70, .69, .66), smoothstep(.50, .22, fine) * .42); s.rough = min(1., s.rough + .14 * fine); }
        else s.alb = mix(s.alb, float3(.115, .118, .086), smoothstep(.50, .80, k) * .34); }
    bool chestnut = (m.flags & (F_BARK | F_TINTONLY)) == (F_BARK | F_TINTONLY);
    if (chestnut) {      // The weathering byte follows limb thickness. Young wood has yet to split.
        float age = in.ex.x;
        s.alb = mix(float3(.106, .104, .099) * in.col.rgb, s.alb, age);
        bump *= .14 + .86 * age; s.ao = mix(in.col.a, s.ao, age);
    } else {
        if ((m.flags & F_BARK) && dist < 7) { float k = 1 - smoothstep(2., 7., dist); float2 g = uv * float2(520, 430); float e0 = vnoise(g) + .6 * vnoise(g * float2(2.4, 1.7) + 9), e1 = vnoise(g + float2(.6, 0)) + .6 * vnoise((g + float2(.6, 0)) * float2(2.4, 1.7) + 9), e2 = vnoise(g + float2(0, .6)) + .6 * vnoise((g + float2(0, .6)) * float2(2.4, 1.7) + 9); bump += float2(e0 - e1, e0 - e2) * .26 * k; s.alb *= 1 + (e0 - .8) * .24 * k; }      // pores of the bark
        if ((m.flags & F_BARK) && F.org.w > .5) s.alb = max(s.alb, float3(.082, .072, .058) * in.col.rgb);      // the furrows of old bark are brown, not black
    }
    bool gravel = (m.flags & (F_ROAD | F_TINTONLY)) == (F_ROAD | F_TINTONLY);
    if ((m.flags & (F_STONE | F_ROAD)) && dist < 7 && !(m.flags & F_FACADE) && !gravel) {      // grain that only shows close up
        float k = 1 - smoothstep(2.5, 7., dist); float2 g = uv / m.scale * 210; float e0 = vnoise(g) + .5 * vnoise(g * 2.3 + 9), e1 = vnoise(g + float2(.6, 0)) + .5 * vnoise((g + float2(.6, 0)) * 2.3 + 9), e2 = vnoise(g + float2(0, .6)) + .5 * vnoise((g + float2(0, .6)) * 2.3 + 9); float kf = (m.flags & F_STONE) && in.ex.y <= 0 ? 1 - smoothstep(1.1, 3.4, dist) : 0, kc = k * (1 - .55 * kf);
        bump += float2(e0 - e1, e0 - e2) * .30 * kc; s.alb *= 1 + (e0 - .75) * .26 * kc; s.rough = clamp(s.rough + (e0 - .75) * .14 * kc, .02, 1.);
        if (kf > 0) {      // at arm's length: grain of a millimetre or two, small shells and pores in clusters, faint strokes of the mason's comb
            float2 q = uv / m.scale, f = q * 560; float a0 = vnoise(f), a1 = vnoise(f + float2(.7, 0)), a2 = vnoise(f + float2(0, .7)); bump += float2(a0 - a1, a0 - a2) * .34 * kf; s.alb *= 1 + (a0 - .5) * .22 * kf;
            float rich = vnoise(q * 3.7) * .7 + vnoise(q * 17 + 5) * .3, comb = sin((q.x * .34 + q.y) * 760 + vnoise(q * 23) * 5) * smoothstep(.45, .70, vnoise(q * float2(5, 9) + 31)); bump += float2(.34, 1) * comb * .040 * kf; s.alb *= 1 + comb * .018 * kf;
            for (int o = 0; o < 2; o++) { float2 c = (o ? float2(q.x * .82 - q.y * .57, q.x * .57 + q.y * .82) * float2(150, 180) : float2(q.x * .92 + q.y * .39, q.y * .92 - q.x * .39) * float2(58, 74)) + o * 17.3; c.x += hash2(float2(floor(c.y), 3 + o)) * 7; float2 ci = floor(c), h = hash22(ci); if (hash2(ci + 7.7) > .05 + .60 * smoothstep(.38, .78, rich)) continue; float r = (.10 + .20 * h.x * h.x), an = h.y * 3.1; float2 v = fract(c) - (.27 + .46 * h.yx); v = float2(v.x * cos(an) + v.y * sin(an), (v.y * cos(an) - v.x * sin(an)) * (1.2 + 1.3 * h.x)); float l = length(v), pit = smoothstep(r, r * .40, l); bump += v / max(l, 1e-3) * smoothstep(r * 1.25, r * .8, l) * smoothstep(r * .15, r * .7, l) * .55 * kf; s.alb *= 1 - pit * .42 * kf; s.ao *= 1 - pit * .45 * kf; } } }
    if (m.flags & F_FACADE) {        // flat facades seen from afar: drawn windows, lit rooms at night
        float e = T.t[m.emi].sample(sRep, uv, gradient2d(gx, gy)).r; s.alb *= .88 + .22 * big; if (nm.z < .16) { s.rough = .06; s.type = 1; } s.emi = farGlow(T.t[m.emi].sample(sRep, uv, gradient2d(gx, gy)).rgb * m.emis, wa, m.emis) * F.expo.y * step(.0, e); }
    else if (m.emis > 0) { float3 e = T.t[m.emi].sample(sRep, uv, gradient2d(gx, gy)).rgb * m.emis; if (m.flags & F_TINTONLY) e *= in.col.rgb; s.emi = e * ((m.flags & F_NIGHT) ? F.expo.y : 1.); if (m.flags & F_LAMP) s.emi *= in.col.rgb; }
    if (m.flags & (F_WINDOW | F_SHOPWIN)) {
        bool shop = m.flags & F_SHOPWIN; float3 amb = shIrr(sh, n) + F.sunCol.rgb * saturate(dot(n, F.sun.xyz)) * .5; bool trade = shop && F.org.w > .5; Room r = trade ? room(in.uv, v, n, in.seed, shop, night, F.expo.y, amb, int(in.seed * 32 + .01) & 31, dist < 34, false, in.col.g > .02 && in.col.g < .4 ? float2(in.col.r, in.col.g) * 5.2 + float2(0, .06) : float2(-90, 0)) : room(in.uv, v, n, in.seed + floor(in.wp.y * .3) * .137 + (F.org.w > .5 && abs(in.col.b - .125) < .01 ? hash2(floor(sqrt(in.col.rg) * 255 + .5)) : 0.), shop, night, F.expo.y, amb, -1, false, F.org.w > .5); s.emi = r.emi * .8; s.alb = .012 + r.alb; s.rough = .035; s.metal = 0; s.ao = in.col.a; s.type = 1; nst = 0; s.coat = 0;
        float2 w = in.uv * 5 + in.seed * 30; if (in.col.b < .5) { float2 k = in.col.rg - .5 + (hash22(in.col.rg * 91 + in.seed * 57) - .5) * .8; n = normalize(n + cross(float3(0, 1, 0), n) * k.x * .034 + float3(0, k.y * .034, 0)); }      // every old pane sits at its own angle
        n = normalize(n + float3(vnoise(w) - .5, vnoise(w + 9) - .5, vnoise(w + 21) - .5) * .018); s.n = n; if (in.col.b < .05 && !shop) { s.rough = .9; s.type = 0; s.n = fr[2]; } }      // blue 0: the casement stands open, no glass
    else if (m.flags & F_WATER) {
        float t = F.env.w; float2 p = in.wp.xz, og = F.org.xz; float2 b = 0; float4 q0 = T.t[m.nrm].sample(sTri, onWorld(p * .11, og * .11) + float2(t * .021, t * .012)), q1 = T.t[m.nrm].sample(sTri, onWorld(p.yx * .043, og.yx * .043) - float2(t * .011, -t * .009)), q2 = T.t[m.nrm].sample(sTri, onWorld(p * .31, og * .31) + float2(-t * .05, t * .035)); b = (q0.xy * 2 - 1) * .5 + (q1.xy * 2 - 1) * .7 + (q2.xy * 2 - 1) * .28; if (F.org.w > .5) { float near = 1 - smoothstep(30., 90., dist); float2 fine = near > 0 ? (T.t[m.nrm].sample(sTri, onWorld(p * .83, og * .83) + float2(t * .07, -t * .06)).xy + T.t[m.nrm].sample(sTri, onWorld(p.yx * 1.57, og.yx * 1.57) - float2(t * .11, t * .05)).xy - 1) * near : float2(0); b = b * .62 + fine * .55; }      /* a town river: small waves over the slow ones */ b *= mix(.24, .05, saturate(dist / 420)); s.n = normalize(float3(b.x, 1, b.y)); s.alb = F.org.w > .5 ? float3(.042, .054, .036) : float3(.020, .034, .026); s.rough = mix(.05, .16, saturate(dist / 300)); s.type = 2; s.ao = 1; return s; }
    if (m.flags & F_LEAF) { s.alb = a.rgb * in.col.rgb; s.sss = .85; s.type = 3; s.rough = clamp(s.rough, .45, 1.); }
    if (m.flags & F_SKIN) { s.type = 4; float3 o = in.ax; s.alb *= .94 + .10 * vnoise(o.xy * 300); if (!(m.flags & F_SCAN)) s.rough = .44 + .10 * vnoise(o.xy * 420 + o.z * 130);
        if (dist < 5) { float h = vnoise(o.xy * 760 + o.z * 330) + .6 * vnoise(o.zy * 1500 + o.x * 210); float3 px = dfdx(in.wp), py = dfdy(in.wp), r1 = cross(py, n), r2 = cross(n, px); float det = dot(px, r1); float3 q = abs(det) * n - .00011 * (1 - smoothstep(2., 5., dist)) * sign(det) * (dfdx(h) * r1 + dfdy(h) * r2); if (dot(q, q) > 1e-24) n = normalize(q); } s.n = n; }
    if (m.flags & F_HAIR) { float3 o = in.ax; float wv = vnoise(o.yz * 60) * 2.2 + vnoise(o.xy * 34) * 2; float st = vnoise(float2(atan2(o.x, o.z + .02) * 46 + wv, o.y * 9)) * .5 + vnoise(float2(atan2(o.x, o.z + .02) * 170 + wv * 5, o.y * 22)) * .5; s.alb = in.col.rgb * (.45 + 1.0 * st); s.rough = .52 + .22 * st; s.type = 5; n = normalize(n + (st - .5) * .5 * normalize(cross(n, float3(0, 1, .01)))); s.n = n; nst = 0; }
    if ((m.flags & F_CLOTH) && (m.flags & F_SCAN)) s.type = 6; else if (m.flags & F_CLOTH) { float3 o = in.ax; float w = fbm(float2(o.y * 9 + fbm(o.xz * 14) * 2.6, (o.x + o.z) * 8)); float3 g = float3(dfdx(w), dfdy(w), 0); float3 px = dfdx(in.wp), py = dfdy(in.wp); float3 r1 = cross(py, n), r2 = cross(n, px); float det = dot(px, r1); n = normalize(abs(det) * n - .022 * sign(det) * (g.x * r1 + g.y * r2)); s.alb *= .80 + .34 * w; s.type = 6; }
    if ((m.flags & F_PAINT) && in.seed > 1.5) {      // burnt out: soot low down and inside, bare steel that rusted at once where the fire was hottest, white ash on whatever lies flat. in.col.r says what it was: 1 steel, .5 plastic and cloth, 0 a hole
        float3 o = in.ob.xyz; float3 on = abs(normalize(cross(dfdx(o), dfdy(o)) + 1e-9)); on *= on * on; on /= on.x + on.y + on.z; float3 q0 = o + in.seed * 13; float2 a0 = on.x > max(on.y, on.z) ? q0.zy : on.y > on.z ? q0.xz : q0.xy;      // three pictures from three sides, so that nothing runs down a slope in streaks
        #define AROUND(f, s) (on.x * fbm(q0.zy * (f) + (s)) + on.y * fbm(q0.xz * (f) + (s)) + on.z * fbm(q0.xy * (f) + (s)))
        float big = AROUND(1.7, 0.), mid = AROUND(5.2, big * 1.5), fine = AROUND(31., 3.), k = in.col.r, up = saturate(n.y), heat = smoothstep(.25, 1.15, o.y + (big - .5) * 1.3);
        float steel = smoothstep(.75, .95, k), rust = steel * smoothstep(.50, .70, big * .45 + mid * .45 + heat * .14 + (fine - .5) * .20), bare = rust * smoothstep(.56, .70, mid * .6 + fine * .25 + heat * .14), ash = smoothstep(.10, .35, k) * smoothstep(.50, .78, mid * .35 + fine * .28 + up * .28 + (1 - steel) * .06);
        s.alb = float3(.0100, .0092, .0088) * (.55 + 1.1 * fine) * (.25 + .75 * saturate(k * 2)); s.alb = mix(s.alb, mix(float3(.024, .0125, .0082), float3(.064, .031, .0170), fine * .6 + mid * .4), rust); s.alb = mix(s.alb, float3(.105, .086, .074) * (.7 + .6 * fine), bare * .7); s.alb = mix(s.alb, float3(.20, .195, .188) * (.5 + .9 * fine), ash * .62);
        #undef AROUND
        s.rough = mix(.62, .92, max(rust, ash)); s.metal = 0; s.coat = 0; if (dist < 14) { float2 q = a0 * 42; n = normalize(n + (float3(vnoise(q), vnoise(q + 17), vnoise(q + 41)) - .5) * .34 * (1 - smoothstep(4., 14., dist)) * saturate(k * 2)); } fr[2] = n; nst = 0; }
    else if (m.flags & F_PAINT) {      // lacquer: road grime low down, a film of dust on top, faint runs down the sides. in.seed says how dirty this one is
        float3 o = in.ob.xyz; float own = fract(in.seed * 3.77), dirty = .30 + .70 * own * sqrt(own); s.alb = in.col.rgb; float L = lum(s.alb), flake = smoothstep(.015, .05, L) * (1 - smoothstep(.42, .55, L)) * (1 - saturate((s.alb.r - s.alb.b) / max(s.alb.r, .02) * 1.6 - .3));      // greys and blues are metallic, white, black and red are not
        s.rough = .34; s.metal = mix(.04, .50, flake); if (dist < 5) { float f = hash3(floor(o * 1500)); s.alb *= 1 + flake * (f * f * f - .25) * 1.1 * (1 - smoothstep(1.5, 5., dist)); }
        float up = saturate(n.y), low = smoothstep(.62, .12, o.y); low = low * low * (.35 + .85 * fbm(o.zy * float2(7, 11) + in.seed * 9)); float cloud = fbm(o.xz * 2.3 + in.seed * 31), run = vnoise(float2(o.z * 38 + in.seed * 90, o.y * 2.2)) * vnoise(float2(o.z * 11, o.y * 1.1 + 5));
        float film = (up * (.035 + .17 * cloud) + (1 - up) * (.008 + .22 * run * smoothstep(1.0, .55, o.y))) * mix(.45, 1., smoothstep(.01, .14, L)), g = saturate(low * .60 * dirty + film * dirty + in.ob.w * (.55 + .45 * dirty) * (.55 + .8 * fbm(o.zy * float2(9, 14) + o.x * 5))); s.alb = mix(s.alb, float3(.104, .097, .086), g * .80); s.metal *= 1 - g; s.coat = m.coat * (1 - g * .75); s.rough = mix(s.rough, .66, g); s.type = 7; }
    if (!(m.flags & (F_WINDOW | F_SHOPWIN | F_SKIN | F_HAIR)) || (m.flags & F_SCAN)) { float2 b = bump * nst * mix(1., .35, saturate(dist / 120)); float3 bn = fr * float3(b.x, -b.y, 1); s.n = normalize(all(isfinite(bn)) ? bn : n); }
    if (in.mat == 16 && in.uv.y < -127.) {
        float fin;
        s.emi = offices(in.uv, abs(gx) + abs(gy), F.expo.y, s.alb, fin);
        // Metal-coated glass: it mirrors the sky in bronze, not in blue.
        s.alb = mix(s.alb * float3(1.65, 1.4, 1.1), s.alb, fin);
        s.metal = .60 * (1. - fin);
        s.rough = mix(.21, .42, fin);
        s.coat = .05 * (1. - fin);
    }
    // Opal glass has a shorter luminous path near the edge.
    if (in.ex.y > 0 && (m.flags & F_LAMP) && in.uv.x < 0) {
        float facing = saturate(-dot(s.n, v));
        s.emi *= .075 + .78 * facing * facing;
        s.alb *= .24;
    }
    if (in.ex.y > 0) { indoors(s, in.ex.y, in.wp, v, in.seed, F); s.type = 14; s.sss = 0; return s; }
    if (F.right.w > 0) {
        float glass = in.mat == 16 && in.ex.x > .99 ? palacePane(s, in, n, v, dist, F, sh) : 1.;
        if (F.expo.y > .001) s.emi += glass * palaceLight(wa, n, s.alb, in.mat, F);
    }
    // Compacted sand drains quickly. Only isolated hollows on the walks reflect the lamps.
    if (gravel) {
        float2 p = wa.xz; float grain = vnoise(p * 6.5);
        float aisle = abs(p.x - 1345.1 + (p.y - 1286.) * .048 + (big - .5) * 2.);
        float wear = smoothstep(8., 3., aisle) * smoothstep(1174., 1200., p.y) * smoothstep(1310., 1298., p.y);
        s.alb *= float3(1.042, 1., .951) * (.94 + .12 * grain + .24 * wear);
        float grove = smoothstep(.939, .932, in.col.r);      // paths worn into it stay part of the grove
        if (grove > 0) {
            float damp = grove * smoothstep(.52, .68, .52 * vnoise(p * .86) + .32 * big + .16 * grain);
            s.alb *= mix(float3(1), float3(.94, .985, 1.07), grove) * (1 - .28 * damp);
            s.rough -= .13 * damp;
        }
        if (dist < 7.) sandMarks(s, p, grain, dist, max(length(gx), length(gy)) / m.scale);
        if (in.ex.x > .99) {      // sand worn into the turf beside the iron
            float blades = vnoise(p * float2(64, 86)), edge = .45 * grain + .29 * blades + .26 * vnoise(p * 19);
            float turf = smoothstep(.26, .71, 1 - in.uv.y + (edge - .5) * 1.94);
            s.alb = mix(s.alb, float3(.071, .117, .026) * (.53 + blades * .97), turf);
        }
        if (wet > .01) {
            float pool = smoothstep(.67, .75, .30 * big + .59 * vnoise(p * .79) + .11 * grain) * smoothstep(.48, .9, wet);
            s.alb *= mix(1., .56, wet) * (1 - .29 * pool);
            s.rough = mix(mix(s.rough, .67, wet), .048, pool);
            if (pool > 0) { float2 r = drops(p, F.env.w) * F.env.z * .12; s.n = normalize(mix(s.n, float3(r.x, 1, r.y), pool)); }
            if (pool > .5) s.type = 2;
        }
        return s;
    }
    // rain: darker and glossier, puddles where the ground is low
    if (wet > .01 && in.fade != -2 && !(m.flags & (F_WINDOW | F_SHOPWIN | F_WATER | F_SKIN))) {
        if ((m.flags & F_PAINT) && in.seed < 1.5 && dist < 8) { float b; s.n = rained(in.ob.xyz, wa, s.n, F, 1 - smoothstep(3., 8., dist), b); s.coat = max(s.coat, b); }
        if (chestnut) {      // Rain darkens porous bark without polishing it under the lamps.
            s.alb *= 1 - wet * (.18 + .22 * saturate(n.y)); s.rough -= .12 * wet;
            return s;
        }
        bool lawn = in.mat == 10 && F.org.w > .5;      // grass drinks its rain: no puddles on it
        soak(wa, saturate(n.y * 1.4 - .3), wet, F.env.z, F.env.w, a.a, (m.flags & F_GROUND) && !lawn, m.flags & (F_ROAD | F_STONE | F_CLOTH) ? 1 : .3, s.alb, s.n, s.rough, s.ao, s.type, s.shade);
    }
    return s;
}

static inline bool missingPart(VO in, constant Frame& F) { if (in.part == 1) return false; float d = ign(in.pos.xy, F.idx.x); return in.part > 0 ? d > in.part : d <= 1 + in.part; }
// Keep the physical widths and the contact test with DentSurface.wear in DentTest.swift.
static inline float grainAt(int i) { return float(pcg(uint(i)) & 65535) / 65535.; }
static inline void scuff(thread Surf& s, VO in, constant Material* M, device const float4* D, uint mask, float pixel) {
    float3 p = in.ob.xyz; uint flags = M[in.mat].flags;
    if ((flags & F_LAMP) && darkLamp(p, D)) {
        s.emi = 0; s.alb = .08; s.metal = .72; s.rough = .31; s.coat = 0; return;
    }
    if (in.mat == 41 && brokenLens(p, D) < 1) {
        s.alb = .013 + .075 * s.alb; s.coat = 0; s.metal = .18; s.rough = .44; s.emi = 0; return;
    }
    // Type 14 takes no sky reflections. Use the two lips of the shut line as a recessed return.
    uint part = uint(round(in.ex.x * 255));
    bool slot = in.mat == 33 && (part == 8 || part == 9);
    if (slot || (D[0].z == 0 && p.z > D[2].z + .18 && !(flags & F_PLATE))) {
        float drive = D[0].w - floor(D[0].w);
        if (drive != 0) {
            drive = (drive - .5) * 4;
            float k = abs(drive), u = p.x * sign(drive), y = p.y - D[6].z;
            float gap = clipGap(u, k, D[6].w);
            // Compensate for the stretch over the last fastener.
            bool clip = abs(y) < .5 * gap / (1 + 46.875 * gap);
            float crack = p.x + .15 * y + .007 * sin(p.y * 68);
            bool bars = part == 5 && p.z > D[6].y && abs(crack) < .044 * k;
            if (slot || clip || bars) {
                s.alb = .009; s.ao = .10; s.rough = .96; s.type = 14;
                s.coat = s.metal = s.sss = 0; s.emi = 0; return;
            }
        }
    }
    uint ridge = mask >> 3;
    if (!ridge || ridge == 7 || (!(flags & (F_PAINT | F_PLATE)) && in.mat != 59 && in.mat != 33 && in.mat != 41 && in.mat != 34)) return;
    device const float4* strike = D + dentHeader + dentStride * (mask & 7);
    float4 a = strike[0]; float3 d = p - a.xyz;
    if (dot(d, d) >= sq(a.w)) return;
    float4 b = strike[1], c = strike[2];
    float2 uv = dentPlane(d, b.xyz);
    bool scooter = D[0].z == 2, plate = flags & F_PLATE;
    bool plastic = !(flags & F_PAINT) || scooter || (abs(p.z) > D[4].w - .69 && p.y < D[3].w + .14);
    float force = smoothstep(.008, .19, b.w);
    float edge = 0, patch = 0, mark = 0, deep = 0, split = 0;
    if (plate) {
        if (scooter && abs(d.y) > .10) return;
        float y = p.y - (p.z > 0 ? strike[3].z : strike[3].w);
        float rim = smoothstep(.047, .055, abs(y)) * smoothstep(.23, .58, lum(s.alb));
        float scuff = rim * (1 - smoothstep(.026, .114, abs(uv.x))) * (.25 + .75 * force);
        s.alb = mix(s.alb, float3(.13, .105, .078), .18 * scuff); s.rough = mix(s.rough, .64, scuff); return;
    }
    if (ridge <= 5 && !plastic && in.mat == 35 && round(in.ex.x * 255) != 1) {
        float4 f = strike[3 + ridge]; float t = dot(uv, f.xy);
        if (t > .26 && t < .55) {
            float depth = min(dentRoom(p, D[1], D[2]), b.w) * (1 - smoothstep(.055, .74, dot(d, d) / sq(a.w)));
            if (6 * depth * abs(f.w) * .015 > sq(f.z)) {
                float len = rsqrt(dot(f.xy, f.xy)), run = (t - .26) * len; int cell = int(run / .135);
                float grain = grainAt(cell + int(abs(f.w) * 1000));
                float start = cell * .135 + .014 + .034 * grain, end = start + .016 + .017 * grain;
                if (end <= .29 * len && run >= start && run <= end)
                    edge = .64 * threadCover(dentFold(uv, f).y, .00065 + .0015 * grain, pixel);
            }
        }
    }
    // Slip is the body's velocity along the tangent. The obstacle crosses the paint in the opposite direction.
    if (abs(d.y) < .10 && abs(dot(d, b.xyz)) < (scooter ? .24 : .16)) {
        float r = length(float2(uv.x, d.y * 1.65)), size = .016 + .035 * force;
        if (r < size) {
            float chip = grainAt(int(floor(uv.x * 310)) + 71 * int(floor(d.y * 310)));
            patch = (1 - smoothstep(.37, .76 + .24 * chip, r / size)) * (.24 + .76 * force);
        }
        float u = -sign(c.w) * uv.x, reach = min(.80 * a.w, .11 * abs(c.w));
        if (abs(c.w) > .35 && u > 0 && u < reach) {
            float h = (d.y + .10) * 90; int i = int(h);
            float seed = grainAt(i + 91), t = u / (reach * (.09 + .91 * seed));
            float y = (fract(h) - .22 - .56 * grainAt(i + 37)) / 90 - .0016 * t * (seed - .5);
            mark = threadCover(y, .0005 + .0025 * grainAt(i + 56), pixel) * smoothstep(0., .14, t) * (1 - smoothstep(.58, 1., t));
            deep = grainAt(i + 15) > .84 ? mark * force : 0;
        }
    }
    if (plastic && !plate && !scooter && b.w > .11 && d.y < .04 && d.y > -.26) {
        float x = uv.x - .115 * a.w + d.y * .31 + .59 * max(0., -d.y - .11);
        split = threadCover(x, .0026 * smoothstep(-.26, -.13, d.y), pixel) * force;
    }
    float cut = max(max(edge, deep), patch), wear = max(cut, max(mark, split));
    if (wear <= 0) return;

    float steel = smoothstep(.63, .95, max(edge, patch));
    float3 under = plastic ? mix(float3(.017), float3(.63), max(edge, deep)) : mix(float3(.34, .36, .37), float3(.24, .25, .26), steel);
    s.alb = mix(mix(s.alb, c.rgb, .095 * mark), under, cut);
    s.alb = mix(s.alb, float3(.006), split);
    s.metal = mix(s.metal, plastic ? 0. : .26 * steel, max(cut, split));
    s.rough = mix(s.rough, plastic ? .66 : .77 - .20 * steel, wear);
    if (steel > 0) s.rough = max(s.rough, .45);
    s.coat *= 1 - max(wear, saturate(edge * 1.56));
}
// Inline at the entry point so clean materials have no scuff or ownership path.
static inline __attribute__((always_inline)) GOut surfaceOut(VO in, bool front, constant Frame& F, constant Material* M, device const Tex& T, constant float4* sh, device const float4* rows = nullptr) {
    uint id = (in.mat >> 8) & 65535, mask = in.mat >> 24; if (rows) in.mat &= 255;
    if (FC_FADE && missingPart(in, F)) discard_fragment();
    Surf s = surfaceOf(in, front, F, M, T, sh);
    if (FC_CUT) {
        // Close up a cut-out has a sharp edge. Ironwork thinner than a pixel covers a share of it instead:
        // with one fixed limit the bars of a distant balcony would vanish and its denser bands turn solid black.
        Material m = M[in.mat]; bool paint = m.flags & G_PAINT;
        float thin = paint ? 1. : m.metal > .1 ? smoothstep(.5, 2., T.t[m.alb].calculate_unclamped_lod(sTri, in.uv * m.scale)) : 0.;
        if (s.alpha < mix(.42, .04 + .92 * ign(in.pos.xy, F.idx.x), thin)) discard_fragment();
    }
    if (rows) scuff(s, in, M, rows + id, mask & 63, max(.0002, .5 * (length(dfdx(in.ob.xyz)) + length(dfdy(in.ob.xyz)))));
    GOut o; o.alb = float4(saturate(s.alb), s.ao); o.nrm = float4(octE(s.n) * .5 + .5, s.rough, s.metal); o.mot = moved(in.pos.xy, in.prv, F); o.emi = float4(min(s.emi, 200.), 1); o.misc = float4(s.coat, s.sss, s.shade, (s.type + .5) / 255 * 8);
    if (rows && (mask & 64)) {
        uint4 bits = uint4(7, 7, 255, 255), tag = uint4(3, 5, id, id >> 8);
        o.nrm = float4((uint4(round(saturate(o.nrm) * 65535)) & ~bits) | (tag & bits)) / 65535;
        o.misc.a = (s.type * 8 + 1) / 255;
    }
    return o;
}
fragment GOut fsG(VO in [[stage_in]], bool front [[front_facing]], constant Frame& F [[buffer(2)]], constant Material* M [[buffer(3)]], device const Tex& T [[buffer(6)]], constant float4* sh [[buffer(7)]]) { return surfaceOut(in, front, F, M, T, sh); }
fragment GOut fsDent(VO in [[stage_in]], bool front [[front_facing]], constant Frame& F [[buffer(2)]], constant Material* M [[buffer(3)]], device const Tex& T [[buffer(6)]], constant float4* sh [[buffer(7)]], device const float4* rows [[buffer(13)]]) { return surfaceOut(in, front, F, M, T, sh, rows); }
fragment GOut fsGT(VT in [[stage_in]], bool front [[front_facing]], constant Frame& F [[buffer(2)]], constant Material* M [[buffer(3)]], device const Tex& T [[buffer(6)]], constant float4* sh [[buffer(7)]]) { return surfaceOut(full(in, F), front, F, M, T, sh); }
fragment GOut fsDentT(VT in [[stage_in]], bool front [[front_facing]], constant Frame& F [[buffer(2)]], constant Material* M [[buffer(3)]], device const Tex& T [[buffer(6)]], constant float4* sh [[buffer(7)]], device const float4* rows [[buffer(13)]]) { return surfaceOut(full(in, F), front, F, M, T, sh, rows); }
fragment void fsShadowCut(VO in [[stage_in]], constant Material* M [[buffer(3)]], device const Tex& T [[buffer(6)]]) { Material m = M[in.mat]; if (T.t[m.alb].sample(sTri, in.uv * m.scale).a < .42) discard_fragment(); }

// shadow vertices reuse the same transforms with a different matrix
struct SO { float4 pos [[position]]; float2 uv; uint mat [[flat]]; };
vertex SO vsShStatic(uint vid [[vertex_id]], uint iid [[instance_id]], device const PV* V [[buffer(0)]], device const SInst* I [[buffer(1)]], constant Frame& F [[buffer(2)]], constant Material* M [[buffer(3)]], constant float4x4& L [[buffer(8)]]) {
    PV v = V[vid]; SInst s = I[iid]; float3 wp = rowsMul(s.r0, s.r1, s.r2, float4(float3(v.p), 1)); SO o; o.mat = v.aux & 255; float w = float((v.aux >> 9) & 127) / 127; if (M[o.mat].flags & F_LEAF) wp += windAt(wp + F.org.xyz, w * 2, F.env.w); else if (M[o.mat].flags & F_BARK) wp += treeWind(wp, float3(s.r0[3], s.r1[3], s.r2[3]), w, 0, F, F.env.w); o.pos = L * float4(wp, 1); o.uv = v.uv; return o; }
vertex SO vsShDyn(uint vid [[vertex_id]], device const PV* V [[buffer(0)]], device const DInst& s [[buffer(1)]], constant float4x4& L [[buffer(8)]]) { PV v = V[vid]; SO o; o.mat = v.aux & 255; o.pos = L * float4(rowsMul(s.r0, s.r1, s.r2, float4(float3(v.p), 1)), 1); o.uv = v.uv; return o; }
// The shadow camera maps 600 metres to unit depth. Bias the moved caster away from the sun.
static inline float4 panelShadow(PV v, float3 move, device const DInst& s, constant float4x4& L) {
    float4 q = L * float4(rowsMul(s.r0, s.r1, s.r2, float4(float3(v.p) + move, 1)), 1);
    q.z += min(.077, 1.25 * length(move)) / 600;
    return q;
}
vertex SO vsShDent(uint vid [[vertex_id]], device const PV* V [[buffer(0)]], device const DInst& s [[buffer(1)]], constant float4x4& L [[buffer(8)]], device const float4* rows [[buffer(13)]]) { PV v = V[vid]; SO o; o.mat = v.aux & 255; o.pos = panelShadow(v, dentShadow(v, s.ids.w, rows), s, L); o.uv = v.uv; return o; }
static inline float3 bakedShadow(PV v, device const uint2* cache, uint vid) {
    uint2 w = dentRecord(cache, vid);
    return (w.x >> 31) ? -float3(v.p) : bakedMove(w);
}
vertex SO vsShBaked(uint vid [[vertex_id]], device const PV* V [[buffer(0)]], device const DInst& s [[buffer(1)]], constant float4x4& L [[buffer(8)]], device const uint2* cache [[buffer(14)]]) { PV v = V[vid]; SO o; o.mat = v.aux & 255; o.pos = panelShadow(v, bakedShadow(V[vid], cache, vid), s, L); o.uv = v.uv; return o; }
vertex SO vsShSkin(uint vid [[vertex_id]], device const PV* V [[buffer(0)]], device const DInst& s [[buffer(1)]], device const SkinV* K [[buffer(4)]], device const Bone* B [[buffer(5)]], constant float4x4& L [[buffer(8)]]) {
    PV v = V[vid]; SkinV k = K[vid]; float3 c = 0; for (int j = 0; j < 4; j++) { float w = k.w[j] / 255.; if (w <= 0) continue; Bone b = B[s.ids.x + k.i[j]]; c += w * rowsMul(b.r0, b.r1, b.r2, float4(float3(v.p), 1)); } SO o; o.mat = v.aux & 255; o.pos = L * float4(c, 1); o.uv = v.uv; return o; }
/// solid things need nothing but their place
vertex float4 vsPlStatic(uint vid [[vertex_id]], uint iid [[instance_id]], device const PV* V [[buffer(0)]], device const SInst* I [[buffer(1)]], constant Frame& F [[buffer(2)]], constant Material* M [[buffer(3)]], constant float4x4& L [[buffer(8)]]) {
    device const PV& v = V[vid]; SInst s = I[iid]; float3 wp = rowsMul(s.r0, s.r1, s.r2, float4(float3(v.p), 1)); uint x = v.aux, f = M[x & 255].flags; if (f & (F_LEAF | F_BARK)) { float w = float((x >> 9) & 127) / 127; wp += f & F_LEAF ? windAt(wp + F.org.xyz, w * 2, F.env.w) : treeWind(wp, float3(s.r0[3], s.r1[3], s.r2[3]), w, 0, F, F.env.w); } return L * float4(wp, 1); }
vertex float4 vsPlDyn(uint vid [[vertex_id]], device const PV* V [[buffer(0)]], device const DInst& s [[buffer(1)]], constant float4x4& L [[buffer(8)]]) { return L * float4(rowsMul(s.r0, s.r1, s.r2, float4(float3(V[vid].p), 1)), 1); }
vertex float4 vsPlDent(uint vid [[vertex_id]], device const PV* V [[buffer(0)]], device const DInst& s [[buffer(1)]], constant float4x4& L [[buffer(8)]], device const float4* rows [[buffer(13)]]) { return panelShadow(V[vid], dentShadow(V[vid], s.ids.w, rows), s, L); }
vertex float4 vsPlBaked(uint vid [[vertex_id]], device const PV* V [[buffer(0)]], device const DInst& s [[buffer(1)]], constant float4x4& L [[buffer(8)]], device const uint2* cache [[buffer(14)]]) { return panelShadow(V[vid], bakedShadow(V[vid], cache, vid), s, L); }
vertex float4 vsPlSkin(uint vid [[vertex_id]], device const PV* V [[buffer(0)]], device const DInst& s [[buffer(1)]], device const SkinV* K [[buffer(4)]], device const Bone* B [[buffer(5)]], constant float4x4& L [[buffer(8)]]) {
    float4 p = float4(float3(V[vid].p), 1); SkinV k = K[vid]; float3 c = 0; for (int j = 0; j < 4; j++) { float w = k.w[j] / 255.; if (w <= 0) continue; Bone b = B[s.ids.x + k.i[j]]; c += w * rowsMul(b.r0, b.r1, b.r2, p); } return L * float4(c, 1); }
fragment void fsShCut(SO in [[stage_in]], constant Material* M [[buffer(3)]], device const Tex& T [[buffer(6)]]) { Material m = M[in.mat]; if (T.t[m.alb].sample(sTri, in.uv * m.scale).a < .42) discard_fragment(); }

// sky fills what is left, only to give it motion
struct QO { float4 pos [[position]]; float2 uv; };
/// the shadows of what stands still, taken over from their store
struct AgO { float d [[depth(any)]]; };
fragment AgO fsAgain(QO in [[stage_in]], depth2d_array<float> old [[texture(0)]], constant uint& k [[buffer(0)]]) { return { old.read(uint2(in.pos.xy), k) }; }
vertex QO vsFull(uint i [[vertex_id]]) { QO o; o.uv = float2((i << 1) & 2, i & 2); o.pos = float4(o.uv.x * 2 - 1, 1 - o.uv.y * 2, 0, 1); return o; }
fragment GOut fsSkyG(QO in [[stage_in]], constant Frame& F [[buffer(2)]]) { GOut o; o.alb = 0; o.nrm = float4(.5, .5, 1, 0); o.emi = 0; o.misc = 0; float3 d = rayAt(F, in.uv); float4 a = F.vpNJ * float4(F.cam.xyz + d * 2000, 1), b = F.prevNJ * float4(F.prevCam.xyz + d * 2000, 1); o.mot = moved(a, b); return o; }
