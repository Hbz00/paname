// ---- trees: bark, and how they move

/// bark of a plane tree: thin plates come off year after year, so every patch shows how long ago it was laid bare, from cream to olive to grey brown. 41: lime tree, grey and furrowed
static Tx bark(uint id, float2 uv) {
    Tx t; float n1 = pfbm(uv, 4, 5, 0), n2 = pfbm(uv, 18, 5, 3), n3 = pfbm(uv, 110, 3, 9);
    if (id == 42) {      // Chestnut. A 1.32 m tile, with shallow cracks and a lifting edge on some scales.
        float2 q = uv + (float2(n2, pfbm(uv, 21, 4, 7)) - .5) * .027;
        float4 plate = wrl(q, float2(25, 18), .88); float age = hash2(plate.zw + 41);
        float gap = plate.y - plate.x, seam = 1 - smoothstep(.015, .16, gap);
        float lip = smoothstep(.07, .19, gap) * (1 - smoothstep(.19, .39, gap)) * age;
        float tone = .88 + .15 * age + .12 * n1 + .10 * (n3 - .5) + .06 * lip;
        t.c = float3(.129, .114, .098) * mix(tone, .755 + .055 * n3, seam);
        t.h = .49 + .045 * age + .044 * n3 + .036 * lip - .095 * seam; t.r = .91; return t; }
    if (id == 41) {
        float2 q = uv + (float2(pfbm(uv, float2(6, 3), 4, 2), 0) - .5) * float2(.10, 0); float r = pfbm(q, float2(26, 5), 5, 4), f = 1 - abs(2 * r - 1), c = smoothstep(.74, .97, f), g = pfbm(uv, float2(70, 16), 3, 7);
        t.c = mix(float3(.215, .200, .172), float3(.135, .122, .100), n2) * (.72 + .55 * g); t.c = mix(t.c, float3(.052, .046, .038), c * .85); t.c = mix(t.c, float3(.165, .180, .105), smoothstep(.56, .74, n1) * .35 * (1 - c)); t.h = (1 - c) * .62 + g * .22 + n3 * .10; t.r = .92; return t; }
    float2 w0 = (float2(pfbm(uv, 7, 5, 2), pfbm(uv, 7, 5, 9)) - .5) * .19, w1 = (float2(pfbm(uv, 13, 5, 12), pfbm(uv, 13, 5, 19)) - .5) * .12;
    // the youngest skin, laid bare this year: cream, a little green where it already breathes
    float3 c = mix(float3(.445, .408, .290), float3(.350, .335, .218), smoothstep(.35, .70, n1)); c *= .88 + .24 * n2; float h = .10 + .05 * n2, ro = .72;
    // three coats of older plates over it, each with its own outline
    const float2 fr[4] = {float2(9, 6), float2(15, 10), float2(8, 5), float2(27, 19)}; const float keep[4] = {.60, .40, .33, .13};
    const float3 ca[4] = {float3(.245, .236, .148), float3(.300, .270, .190), float3(.172, .155, .118), float3(.112, .098, .076)}, cb[4] = {float3(.192, .194, .122), float3(.215, .198, .144), float3(.126, .113, .088), float3(.150, .132, .104)};
    for (int k = 0; k < 4; k++) { float2 q = uv + (k & 1 ? w1 : w0) * (k == 3 ? .7 : 1.) + float2(.37, .61) * k; float4 v = wrl(q, fr[k], .95); float on = hash2(v.zw + 11 * k + 3), nb = pfbm(uv + .19 * k, 5, 3, 4 + k); on = on * .75 + nb * .25; if (on > keep[k] * .75 + .125) continue;
        float rim = (v.y - v.x) * (6. / fr[k].x), hs = hash2(v.zw + 40 + k); float edge = smoothstep(0., .035, rim); float3 a = mix(ca[k], cb[k], saturate(hs * .8 + (n2 - .5) * 1.2)); a *= .84 + .32 * pfbm(uv, float2(70, 40), 3, k + 5); a = mix(a * 1.18, a, smoothstep(.02, .10, rim));      // a pale rim where the plate starts to lift
        float up = .16 + .06 * k; c = mix(c * .62, a, smoothstep(0., .45, edge)); h = mix(h, h + up * (.55 + .45 * edge) + n2 * .05, edge); ro = .80 + .04 * k; }
    float dots = smoothstep(.40, .16, wrl(uv + w1 * .3, float2(70, 120), 1).x) * step(.70, hash2(wrl(uv + w1 * .3, float2(70, 120), 1).zw + 2)); c *= 1 - .22 * dots; c *= .93 + .14 * n3; float fine = pfbm(uv, float2(180, 60), 2, 8); c *= .94 + .12 * fine;
    t.c = c; t.h = h + n3 * .035 + dots * .015 + fine * .02; t.r = ro; return t;
}

/// Where a point of a tree has moved to. `w`: how far out on the limbs it is, `leaf`: swing and beat of the single leaf. Limbs swing slowly, twigs faster, leaves flutter; gusts wander through the street and rain brings more wind
static inline float3 treeWind(float3 p, float3 root, float w, uint leaf, constant Frame& F, float t) {
    float3 q = p - root; float s = hash2(root.xz + F.org.xz) * 6.283; p.xz += F.org.xz; float force = mix(.60, 1.55, F.env.z); float gust = .62 + .38 * sin(t * .43 + p.x * .055 + p.z * .04) * sin(t * .19 + p.x * .021 - p.z * .03 + 1.3); force *= gust;
    float a = s + q.y * .32 + q.x * .45 + q.z * .38; float3 o = float3(.8, 0, .6) * (.35 + .65 * sin(t * .92 + a)) + float3(-.6, .35, .8) * sin(t * 1.27 + a * 1.7) * .5; o *= w * .075;
    o += float3(sin(t * 2.7 + q.x * 2.0 + q.y * 1.4 + s), sin(t * 3.2 + q.z * 2.2 + q.x * 1.1) * .8, cos(t * 2.5 + q.z * 1.8 + q.y * 1.6 + s)) * (w * w * .017);
    float k = float(leaf >> 5) / 7, b = float(leaf & 31) * .2027; o += float3(sin(t * 5.3 + b), sin(t * 6.7 + b * 3.1) * 1.2, cos(t * 4.9 + b * 5.3)) * (k * .013);
    return o * force;
}
