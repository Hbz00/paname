// The light filters of 40_light in their fast form. The half-size guide (direction, distance) is worked out once for all of them, and each group of 16 x 16 pixels first fetches what it needs and then works from its own memory.
struct Half { float z; float4 n, gd; int ty; bool panel; };
static Half halfOf(depth2d<float> dep, texture2d<float> nrm, texture2d<float> misc, constant Frame& F, uint2 g) {
    uint2 p = min(g * 2 + uint2(F.idx.x & 1, (F.idx.x >> 1) & 1), uint2(F.res.xy) - 1); float z = dep.read(p); float4 n = nrm.read(p), m = misc.read(p); float ty = floor(m.a * 255 / 8); float ro = n.z; if (m.r > .3) ro = -.02 - (1 - m.r) * .04; if (ty == 2 || ty == 3 || ty == 8) n.xy = octE(float3(0, 1, 0)) * .5 + .5;
    if (ty == 14 && (F.idx.w >> 11 & 1)) z = 0;      // inside a shop nothing of the bounced light is used: no rays, no filtering, and it is no neighbour to the shop front
    return { z, float4(n.xy, abs(ro), (ty + (ro < 0 ? 16 : 0)) / 32.), z > 0 ? float4(octD(n.xy * 2 - 1), linZ(F, z)) : float4(0), int(ty), (uint(round(m.a * 255)) & 7) == 1 }; }
kernel void halfGuide(depth2d<float> dep [[texture(0)]], texture2d<float> nrm [[texture(1)]], texture2d<float> misc [[texture(2)]], texture2d<float, access::write> hz [[texture(3)]], texture2d<float, access::write> hn [[texture(4)]], texture2d<float, access::write> gd [[texture(5)]], constant Frame& F [[buffer(0)]], uint2 g [[thread_position_in_grid]]) {
    Half h = halfOf(dep, nrm, misc, F, g); hz.write(float4(h.z), g); hn.write(h.n, g); gd.write(h.gd, g); }
/// a real town: how much of the light from all round what stands right beside a place keeps from it, within a metre. Four looks at the half-size guide, turned from pixel to pixel; the upscaler makes them one. Reckoned as the eye sees it: no matrix
// The half-size normal keeps these two three-bit marks. Most rays need no full-size texture read.
// The material ID occupies the upper five bits of misc.a in both lighting paths.
static inline uint panelOwner(uint2 p, float2 normal, texture2d<float> misc, texture2d<float> nrm) {
    if (any((uint2(round(normal * 65535)) & 7) != uint2(3, 5))) return 0;
    if ((uint(round(misc.read(p).a * 255)) & 7) != 1) return 0;
    uint2 q = uint2(round(nrm.read(p).zw * 65535)) & 255;
    return q.x | (q.y << 8);
}
template<bool panels> static inline void nookAt(texture2d<float> gd, texture2d<float, access::write> out, constant Frame& F,
    uint2 g, texture2d<float> hn, texture2d<float> misc, texture2d<float> nrm, device const float4* rows) {
    int2 s = int2(gd.get_width(), gd.get_height()); if (any(int2(g) >= s)) return; float4 me = gd.read(g); float lz = me.w; if (lz <= 0 || lz > 32) { out.write(float4(1), g); return; }
    uint2 subpixel = uint2(F.idx.x & 1, (F.idx.x >> 1) & 1);
    uint owner = panels ? panelOwner(2 * g + subpixel, hn.read(g).xy, misc, nrm) : 0;
    float clear = owner ? rows[owner + 5].w : 0;
    const float R = .95; float2 sub = float2(F.idx.x & 1, (F.idx.x >> 1) & 1) + .5 - F.res.xy * .5; float k0 = min(R * F.up.w / lz, 170.) * .5, i1 = 1 / F.up.w, o = 0, e0 = .012 + .0016 * lz; float3 n = me.xyz, m = float3(dot(n, F.right.xyz), -dot(n, F.up.xyz), dot(n, F.fwd.xyz)), p = float3((float2(g) * 2 + sub) * i1, 1) * lz;
    // sixteen turns, each once in every four by four pixels: nookSoft takes the mean of just as many, so no pattern is left
    uint2 c4 = g & 3; uint x4 = c4.x ^ c4.y, b4 = (x4 & 1) << 3 | (c4.y & 1) << 2 | (x4 & 2) | c4.y >> 1; float turn = fract(F.idx.x * .61803399f), rot = fract((b4 + .5) / 16 + turn), cs, sn = sincos(rot * 6.2831853, cs), f = .15 + .85 * fract(((b4 * 7 & 15) + .5) / 16 + turn); float2 a = float2(cs, sn) * k0 * .25;
    for (int i = 0; i < 4; i++) { int2 q = clamp(int2(float2(g) + .5 + a * (i + f)), int2(0), s - 1); a = float2(-a.y * .94 - a.x * .34, a.x * .94 - a.y * .34); float z = gd.read(uint2(q)).w; if (z <= 0) continue; float3 e = float3((float2(q) * 2 + sub) * i1, 1) * z - p; float d2 = dot(e, e), r = rsqrt(d2 + 1e-6);
        if (panels && owner && d2 <= clear * clear && panelOwner(2 * uint2(q) + subpixel, hn.read(uint2(q)).xy, misc, nrm) == owner) continue;
        o += saturate((dot(e, m) - e0) * r * 1.2 - .20) * saturate(1.35 - d2 * (.9 / (R * R))); }
    out.write(float4(mix(1 - min(o * .28, .45), 1., max(smoothstep(20., 32., lz), smoothstep(.4, .7, F.env.x)))), g); }
