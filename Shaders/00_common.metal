#include <metal_stdlib>
#include <metal_raytracing>
using namespace metal;
using namespace raytracing;

// Must match Frame in Renderer.swift
struct Frame {
    float4x4 vp, vpNJ, prevNJ, inv, view;
    float4x4 shadow[4];
    float4 cam, prevCam, sun, sunCol, jitter, res, out, cascR, fog, env, expo, grid;  // cam.w: the lens is inside a shop
    uint4 idx;          // frame, nLights, flags, rendering options
    float4 moon;
    float4 fwd, right, up;
    float4 room, nook, glow;   // the shop the player is in. room: middle of its front (x, z) and the way out ; nook: half width, depth (0: in none), floor, share ; glow: colour of its light, spare
    float4 dome, air, org, deep;   // dome: how far the clouds of the two sky pictures have drifted ; air: haze falloff with height, morning street washing, lamp shadows on, 1 = reference picture for a test: bounced light is gathered for long and nothing smooths it
};
// env: night, wet, rain, time     expo: exposure bias, city lights on, sky blend, seconds of the game since the last picture     sunCol.w: cloud cover
struct PV { packed_float3 p; uint n; packed_float2 uv; uint col; uint aux; };
struct Material { uint alb, nrm, emi, flags; float scale, rough, metal, nstr; float coat, sss, relief, emis; };
struct SInst { packed_float4 r0, r1, r2; packed_float4 tint; };                     // static instance, tint.w = seed
struct DInst { packed_float4 r0, r1, r2, p0, p1, p2, tint; uint4 ids; };            // ids: bone offset or rigid share (0 whole), previous bone offset (same if unknown) or rigid wiper phase (-2 sheltered), material override + 1 or shop tone/light/shelter in successive bytes, person or rigid missing history
struct Light { float4 pos, col, dir, ext; };                                        // pos.w range, col.w type 0 point 1 dipped 2 street 3 pane, ext.y hides streaks, ext.z lamp spacing from centre or -1 indoors, ext.w room depth
struct Rec { device const PV* v; device const uint* i; float4 tint; uint4 ids; };       // override + 1, short indices, rigid wiper phase, spare
struct Tex { array<texture2d<float>, 512> t [[id(0)]]; };

constant float PI = 3.14159265359;
/// how far a point has moved on the screen, from where it was to where it is, both before the division. What was behind the eye, or more than a screen and a half away, has no place in the last picture: 2 stands for that, and every filter then starts anew
static inline float2 moved(float4 now, float4 was) { float2 m = (was.xy / was.w - now.xy / now.w) * float2(.5, -.5); return was.w > .02 && all(abs(m) < 1.5) ? m : float2(2); }
static inline float2 moved(float2 pixel, float4 was, constant Frame& F) { float2 u = (pixel - F.jitter.xy) * F.res.zw; return moved(float4(u.x * 2 - 1, 1 - u.y * 2, 0, 1), was); }
constexpr sampler sRep(filter::linear, mip_filter::linear, address::repeat, max_anisotropy(8));
constexpr sampler sTri(filter::linear, mip_filter::linear, address::repeat);
constexpr sampler sLin(filter::linear, mip_filter::linear, address::clamp_to_edge);
constexpr sampler sPt(filter::nearest, address::clamp_to_edge);
constexpr sampler sCmp(filter::linear, address::clamp_to_edge, compare_func::less_equal);

enum { F_WORLD = 1, F_GROUND = 2, F_WINDOW = 4, F_WATER = 8, F_LEAF = 16, F_NIGHT = 32, F_PAINT = 64, F_SHOPWIN = 128, F_CUT = 256, F_FACADE = 512, F_SKIN = 1024, F_HAIR = 2048, F_CLOTH = 4096, F_LAMP = 8192, F_STONE = 16384, F_ASPHALT = 32768, F_GLASS = 65536, F_MARKER = 131072, F_DECAL = 262144, F_TINTONLY = 524288, F_BARK = 1048576, F_ROAD = 2097152, F_PAVED = 4194304, F_METALMAP = 8388608, F_SCAN = 16777216, F_PLATE = 33554432 };

