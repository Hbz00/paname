// ---- tileable surface textures, synthesised once at launch
static inline float pv(float2 p, float2 per) { float2 i = floor(p), f = fract(p); f = f * f * (3 - 2 * f); float2 a = i - floor(i / per) * per, b = i + 1; b -= floor(b / per) * per;
    return mix(mix(hash2(a), hash2(float2(b.x, a.y)), f.x), mix(hash2(float2(a.x, b.y)), hash2(b), f.x), f.y); }
static float pfbm(float2 uv, float2 f, int o, float2 s) { float r = 0, a = .5, n = 0; for (int i = 0; i < o; i++) { r += a * pv(uv * f + s * 7.0 * (i + 1.), f); n += a; f *= 2; a *= .5; s += 3; } return r / n; }
static float4 wrl(float2 uv, float2 f, float jit) { float2 p = uv * f, i = floor(p), u = fract(p); float a = 9, b = 9; float2 id = 0; for (int y = -1; y < 2; y++) for (int x = -1; x < 2; x++) { float2 o = float2(x, y), c = i + o; c -= floor(c / f) * f; float2 r = o + .5 + (hash22(c + 1.7) - .5) * jit - u; float d = length(r); if (d < a) { b = a; a = d; id = c; } else if (d < b) b = d; } return float4(a, b, id); }
static float3 srgbE(float3 c) { c = saturate(c); return select(1.055 * pow(c, 1 / 2.4) - .055, c * 12.92, c < .0031308); }
static float rbox(float2 p, float2 b, float r) { float2 q = abs(p) - b + r; return length(max(q, 0.)) + min(max(q.x, q.y), 0.) - r; }