kernel void nookKernel(texture2d<float> gd [[texture(0)]], texture2d<float, access::write> out [[texture(1)]], constant Frame& F [[buffer(0)]], uint2 g [[thread_position_in_grid]]) {
    nookAt<false>(gd, out, F, g, gd, gd, gd, nullptr);
}
kernel void nookPanel(texture2d<float> gd [[texture(0)]], texture2d<float, access::write> out [[texture(1)]],
    texture2d<float> hn [[texture(2)]], texture2d<float> misc [[texture(3)]], texture2d<float> nrm [[texture(4)]],
    constant Frame& F [[buffer(0)]], device const float4* rows [[buffer(13)]], uint2 g [[thread_position_in_grid]]) {
    nookAt<true>(gd, out, F, g, hn, misc, nrm, rows);
}
/// its grain, smoothed over four by four pixels of one surface
kernel void nookSoft(texture2d<float> in [[texture(0)]], texture2d<float> gd [[texture(1)]], texture2d<float, access::write> out [[texture(2)]], constant Frame& F [[buffer(0)]], uint2 g [[thread_position_in_grid]]) {
    float2 s = float2(gd.get_width(), gd.get_height()); if (any(float2(g) >= s)) return; float z = gd.read(g).w; if (z <= 0 || z > 32) { out.write(float4(1), g); return; }
    float it = 1 / (.03 * z + .03), a = 0, w = 0; for (int i = 0; i < 4; i++) { float2 u = (float2(g) + float2(i & 1 ? 1 : -1, i >> 1 ? 1 : -1)) / s; float4 k = in.gather(sPt, u), q = abs(gd.gather(sPt, u, int2(0), component::w) - z) * it, e = saturate(1 - q); a += dot(k, e); w += dot(e, float4(1)); }
    out.write(float4(w > 0 ? a / w : 1), g); }
