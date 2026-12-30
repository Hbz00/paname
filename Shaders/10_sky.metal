// ---- atmosphere
constant float RE = 6360e3, RA = 6440e3;
constant float3 bR = float3(5.8e-6, 13.5e-6, 33.1e-6), bO = float3(.65e-6, 1.88e-6, .085e-6);
static inline float2 rsi(float3 o, float3 d, float r) { float b = dot(o, d), c = dot(o, o) - r * r, h = b * b - c; if (h < 0) return float2(1e9, -1e9); h = sqrt(h); return float2(-b - h, -b + h); }
static float3 atmoOD(float3 p, float3 l, float bm) {      // transmittance towards l
    float t1 = rsi(p, l, RA).y, dt = t1 / 6; float r = 0, m = 0, o = 0;
    for (int i = 0; i < 6; i++) { float h = max(length(p + l * dt * (i + .5)) - RE, 0.); r += exp(-h / 8000); m += exp(-h / 1200); o += max(0., 1 - abs(h - 25000) / 15000); }
    float g = rsi(p, l, RE - 200).x; float sh = g > 0 && g < 1e8 ? 0 : 1;
    return exp(-(bR * r + bm * 1.1 * m + bO * o) * dt) * sh;
}
static float3 atmosphere(float3 d, float3 sun, float3 sunI, float bm, thread float3& trans) {
    float3 o = float3(0, RE + 60, 0); d.y = max(d.y, -.02); d = normalize(d);
    float t1 = rsi(o, d, RA).y, g = rsi(o, d, RE).x; if (g > 0) t1 = min(t1, g);
    const int N = 20; float3 sR = 0, sM = 0, ms = 0; float oR = 0, oM = 0, oO = 0, mu = dot(d, sun), pt = 0;
    for (int i = 0; i < N; i++) {
        float t = t1 * sq((i + 1.) / N), dt = t - pt; float3 p = o + d * (pt + dt * .5); pt = t; float h = max(length(p) - RE, 0.);
        float hr = exp(-h / 8000) * dt, hm = exp(-h / 1200) * dt; oR += hr; oM += hm; oO += max(0., 1 - abs(h - 25000) / 15000) * dt;
        float3 T = exp(-(bR * oR + bm * 1.1 * oM + bO * oO)), L = atmoOD(p, sun, bm);
        sR += T * L * hr; sM += T * L * hm; ms += T * (hr * bR + hm * bm) * (.62 * saturate(sun.y * 1.7 + .40));
    }
    trans = exp(-(bR * oR + bm * 1.1 * oM + bO * oO));
    float pr = 3 / (16 * PI) * (1 + mu * mu), G = .78, pm = 3 / (8 * PI) * ((1 - G * G) * (1 + mu * mu)) / ((2 + G * G) * pow(1 + G * G - 2 * G * mu, 1.5));
    return sunI * (sR * bR * pr + sM * bm * pm + ms * mix(float3(.058, .080, .118), float3(.075, .082, .09), smoothstep(.0, .35, sun.y)));      // high ozone turns the light of a low sun blue
}
// ---- volumetric clouds
static inline float remap(float x, float a, float b, float c, float d) { return c + saturate((x - a) / (b - a)) * (d - c); }
constant float CB = 1300, CH = 1900;      // cloud base and depth of the layer, metres
struct SkyU { float4 sun, sunI, moon, cfg, cfg2; uint4 tile; };   // cfg: mie, cover, night, drift x ; cfg2: drift z, slow change of shape, veil of high ice cloud, city light ; tile: index, count, size
/// density of the cloud at a point: flat bases, tops that rise where there is most cloud, edges eaten away by finer noise
static float cloudD(texture3d<float> n3, float3 p, float h, constant SkyU& S, bool fine) {
    if (h <= 0 || h >= 1) return 0;
    float3 w = p + float3(S.cfg.w, 0, S.cfg2.x); float wx = n3.sample(sRep, float3(w.xz * .000031 + .13, .37 + S.cfg2.y * .11), level(0)).r, cv = saturate(S.cfg.y + (wx - .5) * 1.2);
    float top = mix(.22, 1., smoothstep(.25, .95, cv)), hh = h / top; if (hh >= 1) return 0;
    float4 n = n3.sample(sRep, w * float3(.00018, .00022, .00018) + float3(0, S.cfg2.y * .19, 0), level(0));
    float base = remap(n.r, .65 - (n.g * .62 + n.b * .26 + n.a * .12), 1, 0, 1);
    float thr = 1 - cv * (1 - hh * hh * .62), d = saturate((base - thr) / max(1 - thr, .05)) * smoothstep(0., .07, hh); if (d <= 0 || !fine) return d;
    float4 f = n3.sample(sRep, w * .00125 + float3(0, S.cfg2.y * .9, 0), level(0)); float e = f.g * .56 + f.b * .28 + f.a * .16; e = mix(e, 1 - e, saturate(1 - h * 7));
    d = saturate((d - e * .50 * (1 - d * .7)) / (1 - e * .50)); return saturate(d * 2.6) * mix(.45, 1.3, hh);
}
static inline float hg(float g, float c) { return (1 - g * g) / (4 * PI * pow(1 + g * g - 2 * g * c, 1.5)); }