struct Tx { float3 c; float h, r; };
static Tx bark(uint id, float2 uv);
static Tx bakery(float2 p);
static Tx synth(uint id, float2 uv) {
    Tx t; t.c = .5; t.h = .5; t.r = .8;
    float n1 = pfbm(uv, 4, 5, 0), n2 = pfbm(uv, 16, 5, 3), n3 = pfbm(uv, 90, 3, 9), n4 = pfbm(uv, 256, 1, 5);
    switch (id) {
    case 40: case 41: case 42: return bark(id, uv);
    case 29: return bakery(uv * 1024);
    case 0: t.c = 1 - .06 * n2; t.h = .5 + .05 * n3; t.r = .5; break;
    case 1: {        // asphalt: stones in tar
        float4 w = wrl(uv, 200, .95), w2 = wrl(uv + .37, 90, .95); float s = smoothstep(.62, .2, w.x), s2 = smoothstep(.5, .15, w2.x) * step(.62, hash2(w2.zw + 9)); float tone = hash2(w.zw);
        float3 st = mix(float3(.060, .060, .062), float3(.165, .160, .150), tone * tone); t.c = mix(float3(.030, .030, .032), st, s * .85); t.c = mix(t.c, float3(.19, .18, .165) * (.6 + .6 * hash2(w2.zw)), s2 * .7);
        t.c *= .78 + .5 * n1; t.h = s * .5 * (.6 + .4 * tone) + s2 * .5 + n2 * .2;
        float2 q = uv + (float2(pfbm(uv, 8, 4, 1), pfbm(uv, 8, 4, 6)) - .5) * .12; float4 c = wrl(q, 3, 1); float cr = smoothstep(.016, .0, c.y - c.x) * smoothstep(.50, .62, pfbm(uv, 3, 2, 4)); t.c *= 1 - .75 * cr; t.h -= cr * 1.1; t.r = .88 - .14 * s; break; }
    case 2: {        // small square setts
        float2 p = uv * 20; float row = floor(p.y); p.x += fmod(row, 2.) * .5 + (hash1(row + 3) - .5) * .22; float2 i = floor(p); i.x -= floor(i.x / 20) * 20; float2 f = fract(p) - .5, j = hash22(i + 5) - .5;
        float2 e = (float2(pfbm(uv, 60, 2, 2), pfbm(uv, 60, 2, 8)) - .5) * .16; float d = rbox(f + e - j * .05, float2(.42) + j * .045, .16); float top = smoothstep(.02, -.13, d);
        float tone = hash2(i); float3 c = mix(float3(.17, .165, .16), float3(.36, .345, .32), tone); c = mix(c, c * float3(1.05, .93, .88), step(.72, hash2(i + 40))); c = mix(c, c * float3(.86, .93, 1.05), step(.7, hash2(i + 80))); c *= .8 + .4 * n3; c *= .86 + .28 * n4;
        t.c = mix(float3(.085, .076, .064) * (.6 + .8 * n3), c, smoothstep(.0, .35, top)); t.h = top * (.78 + .16 * hash2(i + 11)) + dot(f, j) * .5 * top + n3 * .16; t.r = mix(.95, .60 + .16 * n3, top); break; }
    case 3: {        // granite paving slabs
        float2 p = uv * float2(3, 5); float row = floor(p.y); p.x += fmod(row, 2.) * .5; float2 i = floor(p); i.x -= floor(i.x / 3) * 3; float2 f = (fract(p) - .5) / float2(3, 5) * 4; float2 hb = float2(.5) / float2(3, 5) * 4; float d = rbox(f, hb - .004, .01); float in = smoothstep(.004, -.008, d);
        float4 w = wrl(uv, 260, 1); float sp = hash2(w.zw); float3 c = mix(float3(.30, .295, .285), float3(.40, .39, .37), hash2(i + 2)); c *= .80 + .32 * sp; c = mix(c, float3(.10), step(.93, sp) * .55); c *= .72 + .5 * n1; c *= .92 + .16 * n2;
        float4 g = wrl(uv + .21, 17, 1); float gum = smoothstep(.075, .055, g.x) * step(.88, hash2(g.zw + 4)); c = mix(c, float3(.13, .125, .12), gum * .6);
        t.c = mix(float3(.06, .055, .05), c, in); t.h = in * .8 + hash2(i + 30) * .05 + sp * .03 + gum * .05; t.r = mix(.95, .66 + .12 * sp, in); break; }
    case 24: case 4: {        // dressed limestone blocks
        float2 p = uv * float2(4, 8); float row = floor(p.y); p.x += fmod(row, 2.) * .5; float2 i = floor(p); i.x -= floor(i.x / 4) * 4; float2 f = (fract(p) - .5) / float2(4, 8) * 3.2, hb = float2(.5) / float2(4, 8) * 3.2; float d = rbox(f, hb - .0035, .006); float in = smoothstep(.004, -.004, d);
        bool wh = id == 24; float3 c = (wh ? float3(1.02, 1.0, .965) : float3(.72, .655, .54)) * mix(wh ? .93 : .88, 1.06, hash2(i + 1)); c = mix(c, c * float3(1, .96, .88), hash2(i + 22) * (wh ? .4 : .6)); c *= .84 + .3 * n2; c *= .9 + .2 * pfbm(uv, float2(60, 6), 3, 2); float pit = smoothstep(.74, .88, pfbm(uv, 210, 2, 7)); c *= 1 - pit * .13;
        t.c = mix(c * (wh ? .66 : .50), c, in); t.h = in * .7 + n3 * .08 - pit * .05 + hash2(i + 9) * .03; t.r = .84 + .08 * n3; break; }
    case 5: {        // lime plaster
        float s = pfbm(uv, float2(30, 5), 4, 3); t.c = float3(.80, .785, .75) * (.84 + .22 * n1) * (.92 + .14 * s); float cr = smoothstep(.02, 0., wrl(uv + (n2 - .5) * .05, 4, 1).y - wrl(uv + (n2 - .5) * .05, 4, 1).x) * smoothstep(.55, .65, n1); t.c *= 1 - .3 * cr; t.h = .5 + n2 * .22 + n3 * .14 - cr * .3; t.r = .92; break; }
    case 6: {        // slates
        float2 p = uv * float2(12, 18); float row = floor(p.y); p.x += fmod(row, 2.) * .5; float2 i = floor(p); i.x -= floor(i.x / 12) * 12; float2 f = fract(p); float ed = smoothstep(.0, .035, f.x) * smoothstep(1., .965, f.x); float lo = smoothstep(1., .955, f.y + (hash2(i + 50) - .5) * .03);
        float k = hash2(i + 7); float3 c = mix(float3(.075, .088, .110), float3(.165, .180, .205), k); c = mix(c, float3(.15, .145, .16), step(.88, hash2(i + 70))); float li = smoothstep(.60, .74, pfbm(uv, 9, 4, 8)); c = mix(c, float3(.17, .175, .135), li * .28); c *= .8 + .4 * pfbm(uv, float2(120, 18), 2, 3);
        t.c = c * mix(.35, 1., ed * lo); t.h = (f.y * .55 + k * .16) * ed * lo + n3 * .06; t.r = .50 + .18 * n3 + li * .2; break; }
    case 7: {        // zinc with standing seams
        float x = uv.x * 4, f = fract(x); float se = smoothstep(.035, .018, abs(f - .5)); float lap = smoothstep(.006, .0, abs(fract(uv.y * 2 + hash1(floor(x)) * .5) - .5)); float3 c = mix(float3(.30, .325, .345), float3(.46, .485, .50), n1); c *= .86 + .25 * pfbm(uv, float2(50, 4), 4, 5); c = mix(c, float3(.58, .60, .60), smoothstep(.6, .8, n2) * .28); c = mix(c, c * .55, lap * .7); c *= mix(.9 + .1 * hash1(floor(x) + 4), 1., se);
        t.c = c * (1 - .25 * smoothstep(.07, .036, abs(f - .5)) * (1 - se)); t.h = se * .9 + n1 * .10 + lap * .12; t.r = .42 + .2 * n2; break; }
    case 8: t.c = .94 + .06 * n2; t.h = .5 + pfbm(uv, 40, 2, 5) * .16 + n4 * .02; t.r = .5 + .12 * n2; break;            // painted metal
    case 9: {        // lawn
        float b = 0, m = 0; for (int k = 0; k < 6; k++) { float a = (k - 2.5) * .22; float2 q = uv; q.x += q.y * round(tan(a) * 3) / 3; float v = pv(q * float2(300, 34) + float2(k * 31, k * 17), float2(300, 34)); float s = smoothstep(.5, .95, v); if (s > b) { b = s; m = hash1(k + floor(q.x * 300)); } }
        float3 c = mix(float3(.035, .060, .014), float3(.125, .195, .045), b); c = mix(c, float3(.24, .23, .085), smoothstep(.62, .85, m) * b * .45); c *= .62 + .75 * n1; t.c = c; t.h = b * .8 + n2 * .3; t.r = .85; break; }
    case 10: {       // stabilised sand
        float4 w = wrl(uv, 150, 1); float s = smoothstep(.5, .1, w.x) * step(.55, hash2(w.zw)); t.c = float3(.50, .415, .29) * (.76 + .4 * n1) * (.86 + .28 * n3); t.c = mix(t.c, float3(.52, .48, .42) * (.5 + .7 * hash2(w.zw + 3)), s * .55); t.h = n2 * .4 + s * .4 + n3 * .2; t.r = .95; break; }
    case 11: {       // plane tree bark
        float2 q = uv + (float2(pfbm(uv, 6, 4, 2), pfbm(uv, 6, 4, 9)) - .5) * .16; float4 w = wrl(q, float2(5, 4), 1), v = wrl(q + .3, float2(9, 7), 1); float k = hash2(w.zw), k2 = hash2(v.zw + 8); float3 c = k < .35 ? float3(.33, .30, .20) : (k < .7 ? float3(.24, .225, .165) : float3(.47, .44, .32)); if (k2 > .62) c = mix(c, float3(.155, .14, .10), .75); c *= .75 + .5 * pfbm(uv, float2(16, 60), 3, 4);
        float ed = smoothstep(.0, .08, w.y - w.x); t.c = c * (.6 + .4 * ed); t.h = k * .35 + (k2 > .62 ? .28 : 0.) + ed * .1 + n3 * .16; t.r = .9; break; }
    case 12: {       // clay roof tiles
        float2 p = uv * float2(12, 10); float row = floor(p.y); p.x += fmod(row, 2.) * .5; float2 i = floor(p); i.x -= floor(i.x / 12) * 12; float2 f = fract(p); float lo = smoothstep(1., .93, f.y), ed = smoothstep(0., .05, f.x) * smoothstep(1., .95, f.x); float3 c = mix(float3(.30, .105, .055), float3(.50, .22, .125), hash2(i)); c = mix(c, float3(.16, .13, .10), smoothstep(.55, .75, n1) * .5); t.c = c * (.8 + .35 * n3) * mix(.35, 1., lo * ed); t.h = (f.y * .5 + hash2(i + 5) * .15 + (1 - sq(f.x * 2 - 1)) * .18) * lo * ed; t.r = .86; break; }
    case 13: {       // woven cloth
        float2 p = uv * 96, f = fract(p) - .5; float2 i = floor(p); bool o = fmod(i.x + i.y, 2.) < 1; float a = o ? f.x : f.y, b = o ? f.y : f.x; float h = (1 - sq(a * 2) * .8) * (1 - sq(b * 2) * .35); t.c = (.70 + .3 * h) * (.88 + .18 * n2) * (.94 + .1 * hash2(i)); t.h = h; t.r = .92; break; }
    case 14: {       // denim twill
        float2 p = uv * 128; float d = fract((p.x + p.y) * .5), y = fract(p.y * .5); float h = smoothstep(0., .5, d) * smoothstep(1., .55, d); t.c = mix(float3(1.25), float3(.62), h) * (.85 + .3 * pfbm(uv, float2(120, 20), 3, 3)) * (.88 + .1 * y); t.h = h; t.r = .94; break; }
    case 15: { float4 w = wrl(uv, 46, 1); float c = smoothstep(.0, .22, w.y - w.x); t.c = .82 + .18 * c - .1 * n2; t.h = c * .6 + n2 * .3; t.r = .46 + .22 * (1 - c); break; }     // leather
    case 16: {       // big quay blocks
        float2 p = uv * float2(4, 8); float row = floor(p.y); p.x += fmod(row, 2.) * .5 + (hash1(row + 2) - .5) * .2; float2 i = floor(p); i.x -= floor(i.x / 4) * 4; float2 e = (float2(n3, n2) - .5) * .02; float2 f = (fract(p) - .5) / float2(4, 8) * 4 + e, hb = float2(.5) / float2(4, 8) * 4; float d = rbox(f, hb - .012, .03); float in = smoothstep(.01, -.03, d);
        float3 c = float3(.52, .47, .385) * mix(.68, 1.08, hash2(i)); c *= .70 + .55 * n2; float bl = smoothstep(.52, .75, pfbm(uv, float2(7, 3), 4, 6)); c = mix(c, c * .42, bl * .7); t.c = mix(c * .35, c, in); t.h = in * .7 + n2 * .28 + n3 * .14; t.r = .92; break; }
    case 17: { float4 w = wrl(uv, 60, 1); t.c = float3(.115, .082, .055) * (.5 + .9 * n2) * (.8 + .4 * hash2(w.zw)); t.h = n2 * .6 + smoothstep(.5, 0., w.x) * .4; t.r = .97; break; }        // soil
    case 18: {       // boards
        float x = uv.x * 6, f = fract(x), i = floor(x); float g = smoothstep(0., .03, f) * smoothstep(1., .97, f); float gr = pfbm(float2(uv.x + (n1 - .5) * .02, uv.y), float2(90, 5), 4, i); t.c = mix(float3(.17, .095, .045), float3(.38, .235, .125), gr) * mix(.75, 1.12, hash1(i + 3)) * (.35 + .65 * g); t.h = g * .7 + gr * .2; t.r = .55 + .2 * gr; break; }
    case 19: { float gr = pfbm(uv, float2(60, 4), 4, 2); t.c = .93 + .06 * (gr - .5) - .06 * (n1 - .5); t.h = .5 + gr * .12; t.r = .36 + .16 * n2; break; }    // gloss painted wood: the grain hardly shows
    case 25: {       // painted slats: grain under old gloss paint, a few hairline cracks along it, small chips
        float gr = pfbm(uv, float2(110, 5), 4, 2), x = uv.x * 26 + (pfbm(uv, float2(5, 4), 2, 3) - .5) * .55, ce = floor(x), len = smoothstep(.60, .74, pfbm(float2((fmod(ce + 26., 26.) + .5) / 26., uv.y), float2(26, 6), 2, 4)), hair = smoothstep(.030, .012, abs(x - ce - .5)) * len, chip = smoothstep(.74, .79, pfbm(uv, float2(64, 22), 3, 6));
        t.c = .84 + .12 * (gr - .5) - .10 * (n1 - .5) + .06 * (n2 - .5); t.c = mix(t.c, float3(1, .96, .86), chip * .55); t.c *= 1 - hair * .55; t.h = .5 + (gr - .5) * .34 - hair * .30 - chip * .10; t.r = mix(.40 + .16 * n2 + .12 * gr, .80, max(chip * .7, hair)); break; }
    case 20: { float pit = smoothstep(.66, .80, pfbm(uv, 70, 3, 7)); t.c = float3(1.0, .985, .955) * (.80 + .24 * n1) * (.90 + .16 * n2) * (1 - pit * .10); t.c *= .92 + .14 * pfbm(uv, float2(40, 5), 3, 4); t.h = .5 + n2 * .14 + n3 * .10 - pit * .09; t.r = .86; break; }  // carved stone
    case 21: { t.c = float3(.9) * (.8 + .3 * n2); t.h = .5 + n4 * .2; t.r = .82; break; }          // rubber
    case 22: {       // knitwear
        float2 p = uv * float2(40, 52); float2 i = floor(p), f = fract(p); f.x = abs(f.x - .5) * 2; float v = fract(f.y + f.x * .55); float h = (1 - sq(f.x * 1.6 - .8)) * (.55 + .45 * sin(v * PI)); t.c = (.62 + .42 * saturate(h)) * (.9 + .16 * n2) * (.95 + .1 * hash2(i)); t.h = saturate(h); t.r = .96; break; }
    case 26: case 43: {       // brickwork, red and cream, 22 x 6 cm in lime mortar, 0.94 x 0.96 m a picture
        float2 p = uv * float2(4, 14); float row = floor(p.y); p.x += fmod(row, 2.) * .5; float2 i = floor(p); i.x -= floor(i.x / 4) * 4; float2 f = (fract(p) - .5) / float2(4, 14) * .94, hb = float2(.5) / float2(4, 14) * .94; float d = rbox(f + (float2(n3, n4) - .5) * .003, hb - .0045, .005), in = smoothstep(.0015, -.002, d); float k = hash2(i + 3);
        float3 c = mix(float3(.33, .150, .098), float3(.45, .245, .155), k); c = mix(c, float3(.22, .11, .09), step(.88, hash2(i + 19)) * .55);
        if (id == 43) { c = mix(float3(.555, .475, .375), float3(.655, .575, .465), k); c = mix(c, float3(.50, .40, .29), step(.88, hash2(i + 19)) * .55); }
        c *= .93 + .12 * n2; c *= .9 + .2 * n3; t.c = mix(float3(.56, .53, .46) * (.75 + .3 * n3), c, in); t.h = in * (.7 + .1 * k) + n3 * .16; t.r = .90; break; }
    case 27: {       // crust, rind, peel: soft mottling in three sizes and a fine grain
        float a = pfbm(uv, 7, 4, 2), b = pfbm(uv, 34, 3, 6); float4 w = wrl(uv, 60, 1); t.c = .80 + .34 * (a - .5) + .30 * (b - .5) + .14 * n3; t.c *= mix(float3(1), float3(1.05, .97, .88), n1); t.h = b * .5 + a * .3 + smoothstep(.5, .1, w.x) * .16; t.r = .62 + .3 * b; break; }
    case 28: { float a = pfbm(uv, float2(7, 5), 3, 4); t.c = .93 + .08 * n3 + .05 * (a - .5); t.h = .5 + n4 * .12 + n3 * .1; t.r = .95; break; }      // felt, matt card
    case 23: {       // water ripples (height only)
        float h = 0, a = .5; float2 f = 5; for (int k = 0; k < 5; k++) { h += a * (1 - abs(2 * pv(uv * f + k * 7.3, f) - 1)); f *= 2; a *= .55; } t.c = 1; t.h = h; t.r = .1; break; }
    case 30: {       // old street asphalt, 2.4 m: crushed stone of three sizes, tar worn off the tops, sand in the pits
        float4 a = wrl(uv, 150, 1), b = wrl(uv + .37, 270, 1), e = wrl(uv + .71, 430, 1); float ha = hash2(a.zw + 3), hb = hash2(b.zw + 5), he = hash2(e.zw + 7);
        float sa = smoothstep(.02, .30, a.y - a.x) * step(.45, ha), sb = smoothstep(.02, .30, b.y - b.x) * step(.25, hb), se = smoothstep(.0, .35, e.y - e.x);
        float3 ca = mix(float3(.120, .118, .115), float3(.290, .278, .258), sq(hash2(a.zw + 11))), cb = mix(float3(.105, .104, .103), float3(.255, .247, .232), sq(hash2(b.zw + 13))); ca = mix(ca, ca * float3(1.12, .96, .82), step(.82, hash2(a.zw + 21))); cb = mix(cb, cb * float3(.86, .95, 1.10), step(.80, hash2(b.zw + 23)));
        float wear = smoothstep(.30, .62, n2); t.c = mix(float3(.058, .057, .056), float3(.150, .147, .140) * (.7 + .5 * he), se * .8); t.c = mix(t.c, cb, sb * mix(.55, .95, wear)); t.c = mix(t.c, ca, sa * mix(.5, .95, wear)); t.c *= (.88 + .24 * n1) * float3(.60, .615, .64);
        t.h = .20 + se * .16 + sb * (.22 + .10 * hb) + sa * (.30 + .14 * ha) + n2 * .10; t.r = .86 - .16 * max(sa, sb) + .06 * n3; break; }
    case 31: {       // poured pavement asphalt, 1.5 m: smooth, fine sand and a few pale grains
        float4 a = wrl(uv, 210, 1), b = wrl(uv + .53, 400, 1); float ha = hash2(a.zw + 3), hb = hash2(b.zw + 5), g = smoothstep(.40, .15, a.x) * step(.80, ha), f = smoothstep(.5, .1, b.x);
        t.c = float3(.128, .127, .126) * (.80 + .34 * hb * f + .12 * n4) * (.86 + .28 * n1); t.c = mix(t.c, mix(float3(.215, .21, .20), float3(.075, .073, .07), step(.93, ha)), g * .55 * step(.86, ha)); float pit = smoothstep(.70, .92, pfbm(uv, 210, 2, 12)); t.c *= 1 - pit * .20;
        t.h = .5 + f * .10 * hb + g * .14 - pit * .13 + n2 * .16; t.r = .82 + .10 * n3 - g * .15; break; }
    case 32: {       // flamed granite, 1 m: feldspar, quartz and mica
        float4 a = wrl(uv + (float2(n3, n4) - .5) * .004, 270, 1), b = wrl(uv + .37, 380, 1); float ha = hash2(a.zw), hb = hash2(b.zw + 9); float3 c = mix(float3(.300, .292, .280), float3(.430, .418, .398), ha); c = mix(c, float3(.235, .234, .234), step(.74, ha) * .7); c = mix(c, float3(.45, .425, .39), step(.90, hb) * .5); c = mix(c, float3(.120, .117, .114), step(.90, hash2(a.zw + 31)) * smoothstep(.42, .22, a.x) * .6);
        t.c = c * (.90 + .20 * n1) * (.93 + .14 * n2); float pit = smoothstep(.64, .80, pfbm(uv, 150, 3, 7)); t.c *= 1 - .22 * pit; t.h = .5 + (ha - .5) * .16 + (hb - .5) * .10 - pit * .26 + n2 * .10; t.r = .70 + .16 * n3 - .22 * step(.72, ha); break; }
    case 33: {       // gutter setts, 1.28 m: eight long, twelve rows
        float2 g = float2(8, 12), p = uv * g; float row = floor(p.y); p.x += fmod(row, 2.) * .5 + (hash1(row + 3) - .5) * .30; float2 i = floor(p); i.x -= floor(i.x / 8) * 8; float2 f = (fract(p) - .5) / g * 12., j = hash22(i + 5) - .5, hb = .5 / g * 12.;
        float2 e = (float2(pfbm(uv, 50, 3, 2), pfbm(uv, 50, 3, 8)) - .5) * .22; float d = rbox(f + e - j * .07, hb - float2(.085, .075) + j * .03, .17), top = smoothstep(.03, -.20, d); float tone = hash2(i + 2);
        float3 c = mix(float3(.150, .148, .146), float3(.330, .318, .298), tone); c = mix(c, c * float3(1.08, .90, .82), step(.74, hash2(i + 40))); c = mix(c, c * float3(.84, .93, 1.06), step(.72, hash2(i + 80))); c *= .74 + .5 * n3; c *= .86 + .28 * n4;
        t.c = mix(float3(.060, .055, .047) * (.6 + .8 * n3), c, smoothstep(.0, .45, top)); t.h = top * (.70 + .18 * hash2(i + 11)) + dot(f, j) * .30 * top + n3 * .16 + n2 * .08; t.r = mix(.95, .62 + .16 * n3, top); break; }
    }
    return t;
}
struct BakeU { uint id, size; float k, ao; };
kernel void bakeA(texture2d<float, access::write> a [[texture(0)]], texture2d<float, access::write> b [[texture(1)]], constant BakeU& U [[buffer(0)]], uint2 g [[thread_position_in_grid]]) {
    Tx t = synth(U.id, (float2(g) + .5) / U.size); a.write(float4(t.c, t.h), g); b.write(float4(t.r), g); }