constant int2 TA[24] = {int2(-1,-1),int2(1,-1),int2(-1,1),int2(1,1),int2(-2,0),int2(2,0),int2(0,-2),int2(0,2),int2(-2,-2),int2(2,-2),int2(-2,2),int2(2,2), int2(-1,0),int2(1,0),int2(0,-1),int2(0,1),int2(-2,-1),int2(-1,-2),int2(1,-2),int2(2,-1),int2(-2,1),int2(-1,2),int2(1,2),int2(2,1)};
constant float TW[24] = {.4356,.4356,.4356,.4356,.16,.16,.16,.16,.0256,.0256,.0256,.0256, .66,.66,.66,.66,.1056,.1056,.1056,.1056,.1056,.1056,.1056,.1056};
/// one pass of the filter over the bounced light. K 0: the first, 1: takes the lamp shadows along, 2: the last at night, 3: by day. Fourth channel: years of history in the first pass, afterwards the share of lamplight, + 2 while the history is short
template<int K> kernel void atrousT(texture2d<float> in [[texture(0)]], texture2d<float> gd [[texture(1)]], texture2d<float, access::write> out [[texture(2)]], texture2d<float> lamp [[texture(3)]], constant Frame& F [[buffer(0)]], constant AtrU& U [[buffer(1)]], uint2 g [[thread_position_in_grid]]) {
    int2 s = int2(gd.get_width(), gd.get_height()); if (any(int2(g) >= s)) return; float4 me = gd.read(g), c = in.read(g); if (me.w <= 0) { out.write(c, g); return; }
    float3 n = me.xyz; float cx = dot(F.inv[0].xyz, n), cy = dot(F.inv[1].xyz, n), kx = cx * 2 / s.x, ky = -cy * 2 / s.y, k0 = dot(F.inv[3].xyz, n) + cx * ((g.x + .5) * 2 / s.x - 1) + cy * (1 - (g.y + .5) * 2 / s.y), pn = me.w * k0, ip = 1 / (.012 * me.w + .015);
    bool young = K < 2 || K == 3 ? c.a < 6 : c.a > 1.5; float lc = lum(c.rgb), is = 1 / (U.k * (young ? 6. : 1.) * (lc + .03)); float3 a = c.rgb; float w = 1, la = 0, lw = 0; if (K == 1) { la = lamp.read(g).r; lw = 1; } int rot = int(pcg(F.idx.x + uint(U.step)) & 1), i0 = K > 0 && rot ? 12 : 0, i1 = K > 0 ? i0 + 12 : 24; kx *= U.step; ky *= U.step;
    for (int i = i0; i < i1; i++) { int2 t = TA[i], o = int2(g) + t * U.step; if (any(o < 0) || any(o >= s)) continue; float4 q = gd.read(uint2(o)); if (q.w <= 0) continue; float pd = abs(q.w * (k0 + t.x * kx + t.y * ky) - pn); float d = saturate(dot(q.xyz, n)); d *= d; d *= d; d = d * d * d; float3 k = in.read(uint2(o)).rgb; float dl = abs(lum(k) - lc) * is;
        if (K == 1) { float we = TW[i] * d * exp(-pd * ip), ww = we * exp(-dl); a += k * ww; w += ww; la += lamp.read(uint2(o)).r * we; lw += we; } else { float ww = TW[i] * d * exp(-pd * ip - dl); a += k * ww; w += ww; } }
    out.write(float4(a / w, K == 0 ? c.a : (K == 1 ? saturate(la / lw) + (young ? 2. : 0.) : (K == 3 ? (U.last ? 1. : c.a) : (U.last ? (young ? c.a - 2 : c.a) : c.a)))), g);
}
template [[host_name("atrousD")]] kernel void atrousT<3>(texture2d<float>, texture2d<float>, texture2d<float, access::write>, texture2d<float>, constant Frame&, constant AtrU&, uint2);
template [[host_name("atrousC")]] kernel void atrousT<2>(texture2d<float>, texture2d<float>, texture2d<float, access::write>, texture2d<float>, constant Frame&, constant AtrU&, uint2);
template<int ST, int K> kernel void atrousG(texture2d<float> in [[texture(0)]], texture2d<float> gd [[texture(1)]], texture2d<float, access::write> out [[texture(2)]], texture2d<float> lamp [[texture(3)]], constant Frame& F [[buffer(0)]], constant AtrU& U [[buffer(1)]], uint2 g [[thread_position_in_grid]], uint2 l [[thread_position_in_threadgroup]], uint2 tg [[threadgroup_position_in_grid]], uint li [[thread_index_in_threadgroup]], uint2 tn [[threads_per_threadgroup]]) {
    constexpr int R = 2 * ST, N = 16 + 2 * R; threadgroup half4 C[N * N]; threadgroup half4 Q[N * N]; int2 s = int2(gd.get_width(), gd.get_height()), o0 = int2(tg * 16) - R;
    for (uint i = li; i < uint(N * N); i += tn.x * tn.y) { int2 o = o0 + int2(int(i) % N, int(i) / N); bool ok = all(o >= 0) && all(o < s); half4 q = 0, c = 0; if (ok) { q = half4(gd.read(uint2(o))); c = half4(in.read(uint2(o))); if (K == 1) c.a = half(lamp.read(uint2(o)).r); } Q[i] = q; C[i] = c; }
    threadgroup_barrier(mem_flags::mem_threadgroup);
    int b = (int(l.y) + R) * N + int(l.x) + R; float4 me = float4(Q[b]), c = in.read(g); if (me.w <= 0) { out.write(c, g); return; }
    float3 n = me.xyz; float cx = dot(F.inv[0].xyz, n), cy = dot(F.inv[1].xyz, n), kx = cx * 2 * ST / s.x, ky = -cy * 2 * ST / s.y, k0 = dot(F.inv[3].xyz, n) + cx * ((g.x + .5) * 2 / s.x - 1) + cy * (1 - (g.y + .5) * 2 / s.y), pn = me.w * k0, ip = 1 / (.012 * me.w + .015);
    bool young = K < 2 || K == 3 ? c.a < 6 : c.a > 1.5; float lc = lum(c.rgb), is = 1 / (U.k * (young ? 6. : 1.) * (lc + .03)); float3 a = c.rgb; float w = 1, la = 0, lw = 0; if (K == 1) { la = float(C[b].a); lw = 1; } int rot = int(pcg(F.idx.x + uint(ST)) & 1), i0 = ST > 1 && rot ? 12 : 0, i1 = ST > 1 ? i0 + 12 : 24;
    for (int i = i0; i < i1; i++) { int2 t = TA[i]; int j = b + (t.y * N + t.x) * ST; float4 q = float4(Q[j]); if (q.w <= 0) continue; float4 k4 = float4(C[j]); float pd = abs(q.w * (k0 + t.x * kx + t.y * ky) - pn); float d = saturate(dot(q.xyz, n)); d *= d; d *= d; d = d * d * d; float dl = abs(lum(k4.rgb) - lc) * is;
        if (K == 1) { float we = TW[i] * d * exp(-pd * ip), ww = we * exp(-dl); a += k4.rgb * ww; w += ww; la += k4.a * we; lw += we; } else { float ww = TW[i] * d * exp(-pd * ip - dl); a += k4.rgb * ww; w += ww; } }
    out.write(float4(a / w, K == 1 ? saturate(la / lw) + (young ? 2. : 0.) : c.a), g);
}
#define AG(n, s, k) template [[host_name(n)]] kernel void atrousG<s, k>(texture2d<float>, texture2d<float>, texture2d<float, access::write>, texture2d<float>, constant Frame&, constant AtrU&, uint2, uint2, uint2, uint, uint2);
AG("groupA", 1, 0) AG("groupBn", 2, 1) AG("groupBd", 2, 3) AG("groupCn", 4, 2) AG("groupCd", 4, 3)
#undef AG
kernel void groupRefl(texture2d<float> cur [[texture(0)]], texture2d<float> hist [[texture(1)]], texture2d<float> hz [[texture(2)]], texture2d<float> hn [[texture(3)]], texture2d<float> pz [[texture(4)]], texture2d<float> pn [[texture(5)]], texture2d<float> mot [[texture(6)]], texture2d<float, access::write> out [[texture(7)]], texture2d<float> gd [[texture(8)]], constant Frame& F [[buffer(0)]], uint2 g [[thread_position_in_grid]], uint2 l [[thread_position_in_threadgroup]], uint2 tg [[threadgroup_position_in_grid]], uint li [[thread_index_in_threadgroup]], uint2 tn [[threads_per_threadgroup]]) {
    constexpr int N = 20; threadgroup half4 C[N * N]; threadgroup half4 Q[N * N]; int2 s = int2(gd.get_width(), gd.get_height()), o0 = int2(tg * 16) - 2;
    for (uint i = li; i < uint(N * N); i += tn.x * tn.y) { int2 o = o0 + int2(int(i) % N, int(i) / N); bool ok = all(o >= 0) && all(o < s); half4 q = 0, c = half4(0, 0, 0, -2); if (ok) { c = half4(cur.read(uint2(o))); if (c.a > -1) q = half4(gd.read(uint2(o))); } Q[i] = q; C[i] = c; }
    threadgroup_barrier(mem_flags::mem_threadgroup); int b = (int(l.y) + 2) * N + int(l.x) + 2;
    float4 c = float4(C[b]); if (c.a < -1 && c.a > -2.5) { out.write(float4(0), g); return; } bool sent = c.a > -1;
    float z = hz.read(g).r, rg = hn.read(g).z; float4 me = gd.read(g); float3 n = me.xyz; uint2 fp = g * 2 + uint2(F.idx.x & 1, (F.idx.x >> 1) & 1); float2 uv = (float2(fp) + .5) * F.res.zw; float3 p = worldAt(F, uv, z);
    float3 a = 0, lo = 1e9, hi = -1e9; float w = 0, hd = 0, iz = 1 / (.03 * me.w + .02), ir = rg < .06 ? 1 / .35 : 1 / 3.; int rr = rg < .06 ? 1 : 2; for (int y = -rr; y <= rr; y++) for (int x = -rr; x <= rr; x++) { int j = b + y * N + x; float4 k = float4(C[j]); if (k.a < -1) continue; float4 q = float4(Q[j]); float d = saturate(dot(q.xyz, n)); d *= d; d *= d; d *= d; d *= d; d *= d; d *= d; float ww = d * exp(-abs(q.w - me.w) * iz - float(x * x + y * y) * ir), lw = ww / (1 + lum(k.rgb) * .5); a += k.rgb * lw; w += lw; hd += k.a * lw; if (ww > .01) { lo = min(lo, k.rgb); hi = max(hi, k.rgb); } }
    if (w > 1e-5) { a /= w; hd /= w; } else if (sent) { a = c.rgb; hd = c.a; } bool any1 = w > 1e-5 || sent;
    float3 v = normalize(p - F.cam.xyz); float3 vp = p + v * hd * (1 - rg) * (sqrt(1 - rg) + rg); float4 pc = F.prevNJ * float4(vp, 1), ps = F.prevNJ * float4(p, 1), cs = F.vpNJ * float4(p, 1); float2 m = mot.read(fp).xy, still = (ps.xy / ps.w - cs.xy / cs.w) * float2(.5, -.5); float2 pu = length(m - still) > .0006 ? uv + m : (pc.xy / pc.w * float2(.5, -.5) + .5);
    float len = any1 ? 1 : 0; float3 o = a; if (F.idx.z == 0 && all(pu > 0) && all(pu < 1)) { float oz = pz.sample(sPt, uv + m).r; float ol = linZ(F, oz); bool ok = oz > 0 && min(abs(ol - ps.w), length(m - still) > .0006 ? abs(ol - cs.w) : 1e9) < .05 * ps.w + .08 && dot(octD(pn.sample(sPt, uv + m).xy * 2 - 1), n) > .85; float4 h = hist.sample(sLin, pu); if (ok && h.a > 0) { if (rg < .1) h.rgb = sharpRead(hist, pu); if (any1) { if (lo.x > hi.x) lo = hi = a; float3 mid = (lo + hi) * .5, ext = (hi - lo) * .5 * (1.1 + rg * 1.5) + min(.02, .002 / F.expo.x); h.rgb = clamp(h.rgb, mid - ext, mid + ext); len = min(h.a + 1, rg < .06 ? 10. : 24.); o = mix(h.rgb, a, 1 / len); } else { o = h.rgb; len = h.a; } } }
    out.write(float4(finite3(o), len), g);
}
/// takes the gathered light of the last picture over to another picture size
kernel void carryKernel(texture2d<float> old [[texture(0)]], texture2d<float, access::write> out [[texture(1)]], uint2 g [[thread_position_in_grid]]) { float2 s = float2(out.get_width(), out.get_height()); if (any(float2(g) >= s)) return; out.write(old.sample(sPt, (float2(g) + .5) / s), g); }

