// ---- camera: bloom, exposure, motion blur, film response
kernel void bloomDown(texture2d<float> in [[texture(0)]], texture2d<float, access::write> out [[texture(1)]], constant float4& U [[buffer(0)]], uint2 g [[thread_position_in_grid]]) {
    float2 s = float2(out.get_width(), out.get_height()); if (any(float2(g) >= s)) return; float2 uv = (float2(g) + .5) / s, t = U.z / float2(in.get_width(), in.get_height()); float3 c = 0; float w = 0;
    const float2 O[13] = {{0,0},{-1,-1},{1,-1},{-1,1},{1,1},{-2,0},{2,0},{0,-2},{0,2},{-2,-2},{2,-2},{-2,2},{2,2}}; const float K[13] = {.125,.125,.125,.125,.125,.0625,.0625,.0625,.0625,.03125,.03125,.03125,.03125};
    for (int i = 0; i < 13; i++) { float3 k = in.sample(sLin, uv + O[i] * t, level(0)).rgb; float f = K[i]; if (U.x > .5) { k = min(finite3(k), 60.); f /= 1 + lum(k); } c += k * f; w += f; } out.write(float4(c / w, 1), g); }
kernel void bloomUp(texture2d<float> lo [[texture(0)]], texture2d<float> cur [[texture(1)]], texture2d<float, access::write> out [[texture(2)]], constant float4& U [[buffer(0)]], uint2 g [[thread_position_in_grid]]) {
    float2 s = float2(out.get_width(), out.get_height()); if (any(float2(g) >= s)) return; float2 uv = (float2(g) + .5) / s, t = 1 / float2(lo.get_width(), lo.get_height()); float3 c = 0; const float K[3] = {1, 2, 1}; for (int y = -1; y < 2; y++) for (int x = -1; x < 2; x++) c += lo.sample(sLin, uv + float2(x, y) * t, level(0)).rgb * K[x + 1] * K[y + 1]; out.write(float4(mix(cur.read(g).rgb, c / 16, U.y), 1), g); }
/// enlarges the picture for as long as the upscaler of the system stays away: a sharp cubic filter that takes the shift of this picture back
kernel void plainUp(texture2d<float> in [[texture(0)]], texture2d<float, access::write> out [[texture(1)]], constant Frame& F [[buffer(0)]], uint2 g [[thread_position_in_grid]]) {
    float2 s = float2(in.get_width(), in.get_height()), p = (float2(g) + .5) / float2(out.get_width(), out.get_height()) * s + F.jitter.xy, b = floor(p - .5) + .5, f = p - b, f2 = f * f, f3 = f2 * f; float2 W[4] = {f2 - .5 * (f3 + f), 1.5 * f3 - 2.5 * f2 + 1, 2 * f2 - 1.5 * f3 + .5 * f, .5 * (f3 - f2)};
    float3 c = 0, mn = 1e9, mx = 0; for (int y = 0; y < 4; y++) for (int x = 0; x < 4; x++) { float3 k = finite3(in.sample(sPt, (b + float2(x - 1, y - 1)) / s, level(0)).rgb); c += k * W[x].x * W[y].y; if (x % 3 && y % 3) { mn = min(mn, k); mx = max(mx, k); } } out.write(float4(clamp(c, mn, mx), 1), g); }
/// how bright the picture is: the mean of the middle and upper tones, so that neither a dark doorway nor the sun itself decides
kernel void meterKernel(texture2d<float> in [[texture(0)]], device float* o [[buffer(0)]], uint g [[thread_position_in_grid]]) {
    float h[64]; for (int i = 0; i < 64; i++) h[i] = 0; float w = 0;
    for (int y = 0; y < 24; y++) for (int x = 0; x < 36; x++) { float2 u = (float2(x, y) + .5) / float2(36, 24); float2 c = u - float2(.5, .56); float k = exp(-dot(c, c) * 2.6); float l = log2(max(lum(in.sample(sLin, u, level(0)).rgb), 1e-6)); h[clamp(int((l + 20) * 2), 0, 63)] += k; w += k; }
    float a = 0, n = 0, s = 0; for (int i = 0; i < 64; i++) { float lo = max(s, w * .30), hi = min(s + h[i], w * .95); if (hi > lo) { a += (hi - lo) * ((i + .5) / 2 - 20); n += hi - lo; } s += h[i]; } o[0] = exp2(a / max(n, 1e-4));
}