kernel void bakeB(texture2d<float> a [[texture(0)]], texture2d<float> b [[texture(1)]], texture2d<float, access::write> oa [[texture(2)]], texture2d<float, access::write> on [[texture(3)]], constant BakeU& U [[buffer(0)]], uint2 g [[thread_position_in_grid]]) {
    float2 uv = (float2(g) + .5) / U.size, e = float2(1. / U.size, 0); float4 c = a.sample(sRep, uv, level(0)); float h = c.a;
    float dx = a.sample(sRep, uv + e.xy, level(0)).a - a.sample(sRep, uv - e.xy, level(0)).a, dy = a.sample(sRep, uv + e.yx, level(0)).a - a.sample(sRep, uv - e.yx, level(0)).a;
    float3 n = normalize(float3(-dx * U.k, dy * U.k, 1)); float occ = 0; for (int i = 0; i < 16; i++) { float t = i * 2.39996, r = sqrt((i + .5) / 16) * U.ao / U.size; occ += max(0., a.sample(sRep, uv + float2(cos(t), sin(t)) * r, level(0)).a - h); }
    float ao = saturate(1 - occ / 16 * 2.2); oa.write(float4(srgbE(c.rgb), saturate(h)), g); on.write(float4(n.xy * .5 + .5, b.sample(sRep, uv, level(0)).r, ao), g); }