static inline float sq(float x) { return x * x; }
static inline float hash1(float n) { return fract(sin(n * 12.9898) * 43758.5453); }
static inline float hash2(float2 p) { float3 q = fract(float3(p.xyx) * .1031); q += dot(q, q.yzx + 33.33); return fract((q.x + q.y) * q.z); }
static inline float2 hash22(float2 p) { float3 q = fract(float3(p.xyx) * float3(.1031, .1030, .0973)); q += dot(q, q.yzx + 33.33); return fract((q.xx + q.yz) * q.zy); }
static inline float hash3(float3 p) { p = fract(p * .1031); p += dot(p, p.zyx + 31.32); return fract((p.x + p.y) * p.z); }
static inline float3 hash33(float3 p) { p = fract(p * float3(.1031, .1030, .0973)); p += dot(p, p.yxz + 33.33); return fract((p.xxy + p.yxx) * p.zyx); }
/// two of them for the price of one
static inline float2 vnoise2(float2 p) { float2 i = floor(p), f = fract(p); f = f * f * (3 - 2 * f); return mix(mix(hash22(i), hash22(i + float2(1, 0)), f.x), mix(hash22(i + float2(0, 1)), hash22(i + float2(1, 1)), f.x), f.y); }
static inline float vnoise(float2 p) { float2 i = floor(p), f = fract(p); f = f * f * (3 - 2 * f); return mix(mix(hash2(i), hash2(i + float2(1, 0)), f.x), mix(hash2(i + float2(0, 1)), hash2(i + float2(1, 1)), f.x), f.y); }
static inline float fbm(float2 p) { float s = 0, a = .5; for (int i = 0; i < 4; i++) { s += a * vnoise(p); p = p * 2.03 + 17.1; a *= .5; } return s; }
static inline float ign(float2 p, uint f) { p += 5.588238 * float(f & 63); return fract(52.9829189 * fract(dot(p, float2(.06711056, .00583715)))); }
static inline uint pcg(uint v) { uint s = v * 747796405u + 2891336453u; uint w = ((s >> ((s >> 28u) + 4u)) ^ s) * 277803737u; return (w >> 22u) ^ w; }
static inline float2 rnd2(uint2 p, uint f) { uint a = pcg(p.x + pcg(p.y + pcg(f))); uint b = pcg(a); return float2(a, b) * 2.3283064365386963e-10; }
/// low discrepancy over frames, decorrelated over pixels
static inline float2 r2seq(uint2 p, uint f, uint salt) { float2 o = rnd2(p, salt); return fract(o + float2(.75487766624669276, .56984029099805327) * float(f & 1023)); }

