// ---- the dark rim where a shoe touches the ground, laid over the surfaces before any light falls on them: it dims the light of sky and street far more than that of a lamp or the sun
/// Must match SolePrint in Contact.swift. a, b: the ground under heel and tip, w how high the sole is above it; c: half width, how far the shade reaches, how deep it is, how much of it also dims direct light
struct SolePrint { packed_float4 a, b, c; };
struct PrO { float4 pos [[position]]; float2 q; float4 k [[flat]]; float3 h [[flat]]; };
vertex PrO vsPrint(uint vid [[vertex_id]], uint iid [[instance_id]], device const SolePrint* P [[buffer(0)]], constant Frame& F [[buffer(2)]]) {
    SolePrint p = P[iid]; float3 a = float4(p.a).xyz, b = float4(p.b).xyz; float2 d = b.xz - a.xz; float L = max(length(d), 1e-3); d /= L; float2 s = float2(vid & 1, vid >> 1) * 2 - 1; float m = p.c[0] + p.c[1];
    PrO o; o.q = float2(s.x > 0 ? L + m : -m, s.y * m); float t = o.q.x / L; float3 w = float3(a.x + d.x * o.q.x - d.y * o.q.y, a.y + clamp(b.y - a.y, -.05f, .05f) * clamp(t, -1.f, 2.f), a.z + d.y * o.q.x + d.x * o.q.y);
    float3 e = F.cam.xyz - w; w += e * min((.010 + p.c[1] * .03) / max(e.y, .05), .5);      // seen where it lies, but clear of the paving in depth
    o.pos = F.vp * float4(w, 1); o.k = float4(p.c); o.h = float3(p.a[3], p.b[3], L); return o;
}
struct PrT { float4 alb [[color(0)]]; };
fragment PrT fsPrint(PrO in [[stage_in]]) {
    float t = saturate(in.q.x / in.h.z), h = max(mix(in.h.x, in.h.y, t), 0.), d = length(in.q - float2(t * in.h.z, 0)) - in.k.x * mix(.86, 1.12, t), r = in.k.y * saturate(.72 + h * 6);
    float x = saturate((d + in.k.x * .6) / (r + in.k.x * .6)), k = in.k.z * sq(1 - x) * (1 + 2 * x) / (1 + sq(h / (.03 + in.k.y * .25))); if (k < .004) discard_fragment();
    return { float4(float3(k * in.k.w), k) };
}