/// the same meter with one thread for each of the 36 x 24 places it looks at
kernel void meterWide(texture2d<float> in [[texture(0)]], device float* o [[buffer(0)]], threadgroup atomic_uint* h [[threadgroup(0)]], uint2 g [[thread_position_in_threadgroup]], uint li [[thread_index_in_threadgroup]]) {
    if (li < 64) atomic_store_explicit(h + li, 0, memory_order_relaxed); threadgroup_barrier(mem_flags::mem_threadgroup);
    float2 u = (float2(g) + .5) / float2(36, 24), c = u - float2(.5, .56); float k = exp(-dot(c, c) * 2.6), l = log2(max(lum(in.sample(sLin, u, level(0)).rgb), 1e-6)); atomic_fetch_add_explicit(h + clamp(int((l + 20) * 2), 0, 63), uint(k * 65536), memory_order_relaxed); threadgroup_barrier(mem_flags::mem_threadgroup);
    if (li == 0) { float q[64], w = 0, a = 0, n = 0, s = 0; for (int i = 0; i < 64; i++) { q[i] = atomic_load_explicit(h + i, memory_order_relaxed) / 65536.; w += q[i]; } for (int i = 0; i < 64; i++) { float lo = max(s, w * .30), hi = min(s + q[i], w * .95); if (hi > lo) { a += (hi - lo) * ((i + .5) / 2 - 20); n += hi - lo; } s += q[i]; } o[0] = exp2(a / max(n, 1e-4)); }
}