// ---- rays from lists. Where enough has been gathered, two neighbours take turns in sending a ray; the chip works on 32 rays at a time, so only a list without gaps makes fewer rays cheaper
/// is there enough history at this place? The new picture of the lamps' share goes on at its old rate
static bool settled(constant Frame& F, texture2d<float> mot, texture2d<float> pz, texture2d<float> old, uint2 fp, float2 uv, float z, float2 S, float least) {
    if (F.idx.z != 0) return false; float2 pu = uv + mot.read(fp).xy; if (any(pu <= 0) || any(pu >= 1)) return false; uint2 o = uint2(pu * S); float oz = pz.read(o).r; float lz = linZ(F, z); return oz > 0 && abs(linZ(F, oz) - lz) < .05 * lz + .2 && old.read(o).a >= least; }
/// adds the points of 32 threads to a list in one go and counts the groups of 64 that will follow it
static void note(device atomic_uint* n, device uint* list, bool want, uint what, uint end = 0) { uint k = simd_prefix_exclusive_sum(want ? 1u : 0u), all = simd_sum(want ? 1u : 0u), at = 0; if (!all) return; if (simd_is_first()) { at = atomic_fetch_add_explicit(n, all, memory_order_relaxed); atomic_fetch_max_explicit(n + 1, (at + all + 63) / 64, memory_order_relaxed); } at = simd_broadcast_first(at); if (want) list[end ? end - 1 - at - k : at + k] = what; }
/// the half-size guide, and with it the lists of the points that send a ray for the bounced light (of two neighbours one, the other only while its history is short) and for what they mirror
/// (leaves never: what a heap of wet ones mirrors is not to be told from the sky's light on them; clear mirrors always, wet ground and other dull ones every second time once 12 pictures have been gathered). Fourth channel of the points without a ray: -2 for the bounced light, -3 or, where nothing is mirrored, -2 for the mirrors
template<bool panels> kernel void guideRays(depth2d<float> dep [[texture(0)]], texture2d<float> nrm [[texture(1)]], texture2d<float> misc [[texture(2)]], texture2d<float, access::write> hz [[texture(3)]], texture2d<float, access::write> hn [[texture(4)]], texture2d<float, access::write> gd [[texture(5)]], texture2d<float> mot [[texture(6)]], texture2d<float> pz [[texture(7)]], texture2d<float> old [[texture(8)]], texture2d<float> oldR [[texture(9)]], texture2d<float, access::write> gi [[texture(10)]], texture2d<float, access::write> lsh [[texture(11)]], texture2d<float, access::write> rc [[texture(12)]],
    constant Frame& F [[buffer(0)]], device atomic_uint* n [[buffer(8)]], device uint* giL [[buffer(9)]], device uint* rcL [[buffer(10)]], uint2 g [[thread_position_in_grid]]) {
    float2 S = float2(hz.get_width(), hz.get_height()); bool in = all(float2(g) < S), ray = false, first = false, mir = false, bent = false, paint = false;
    if (in) { Half h = halfOf(dep, nrm, misc, F, g); hz.write(float4(h.z), g); hn.write(h.n, g); gd.write(h.gd, g); int ty = h.ty; float ro = h.n.z; uint2 fp = g * 2 + uint2(F.idx.x & 1, (F.idx.x >> 1) & 1); float2 uv = (float2(fp) + .5) * F.res.zw;
        if (h.z <= 0 || ty == 14) { gi.write(float4(0, 0, 0, h.z <= 0 ? 0 : 1), g); lsh.write(float4(1), g); rc.write(float4(0, 0, 0, -2), g); }
        else { first = (g.x & 1) == ((g.y + F.idx.x + (F.idx.x >> 2)) & 1); ray = first || !settled(F, mot, pz, old, fp, uv, h.z, S, 16); if (!ray) gi.write(float4(0, 0, 0, -2), g); if (!first) lsh.write(float4(-1), g);
            mir = ty != 3 && traces(ty, ro, h.n.w * 32 > 15.5); bool turn = mir && ro >= .06 && ((g.x + g.y + F.idx.x) & 1) && settled(F, mot, pz, oldR, fp, uv, h.z, S, 12); if (turn || !mir) rc.write(float4(0, 0, 0, mir ? -3 : -2), g); mir = mir && !turn;
            if (panels) {
                bent = paint = h.panel;
                // Mirror rays can come from any of the four full-size samples.
                if (mir && !paint && mirrored(F, h.z, h.n.w)) {
                    float4 tags = misc.gather(sPt, (float2(g) + .5) / S, int2(0), component::w);
                    paint = any((uint4(round(tags * 255)) & 7) == 1);
                }
            }
        }
    }
    // Grow two disjoint lists from opposite ends of the same allocation.
    uint end = uint(S.x) * uint(S.y), pixel = g.x | (g.y << 16), giPixel = pixel | (first ? 1u << 31 : 0);
    note(n + 4, giL, ray && !bent, giPixel);
    note(n + 8, rcL, mir && !paint, pixel);
    if (panels && simd_any(bent || paint)) {
        note(n + 12, giL, ray && bent, giPixel, end);
        note(n + 16, rcL, mir && paint, pixel, end);
    }
}
#define GUIDE(name, panels) template [[host_name(name)]] kernel void guideRays<panels>(depth2d<float>, texture2d<float>, texture2d<float>, \
    texture2d<float, access::write>, texture2d<float, access::write>, texture2d<float, access::write>, texture2d<float>, texture2d<float>, \
    texture2d<float>, texture2d<float>, texture2d<float, access::write>, texture2d<float, access::write>, texture2d<float, access::write>, \
    constant Frame&, device atomic_uint*, device uint*, device uint*, uint2);