/// normal map from the red channel of a drawn height picture, roughness from green, occlusion kept in alpha
kernel void bakeN(texture2d<float> a [[texture(0)]], texture2d<float, access::write> on [[texture(1)]], constant BakeU& U [[buffer(0)]], uint2 g [[thread_position_in_grid]]) {
    float2 s = float2(a.get_width(), a.get_height()), uv = (float2(g) + .5) / s, e = 1 / s; float dx = a.sample(sRep, uv + float2(e.x, 0), level(0)).r - a.sample(sRep, uv - float2(e.x, 0), level(0)).r, dy = a.sample(sRep, uv + float2(0, e.y), level(0)).r - a.sample(sRep, uv - float2(0, e.y), level(0)).r;
    float3 n = normalize(float3(-dx * U.k, dy * U.k, 1)); float4 c = a.sample(sRep, uv, level(0)); float occ = 0; for (int i = 0; i < 16; i++) { float t = i * 2.39996, r = sqrt((i + .5) / 16) * U.ao; occ += max(0., a.sample(sRep, uv + float2(cos(t), sin(t)) * r * e, level(0)).r - c.r); }
    on.write(float4(n.xy * .5 + .5, c.g, saturate(1 - occ / 16 * 1.6)), g); }

/// noise shared by all ground surfaces: broad clouds, fine clouds, cracks (1 on the line, fading over a hand's width), blotches
kernel void bakeNoise(texture2d<float, access::write> o [[texture(0)]], uint2 g [[thread_position_in_grid]]) {
    float2 uv = (float2(g) + .5) / o.get_width(); float2 q = uv + (float2(pfbm(uv, 9, 5, 1), pfbm(uv, 9, 5, 6)) - .5) * .10; float4 a = wrl(q, 4, 1), b = wrl(q + .4, 9, 1); float m = pfbm(uv, 3, 3, 4);
    float la = 1 - saturate((a.y - a.x) * 256 / 40.), lb = (1 - saturate((b.y - b.x) * 114 / 40.)) * smoothstep(.50, .60, m);
    o.write(float4(saturate((pfbm(uv, 4, 5, 0) - .5) * 1.7 + .5), saturate((pfbm(uv, 24, 4, 3) - .5) * 1.7 + .5), max(la, lb), saturate((pfbm(uv, 96, 3, 9) - .5) * 1.8 + .5)), g); }