/// film response: a long gentle shoulder in which strong light loses its colour bit by bit, and a soft toe that keeps drawing in the shade
static float3 film(float3 c, float sat) {
    const float3x3 A = float3x3(float3(.8425, .0423, .0424), float3(.0784, .8785, .0784), float3(.0792, .0792, .8791)), B = float3x3(float3(1.1969, -.0529, -.0530), float3(-.0980, 1.1519, -.0980), float3(-.0990, -.0990, 1.1511));
    float3 x = saturate((log2(max(A * c, 1e-10)) + 12.47393) / 16.5), x2 = x * x, x4 = x2 * x2; x = 15.5 * x4 * x2 - 40.14 * x4 * x + 31.96 * x4 - 6.868 * x2 * x + .4298 * x2 + .1191 * x - .00232;
    x = max(x, 0.); float l = lum(x); x = l + (x - l) * sat; x = pow(max(x, 0.), float3(1.75)) * 1.10; return pow(saturate(B * x), float3(2.2));
}
struct PostU { float4 a, b, wb; };       // blur strength, vignette, grain, aberration ; bloom, saturation, focus blur, time ; white balance
/// motion and depth of the nearest of the four points around q
static float3 nearest(texture2d<float> dep, texture2d<float> mot, float2 q, float2 n) {
    float4 g = dep.gather(sLin, q); float2 o = float2(0, 0); float z = g.w; if (g.z > z) { z = g.z; o = float2(1, 0); } if (g.x > z) { z = g.x; o = float2(0, 1); } if (g.y > z) { z = g.y; o = float2(1, 1); }
    return float3(mot.sample(sPt, (floor(q * n - .5) + .5 + o) / n).xy, z);
}
fragment float4 fsFinal(QO in [[stage_in]], texture2d<float> hdr [[texture(0)]], texture2d<float> bloom [[texture(1)]], texture2d<float> mot [[texture(2)]], texture2d<float> dep [[texture(3)]], texture2d<float> signature [[texture(4)]], constant PostU& U [[buffer(0)]], constant Frame& F [[buffer(2)]]) {
    float2 uv = in.uv, px = 1 / float2(hdr.get_width(), hdr.get_height()), c0 = uv - .5; float3 m0 = hdr.sample(sLin, uv).rgb, c = m0;
    // fsStill marks visible paper with motion 2. Leave the roof boundary to the upscaler.
    // Inside the sheet, keep the exact mark clear of bloom, grain and colour grading.
    if (!is_null_texture(signature) && all(mot.gather(sLin, uv) == 2.)) {
        float4 mark = signature.sample(sLin, uv);
        if (mark.a == 1.) return mark;
    }
    // sharpen what the upscaler softened
    float3 a = hdr.sample(sLin, uv + float2(px.x, 0)).rgb, b = hdr.sample(sLin, uv - float2(px.x, 0)).rgb, d = hdr.sample(sLin, uv + float2(0, px.y)).rgb, e = hdr.sample(sLin, uv - float2(0, px.y)).rgb; float3 mn = min(c, min(min(a, b), min(d, e))), mx = max(c, max(max(a, b), max(d, e))); c = clamp(c + (c - (a + b + d + e) * .25) * .55, mn, mx);
    // the lens bends red and blue a little towards the rim: added as a difference, so that every colour keeps the same sharpening, and never while the picture is blurred by motion (one colour alone would leave ghosts)
    float rim = U.a.w > 0 ? 1 : 0;
    // motion blur along the fastest nearby motion. A sample counts if its own motion carries it over this point and nothing nearer hides it, or if this point itself moves over it and uncovers it:
    // so a street rushing past never runs over a figure that stands still in the picture, not even over a shoe a hand's breadth above it. (depth is large near by and small far away. What the two share
    // needs no soft limit: on a surface that recedes one of the two always counts in full. At an outline the nearest of the points around decides, so that its smooth rim belongs to the figure,
    // and only movement along the line of the blur carries anything over: the tyre of a turning wheel moves along its own edge and not out of it. What moves itself blurs its own way, unless something twice as fast is near. Where everything around moves alike, each sample counts in full and only the colour is read)
    if (U.a.x > 0) { float2 nr = float2(dep.get_width(), dep.get_height()), hp = .75 / nr; float3 n0 = nearest(dep, mot, uv - hp, nr), n1 = nearest(dep, mot, uv + hp, nr); if (n1.z > n0.z) n0 = n1;
        float2 v0 = n0.xy, v = v0; float best = dot(v, v); best *= best > 1e-5 ? 4 : 1; float odd = 0; for (int i = 0; i < 4; i++) { float2 o = float2(i & 1 ? 1 : -1, i & 2 ? 1 : -1) * 10 * px, k = mot.sample(sPt, uv + o).xy; odd = max(odd, length_squared(k - v0)); if (all(abs(k) < 1.5) && dot(k, k) > best) { best = dot(k, k); v = k; } }
        bool even = odd < .0144 * dot(v0, v0); if (any(abs(v0) >= 1.5) || dot(v, v) > 4) v = 0; v *= U.a.x; float l = length(v / px); rim *= 1 - smoothstep(.6, 2.5, l);
        if (l > 1.2) { float most = .011 / px.x, own = min(abs(dot(v0 / px, v / px)) / l * U.a.x, most) * .5; v *= min(1., most / l); l = min(l, most); float z0 = max(n0.z, 1e-7), j = ign(in.pos.xy, 0) - .5, w = 1; float3 s = c; int half_ = F.idx.w >> 31 & 1 ? clamp(int(ceil(l * .25 - .5)), 1, 4) : 4; float all = 2 * half_ + 1; if (half_ < 4) j = 0;      /* each reading blends two points of the picture, so one for every two points leaves nothing out */ if (even) { for (int i = -half_; i <= half_; i++) if (i) s += hdr.sample(sLin, uv + v * ((i + j) / all)).rgb; c = s / all; } else {
            for (int i = -half_; i <= half_; i++) { if (!i) continue; float f = (i + j) / all, d = abs(f) * l; float2 q = uv + v * f; float3 m = nearest(dep, mot, q, nr); if (any(abs(m.xy) >= 1.5)) continue; float r = m.z / z0, his = min(abs(dot(m.xy / px, v / px)) / l * U.a.x, most) * .5;
                float k = saturate(saturate(1 + (r - 1) * 300) * saturate((his * 1.15 - d) / 2 + .5) * step(1.2, his * 2) + saturate(1 + (1 - r) * 300) * saturate((own * 1.15 - d) / 2 + .5) * step(1.2, own * 2)); s += hdr.sample(sLin, q).rgb * k; w += k; }
            c = s / w; } } }
    if (rim > 0) { float2 o = c0 * dot(c0, c0) * U.a.w; float3 e = float3(hdr.sample(sLin, uv - o).r - m0.r, 0, hdr.sample(sLin, uv + o).b - m0.b) * .8; c += clamp(e, -m0 * .3, m0 * .3) * rim; }
    c = max(c, 0.);
    c = mix(c, bloom.sample(sLin, uv).rgb, U.b.x); float r = dot(c0 * float2(1.15, 1), c0 * float2(1.15, 1)); c *= mix(1., smoothstep(1.05, .10, r), U.a.y);
    c = film(c * U.wb.rgb * 4.0, 1.10 * U.b.y); float l = lum(c); c *= mix(float3(.965, 1.0, 1.055), float3(1.022, 1.0, .965), smoothstep(.02, .45, l));      // cool shade, warm light
    c = srgbE(c); float gr = hash2(in.pos.xy + fract(U.b.w * 7.13) * 911) - .5; c += gr * U.a.z * (1 - l * .6) + (hash2(in.pos.yx + 3.1) - .5) / 255; return float4(saturate(c), 1);
}
kernel void depthCopy(depth2d<float> d [[texture(0)]], texture2d<float, access::write> o [[texture(1)]], uint2 g [[thread_position_in_grid]]) { if (g.x < o.get_width() && g.y < o.get_height()) o.write(float4(d.read(g)), g); }
/// nothing but work, for measurements
kernel void loadKernel(texture2d<float> t [[texture(0)]], device float* o [[buffer(0)]], constant uint& n [[buffer(1)]], uint2 g [[thread_position_in_grid]]) { float a = g.x * .001 + g.y; for (uint i = 0; i < n * 8; i++) a = sin(a) * 1.1 + cos(a * .7); if (!is_null_texture(t)) a += t.read(uint2(0)).r; o[(g.y * 512 + g.x) & 262143] = a; }
