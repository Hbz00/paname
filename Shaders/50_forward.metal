// ---- glass, glows and particles, drawn over the lit picture
/// what a shop window mirrors when seen from some way off: the other side of the street, drawn from a few rules instead of a ray. Sky over the roofs, stone with its windows, dark shop fronts, tree tops, the ground
static float3 opposite(float3 p, float3 r, float3 n, texture2d<float> skyA, texture2d<float> skyB, constant Frame& F, constant float4* sh) {
    float gy = F.cam.y - 1.7, t = 27 / max(dot(r, n), .04); float3 h = p + r * t; float s = dot(h, float3(-n.z, 0, n.x)), y = h.y - gy, house = floor(s / 13.3), k = hash1(house * 3.7 + 1);
    if (y > 17 + 5 * k) { float3 q = r; q.y = max(q.y, .015); return min(skyCol(skyA, skyB, normalize(q), F.expo.z, 1.5), 40.); }
    if (y < 0) return .13 * (shIrr(sh, float3(0, 1, 0)) / PI * .6 + F.sunCol.rgb / PI * saturate(F.sun.y) * .45);
    float3 li = shIrr(sh, -n) / PI * .55 + F.sunCol.rgb / PI * saturate(-dot(n, F.sun.xyz)) * smoothstep(2., 8., y), c = mix(float3(.50, .44, .34), float3(.42, .40, .36), k) * (.85 + .3 * hash1(house * 1.9 + 5)); float2 g = float2(s / 2.5, (y - .6) / 3.2), f = abs(fract(g) - .5), id = floor(g); float win = smoothstep(.26, .21, f.x) * smoothstep(.38, .33, f.y) * step(3.8, y);
    c = mix(c, .045, win); if (y < 3.8) c = mix(c, ware(hash1(floor(s / 5.1) * 2.3 + 4)) * .6, .8); float leaf = smoothstep(.44, .60, vnoise(float2(s * .16, y * .10)) * .7 + vnoise(float2(s * .9, y * .9)) * .3) * smoothstep(2.6, 4.2, y) * smoothstep(11., 8., y); win *= 1 - leaf; c = mix(c, float3(.075, .115, .030), leaf);
    return c * li + win * step(.62, hash2(id + 7)) * float3(1, .66, .34) * .16 * F.expo.y;
}
/// 1 on the part of a windscreen that the wipers keep clean
static float cleaned(VO in) { return in.ob.w > .5 ? smoothstep(.485, .515, in.col.g) : 0; }
/// how much of the rain has come back to this spot of a windscreen since the wiper passed. Red: how far the wiper has turned when it is here
static float wiped(VO in, constant Frame& F) {
    float c = cleaned(in); if (c <= 0 || in.fade < 2) return 1; float u = in.fade - 2, a = acos(1 - 2 * saturate(in.col.r)) / (2 * PI), b = 1 - a, rest = 2.2 * max(0., 1 - F.env.z / .5);
    float t = u >= b ? u - b : u >= a ? u - a : u + 1 + rest - b; return mix(1., smoothstep(.0, 1.4, t) * .85, c); }