/// reading place of a repeating picture that lies on the world: exact at any distance from the middle of the town, since whole repeats are left out
static inline float2 onWorld(float2 near, float2 org) { return near + (org - floor(org)); }
static inline float2 sgn2(float2 v) { return select(float2(-1), float2(1), v >= 0); }
static inline float3 octD(float2 e) { float3 v = float3(e, 1 - abs(e.x) - abs(e.y)); if (v.z < 0) v.xy = (1 - abs(v.yx)) * sgn2(v.xy); return normalize(v); }
static inline float2 octE(float3 n) { n /= abs(n.x) + abs(n.y) + abs(n.z); return n.z >= 0 ? n.xy : (1 - abs(n.yx)) * sgn2(n.xy); }
static inline float3 unpackN(uint n) { return octD(unpack_snorm2x16_to_float(n)); }
static inline float4 unpackC(uint c) { float4 v = unpack_unorm4x8_to_float(c); return float4(v.rgb * v.rgb, v.a); }
// Seven wind bits are spare on stationary masonry. See Geo.pack.
static inline float4 masonryColour(PV v, constant Material* M) {
    float4 c = unpackC(v.col);
    if (((v.aux >> 9) & 127) == 126 && (M[v.aux & 255].flags & F_STONE)) c.rgb *= 8;
    return c;
}
static inline float2 dirSky(float3 d) { return octE(d.xzy) * .5 + .5; }
static inline float3 skyDir(float2 u) { return octD(u * 2 - 1).xzy; }
/// the sky pictures hold only the upper half, folded onto a square: the horizon is its edge
static inline float2 dirDome(float3 d) { float2 p = d.xz / (abs(d.x) + max(d.y, 0.) + abs(d.z) + 1e-6); return float2(p.x + p.y, p.x - p.y) * .5 + .5; }
static inline float3 domeDir(float2 u) { u = u * 2 - 1; float2 p = float2(u.x + u.y, u.x - u.y) * .5; return normalize(float3(p.x, max(1 - abs(p.x) - abs(p.y), 0.), p.y)); }
/// where to look in a sky picture whose clouds have since drifted by `o`
static inline float2 domeAt(float3 d, float2 o) { return dirDome(normalize(d + float3(o.x, 0, o.y) * max(d.y, 0.))); }
static inline float lum(float3 c) { return dot(c, float3(.2126, .7152, .0722)); }
static inline float3x3 basis(float3 n) { float s = n.z >= 0 ? 1. : -1., a = -1 / (s + n.z), b = n.x * n.y * a; return float3x3(float3(1 + s * n.x * n.x * a, s * b, -s * n.x), float3(b, s + n.y * n.y * a, -n.y), n); }
static inline float3 finite3(float3 c) { return select(c, float3(0), isnan(c) || isinf(c)); }

static inline float3 worldAt(constant Frame& F, float2 uv, float z) { float4 p = F.inv * float4(uv.x * 2 - 1, 1 - uv.y * 2, max(z, 1e-7), 1); return p.xyz / p.w; }
static inline float3 rayAt(constant Frame& F, float2 uv) { return normalize(worldAt(F, uv, .5) - F.cam.xyz); }

// ---- BRDF
static inline float D_GGX(float a2, float nh) { float d = (nh * a2 - nh) * nh + 1; return a2 / (PI * d * d + 1e-7); }
static inline float V_Smith(float a, float nv, float nl) { return .5 / (nl * (nv * (1 - a) + a) + nv * (nl * (1 - a) + a) + 1e-5); }
static inline float3 F_Sch(float3 f0, float vh) { float f = pow(1 - vh, 5.); return f + f0 * (1 - f); }
static inline float3 envBRDF(float3 f0, float r, float nv) { float4 c0 = float4(-1, -.0275, -.572, .022), c1 = float4(1, .0425, 1.04, -.04); float4 q = r * c0 + c1; float a = min(q.x * q.x, exp2(-9.28 * nv)) * q.x + q.y; float2 AB = float2(-1.04, 1.04) * a + q.zw; return f0 * AB.x + AB.y; }

static inline float3 shIrr(constant float4* s, float3 n) {
    return max(float3(0), .886227 * s[0].rgb + 1.023328 * (s[1].rgb * n.y + s[2].rgb * n.z + s[3].rgb * n.x)
        + .858086 * (s[4].rgb * n.x * n.y + s[5].rgb * n.y * n.z + s[7].rgb * n.x * n.z) + s[6].rgb * (.743125 * n.z * n.z - .247708) + .429043 * s[8].rgb * (n.x * n.x - n.y * n.y));
}

/// a real town: the share of the open sky that a place sees, see TownSky. The height counts from the ground under the camera
static inline float skyShare(constant Frame& F, texture2d<float> t, float3 p) {
    float4 s = t.sample(sTri, (p.xz + F.org.xz) / 2048, level(0)); float h = p.y - F.org.w + 1; return h < 8 ? mix(s.x, s.y, saturate((h - 1.5) / 6.5)) : h < 16 ? mix(s.y, s.z, (h - 8) / 8) : mix(mix(s.z, s.w, saturate((h - 16) / 12)), 1., saturate((h - 30) / 14)); }