kernel void skyKernel(texture2d<float, access::write> out [[texture(0)]], texture3d<float> n3 [[texture(1)]], constant SkyU& S [[buffer(0)]], uint2 g [[thread_position_in_grid]]) {
    uint2 px = g; uint rows = S.tile.z / S.tile.y; px.y += S.tile.x * rows; if (px.y >= S.tile.z) return;
    float2 uv = (float2(px) + .5) / float(S.tile.z); float3 d = domeDir(uv);
    float3 T; float3 sky = atmosphere(d, S.sun.xyz, S.sunI.xyz, S.cfg.x, T); float night = S.cfg.z, city = S.cfg2.w;
    float hz = exp(-max(d.y, 0.) * 4.2);
    sky += night * (float3(.0052, .0078, .0165) + float3(.004, .005, .008) * hz) + city * hz * hz * float3(.040, .028, .019);       // the sky over a lit city: blue overhead, warm at the edge
    float mo = max(dot(d, S.moon.xyz), 0.); sky += night * (pow(mo, 60.) * .012 + pow(mo, 900.) * .05) * float3(.8, .88, 1);
    float Tc = 1; bool moonlit = S.sun.y < -.10; float3 L = moonlit ? S.moon.xyz : S.sun.xyz; float mu = dot(d, L), day = saturate(S.sun.y * 6 + .4);
    float3 Ls = moonlit ? float3(.012, .015, .022) * .6 : S.sunI.xyz * atmoOD(float3(0, RE + 3200, 0), L, S.cfg.x) * mix(.20, 1., smoothstep(-.02, .30, S.sun.y)); if (!moonlit) Ls = mix(Ls, lum(Ls) * float3(1.12, .98, .90), .30);
    if (d.y > .004) {
        float3 o = float3(0, RE + 60, 0), q; float3 zen = atmosphere(float3(.3, 1, .2), S.sun.xyz, S.sunI.xyz, S.cfg.x, q);
        // a thin high veil of ice, drawn out by the wind
        { float t = rsi(o, d, RE + 8600).y; float2 c = (o + d * t).xz * .00003 + float2(S.cfg.w, S.cfg2.x) * .00005 + S.cfg2.y * .17; float2 r = float2(c.x * .86 + c.y * .5, c.y * .86 - c.x * .5); float w0 = n3.sample(sRep, float3(r * float2(.55, 1.1), .81), level(0)).r;
          float w1 = n3.sample(sRep, float3(r.x * 1.5 + w0 * .9, r.y * 3.4 + w0 * 1.6, .23), level(0)).r, w2 = n3.sample(sRep, float3(r.x * 5.1 + w0, r.y * 11 + w0 * 2, .57), level(0)).r;
          float a = smoothstep(.42, .80, w0) * smoothstep(.34, 1., w1 * .80 + w2 * .30) * S.cfg2.z * smoothstep(.0, .12, d.y); float e = 1 - exp(-a * .55); float ph = mix(hg(.7, mu), .08, .6);
          sky = sky * (1 - e * .5) + (Ls * ph * 1.5 + zen * .9 + city * float3(.004, .003, .002)) * e; }
        float t0 = rsi(o, d, RE + CB).y, t1 = rsi(o, d, RE + CB + CH).y; const int N = int(mix(112., 60., saturate(d.y * 1.4))); float dt = (t1 - t0) / N;
        float3 gnd = (S.sunI.xyz * T * max(S.sun.y, 0.) * .5 + zen * 2.6) * float3(.17, .165, .15) / PI + city * float3(.0215, .0180, .0155);      // light thrown back up by the town
        float ph0 = mix(hg(.82, mu), hg(-.18, mu), .42), ph1 = mix(hg(.5, mu), hg(-.1, mu), .45), ph2 = 1 / (4 * PI); float3 col = 0; float t = t0 + dt * (.15 + .7 * hash2(float2(px)));
        if (t0 < 70000) for (int i = 0; i < N && Tc > .012; i++, t += dt) {
            float3 p = o + d * t; float h = (length(p) - RE - CB) / CH; p.y = h * CH; float den = cloudD(n3, p, h, S, true); if (den <= .002) continue;
            float od = 0, pk = 0; for (int k = 1; k <= 6; k++) { float s = float(k * k) * 26., m = (s + pk) * .5; float3 lp = p + L * m; od += cloudD(n3, lp, lp.y / CH, S, k < 4) * (s - pk); pk = s; } od *= .030;
            float s = den * .055, e = exp(-s * dt);
            float3 li = Ls * (exp(-od) * ph0 * 2.0 + exp(-od * .30) * ph1 * 1.7 + exp(-od * .08) * ph2 * 1.5) + zen * mix(.34, .85, h) + gnd * (1 - h) * (1 - h) * .8;      // light scattered once, a few times, many times
            col += Tc * li * (1 - e); Tc *= e;
        }
        Tc = saturate((Tc - .012) / .988); float3 far = atmosphere(normalize(float3(d.x, .03, d.z)), S.sun.xyz, S.sunI.xyz, S.cfg.x, q) + city * hz * float3(.018, .0125, .0085);
        float ap = exp(-t0 * .000034); col = mix(far * (1 - Tc), col, ap); sky = sky * Tc + col;      // distant clouds sink into the haze
    }
    out.write(float4(min(sky, 60.), Tc), px);
}
static float3 skyCol(texture2d<float> a, texture2d<float> b, float3 d, float t, float lod) { float2 u = dirDome(d); return mix(a.sample(sLin, u, level(lod)).rgb, b.sample(sLin, u, level(lod)).rgb, t); }