/// what a see-through surface has to know about itself, worked out the same way when it asks for its rays and when it is drawn
struct Glaze { float3 d, n, r; float far, fr; bool pane, ray, share, want; ushort k; };
static Glaze glaze(VO in, bool front, Material m, constant Frame& F) {
    Glaze g; g.d = normalize(in.wp - F.cam.xyz); float3 n = normalize(in.n); if (!front) n = -n; g.pane = m.rough < .1; g.far = length(in.wp - F.cam.xyz); if (g.pane && g.far < 18) { float2 w = in.wp.xy * float2(1.7, 2.3) + in.wp.z * 1.7 + in.seed * 9; n = normalize(n + float3(vnoise(w) - .5, vnoise(w + 9) - .5, vnoise(w + 21) - .5) * .010 + cross(float3(0, 1, 0), n) * (in.col.r - .5) * .03 + float3(0, (in.col.g - .5) * .03, 0)); }      // rolled glass is never quite flat
    float bead = 0; if (!g.pane && F.env.y > .2 && front && g.far < 8) n = rained(in.ob.xyz, in.wp, n, F, (1 - smoothstep(3., 8., g.far)) * wiped(in, F), bead);
    g.n = n; float nv = saturate(-dot(n, g.d)); g.fr = max(.04 + .96 * pow(1 - nv, 5.), .22 * bead); g.r = reflect(g.d, n); float ign = fract(52.9829189 * fract(dot(in.pos.xy, float2(.06711056, .00583715))) + F.idx.x * .618034); g.ray = g.pane ? g.far <= mix(3.5, 7.5, smoothstep(.045, .13, g.fr)) + 3 * ign : front;
    // A window can fill the view from the counter. Share faint reflections on its inner face too.
    // Only the ray rotates among the four pixels. The sheen and dirt stay per pixel.
    bool inside = F.cam.w > 0 && !front && g.fr < .05 && g.far > 1.25;
    g.share = (F.idx.w >> 12 & 1) && g.pane && quad_all(g.far > 2.5 || inside); g.want = g.ray; g.k = F.idx.x & 3;
    if (g.share) { uint c = uint(quad_vote::vote_t(quad_ballot(g.ray && !simd_is_helper_thread()))); g.want = c != 0; for (ushort i = 0; i < 3 && !(c >> g.k & 1); i++) g.k = (g.k + 1) & 3; }
    return g;
}
/// Rays sent while drawing cost the driver half a gigabyte, rays sent from a list nothing extra. So every pane first only writes down which rays it wants, on top of the finished surfaces, up to PANES panes one behind the other in a pixel;
/// the list is followed together with the other light, and the pane finds the answer when it is drawn. `n`: how many panes have asked in this pixel so far, in both turns the same
constant uint PANES = 3;
struct PaneN { uint n [[color(5)]]; };
[[early_fragment_tests]] fragment PaneN fsPane(VO in [[stage_in]], bool front [[front_facing]], uint was [[color(5)]], constant Frame& F [[buffer(2)]], constant Material* M [[buffer(3)]], device atomic_uint* cnt [[buffer(10)]], device uint4* ask [[buffer(11)]], device uint* map [[buffer(12)]], uint lane [[thread_index_in_quadgroup]], device const float4* rows [[buffer(13)]]) {
    uint id = (in.mat >> 8) & 65535, mask = in.mat >> 24; in.mat &= 255;
    Material m = M[in.mat]; PaneN o; o.n = was; if (missingPart(in, F) || (m.flags & (F_MARKER | F_DECAL | F_LAMP))) return o; if (id && fracture(in.ob.xyz, in.uv, in.ex.x, rows + id, mask & 63, false, 0) < 0) return o; Glaze g = glaze(in, front, m, F); if (!g.want) return o; uint s = 0;
    if ((!g.share || lane == g.k) && !simd_is_helper_thread() && was < PANES) { uint i = atomic_fetch_add_explicit(cnt, 1, memory_order_relaxed); if (i < uint(F.res.x * F.res.y)) { uint q = pack_float_to_snorm2x16(octE(g.r)) & ~3u;
        uint3 origin = as_type<uint3>(in.wp + g.n * .02);
        if (mask & 64) {
            uint3 bits = uint3(31, 63, 31);
            origin = (origin & ~bits) | (uint3(id, id >> 5, id >> 11) & bits);
            q |= 2;
        }
        ask[i] = uint4(origin, g.pane ? q : q | 1); s = i + 1; } }
    if (g.share) s = quad_shuffle(s, g.k); if (was < PANES) { uint2 p = uint2(in.pos.xy); map[(p.y * uint(F.res.x) + p.x) * PANES + was] = s; } o.n = min(was + 1, PANES); return o;
}
kernel void paneCount(constant Frame& F [[buffer(0)]], device uint* c [[buffer(8)]]) { c[0] = min(c[0], uint(F.res.x * F.res.y)); c[1] = (c[0] + 63) / 64; c[2] = 1; c[3] = 1; }
/// follows the rays the panes have asked for; the light found takes the place of the question
kernel void paneKernel(depth2d_array<float> sm [[texture(3)]], texture2d<float> skyA [[texture(4)]], texture2d<float> skyB [[texture(5)]], constant Frame& F [[buffer(0)]], constant Material* M [[buffer(1)]], device const Tex& T [[buffer(2)]], constant float4* sh [[buffer(3)]], device const Light* L [[buffer(4)]], device const ushort* G [[buffer(5)]], device const Rec* R [[buffer(6)]], instance_acceleration_structure as [[buffer(7)]],
    device const uint* c [[buffer(8)]], device uint4* ask [[buffer(9)]], uint i [[thread_position_in_grid]]) {
    if (i >= c[0]) return; uint4 a = ask[i]; ask[i] = as_type<uint4>(traceRadiance(as_type<float3>(a.xyz), octD(unpack_snorm2x16_to_float(a.w)), a.w & 1 ? 260 : 120, false, SCN_A));
}
kernel void panePanel(depth2d_array<float> sm [[texture(3)]], texture2d<float> skyA [[texture(4)]], texture2d<float> skyB [[texture(5)]], constant Frame& F [[buffer(0)]], constant Material* M [[buffer(1)]], device const Tex& T [[buffer(2)]], constant float4* sh [[buffer(3)]], device const Light* L [[buffer(4)]], device const ushort* G [[buffer(5)]], device const Rec* R [[buffer(6)]], instance_acceleration_structure as [[buffer(7)]],
    device const uint* c [[buffer(8)]], device uint4* ask [[buffer(9)]], uint i [[thread_position_in_grid]]) {
    if (i >= c[0]) return; uint4 a = ask[i]; uint owner = (a.w & 2) ? (a.x & 31) | ((a.y & 63) << 5) | ((a.z & 31) << 11) : 0;
    ask[i] = as_type<uint4>(panelRay(owner, as_type<float3>(a.xyz), octD(unpack_snorm2x16_to_float(a.w & ~2u)), a.w & 1 ? 260 : 120, false, SCN_A));
}
struct Pane2 { float4 c [[color(0)]]; uint n [[color(1)]]; };
[[early_fragment_tests]] fragment Pane2 fsForward(VO in [[stage_in]], bool front [[front_facing]], uint was [[color(1)]], constant Frame& F [[buffer(2)]], constant Material* M [[buffer(3)]], device const Tex& T [[buffer(6)]], constant float4* sh [[buffer(7)]], device const uint4* ask [[buffer(11)]], device const uint* map [[buffer(12)]], depth2d_array<float> sm [[texture(3)]], texture2d<float> skyA [[texture(4)]], texture2d<float> skyB [[texture(5)]], device const float4* rows [[buffer(13)]]) {
    uint id = (in.mat >> 8) & 65535, mask = in.mat >> 24; in.mat &= 255;
    if (missingPart(in, F)) discard_fragment();
    Material m = M[in.mat]; float ex = F.expo.x; Pane2 u; u.n = was;
    if (id && (m.flags & (F_LAMP | F_DECAL)) && darkLamp(in.ob.xyz, rows + id)) discard_fragment();
    if (m.flags & F_MARKER) { float h = saturate(in.uv.y); float a = pow(1 - h, 2.2) * (.8 + .2 * sin(F.env.w * 3 + h * 9)); u.c = float4(in.col.rgb * a * m.emis, 0); return u; }
    if (m.flags & F_DECAL) {      // light that strays in the eye. Headlamps dazzle whoever stands in their beam, tail lamps are seen from half way round, a lit sign shows its picture
        if (in.ob.w <= 0) { u.c = float4(T.t[m.alb].sample(sLin, in.uv).rgb * in.col.rgb * ex, 0); return u; }
        float r = length(in.uv * 2 - 1), k = max(1 - r, 0.), c = -dot(normalize(in.n), normalize(in.wp - F.cam.xyz)); float s = in.col.b > in.col.r ? 1 : in.col.b > in.col.r * .3 ? .10 * smoothstep(.05, .6, c) + .35 * pow(saturate(c), 20.) + .55 * pow(saturate(c), 240.) : smoothstep(-.05, .75, c);
        u.c = float4(in.col.rgb * s * in.ob.w * k * (.80 * exp(-r * r * 110) + .16 * exp(-r * r * 16) + (.04 + .05 * F.env.z) * k * k) * ex, 0); return u; }
    if (m.flags & F_LAMP) { u.c = float4(in.col.rgb * m.emis * ex, 0); return u; }
    float web = id ? fracture(in.ob.xyz, in.uv, in.ex.x, rows + id, mask & 63, true, max(.0002, .5 * (length(dfdx(in.ob.xyz)) + length(dfdy(in.ob.xyz))))) : 0; if (web < 0) discard_fragment();
    Glaze g = glaze(in, front, m, F); float3 n = g.n, r = g.r, d = g.d, c; float fr = g.fr; uint s = 0; if (g.want) { if (was < PANES) { uint2 p = uint2(in.pos.xy); s = map[(p.y * uint(F.res.x) + p.x) * PANES + was]; } u.n = min(was + 1, PANES); }
    if (g.ray && s) c = as_type<float4>(ask[s - 1]).rgb; else if (!g.pane && !front) c = 0; else c = opposite(in.wp, r, n, skyA, skyB, F, sh);
    float3 o = c * fr; float nl = dot(n, F.sun.xyz); if (nl > 0) { float3 h = normalize(F.sun.xyz - d); float g = min(D_GGX(.0004, saturate(dot(n, h))) * .04, 60.) * nl; if (g > .0004) o += F.sunCol.rgb * g * shadowFast(F, sm, in.wp + n * .05); }
    float far = g.far, dirt = g.pane ? .004 + (far < 10 ? .05 * smoothstep(10., 6., far) * smoothstep(.55, .8, fbm(in.wp.xy * 1.9 + in.wp.z * 1.3)) * saturate(1.4 - in.wp.y * .55) : 0) : (fbm(in.uv * 5 + 3) * .030 + .006) * mix(1.7, .55, cleaned(in)); float3 am = shIrr(sh, n) / PI; o += am * dirt * .6; float a = saturate(m.rough + fr + dirt); if (web > 0) { o = mix(o, am * mix(float3(.36, .39, .41), float3(.88), smoothstep(.6, .94, web)), web); a = mix(a, .96, web); } u.c = float4(o * ex, a); return u;
}
struct Part { packed_float4 pos, col, vel; };      // size, alpha, type + age 0..1 in vel.w; vel.x is the seed, for sparks vel is the direction
struct PO { float4 pos [[position]]; float2 uv; float4 col; float3 wp; float age, ty, vz, size; };
vertex PO vsPart(uint vid [[vertex_id]], uint iid [[instance_id]], device const Part* P [[buffer(0)]], constant Frame& F [[buffer(2)]]) {
    Part p = P[iid]; float4 a = float4(p.pos), v = float4(p.vel); float2 q = float2(vid & 1, vid >> 1) * 2 - 1; float ty = floor(v.w), age = fract(v.w); float3 r = F.right.xyz, u = F.up.xyz; PO o; o.uv = q; float3 w = a.xyz;
    if (ty >= 4) {      // tumble, then lie flat in the road
        float t = v.x + (v.y < 0 ? 0 : age * 310), c = cos(t), b = sin(t), f = v.y < 0 ? 0 : sin(1.7 * t);
        float3 side = float3(c, 0, b), up = float3(-b, 0, c) * sqrt(max(0., 1 - f * f)) + float3(0, f, 0);
        w += (side * q.x + up * q.y * .63) * a.w;
    } else if (ty == 2) { float3 dir = v.xyz; float l = length(dir); dir /= max(l, 1e-4); float3 s = normalize(cross(dir, normalize(w - F.cam.xyz))); w += dir * q.y * a.w * (1 + l * .9) + s * q.x * a.w; } else { float t = v.x * 1.7 + age * (ty == 0 ? 1.2 : .6); float c = cos(t), s = sin(t); float2 k = float2(q.x * c - q.y * s, q.x * s + q.y * c); w += (r * k.x + u * k.y) * a.w; }
    o.wp = w; o.pos = F.vp * float4(w, 1); o.col = float4(p.col); o.age = age; o.ty = ty; o.size = a.w; o.vz = v.x; return o;
}
fragment float4 fsPart(PO in [[stage_in]], constant Frame& F [[buffer(2)]], constant float4* sh [[buffer(7)]], texture2d<float> dep [[texture(6)]], depth2d_array<float> sm [[texture(3)]]) {
    float r = length(in.uv); if (r > 1) discard_fragment(); float sz = dep.read(uint2(in.pos.xy)).r; float soft = saturate((.12 / max(sz, 1e-7) - .12 / max(in.pos.z, 1e-7)) / max(in.size * .6, .05)); float ex = F.expo.x;
    if (in.ty == 2) { float a = pow(1 - r, 1.5) * (1 - in.age); return float4(in.col.rgb * a * in.col.a * 24 * ex, 0); }
    if (in.ty >= 4) {
        if (in.ty == 4 && (in.uv.x > .5 - abs(in.uv.y) || in.uv.x < -.67)) discard_fragment();
        float a = in.col.a * (1 - smoothstep(.8, 1., in.age)); float3 l = shIrr(sh, float3(0, 1, 0)) / PI + F.sunCol.rgb * .22;
        float glint = pow(saturate(cos(in.vz + in.age * 74)), 38.) * saturate(1 - in.age * 14);
        return float4((in.col.rgb * l + glint * F.sunCol.rgb) * a * ex, a);
    }
    if (in.ty == 3) { float a = step(max(abs(in.uv.x), abs(in.uv.y)), .7) * in.col.a; float3 l = shIrr(sh, float3(0, 1, 0)) / PI + F.sunCol.rgb * .25; return float4(in.col.rgb * l * a * ex, a); }
    float2 q = in.uv * 1.6 + in.vz * 3.7; float n = fbm(q + in.age * 1.4) * .65 + fbm(q * 2.3 - in.age * 2.2) * .35; float body = smoothstep(1.0, .15, r + (n - .5) * 1.0);
    if (in.ty == 1) { float heat = saturate(body * 1.5 * (1 - in.age * .8) - in.age * .45) * n * 1.9; float3 c = float3(3.2, .75, .10) * heat + float3(3, 2.0, .7) * pow(heat, 3.) * 2.2; float sm2 = body * smoothstep(.25, .7, in.age) * (1 - in.age) * .75; return float4(c * in.col.rgb * in.col.a * 6 * soft * ex + float3(.02) * sm2 * ex, sm2 * soft); }
    float a = body * in.col.a * soft; float3 nn = normalize(F.right.xyz * in.uv.x + F.up.xyz * in.uv.y - F.fwd.xyz * sqrt(max(0., 1 - r * r))); float3 l = shIrr(sh, nn) / PI + F.sunCol.rgb / PI * (saturate(dot(nn, F.sun.xyz) * .5 + .5)) * shadowFast(F, sm, in.wp) * (.6 + .6 * n); return float4(in.col.rgb * l * a * ex, a);
}
/// rain streaks
struct RO { float4 pos [[position]]; float2 uv; float a; };
vertex RO vsRain(uint vid [[vertex_id]], uint iid [[instance_id]], constant Frame& F [[buffer(2)]]) { float3 h = hash33(float3(iid * .37, iid * .11 + 3, 7)); float3 box = float3(26, 16, 26); float sp = 11 + h.x * 4; float3 p = h * box; p.y -= F.env.w * sp; p.x += F.env.w * 1.2; p -= F.cam.xyz + F.org.xyz; p = p - floor(p / box) * box - box * .5; float3 w = F.cam.xyz + p; float2 q = float2(vid & 1, vid >> 1); float3 dir = normalize(float3(1.2, -sp, 0)); float3 s = normalize(cross(dir, normalize(p))); w += dir * (q.y - .5) * .42 + s * (q.x - .5) * .0065 * max(1., length(p) * .35); RO o; o.pos = F.vp * float4(w, 1); o.uv = q; o.a = smoothstep(.6, 2., length(p)); return o; }
fragment float4 fsRain(RO in [[stage_in]], constant Frame& F [[buffer(2)]], constant float4* sh [[buffer(7)]]) { float a = (1 - abs(in.uv.x * 2 - 1)) * sin(in.uv.y * PI) * .26 * in.a * F.env.z; float3 l = shIrr(sh, float3(0, 1, 0)) / PI * .9 + F.expo.y * float3(.05, .035, .02); return float4(l * a * F.expo.x, a * .3); }