// ---- sun shadow maps: concentric boxes round the camera
static inline int pickCascade(constant Frame& F, float3 p, thread float3& s, float pad) {
    for (int i = 0; i < 4; i++) { float4 q = F.shadow[i] * float4(p, 1); if (all(q.xyz > float3(pad, pad, 0)) && all(q.xyz < float3(1 - pad, 1 - pad, F.deep[i]))) { s = q.xyz; return i; } }
    return -1;
}
static inline float shadowFast(constant Frame& F, depth2d_array<float> sm, float3 p) {
    float3 s; int c = pickCascade(F, p, s, .01); if (c < 0) return 1;
    return sm.sample_compare(sCmp, s.xy, c, s.z - .0004);
}
static inline float sunShadow(constant Frame& F, depth2d_array<float> sm, float3 p, float3 n, float nl, float rot, float least = .7) {      // least: narrowest soft edge, in points of the map
    float3 s; int c = pickCascade(F, p, s, .015); if (c < 0) return 1;
    float tx = F.cascR[c]; float3 q = p + n * tx * (1.2 + 2.2 * (1 - nl)); int c2 = pickCascade(F, q, s, .006); if (c2 < 0) return 1; c = c2;
    float ph = rot * 6.2831853, rad = 1. / float(sm.get_width());
    // blocker search, then a penumbra that widens with distance from the caster
    float world = F.cascR[c] * float(sm.get_width()), zspan = 600, bz = 0, bn = 0, sr = clamp(.45 / world, 1.5 * rad, 14 * rad), bias = (.010 + F.cascR[c] * .8) / zspan;
    for (int i = 0; i < 6; i++) { float r = sqrt((i + .5) / 6) * sr, t = ph + i * 2.39996; float z = sm.sample(sPt, s.xy + float2(cos(t), sin(t)) * r, c); if (z < s.z - bias) { bz += z; bn += 1; } }
    if (bn < .5) return 1;
    float pen = clamp((s.z - bz / bn) * zspan * .012 / world, least * rad, 18 * rad), o = 0;
    for (int i = 0; i < 9; i++) { float r = sqrt((i + .5) / 9) * pen, t = ph + i * 2.39996; o += sm.sample_compare(sCmp, s.xy + float2(cos(t), sin(t)) * r, c, s.z - bias - r * world * .5 / zspan); }
    return o / 9;
}
/// clouds drifting over the city dim the sun
static inline float cloudShade(constant Frame& F, texture2d<float> skyA, texture2d<float> skyB, float3 p) {
    if (F.sun.y < .02) return 1;
    float3 d = normalize(F.sun.xyz * (1900 / max(F.sun.y, .06)) + float3(p.x + F.org.x, 0, p.z + F.org.z));       // true place in the world, or the shadows would jump whenever the drawing origin moves
    return mix(skyA.sample(sLin, domeAt(d, F.dome.xy), level(2)).a, skyB.sample(sLin, domeAt(d, F.dome.zw), level(2)).a, F.expo.z);
}

