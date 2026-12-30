// ---- leaves: a drawing path of their own, short, because so many of them lie behind each other
struct LO { float4 pos [[position]]; float3 prv, wp; half3 n; float2 uv; half4 col; ushort mat [[flat]]; half fade [[flat]]; };
constant ushort FOLIAGE = 61, CLIPPED = 83;      // M.foliage, M.clipped
constexpr sampler sLeaf(filter::linear, mip_filter::linear, address::clamp_to_edge, max_anisotropy(4));

vertex LO vsLeaf(uint vid [[vertex_id]], uint iid [[instance_id]], device const PV* V [[buffer(0)]], device const SInst* I [[buffer(1)]], constant Frame& F [[buffer(2)]]) {
    PV v = V[vid]; SInst s = I[iid]; float3 p = rowsMul(s.r0, s.r1, s.r2, float4(float3(v.p), 1)), root = float3(s.r0[3], s.r1[3], s.r2[3]); float w = float((v.aux >> 9) & 127) / 127; uint f = v.aux >> 24; float3 q = p + treeWind(p, root, w, f, F, F.env.w), o0 = p + treeWind(p, root, w, f, F, F.env.w - F.expo.w);
    float4 t = float4(s.tint); LO o; o.fade = 1; if (t.w >= 2) o.fade = floor(t.w * .5) / 64. - 1.; o.wp = q; o.n = half3(rowsN(s.r0, s.r1, s.r2, unpackN(v.n))); o.uv = v.uv; o.col = half4(half3(unpackC(v.col).rgb * t.rgb * 1.0), float((v.aux >> 16) & 255) / 255); o.mat = ushort(v.aux & 255);
    o.prv = (F.prevNJ * float4(o0, 1)).xyw; o.pos = F.vp * float4(q, 1); return o;
}
fragment GOut fsLeaf(LO in [[stage_in]], constant Frame& F [[buffer(2)]], constant Material* M [[buffer(3)]], device const Tex& T [[buffer(6)]]) {
    if (FC_FADE && in.fade != 1) { float d = ign(in.pos.xy, F.idx.x); if (in.fade > 0 ? d > in.fade : d <= 1 + in.fade) discard_fragment(); }
    // leaves right before the lens would hide whoever it follows
    float lens = length_squared(in.wp - F.cam.xyz); if (lens < 10.2 && ign(in.pos.xy, F.idx.x) > smoothstep(1.4, 3.2, sqrt(lens))) discard_fragment();
    Material m = M[in.mat]; float lb = log2(F.out.z); float4 a = T.t[m.alb].sample(sLeaf, in.uv, bias(lb)); float3 px = dfdx(in.wp), py = dfdy(in.wp);
    // a picture of many leaves seen from its edge is a smear: it thins out before that, and shoots that face the eye take over
    float cut = .42; if (in.mat == CLIPPED || in.mat == FOLIAGE) { float3 c = cross(px, py), d = in.wp - F.cam.xyz; float turned = abs(dot(c, d)) * rsqrt(max(length_squared(c) * length_squared(d), 1e-20)); cut += .56 * smoothstep(in.mat == CLIPPED ? .42 : .26, in.mat == CLIPPED ? .14 : .08, turned); }
    if (a.a < cut) discard_fragment();
    float3 nm = T.t[m.nrm].sample(sLeaf, in.uv, bias(lb)).xyz, n = normalize(float3(in.n)), v = normalize(in.wp - F.cam.xyz);
    float3 e = cross(py, n), g = cross(n, px); float2 cx = dfdx(in.uv), cy = dfdy(in.uv); float3 U = e * cx.x + g * cy.x, W = e * cx.y + g * cy.y; float k = rsqrt(max(max(dot(U, U), dot(W, W)), 1e-16)) * (dot(px, e) < 0 ? -1. : 1.); float2 b = nm.xy * 2 - 1; float3 q = U * (k * b.x) + W * (k * b.y) + n * sqrt(max(.05, 1 - dot(b, b))); n = all(isfinite(q)) ? normalize(q) : n;
    if (dot(n, v) > 0) n = -n;      // seen from below, a leaf shows its underside
    float ao = float(in.col.a) * mix(.55, 1., nm.z), wet = F.env.y; float3 alb = a.rgb * float3(in.col.rgb); alb *= 1 - .25 * wet;
    GOut o; o.alb = float4(saturate(alb), ao); o.nrm = float4(octE(n) * .5 + .5, mix(.56, .38, wet), 0); o.mot = moved(in.pos.xy, float4(in.prv.xy, 0, in.prv.z), F); o.emi = float4(0, 0, 0, 1); o.misc = float4(0, 1, 0, 3.5 / 255 * 8); return o;
}
struct LS { float4 pos [[position]]; float2 uv; uint mat [[flat]]; };
vertex LS vsShLeaf(uint vid [[vertex_id]], uint iid [[instance_id]], device const PV* V [[buffer(0)]], device const SInst* I [[buffer(1)]], constant Frame& F [[buffer(2)]], constant float4x4& L [[buffer(8)]]) {
    PV v = V[vid]; SInst s = I[iid]; float3 p = rowsMul(s.r0, s.r1, s.r2, float4(float3(v.p), 1)); p += treeWind(p, float3(s.r0[3], s.r1[3], s.r2[3]), float((v.aux >> 9) & 127) / 127, v.aux >> 24, F, F.env.w); LS o; o.pos = L * float4(p, 1); o.uv = v.uv; o.mat = v.aux & 255; return o; }
fragment void fsShLeaf(LS in [[stage_in]], constant Material* M [[buffer(3)]], device const Tex& T [[buffer(6)]]) { if (T.t[M[in.mat].alb].sample(sLin, in.uv).a < .42) discard_fragment(); }

// ---- light on leaves
/// A leaf throws back part of the light on its lit side and lets nearly as much through to the other, yellower, because it has passed the green twice
static inline float3 leafLight(float3 alb, float3 n, float3 v, float3 l, float rough, float ao) {
    float x = dot(n, l); float3 thru = alb * float3(1.32, 1.17, .46); float3 o = (x > 0 ? alb * x : thru * -x * .85) / PI; o += (alb * .6 + thru * .4) * (.05 * ao);            // light that has been round between the leaves
    if (x > 0) { float3 h = normalize(v + l); float a = rough * rough, nh = saturate(dot(n, h)); o += min(D_GGX(a * a, nh) * V_Smith(a, saturate(dot(n, v)) + 1e-3, x) * .045 * x, .05); } return o;
}
/// how sky light falls on a leaf: both sides count
static inline float3 leafSky(float3 alb, float3 n, float3 irr, float ao, constant float4* sh) {
    float a = lum(shIrr(sh, n)), b = lum(shIrr(sh, -n)); float3 thru = alb * float3(1.24, 1.12, .52) * .8; float m = max((a + b) * .5, 1e-5); return irr * (alb * clamp(a / m, .35, 1.65) + thru * clamp(b / m, .35, 1.65)) * mix(.20, 1., ao); }
/// under street lamps the eye hardly sees green
static inline float3 leafNight(float3 alb) { return mix(alb, lum(alb) * float3(1.16, .98, .66), .6); }