GUIDE("rayGuide", false)
GUIDE("panelGuide", true)
#undef GUIDE
// Walk past just this body. A kerb or another car inside the same interval must still stop the ray.
static inline float panelStart(uint owner, ray r, instance_acceleration_structure as, device const Rec* R, bool lamp) {
    if (!owner) return r.min_distance;
    Isect it = mkIsect();
    if (lamp) it.set_triangle_cull_mode(triangle_cull_mode::none);
    r.max_distance = min(.361, r.max_distance);
    while (r.min_distance < r.max_distance) {
        auto h = it.intersect(r, as);
        if (h.type == intersection_type::none) break;
        uint tag = R[h.user_instance_id].ids.w;
        if ((tag & 65535) != owner || h.distance > float(tag >> 16) * .001) break;
        r.min_distance = h.distance + .0001;
    }
    return r.min_distance;
}
static inline float4 panelRay(uint owner, float3 o, float3 d, float far, bool gi, SCN_P, float cone = 2.2) {
    // Keep the expensive radiance shader outside the retry loop, even for a whole wave of clean pixels.
    float skip = 0;
    if (owner) {
        ray r; r.origin = o; r.direction = d; r.min_distance = .015; r.max_distance = far;
        skip = panelStart(owner, r, as, R, false) - .015;
    }
    float4 c = traceRadiance(o + d * skip, d, far - skip, gi, SCN_A, cone);
    c.w += select(0.f, skip, c.w > 0);
    return c;
}
// With a constant zero owner the ordinary GI list compiles without any proxy checks.
__attribute__((always_inline))
static inline void bounceAt(uint2 g, bool first, uint owner, texture2d<float> hz, texture2d<float> hn,
                            texture2d<float, access::write> out, texture2d<float, access::write> lsh, SCN_P) {
    float z = hz.read(g).r; uint2 fp = g * 2 + uint2(F.idx.x & 1, (F.idx.x >> 1) & 1); float2 uv = (float2(fp) + .5) * F.res.zw;
        float3 p = worldAt(F, uv, z); float4 q = hn.read(g); bool leaf = (int(q.w * 32 + .5) & 15) == 3; float3 n = octD(q.xy * 2 - 1); float dist = length(p - F.cam.xyz);
        float2 u = r2seq(g, F.idx.x, 7); float r = sqrt(u.x), t = u.y * 2 * PI; float3 d = basis(n) * float3(r * cos(t), r * sin(t), sqrt(max(0., 1 - u.x))); if (leaf) { float y = 1 - 2 * u.x, k = sqrt(max(0., 1 - y * y)); d = float3(k * cos(t), y, k * sin(t)); }
        float3 v = normalize(p - F.cam.xyz); float4 c = panelRay(owner, leaf ? p + d * .55 : p + n * (.02 + dist * .0012) - v * .01, d, 90, true, SCN_A); out.write(float4(c.rgb, c.w), g);
        if (F.air.z > .5 && first) { float sv = 1; int gc = gridCell(F, p); if (gc >= 0) { device const ushort* e = G + gc * GC; uint cnt = min(uint(e[0] & 255), 31u), pick = 0; float tot = 0; float2 h = r2seq(g, F.idx.x, 53); float ur = h.x;
            for (uint i = 1; i <= cnt; i++) { float3 l; float at = lightAtt(L[e[i]], p, l); if (at <= 0) continue; float w = lum(L[e[i]].col.rgb) * at * (leaf ? 1. : max(dot(n, l), 0.)); if (w <= 0) continue; tot += w; float k = w / tot; if (ur < k) { pick = i; ur /= k; } else ur = (ur - k) / max(1 - k, 1e-4); }
            if (pick) { Light k = L[e[pick]]; float a = h.y * 2 * PI, b = fract(h.x * 17.31); float3 lp = k.pos.xyz + float3(cos(a), (b - .5) * 1.4, sin(a)) * (k.col.w > 2.5 ? .8 : .11), o = leaf ? p + normalize(k.pos.xyz - p) * .5 : p + n * (.02 + dist * .0012) - v * .01, q = lp - o; float len = length(q), cut = k.col.w > 1.5 && k.col.w < 2.5 ? .55 : .2;
                ray s; s.origin = o; s.direction = q / max(len, 1e-4); s.min_distance = .01; s.max_distance = max(len - cut, .02); Isect it = mkIsect(); it.set_triangle_cull_mode(triangle_cull_mode::none); s.min_distance = panelStart(owner, s, as, R, true);
                it.accept_any_intersection(true); sv = (owner && s.min_distance >= s.max_distance) || it.intersect(s, as).type == intersection_type::none ? 1 : 0; } } lsh.write(float4(sv), g); }
}
kernel void giList(texture2d<float> hz [[texture(0)]], texture2d<float> hn [[texture(1)]], texture2d<float, access::write> out [[texture(2)]], depth2d_array<float> sm [[texture(3)]], texture2d<float> skyA [[texture(4)]], texture2d<float> skyB [[texture(5)]], texture2d<float, access::write> lsh [[texture(6)]],
    constant Frame& F [[buffer(0)]], constant Material* M [[buffer(1)]], device const Tex& T [[buffer(2)]], constant float4* sh [[buffer(3)]], device const Light* L [[buffer(4)]], device const ushort* G [[buffer(5)]], device const Rec* R [[buffer(6)]], instance_acceleration_structure as [[buffer(7)]], device const uint* cnts [[buffer(8)]], device const uint* list [[buffer(9)]], uint i0 [[thread_position_in_grid]]) {
    if (i0 >= cnts[4]) return; uint w = list[i0]; uint2 g = uint2(w & 65535, w >> 16 & 32767); bool first = w >> 31;
    bounceAt(g, first, 0, hz, hn, out, lsh, SCN_A);
}
kernel void giPanelList(texture2d<float> hz [[texture(0)]], texture2d<float> hn [[texture(1)]], texture2d<float, access::write> out [[texture(2)]], depth2d_array<float> sm [[texture(3)]], texture2d<float> skyA [[texture(4)]], texture2d<float> skyB [[texture(5)]], texture2d<float, access::write> lsh [[texture(6)]],
    texture2d<float> misc [[texture(7)]], texture2d<float> nrm [[texture(8)]], constant Frame& F [[buffer(0)]], constant Material* M [[buffer(1)]], device const Tex& T [[buffer(2)]], constant float4* sh [[buffer(3)]], device const Light* L [[buffer(4)]], device const ushort* G [[buffer(5)]], device const Rec* R [[buffer(6)]], instance_acceleration_structure as [[buffer(7)]], device const uint* cnts [[buffer(8)]], device const uint* list [[buffer(9)]], uint i0 [[thread_position_in_grid]]) {
    if (i0 >= cnts[12]) return; uint w = list[hz.get_width() * hz.get_height() - 1 - i0]; uint2 g = uint2(w & 65535, w >> 16 & 32767); bool first = w >> 31;
    uint2 p = g * 2 + uint2(F.idx.x & 1, (F.idx.x >> 1) & 1);
    bounceAt(g, first, panelOwner(p, hn.read(g).xy, misc, nrm), hz, hn, out, lsh, SCN_A);
}
kernel void giPanel(texture2d<float> hz [[texture(0)]], texture2d<float> hn [[texture(1)]], texture2d<float, access::write> out [[texture(2)]], depth2d_array<float> sm [[texture(3)]], texture2d<float> skyA [[texture(4)]], texture2d<float> skyB [[texture(5)]], texture2d<float, access::write> lsh [[texture(6)]],
    texture2d<float> misc [[texture(7)]], texture2d<float> nrm [[texture(8)]], constant Frame& F [[buffer(0)]], constant Material* M [[buffer(1)]], device const Tex& T [[buffer(2)]], constant float4* sh [[buffer(3)]], device const Light* L [[buffer(4)]], device const ushort* G [[buffer(5)]], device const Rec* R [[buffer(6)]], instance_acceleration_structure as [[buffer(7)]], uint2 g [[thread_position_in_grid]]) {
    if (any(g >= uint2(hz.get_width(), hz.get_height()))) return;
    bool first = ((g.x + g.y + F.idx.x) & 1) == 0;
    float z = hz.read(g).r;
    if (z <= 0 || (int(hn.read(g).w * 32 + .5) & 15) == 14) {
        out.write(float4(0, 0, 0, z <= 0 ? 0 : 1), g); lsh.write(float4(1), g); return;
    }
    uint2 p = g * 2 + uint2(F.idx.x & 1, (F.idx.x >> 1) & 1);
    bounceAt(g, first, panelOwner(p, hn.read(g).xy, misc, nrm), hz, hn, out, lsh, SCN_A);
}
kernel void mirrorList(texture2d<float> hz [[texture(0)]], texture2d<float> hn [[texture(1)]], texture2d<float, access::write> out [[texture(2)]], depth2d_array<float> sm [[texture(3)]], texture2d<float> skyA [[texture(4)]], texture2d<float> skyB [[texture(5)]],
    depth2d<float> dep [[texture(6)]], texture2d<float> nrm [[texture(7)]], texture2d<float> misc [[texture(8)]], texture2d<float, access::write> mir [[texture(9)]],
    constant Frame& F [[buffer(0)]], constant Material* M [[buffer(1)]], device const Tex& T [[buffer(2)]], constant float4* sh [[buffer(3)]], device const Light* L [[buffer(4)]], device const ushort* G [[buffer(5)]], device const Rec* R [[buffer(6)]], instance_acceleration_structure as [[buffer(7)]], device const uint* cnts [[buffer(8)]], device const uint* list [[buffer(10)]], uint i [[thread_position_in_grid]]) {
    if (i < cnts[8]) mirrorRay(uint2(list[i] & 65535, list[i] >> 16 & 32767), hz, hn, out, dep, nrm, misc, mir, SCN_A);
}
// As in mirrorRay, with sharing confined to one body.
static void panelMirror(uint2 g, texture2d<float> hz, texture2d<float> hn, texture2d<float, access::write> out, depth2d<float> dep, texture2d<float> nrm, texture2d<float> misc, texture2d<float, access::write> mir, SCN_P) {
    float z = hz.read(g).r; float4 q = hn.read(g); int ty = int(q.w * 32 + .5) & 15; bool outside = z > 0 && ty != 14, near = mirrored(F, z, q.w), soft = outside && traces(ty, q.z, q.w * 32 > 15.5) && !(near && linZ(F, z) < MIRROR * .8); if (!soft) out.write(float4(0, 0, 0, -2), g);
    float4 co = near ? float4(misc.read(g * 2).r, misc.read(g * 2 + uint2(1, 0)).r, misc.read(g * 2 + uint2(0, 1)).r, misc.read(g * 2 + 1).r) : 0;      // the pixel looked at moves on every time, so none at an edge stays out for long
    float4 pair = 0; uint last = 0;
    for (uint j = any(co > .3) ? 0 : 4; j < (soft ? 5 : 4); j++) { uint i = j ^ (((j >> 1) ^ F.idx.x) & 1); if (!(j & 1)) pair.w = 0; float3 p, n, d; uint2 m = g * 2 + uint2(i & 1, i >> 1); float dist; bool twin = false; uint owner;
        if (i < 4) { if (co[i] <= .3) continue; float mz = dep.read(m); if (mz <= 0 || linZ(F, mz) > MIRROR) continue; p = worldAt(F, (float2(m) + .5) * F.res.zw, mz); n = octD(nrm.read(m).xy * 2 - 1); float3 v = normalize(F.cam.xyz - p); owner = panelOwner(m, nrm.read(m).xy, misc, nrm); twin = dot(n, v) > .62 && all(co > .3); if (twin && pair.w && owner == last) { mir.write(pair, m); continue; }      // looked at head-on lacquer gives back a twentieth: there two neighbours take turns
            if (dot(n, v) < .02) n = normalize(n + v * (.02 - dot(n, v))); d = reflect(-v, n); dist = length(p - F.cam.xyz); }
        else {
    uint2 fp = g * 2 + uint2(F.idx.x & 1, (F.idx.x >> 1) & 1); float2 uv = (float2(fp) + .5) * F.res.zw; owner = panelOwner(fp, q.xy, misc, nrm); p = worldAt(F, uv, z); n = octD(q.xy * 2 - 1); float3 v = normalize(F.cam.xyz - p); dist = length(p - F.cam.xyz); float a = q.z * q.z; if (dot(n, v) < .02) n = normalize(n + v * (.02 - dot(n, v)));
    // visible normal sampling
    float2 u = r2seq(g, F.idx.x, 91); u.x *= .82; float3x3 B = basis(n); float3 vl = v * B; float3 vh = normalize(float3(a * vl.xy, vl.z)); float l2 = dot(vh.xy, vh.xy); float3 t1 = l2 > 0 ? float3(-vh.y, vh.x, 0) * rsqrt(l2) : float3(1, 0, 0), t2 = cross(vh, t1); float r = sqrt(u.x), ph = 2 * PI * u.y, x = r * cos(ph), y = r * sin(ph), s = .5 * (1 + vh.z); y = (1 - s) * sqrt(1 - x * x) + s * y; float3 nh = x * t1 + y * t2 + sqrt(max(0., 1 - x * x - y * y)) * vh; float3 h = B * normalize(float3(a * nh.xy, max(1e-4, nh.z)));
    d = reflect(-v, h); if (dot(d, n) < .001) d = reflect(-v, n); }
        float4 c = panelRay(owner, p + n * (.012 + dist * .0008), d, 420, false, SCN_A, i < 4 ? .30 + dist * .05 : 2.2); if (i < 4) { float4 k = float4(min(finite3(c.rgb), 60.), 1); mir.write(k, m); if (twin) { pair = k; last = owner; } } else out.write(float4(c.rgb, c.w < 0 ? 900 : c.w), g); }
}
kernel void mirrorPanelList(texture2d<float> hz [[texture(0)]], texture2d<float> hn [[texture(1)]], texture2d<float, access::write> out [[texture(2)]], depth2d_array<float> sm [[texture(3)]], texture2d<float> skyA [[texture(4)]], texture2d<float> skyB [[texture(5)]],
    depth2d<float> dep [[texture(6)]], texture2d<float> nrm [[texture(7)]], texture2d<float> misc [[texture(8)]], texture2d<float, access::write> mir [[texture(9)]],
    constant Frame& F [[buffer(0)]], constant Material* M [[buffer(1)]], device const Tex& T [[buffer(2)]], constant float4* sh [[buffer(3)]], device const Light* L [[buffer(4)]], device const ushort* G [[buffer(5)]], device const Rec* R [[buffer(6)]], instance_acceleration_structure as [[buffer(7)]], device const uint* cnts [[buffer(8)]], device const uint* list [[buffer(10)]], uint i [[thread_position_in_grid]]) {
    if (i >= cnts[16]) return;
    uint w = list[hz.get_width() * hz.get_height() - 1 - i];
    panelMirror(uint2(w & 65535, w >> 16 & 32767), hz, hn, out, dep, nrm, misc, mir, SCN_A);
}
kernel void mirrorPanel(texture2d<float> hz [[texture(0)]], texture2d<float> hn [[texture(1)]], texture2d<float, access::write> out [[texture(2)]], depth2d_array<float> sm [[texture(3)]], texture2d<float> skyA [[texture(4)]], texture2d<float> skyB [[texture(5)]],
    depth2d<float> dep [[texture(6)]], texture2d<float> nrm [[texture(7)]], texture2d<float> misc [[texture(8)]], texture2d<float, access::write> mir [[texture(9)]],
    constant Frame& F [[buffer(0)]], constant Material* M [[buffer(1)]], device const Tex& T [[buffer(2)]], constant float4* sh [[buffer(3)]], device const Light* L [[buffer(4)]], device const ushort* G [[buffer(5)]], device const Rec* R [[buffer(6)]], instance_acceleration_structure as [[buffer(7)]], uint2 g [[thread_position_in_grid]]) {
    if (all(g < uint2(hz.get_width(), hz.get_height()))) panelMirror(g, hz, hn, out, dep, nrm, misc, mir, SCN_A);
}
/// joins the new rays to the history; pixels that sent none (-2 in the fourth channel) keep theirs, read from their own middle: a quarter of a pixel beside it, as for a new ray, would soften the shading at the foot of things once more in every picture
kernel void giTemporal2(texture2d<float> cur [[texture(0)]], texture2d<float> hist [[texture(1)]], texture2d<float> hz [[texture(2)]], texture2d<float> gd [[texture(3)]], texture2d<float> pz [[texture(4)]], texture2d<float> pn [[texture(5)]], texture2d<float> mot [[texture(6)]], texture2d<float, access::write> out [[texture(7)]], texture2d<float> ls [[texture(8)]], texture2d<float> lh [[texture(9)]], texture2d<float, access::write> lo [[texture(10)]], constant Frame& F [[buffer(0)]], uint2 g [[thread_position_in_grid]]) {
    float2 s = float2(hz.get_width(), hz.get_height()); if (any(float2(g) >= s)) return; float z = hz.read(g).r; if (z <= 0) { out.write(float4(0), g); lo.write(float4(1), g); return; }
    float4 c0 = cur.read(g); bool sent = c0.a > -1.5; float3 c = c0.rgb; uint2 fp = g * 2 + uint2(F.idx.x & 1, (F.idx.x >> 1) & 1); float2 uv = (float2(fp) + .5) * F.res.zw, m = mot.read(fp).xy, pu = (sent ? uv : (float2(g) + .5) / s) + m; float3 n = gd.read(g).xyz; float3 p = worldAt(F, uv, z); float4 pc = F.prevNJ * float4(p, 1); float lz = pc.w, lm = lz;
    { float4 cs = F.vpNJ * float4(p, 1); if (length(m - (pc.xy / pc.w - cs.xy / cs.w) * float2(.5, -.5)) > .0006) lm = cs.w; }
    float3 a = 0, a2 = 0; float cn = 0; for (int y = -1; y < 2; y++) for (int x = -1; x < 2; x++) { float4 k = cur.read(uint2(clamp(int2(g) + int2(x, y), int2(0), int2(s) - 1))); if (k.a < -1.5) continue; a += k.rgb; a2 += k.rgb * k.rgb; cn++; } a /= max(cn, 1.); float3 sd = sqrt(max(a2 / max(cn, 1.) - a * a, 0.)); c = sent ? min(c, a + sd * 1.6 + .02) : a;
    float4 h = 0; float w = 0, vh = 0; if (F.idx.z == 0 && all(pu > 0) && all(pu < 1)) { float2 f = pu * s - .5; int2 b = int2(floor(f)); f -= float2(b); for (int i = 0; i < 4; i++) { int2 o = b + int2(i & 1, i >> 1); if (any(o < 0) || any(o >= int2(s))) continue; float bw = ((i & 1) ? f.x : 1 - f.x) * ((i >> 1) ? f.y : 1 - f.y); float oz = pz.read(uint2(o)).r; if (oz <= 0) continue; float ol = linZ(F, oz); if (min(abs(ol - lz), abs(ol - lm)) > .04 * lz + .06) continue; if (dot(octD(pn.read(uint2(o)).xy * 2 - 1), n) < .7) continue; h += hist.read(uint2(o)) * bw; vh += lh.read(uint2(o)).r * bw; w += bw; } }
    float len = 1; if (w > .02) { h /= w; vh /= w; if (sent) { len = min(h.a + 1, 40.); c = mix(h.rgb, c, max(1 / len, .025)); } else { len = h.a; c = h.rgb; } }
    if (F.air.z > .5) { float k = 0, kn = 0; for (int y = -1; y < 2; y++) for (int x = -1; x < 2; x++) { float o = ls.read(uint2(clamp(int2(g) + int2(x, y), int2(0), int2(s) - 1))).r; if (o >= 0) { k += o; kn++; } } k = kn > 0 ? k / kn : 1; float me = ls.read(g).r, now = me < 0 ? k : mix(me, k, .5); lo.write(float4(w > .02 ? mix(clamp(vh, k - .55, k + .55), now, max(1 / len, .05)) : k), g); }
    out.write(float4(finite3(c), len), g);
}