// ---- local lights, binned in a world grid
constant int GC = 32, GS = 96 * 96 * 32;      // numbers a cell, start of the sectors for streaks on wet ground. F.grid: corner, size of a cell, cells a side (48, in a real town 96 half as large). The first number of a cell: how many lamps, and from bit 8 on how many of them, counted from the first, can be bright enough anywhere in it for the last light pass
static inline float lightAtt(Light L, float3 p, thread float3& l) {
    float3 d = L.pos.xyz - p; float d2 = dot(d, d), r = L.pos.w; if (d2 > r * r) return 0;
    float di = sqrt(d2); l = d / max(di, 1e-3); float w = sq(saturate(1 - sq(d2 / (r * r)))); float a = w / (d2 + .12);
    if (L.col.w > 2.5) a = w / (d2 + 2.2) * saturate(dot(-l, L.dir.xyz) * 1.15 + .02);                  // a shop front lights only what lies before it
    else if (L.col.w > 1.5) { float c = l.y; a = w / (d2 + 7) * (c > 0 ? 1 / (c * c + .35) : mix(2.857, .30, saturate(-c * 1.7))); }        // a street lamp throws more light sideways than straight down: the road stays lit between two posts
    else if (L.col.w > .5) {      // dipped headlamps: optics throw a flat fan far down the road. Its upper edge lies just under the horizon and climbs towards the pavement
        float f = -dot(l.xz, L.dir.xz); if (f < .06) return 0; float az = (l.x * L.dir.z - l.z * L.dir.x) / f, el = -l.y / f, top = -.012 + .10 * clamp(az, 0., .3);
        a = w / (di + 11) * (smoothstep(top + .022, top - .030, el) + .014 * smoothstep(.30, .0, el)) * (.75 * exp(-az * az * 6.5) + .25 * exp(-az * az * 1.6)) * mix(.38, 1., smoothstep(-.36, -.125, el)); l = normalize(l + float3(0, .24, 0)); }
    else if (L.ext.z > 0) a = w / (d2 + .5) * smoothstep(-.02, .55, -dot(l, L.dir.xyz));      // tail lamps shine backwards only
    return a;
}
static inline int gridCell(constant Frame& F, float3 p) { int2 c = int2(floor((p.xz - F.grid.xy) / F.grid.z)); int n = int(F.grid.w); if (any(c < 0) || any(c >= n)) return -1; return c.y * n + c.x; }
/// colour of the light in a shop: most are warm, some neutral, a few cool. The same rule as `GLight.tone`
static inline float3 shopTone(float seed) { float k = fract(seed * 7.31); return k < .50 ? float3(1, .76, .48) : (k < .76 ? float3(1, .90, .74) : float3(.84, .95, 1)); }
/// strength of the lamps in a modelled shop: by day they only help the daylight, after dark they do all the work
static inline float3 shopLamp(float seed, float lights) { return shopTone(seed) * mix(.42, .50, lights); }
/// lit windows drawn on distant walls: as bright and as warm as the real rooms they stand for
static inline float3 farGlow(float3 e, float3 p, float emis) { return lum(e) * (emis > 1.5 ? shopTone(floor((p.x + p.z) * .19) * .137) * .40 : float3(1.18, .96, .66)); }

// ---- rain on vehicles
/// drops in the vehicle's own measure: beads that stand, and on steep sides some that run down and leave a track. Slope along the vehicle's axes, and how much of the spot is water
static inline float4 beads(float3 o, float3 n, float t, float rain) {
    float3 a = abs(n), U = a.x > a.z && a.y <= .62 ? float3(0, 0, 1) : float3(1, 0, 0), V = a.y > .62 ? float3(0, 0, 1) : float3(0, 1, 0); float2 p = float2(dot(o, U), dot(o, V)), g = 0; float m = 0;
    for (int i = 0; i < 2; i++) { float2 q = p * (i ? 46. : 105.) + i * 7.7, c = floor(q), f = fract(q) - .5, h = hash22(c + i * 3); float r = (.12 + .26 * h.x) * step(i ? .62 : .30, h.y); float2 e = f - (hash22(c + 11) - .5) * (.9 - 2 * r); float l = length(e) / max(r, 1e-3); if (l < 1) { g += e / r * l; m = max(m, 1 - l * l * l); } }
    if (a.y <= .62 && rain > .05) { float x = p.x * 24, c = floor(x), h = hash2(float2(c, 3)), y = p.y * 1.3 + t * (.10 + .5 * h * h) + h * 17, k = fract(y), w = fract(x) - .5 - (vnoise(float2(p.y * 13, c * 3.1)) - .5) * .55; if (hash2(float2(c, floor(y) + 5)) < .16 + .22 * rain) {
        float wide = k < .06 ? .15 : .075 * (1 - k), l = abs(w) / max(wide, 1e-3); if (l < 1 && k > .03) { g.x += w / wide * .8; m = max(m, (1 - l * l) * (k < .06 ? 1. : .6)); } } }
    return float4(U * g.x + V * g.y, m); }