// ---- prefiltered environment and ambient harmonics
struct EnvU { float4 ground; float4 cfg; };         // cfg: roughness, blend, size
static float3 envSrc(texture2d<float> a, texture2d<float> b, float3 d, constant EnvU& E, float lod) {
    float3 s = skyCol(a, b, normalize(float3(d.x, max(d.y, .0), d.z) + float3(0, 1e-3, 0)), E.cfg.y, lod); return mix(E.ground.rgb, s, smoothstep(-.06, .015, d.y)); }
kernel void envKernel(texture2d<float> a [[texture(0)]], texture2d<float> b [[texture(1)]], texture2d<float, access::write> out [[texture(2)]], constant EnvU& E [[buffer(0)]], uint2 g [[thread_position_in_grid]]) {
    float3 n = skyDir((float2(g) + .5) / E.cfg.z); float r = E.cfg.x, al = r * r; float3 s = 0; float w = 0; float3x3 B = basis(n); const int N = 40;
    for (int i = 0; i < N; i++) { float2 u = float2((i + .5) / N, fract(i * .61803399 + .13)); float c = sqrt((1 - u.x) / (1 + (al * al - 1) * u.x)), si = sqrt(1 - c * c); float3 h = B * float3(cos(u.y * 2 * PI) * si, sin(u.y * 2 * PI) * si, c); float3 l = 2 * dot(n, h) * h - n; float nl = dot(n, l); if (nl > 0) { s += min(max(envSrc(a, b, l, E, 1 + r * 6), 0.), 12.) * nl; w += nl; } }
    out.write(float4(s / max(w, 1e-4), 1), g);
}
/// the light of the whole sky as nine numbers; what is not a number counts as dark (min alone would make it 12, as bright as it gets)
kernel void shKernel(texture2d<float> a [[texture(0)]], texture2d<float> b [[texture(1)]], constant EnvU& E [[buffer(0)]], device float4* sh [[buffer(1)]], uint g [[thread_position_in_grid]]) {
    float3 c[9]; for (int i = 0; i < 9; i++) c[i] = 0; const int N = 1024;
    for (int i = 0; i < N; i++) { float y = 1 - 2 * (i + .5) / N, r = sqrt(1 - y * y), t = i * 2.39996323; float3 d = float3(cos(t) * r, y, sin(t) * r); float3 L = min(max(envSrc(a, b, d, E, 4), 0.), 12.);
        c[0] += L * .282095; c[1] += L * .488603 * d.y; c[2] += L * .488603 * d.z; c[3] += L * .488603 * d.x; c[4] += L * 1.092548 * d.x * d.y; c[5] += L * 1.092548 * d.y * d.z; c[6] += L * .315392 * (3 * d.z * d.z - 1); c[7] += L * 1.092548 * d.x * d.z; c[8] += L * .546274 * (d.x * d.x - d.y * d.y); }
    for (int i = 0; i < 9; i++) sh[i] = float4(c[i] * 4 * PI / N, 0);
}
// ---- 3D noise for the clouds
static float wor(float3 p, float f) { float3 i = floor(p * f), u = fract(p * f); float m = 1; for (int x = -1; x < 2; x++) for (int y = -1; y < 2; y++) for (int z = -1; z < 2; z++) { float3 o = float3(x, y, z), c = i + o; c = c - floor(c / f) * f; m = min(m, length_squared(o + hash33(c + 3) - u)); } return 1 - saturate(sqrt(m)); }
static float3 grd(float3 c) { return normalize(hash33(c) * 2 - 1 + 1e-4); }
static float per(float3 p, float f) { p *= f; float3 i = floor(p), u = fract(p), w = u * u * u * (u * (u * 6 - 15) + 10); float r[8]; for (int k = 0; k < 8; k++) { float3 o = float3(k & 1, (k >> 1) & 1, k >> 2), c = i + o; c = c - floor(c / f) * f; r[k] = dot(grd(c + 11), u - o); }
    return mix(mix(mix(r[0], r[1], w.x), mix(r[2], r[3], w.x), w.y), mix(mix(r[4], r[5], w.x), mix(r[6], r[7], w.x), w.y), w.z); }
kernel void noise3Kernel(texture3d<float, access::write> o [[texture(0)]], uint3 g [[thread_position_in_grid]]) {
    float3 p = (float3(g) + .5) / float(o.get_width()); float pf = 0, a = .5; for (int i = 0; i < 5; i++) { pf += a * per(p, 4 << i); a *= .5; } pf = saturate(pf * 1.1 + .5);
    float w1 = wor(p, 4) * .625 + wor(p, 8) * .25 + wor(p, 16) * .125, w2 = wor(p, 8) * .625 + wor(p, 16) * .25 + wor(p, 32) * .125, w3 = wor(p, 16) * .75 + wor(p, 32) * .25;
    o.write(float4(remap(pf, w1 - 1, 1, 0, 1), w1, w2, w3), g);
}