/// is the way from a wet spot to a lamp free of vehicles? `H`: how many, then for each its middle and heading, half length and width, bottom and top
static inline float freeWay(constant float4* H, float3 p, float3 q) {
    float o = 1; int n = int(H[0].x); for (int i = 0; i < n; i++) { float4 a = H[1 + 2 * i], b = H[2 + 2 * i]; float2 r = float2(-a.w, a.z), u = p.xz - a.xy, e = q.xz - p.xz; float far = e.x * u.y - e.y * u.x; if (far * far > (b.x * b.x + b.y * b.y) * dot(e, e)) continue;  /* the way passes beside it */ float3 P = float3(dot(u, a.zw), p.y, dot(u, r)), D = float3(dot(e, a.zw), q.y - p.y, dot(e, r)); D = select(D, float3(1e-5), abs(D) < 1e-5);
        float3 s = (float3(-b.x, b.z, -b.y) - P) / D, t = (float3(b.x, b.w, b.y) - P) / D, lo = min(s, t), hi = max(s, t); float in = max(max(lo.x, max(lo.y, lo.z)), 0.), out = min(min(hi.x, min(hi.y, hi.z)), 1.); o *= 1 - smoothstep(0., .45, (out - in) * length(D)); }
    return o; }

// ---- rain on the ground
/// rings from falling drops, as a slope of the water
static inline float2 drops(float2 p, float t) {
    float2 s = 0; for (int i = 0; i < 3; i++) { float2 q = p * (2.3 + i * 1.6) + i * 5.3, c = floor(q), f = fract(q) - .5; float2 h = hash22(c + 3) - .5; float a = fract(t * (1.1 + .3 * i) + hash2(c + i * 7)); float2 e = f - h * .42; float l = length(e), r = a * .46; s += e / max(l, 1e-3) * sin((l - r) * 70) * smoothstep(.085, 0., abs(l - r)) * sq(1 - a) * smoothstep(0., .06, a); }
    return s; }
/// soaked stone and asphalt are darker, a film of water fills the grain, and where the ground is low it stands. `low`: height in the surface picture
static inline void soak(float3 wp, float up, float wet, float rain, float t, float low, bool ground, float porous, thread float3& alb, thread float3& n, thread float& rough, thread float& ao, thread float& type, thread float& shade) {
    float w = wet * mix(.5, 1., up); float l = lum(alb); alb = max(mix(float3(l), alb, 1 + .22 * w * porous), 0.) * mix(1., .46, w * porous); rough = mix(rough, min(rough, .30), w * .85); if (!ground) return;
    float2 p = wp.xz; float pd = fbm(p * .16 + 3) * .74 + vnoise(p * .75 + 9) * .15 + vnoise(p * 3.7 + 1) * .05 + (1 - low) * .20, hi = .69 - .19 * wet; float pu = smoothstep(hi, hi + .045, pd) * up * smoothstep(.3, .85, wet), film = smoothstep(hi - .16, hi + .01, pd) * up * w;
    float3 u = float3(0, 1, 0); n = normalize(mix(n, u, w * up * mix(.30, .80, film))); rough = mix(rough, mix(.31, .13, film) + .05 * (vnoise(p * 1.9 + 4) - .5), w * up);
    if (pu > 0) { if (rain > .02) { float2 r = drops(p, t) * .20 * rain; u = normalize(float3(r.x, 1, r.y)); } n = normalize(mix(n, u, pu)); rough = mix(rough, .02, pu); alb *= mix(1., .55, pu); ao = mix(ao, 1, pu); if (pu > .5) type = 2; shade *= 1 - pu; }
}

// The Luxembourg garden front, including the same light in the basin. right.w marks the palace survey.
static inline float3 palaceLight(float3 p, float3 n, float3 alb, uint mat, constant Frame& F) {
    if (F.right.w == 0 || F.expo.y < .001 || p.x < 1320 || p.x > 1411 || p.z < 911 || p.z > 928 || p.y < 41.6 || p.y > 69.5) return 0;
    float x = p.x - 1365.55, y = p.y - 41.64, z = p.z - 916.77 - x * .045;
    float d = abs(x), wing = abs(d - 34.45);
    if (z < -4.9) return 0;
    float3 warm = float3(1, .61, .305) * F.expo.y;
    if (mat == 16) {      // keep a whole bay on one circuit even when the glass is a single quad
        float2 row = p.x < 1341 ? float2(1323.04, 3.91) : x < 0 && z < -2 ? float2(1343.33, 3.69) : d < 8.4 && z > -2 ? float2(1359.33, 4.15) : p.x < 1389.6 ? float2(1373.57, 3.70) : float2(1391.78, 4.066);
        float bay = round((p.x - row.x) / row.y), floorID = y < 7.6 ? 0. : y < 15 ? 1. : 2.;
        float k = hash2(float2(bay + floor(row.x), floorID + 23));
        return k < .083 && n.z > .6 ? warm * (.26 + 1.9 * k) : 0;
    }
    if (mat == 17 && length(float2(x, y - 23.86)) < 2.) return warm * .36;      // gilt dial and hands
    if (mat != 8 && !(mat == 19 || mat == 57)) return 0;
    float beam = min(d, wing), spread = 3.6 + y * .255;
    float wash = exp(-sq(beam / spread)) * (.035 + .115 * exp(-y * .082));
    float facing = saturate(dot(n, normalize(float3(-x + clamp(round(x / 34.45), -1., 1.) * 34.45, 1 - y, 9))));
    return warm * alb * wash * (.32 + .85 * facing) * smoothstep(27.5, 20., y);
}

// Continuous bronze curtain wall on the existing opaque window glass. One unit per structural bay
// and per storey. Negative v distinguishes these from individual panes. Integrate the thin metal
// across a pixel so the same uprights survive on the skyline and in a rough reflection.
static inline float mullion(float x, float width, float footprint) {
    float w = clamp(footprint, .001, 1.);
    float2 q = x + width * .5 + float2(-.5, .5) * w;
    float2 a = floor(q) * width + min(fract(q), width);
    return saturate((a.y - a.x) / w);
}
static inline float3 offices(float2 uv, float2 pixel, float night, thread float3& alb, thread float& rib) {
    float y = -uv.y - 128;
    bool slab = y >= 64;
    float panes = slab ? 1. : (uv.x < 0 ? 8. : 4.);
    float x = uv.x * panes;
    float2 span = pixel * float2(panes, 1.);
    float row = floor(y);
    float2 id = float2(floor(x), row);
    float variation = hash2(id);
    float fine = 1. - smoothstep(.35, 1.3, max(span.x, span.y));
    float belt = slab ? 0. : 1. - smoothstep(.43, .57, min(abs(y - 16.5), min(abs(y - 42.5), abs(y - 58.5))));
    float sill = mullion(y, .31, pixel.y);
    float joint = max(mullion(x, .046, span.x), mullion(y, .045, pixel.y));
    alb *= (1. + (variation - .5) * fine * .39) * (1. - .32 * sill) * (1. - .48 * joint) * (1. - .72 * belt);
    rib = mullion(uv.x, slab ? .095 : (uv.x < 0 ? .036 : .073), pixel.x);
    alb = mix(alb, float3(.40, .36, .31), rib);
    if (night < .001 || belt > .99) return 0;
    float2 q = abs(fract(float2(x, y)) - float2(.5, .62));
    float lit = (variation < .16 ? .55 + 3. * variation : 0.) * (1. - smoothstep(.26, .35, q.x)) * (1. - smoothstep(.13, .23, q.y));
    return float3(.31, .23, .145) * night * (1. - belt) * (1. - rib) * mix(.027, lit, fine);
}
