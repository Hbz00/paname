// People: skin, eyes, hair and cloth. Everything a person is drawn with lives here. 40_light hands surface types 10...13 to the functions at the end.

/// what makes one person this person. Must match GPerson in Persona.swift
struct Person { float4 skin, hair, iris, eyeR, eyeL, headA, headB, body, face, lip; uint4 tex, maps; float4 tune, more, wear[8]; };
// skin: tone, contrast   hair: colour, share of grey   iris: colour, how much longer than scanned the slit of the lids is   eyeR/L: centre in the resting body, radius   headA/B, body: 1 / mean skin colour of each picture; headB.w how much of the second face
// face: stubble, age, flush, sweat   lip: colour, how much   tex: second face colour and normal, old face colour and normal   wear: colour of a cloth, 1 / its mean brightness
// maps: skin without hair for the head and for the second face, metres inside the hairline   w: which halves of both photographs lay in the shade, and the two pictures of Complexion.swift   tune: how far the hairline has moved, in metres; a number of one's own, whose last bit says which of two maps of folds is on the left; where the twelve maps of folds begin; the map of lines and unevenness of skin (Complexion.age)   more: how much paler the ends of the hair are; the height under which a hem shades the trousers; 1 for a man; how far what hangs over them stands open, in front (above 0) or behind (below)
enum { P_CLOTH = 0, P_FACE = 1, P_EYE = 2, P_HAIR = 3, P_MADE = 4, P_HARD = 5, P_MOUTH = 6, P_LASH = 7, P_HAND = 8 };
static inline float3 personRoom(uint k) { return float3((k >> 8) & 255, k & 255, (k >> 16) & 255) / 255; }
struct PVO { float4 pos [[position]]; float4 prv; float3 wp, n; float2 uv; float3 col; float3 ax; float ao; uint mat [[flat]]; uint kind [[flat]]; uint who [[flat]]; uint cut [[flat]]; float3 rx [[flat]]; float3 ry [[flat]]; float seed [[flat]]; float bend; float3 room [[flat]]; };

vertex PVO vsPerson(uint vid [[vertex_id]], device const PV* V [[buffer(0)]], device const DInst& s [[buffer(1)]], constant Frame& F [[buffer(2)]], device const SkinV* K [[buffer(4)]], device const Bone* B [[buffer(5)]], device const Person* Q [[buffer(9)]], texture2d_array<float> folds [[texture(0)]]) {
    PV v = V[vid]; SkinV k = K[vid]; float4 p = float4(float3(v.p), 1); float3 n0 = unpackN(v.n), c = 0, q = 0, n = 0, rx = 0, ry = 0, rz = 0;
    // clothes fold as the joint under them bends
    uint kd = v.aux >> 28, ct = (v.aux >> 8) & 3; float joint = 0; if ((kd == P_CLOTH || kd == P_MADE) && (ct == 1 || ct == 2)) { device const Person& P = Q[s.ids.w]; bool leg = kd == P_CLOTH && ((v.aux >> 24) & 15) == 2, male = P.more.z > 0; Bone hip = B[s.ids.x + 1]; float3 to = float3(dot(float4(hip.r0), float4(p.xyz, 1)), dot(float4(hip.r1), float4(p.xyz, 1)), dot(float4(hip.r2), float4(p.xyz, 1))) - F.cam.xyz; float away = dot(to, to); if (away < 576) joint = jointBend(p.xyz, leg, male, B + s.ids.x); if (joint > .02 && away < 100) p.xyz += (kd == P_CLOTH ? normalize(unpack_unorm4x8_to_float(v.col).rgb * 2 - 1) /* see Cast.ways */ : n0) * foldMove(folds, (v.aux >> 8) & 255, uint(P.tune.y), p.xyz, leg, joint, male); }
    for (int j = 0; j < 4; j++) { float w = k.w[j] / 255.; if (w <= 0) continue; Bone b = B[s.ids.x + k.i[j]], a = B[s.ids.y + k.i[j]]; c += w * rowsMul(b.r0, b.r1, b.r2, p); q += w * rowsMul(a.r0, a.r1, a.r2, p); n += w * float3(dot(float4(b.r0).xyz, n0), dot(float4(b.r1).xyz, n0), dot(float4(b.r2).xyz, n0)); rx += w * float3(b.r0[0], b.r1[0], b.r2[0]); ry += w * float3(b.r0[1], b.r1[1], b.r2[1]); rz += w * float3(b.r0[2], b.r1[2], b.r2[2]); }
    PVO o; o.wp = c; o.n = normalize(n); o.uv = v.uv; o.col = unpackC(v.col).rgb; o.ax = float3(v.p); o.ao = float((v.aux >> 16) & 255) / 255; o.mat = v.aux & 255; o.kind = v.aux >> 24; o.cut = (v.aux >> 8) & 255; o.who = s.ids.w; o.bend = (o.kind >> 4) == P_HAND ? 4. * k.w[0] * k.w[1] / 65025 : joint;      /* on a hand: how near a joint is; on cloth: how far it is bent */ o.rx = normalize(rx); o.ry = normalize(ry); o.seed = s.tint[3]; o.room = personRoom(s.ids.z);
    // The skin that unfolds borrows the visible strip under the crease.
    if (kd == P_FACE && o.col.r > 0) o.uv.y = mix(o.uv.y, .26 + o.col.b / 32, o.col.r);
    // The original rigs keep their lip weights. Read the smile from the corner lift on those heads.
    if (kd == P_FACE && abs(o.uv.y - .406) < .047 && abs(o.uv.x - .5) < .075 && !(Q[o.who].maps.w & 16)) {
        Bone h = B[s.ids.x + 6], b = B[s.ids.x + (p.x > 0 ? 24 : 23)];
        float3 lift = float3(b.r0[3] - h.r0[3], b.r1[3] - h.r1[3], b.r2[3] - h.r2[3]);
        float y = dot(lift, float3(h.r0[1], h.r1[1], h.r2[1]));
        o.bend = .30 * smoothstep(.00265, .0038, y) + .05 * smoothstep(.0044, .0057, y);
    }
    // All eight rigs have head 6 and cheeks 25/26. The cheek only translates in head space.
    if (kd == P_FACE && abs(o.uv.y - .287) < .065 && abs(abs(o.uv.x - .5) - .13) < .055) {
        Bone h = B[s.ids.x + 6], b = B[s.ids.x + (p.x > 0 ? 26 : 25)];
        float3 lift = float3(b.r0[3] - h.r0[3], b.r1[3] - h.r1[3], b.r2[3] - h.r2[3]);
        o.bend = saturate(dot(lift, float3(h.r0[1], h.r1[1], h.r2[1])) * 200.);
    }
    if (kd == P_EYE) {
        // Eye colour carries the open edge height, its blink weight and depth in the head.
        Bone lid = B[s.ids.x + k.i[2]], head = B[s.ids.x + k.i[3]];
        float3 E = (o.kind & 1) ? Q[o.who].eyeL.xyz : Q[o.who].eyeR.xyz;
        float3 y = normalize(float3(head.r0[1], head.r1[1], head.r2[1])), ball = rowsMul(head.r0, head.r1, head.r2, float4(E, 1));
        float3 rim = float3(p.x - E.x, (o.col.r - .5) * .020, o.col.b * .025);
        float3 edge = rowsMul(lid.r0, lid.r1, lid.r2, float4(rim + E, 1)) - ball;
        o.col = float3(mix(rim.y, dot(edge, y), o.col.g), dot(c - ball, y), 0);
        if (k.i[0] == k.i[3]) {      // the distant cap stays in the socket, the iris still turns
            Bone eye = B[s.ids.x + k.i[1]];
            o.rx = normalize(float3(eye.r0[0], eye.r1[0], eye.r2[0])); o.ry = normalize(float3(eye.r0[1], eye.r1[1], eye.r2[1]));
            o.ax = E + (c - ball) * float3x3(o.rx, o.ry, cross(o.rx, o.ry));
        }
    }
    // A small parting in a smile already lets light onto the incisors.
    if ((o.kind >> 4) == P_MOUTH && (o.kind & 15) != 1 && k.w[2] == 0 && k.w[3] == 0) {
        Bone a = B[s.ids.x + k.i[2]], j = B[s.ids.x + k.i[3]];
        float gap = length(rowsMul(a.r0, a.r1, a.r2, p) - rowsMul(j.r0, j.r1, j.r2, p));
        o.col.r *= Q[o.who].maps.w & 16 ? smoothstep(.00045, .0024, gap) : smoothstep(.0016, .0058, gap);
    }
    o.prv = F.prevNJ * float4(q, 1); if (s.ids.x == s.ids.y) o.prv.w = -1; o.pos = F.vp * float4(c, 1); return o;
}
/// tilts a normal by the slope of a height that was worked out in the picture
static inline float3 bumpBy(float3 n, float3 wp, float h, float k) { float3 px = dfdx(wp), py = dfdy(wp), a = cross(py, n), b = cross(n, px); float det = dot(px, a); float3 q = abs(det) * n - k * sign(det) * (dfdx(h) * a + dfdy(h) * b); return dot(q, q) > 1e-24 ? normalize(q) : n; }
static inline float ell(float2 p, float2 c, float2 r) { return length((p - c) / r); }
static inline float vn3(float3 p) { return mix(vnoise(p.xy + floor(p.z) * 17.3), vnoise(p.xy + floor(p.z) * 17.3 + 17.3), smoothstep(0., 1., fract(p.z))); }

/// a cloth made in code: `w` is a place on it in metres, across and along. Gives height, colour factor, second-colour share, gloss and sheen
struct Weave { float h, c, second, rough, sheen, amp; };
static Weave weave(uint k, float2 w, float fw) {
    Weave o; o.h = 0; o.c = 1; o.second = 0; o.rough = .82; o.sheen = .5; o.amp = 1; float near = 1 - smoothstep(.0006, .0022, fw), mid = 1 - smoothstep(.0025, .009, fw); float n = vnoise(w * 900), slow = vnoise(w * float2(60, 40));
    if (k == 0) { float f = vnoise(w * float2(420, 300)); o.h = (f * .5 + n * .3) * near; o.c = .90 + .14 * f * near + .10 * slow; o.sheen = .75; o.amp = .00035; }                                                           // felted wool
    else if (k == 1) { float t = fract((w.x + w.y) * 700); float s = vnoise(w * float2(900, 420)); float slub = vnoise(w * float2(1500, 26)), wash = fbm(w * float2(9, 5) + 3); o.h = abs(t - .5) * smoothstep(.0006, .0002, fw) * .6; o.c = (.80 + .16 * s * mid + .16 * slub * mid + .08 * slow) * (.86 + .28 * wash) * (1 + .22 * (abs(t - .5) - .25) * smoothstep(.0008, .0003, fw)); o.rough = .84; o.sheen = .22; o.amp = .0005; }   // twill, denim
    else if (k == 2) { float r = sin(w.x * 6.2832 / .0062), m2 = 1 - smoothstep(.0008, .0024, fw); o.h = (.5 + .5 * r) * m2; o.c = .86 + .14 * mix(.5, .5 + .5 * r, m2) + .06 * slow; o.sheen = .55; o.amp = .0016; }                                                       // ribbed knit
    else if (k == 3) { float2 q = w / float2(.0080, .0056); q.y += abs(fract(q.x) - .5) * 1.5; float2 f = fract(q) - .5; float d = 1 - smoothstep(.1, .52, length(f * float2(1.15, .8))), m3 = 1 - smoothstep(.0009, .0027, fw), rib = .5 + .5 * sin(w.x * 6.2832 / .064); o.h = d * m3 * .7 + rib * rib * 1.4 * mid; o.c = mix(.93, .80 + .22 * d, m3) * (.90 + .12 * rib) + .05 * slow; o.sheen = .7; o.amp = .0026; }   // thick knit
    else if (k == 4) { float f = fbm(w * float2(38, 60)); o.h = f * mid; o.c = .92 + .12 * f; o.rough = .58 + .06 * n; o.sheen = .1; o.amp = .0032; }                                                                           // light nylon
    else if (k == 5) { float f = vnoise(w * 260) * .5 + vnoise(w * 520) * .25, cr = fbm(w * float2(24, 48)); o.h = f * near * .35 + cr * mid; o.c = .85 + .25 * cr; o.rough = .44 + .16 * cr; o.sheen = 0; o.amp = .0022; }                    // leather
    else if (k == 6) { float2 q = fract(w / .046), a = abs(q - .5); float s = (smoothstep(.27, .25, a.x) + smoothstep(.27, .25, a.y)) * .42 + max(smoothstep(.475, .485, a.x), smoothstep(.475, .485, a.y)) * .35; float t = fract((w.x + w.y) * 420); o.second = saturate(s); o.h = abs(t - .5) * smoothstep(.0009, .0003, fw); o.c = .94 + .08 * n * near; o.sheen = .55; o.amp = .0005; }   // check
    else if (k == 7) { float s = fract(w.y / .030); o.second = smoothstep(.0, .03, s) * smoothstep(.40, .37, s); o.h = n * near; o.c = .94 + .08 * slow; o.sheen = .2; o.amp = .0004; }                                       // sailor stripes
    else if (k == 8) { float c = floor(w.x / .0085); float t = fract((w.y + (fmod(abs(c), 2.) < 1 ? 1 : -1) * w.x) / .0042), m8 = 1 - smoothstep(.0008, .0020, fw); o.second = mix(.36 + .022 * (fmod(abs(c), 2.) < 1 ? 1 : -1) * mid, smoothstep(.36, .64, t) * .62, m8) * .28; o.h = abs(t - .5) * near; o.c = .88 + .22 * n * near; o.sheen = .7; o.amp = .0006; }   // herringbone
    else if (k == 9) { float r = abs(fract(w.x / .0030) - .5) * 2, m9 = 1 - smoothstep(.0004, .0012, fw); o.h = r * m9; o.c = .78 + .24 * mix(.5, r, m9) + .10 * slow; o.sheen = .8; o.amp = .0006; }                                                            // corduroy
    else if (k == 11) { float f = vnoise(w * float2(300, 420)) * .6 + vnoise(w * 130) * .7; o.h = f * mid; o.c = .74 + .40 * f; o.sheen = .9; o.amp = .0040; }                                                                 // fleece, sheepskin
    else if (k == 12) { float2 q = fract(w / .034) - .5; o.second = smoothstep(.20, .17, length(q)); o.h = n * near; o.sheen = .1; o.rough = .62; o.amp = .0003; }                                                            // spots
    else if (k == 13) { float2 q = w / .038, id = floor(q); q = fract(q) - .5 - (float2(hash2(id), hash2(id + 7)) - .5) * .45; float a = atan2(q.y, q.x) + hash2(id + 3) * 6, r = length(q) / (.16 + .12 * hash2(id + 5)), fl = smoothstep(1.05, .92, r / (.72 + .28 * cos(a * 5))); o.second = fl * smoothstep(.20, .28, r); o.c = .95 + .06 * slow - .35 * smoothstep(.30, .20, r); o.h = n * near; o.sheen = .1; o.rough = .60; o.amp = .0003; }          // small flowers
    else if (k >= 14) { float a = abs(w.x), st = smoothstep(.00055, .00025, abs(a - .0032)), d = fract(w.y / .0034), g = exp(-(a * a) / (.0012 * .0012)), t = st * smoothstep(0., .12, d) * smoothstep(.80, .66, d), pk = vnoise(float2(w.y * 150, w.x * 90)), side = smoothstep(.0055, .0030, a); o.h = (t * .35 - g * 1.1 + pk * .9 * side) * mid; o.c = (1 - .42 * g * mix(.55, 1., near)) * (.95 + .07 * pk + .04 * slow) * mix(1., .96, side); o.second = k == 15 ? .110 : t * near; o.sheen = .4; o.amp = .0011; }       // a seam: a groove in the same cloth, drawn up into small puckers on both sides, and two lines of thread. 15: the same on a herringbone, whose light threads it shares
    else { float f = vnoise(w * float2(620, 1900)), g = vnoise(w * float2(1500, 480) + 9), rib = abs(fract(w.x / .0016) - .5) * 2, m0 = 1 - smoothstep(.0003, .0009, fw); o.h = (rib * m0 + f * .5) * near; o.c = .84 + .10 * slow + (.10 * f + .12 * g) * mix(.5, 1., near) + .05 * rib * m0; o.sheen = .45; o.rough = .88; o.amp = .0005; }                                                                                                                            // plain jersey
    return o;
}
/// long soft folds that hang in a cloth, as a height in metres
static inline float creases(float2 w, float seed) { float2 q = w * float2(8.5, 1.5) + seed * 7; q.x += vnoise(w * float2(2.6, 3.1) + seed) * 1.3; float a = vnoise(q); return a * a * (3 - 2 * a) * .0062; }

/// folds round one bent joint: a few long ones that meet on its inside and spread out towards the outside. `t` along the limb from the joint, `s` 0 on the inside, 1 on the outside. Their depth grows with their width, so none is sharper than cloth can be
static inline float fan(float t, float s, float seed) { float w = .020 + .050 * s, at = abs(t) + w, f = 1.9 * t / at + (vnoise(float2(s * 2.3 + seed, t * 9 + seed)) - .5) * .9 + seed, wide = at * at / (1.9 * w), e = t / .085; return (.5 + .5 * cos(6.2832 * f)) * min(wide, .045) * .15 * exp(-e * e) * (.45 + .75 * vnoise(float2(f * .7 + 3, s * 1.7 + seed))); }
/// every fold of a bent body, by a place on the resting one: elbows, armpits, knees, the crease of the hip
static inline float folds(float3 o, float seed) {
    float x = abs(o.x), side = o.x > 0 ? 3.7 : 0.; seed += side;
    if (o.y > .98 || x > .26) { float al = x * .73 - o.y * .68 + .547; if (al > -.115) return fan(al, saturate(.5 - (o.z + .035) * 9), seed); float2 d = float2(x - .150, o.y - 1.315); float r = length(d), a = atan2(d.y, d.x); return (.5 + .5 * cos(a * 5 + seed + (vnoise(float2(r * 14, a + 5) + seed) - .5) * 2.2)) * min(r, .11) * .085 * smoothstep(.16, .06, r); }
    if (o.y > .70) return fan(o.y - .915, saturate(.5 - (o.z - .02) * 6), seed); return fan(o.y - .50, saturate(.5 + (o.z + .010) * 9), seed); }
static inline float3 foldBy(float3 n, float3 o, float3 rx, float3 ry, float k, float seed) { float3 rz = cross(rx, ry); const float e = .003; float h = folds(o, seed); float3 g = float3(folds(o + float3(e, 0, 0), seed) - h, folds(o + float3(0, e, 0), seed) - h, folds(o + float3(0, 0, e), seed) - h) / e * k; g *= min(1., .75 / max(length(g), 1e-4)); float3 w = rx * g.x + ry * g.y + rz * g.z; return normalize(n - (w - n * dot(w, n))); }

/// a head picture at low resolution, for HeadMaps.swift
kernel void headRead(texture2d<float> t [[texture(0)]], device float4* o [[buffer(0)]], uint2 g [[thread_position_in_grid]]) { o[g.y * 256 + g.x] = t.sample(sLin, (float2(g) + .5) / 256, level(log2(float(t.get_width()) / 256))); }
struct PS { float3 alb, n; float rough, x, y, ao; uint ty; };
/// an eye. x: iris, y: how much light the lids let through. The ball turns under lids that stay where they are, so their shade is measured in the head's own directions
static void eyeAt(thread PS& s, PVO in, constant Frame& F, device const Person& P) {
    float4 E = (in.kind >> 0 & 15) ? P.eyeL : P.eyeR; float3 rz = cross(in.rx, in.ry), d = normalize(in.ax - E.xyz), w = normalize(F.cam.xyz - in.wp), v = float3(dot(w, in.rx), dot(w, in.ry), dot(w, rz));
    float3 ax = normalize(float3(E.x > 0 ? .070 : -.070, .012, 1)); float R = .0061 / E.w; float2 q = d.xy / max(d.z, .2) - ax.xy / ax.z; float near = 1 - smoothstep(1.2, 4., length(in.wp - F.cam.xyz));
    float r0 = length(q) / R; float3 bn = normalize(d + (d - ax * dot(d, ax)) * .55 * smoothstep(1.25, .8, r0));                       // the cornea bulges
    float2 lens = -v.xy / max(v.z, .35) * .16 * smoothstep(1.05, .6, r0) * R; float2 k = q + lens; float r = length(k) / R, a = atan2(k.y, k.x);   // and the iris lies behind it
    float pup = mix(.30, .50, F.env.x), sd = E.x * 90 + in.who * 1.7, fib = mix(.5, vnoise(float2(a * 9 + sd, r * 2.2)) * .5 + vnoise(float2(a * 25 + sd, r * 3 + 9)) * .5, .4 + .6 * near), crown = smoothstep(pup, pup + .06, r) * smoothstep(pup + .30, pup + .12, r + (fib - .5) * .25);
    float3 ir = mix(float3(lum(P.iris.rgb)), P.iris.rgb, .78) * (.50 + 1.0 * fib * fib + .25 * fib); ir = mix(ir, ir * float3(1.45, 1.0, .62), crown * .55); ir *= 1 + .55 * clamp(-k.y / R, -.6, 1.) * smoothstep(1., .5, r);      /* the cornea gathers the light of the sky on the lower half */ ir *= mix(1., .22, smoothstep(.74, 1.02, r + (vnoise(float2(a * 4 + sd, 3)) - .5) * .10)); ir = mix(float3(.0022, .0018, .0016), ir, smoothstep(pup - .025, pup + .035, r));
    float ve = vnoise(float2(a * 9 + sd, r * 1.1)) * vnoise(float2(a * 31, r * 3 + sd)), dk = smoothstep(.22, .05, lum(P.skin.rgb)), old = P.face.y, side = d.x * sign(E.x) * E.w / P.iris.w;
    float3 sc = mix(float3(.385, .350, .328), float3(.285, .238, .198), max(dk, old * .7)); sc *= mix(float3(1), float3(1.0, .83, .77), smoothstep(1.3, 2.6, abs(q.x) / R) * .65); sc *= mix(float3(1), float3(1.0, .50, .42), smoothstep(.34, .60, ve) * smoothstep(1.1, 2.2, r) * .6 * near); sc = mix(sc, float3(.35, .235, .213), smoothstep(-.010, -.012, side)); sc *= .72;
    float iris = smoothstep(1.06, .95, r); s.alb = mix(sc, ir, iris);
    // Shade once, in direct and ambient light alike. Keep some sky even at the outer corner.
    float up = in.col.g / .0062, gap = smoothstep(-.0012, .0055, in.col.r - in.col.g);
    float open = mix(.70, 1., smoothstep(.0148, .0050, abs(side))) * mix(.78, 1., smoothstep(-1.05, -.62, up));
    s.ao = mix(.46, 1., gap * open * mix(.75, 1., in.ao));
    bn = normalize(bn + float3(0, .12 * smoothstep(-.55, -.78, up), 0));
    s.n = normalize(in.rx * bn.x + in.ry * bn.y + rz * bn.z); s.rough = .50; s.x = iris; s.y = s.ao; s.ty = 11;
}
/// how much of a place is taken from the other half of the face, because hair or its shade hid this one. The same as HeadMaps.turn
static float turned(float2 uv, uint k) { if (k == 0) return 0; float s = k == 1 ? uv.x - .5 : .5 - uv.x; return smoothstep(0., .035, s) * (1 - smoothstep(.256, .278, uv.y - max(s - .10, 0.) * .9)); }
/// white hair among coloured: `g` the share of white in what this dot of the picture shows, `h` 0...1 how light this strand is among the white ones
static inline float3 silver(float3 c, float g, float h) { c = mix(c, dot(c, float3(.32, .56, .12)) * float3(1.10, 1., .84), saturate(g * 2.6) * .92) /* or red hair with white in it is pink */; float3 q = mix(sqrt(max(c, 0.)), float3(.745, .728, .705) * (.82 + .24 * h), g); return q * q; }
/// drops of rain on skin, leather and hats: at most one in each little cube of the resting body. The way out of the drop, and how much of it is here
static float4 beads(float3 o, float n, float few) { float3 p = o * n, c = floor(p), f = p - c - .5; float h = hash1(dot(c, float3(1.713, 13.17, 71.39))); if (h < few) return 0; float a = fract(h * 91.7), r = .13 + .20 * a * a; f -= (float3(fract(h * 37.1), fract(h * 53.9), fract(h * 71.3)) - .5) * (1 - 2 * r); float d = length(f) / r; return d < 1 ? float4(f / r, smoothstep(1., .75, d)) : float4(0); }
static PS personSurface(PVO in, bool front, constant Frame& F, constant Material* M, device const Tex& T, device const Person& P, thread float& alpha) {
    PS s; s.x = 0; s.y = 0; s.ao = in.ao; s.ty = 13; alpha = 1; uint kind = in.kind >> 4, sub = in.kind & 15; Material m = M[in.mat]; float3 n = normalize(in.n); float dist = length(in.wp - F.cam.xyz); float2 uv = in.uv, gx = dfdx(uv) * F.out.z, gy = dfdy(uv) * F.out.z;
    if (kind == P_EYE) { eyeAt(s, in, F, P); return s; }
    if (kind == P_LASH && sub == 5) kind = P_FACE;      // distant lid backing uses the scanned skin
    if (kind == P_LASH && sub >= 2) {
        s.n = n;
        if (sub == 3) {
            float upper = in.col.r, wet = smoothstep(.0, .42, (uv.y - 1.) / max(in.col.g, .01) + 1.);
            float3 flesh = P.skin.rgb * float3(.60, .50, .48);      // it looks up into the sky: as light as the skin it would be a white line
            s.alb = mix(flesh, P.skin.rgb * float3(.66, .44, .41), uv.x * wet);
            s.rough = mix(.50, mix(.16, .36, upper), wet); s.ty = 10; s.ao = mix(.62, .45, upper); s.x = .04; return s;
        }
        if (sub == 2) {
            // One taper per triangle. Bend the shaft toward the arch and lose the fine end gradually.
            float t = uv.y, x = abs(uv.x - (.50 - smoothstep(0., .72, t)) * (1 - t)), r = .47 * (1 - t);
            float aa = clamp(.5 * fwidth(uv.x), .025, .52);
            alpha = saturate((r + aa - x) / (2 * aa)) * (1 - smoothstep(.40, 1., t)) * (1 - smoothstep(3.5, 9., dist));
            s.alb = in.col; s.ao = .83; s.rough = .65;
        } else {
            alpha = lashPaint * mix(.53, .96, uv.y) * (1 - smoothstep(3.5, 9., dist));
            s.alb = mix(P.hair.rgb * .38, float3(.019, .010, .008), .72); s.ao = .45; s.rough = .72;
        }
        return s;
    }
    float4 a = T.t[m.alb].sample(sRep, uv, gradient2d(gx, gy));
    if (kind == P_LASH) { alpha = step(.4, a.a); s.alb = mix(P.hair.rgb * .5, float3(.026, .016, .011), .7); s.n = n; s.rough = .80; s.ao = .30; return s; }
    float4 nm = T.t[m.nrm].sample(sRep, uv, gradient2d(gx, gy)); float2 bump = nm.xy * 2 - 1; float3x3 fr = cotFrame(n, in.wp, uv); float3 o = in.ax; float near = 1 - smoothstep(1.6, 5., dist);
    if (kind == P_FACE || kind == P_HAND || kind == P_MOUTH) {
        s.ty = 10; float3 ra = a.rgb * (kind == P_FACE ? P.headA.rgb : P.body.rgb); if (kind == P_HAND && sub == 2) { ra = mix(ra * in.col * 2, float3(.90), .65); in.col = 0; } float ro = nm.z; if (kind == P_HAND && sub == 3) { ra = in.col; bump = 0; ro = .42; in.col = float3(0, .05, 0); } s.x = in.col.g; float corner = 0, gl = 0, hair = 0, scalp = 0, brow0 = 0, fur = 0;      // the last two: how much of a brow or a beard covers the skin, which then neither shines nor sees the sky
        // see Complexion.swift: blood, oil, openness, ring or beard; and sixteen millimetres of pores
        float4 zn = kind == P_FACE ? T.t[P.maps.w >> 8 & 4095].sample(sLin, uv) : float4(sub == 2 ? .12 : .08 + .40 * in.bend, .15, 1, 0); float fair = kind == P_FACE ? smoothstep(.41, .49, P.skin.r) : 0.;
        float2 per = kind == P_FACE ? float2(26.25, 32.5) * (1 + .23 * fair * step(P.face.x, 0.)) : float2(60); float4 po = T.t[P.maps.w >> 20].sample(sRep, uv * per, gradient2d(gx * per, gy * per)); float dk = smoothstep(.24, .06, lum(P.skin.rgb)), ring = 0;
        float fold = kind == P_FACE ? in.col.r : 0;
        float lp = 0, sheltered = 0, detail = 1 - smoothstep(.85, 3., dist);
        if (kind == P_FACE) {
            float tn = turned(uv, P.maps.w & 3); if (tn > .01) { float2 w = float2(1 - uv.x, uv.y); ra = mix(ra, T.t[m.alb].sample(sRep, w, gradient2d(gx, gy)).rgb * P.headA.rgb, tn); float4 q = T.t[m.nrm].sample(sRep, w, gradient2d(gx, gy)); bump = mix(bump, (q.xy * 2 - 1) * float2(-1, 1), tn); ro = mix(ro, q.z, tn); }
            int sc = int(P.body.w); float4 sk = T.t[P.maps.x].sample(sLin, uv); float2 dq = float2(abs(uv.x - .5), uv.y); float dl = smoothstep(1.05, .60, ell(dq, float2(0, .312), float2(.044, .040))), lv = mix(4., 2.3, dl); /* beside the nose the photograph has a shade of its own that would be drawn twice */ float3 low = T.t[P.maps.x].sample(sLin, uv, level(lv)).rgb * 2; float hide = sc == 4 ? 0. : sk.a; ra = mix(ra, sk.rgb * 2, hide); bump *= 1 - hide; ro = mix(ro, .34, hide);      // where the scan had hair: skin filled in from around it
            float ln = T.t[P.maps.z].sample(sLin, uv).r + P.tune.x, same = .62 + .30 * max(dk, sc == 0 || sc == 5 || sc == 3 ? smoothstep(-.050, -.012, ln) : 0.); /* how far the colour of the photograph is evened out */ float fm = smoothstep(1., .72, ell(uv, float2(.5, .32), float2(.158, .178))), wB = fm * P.headB.w * smoothstep(.178, .238, uv.y - .25 * max(abs(uv.x - .5) - .04, 0.)); if (wB > .01) { float4 k2 = T.t[P.maps.y].sample(sLin, uv); float3 rb = T.t[P.tex.x].sample(sRep, uv, gradient2d(gx, gy)).rgb; float4 nb = T.t[P.tex.y].sample(sRep, uv, gradient2d(gx, gy)); float t2 = turned(uv, P.maps.w >> 2 & 3); if (t2 > .01) { float2 w = float2(1 - uv.x, uv.y); rb = mix(rb, T.t[P.tex.x].sample(sRep, w, gradient2d(gx, gy)).rgb, t2); float4 q = T.t[P.tex.y].sample(sRep, w, gradient2d(gx, gy)); q.x = 1 - q.x; nb = mix(nb, q, t2); } rb = mix(rb * P.headB.rgb, k2.rgb * 2, k2.a); ra = mix(ra, rb, wB); bump = mix(bump, (nb.xy * 2 - 1) * (1 - k2.a), wB); ro = mix(ro, mix(nb.z, .34, k2.a), wB); low = mix(low, T.t[P.maps.y].sample(sLin, uv, level(lv)).rgb * 2, wB); }
            if (fold > 0) {
                // Match the broad colour above the crease. Keep the fine paint from the moving lid.
                float x = dq.x - .066, y = .260 + 6 * x * x;
                float2 base = float2(uv.x, y);
                float2 flip = float2(1 - uv.x, y);
                float3 tone = T.t[m.alb].sample(sLin, base, level(2)).rgb;
                if ((P.maps.w & 3) != 0) tone = mix(tone, T.t[m.alb].sample(sLin, flip, level(2)).rgb, turned(base, P.maps.w & 3));
                tone *= P.headA.rgb;
                if (wB > .01) {
                    float3 other = T.t[P.tex.x].sample(sLin, base, level(2)).rgb;
                    uint turn = P.maps.w >> 2 & 3;
                    if (turn != 0) other = mix(other, T.t[P.tex.x].sample(sLin, flip, level(2)).rgb, turned(base, turn));
                    tone = mix(tone, other * P.headB.rgb, wB);
                }
                // The women's scans have darker makeup at the lash line.
                ra = mix(ra, mix(tone, ra + (P.more.z > 0 ? .10 : .17), P.more.z > 0 ? .12 : .30), fold);
            }
            // Keep less of the local tint over the nose and cheeks. In deep shade remove the scan's colour cast as well.
            float cheek = smoothstep(1.1, .65, ell(dq, float2(.055, .343), float2(.101, .043)));
            float ear = smoothstep(1.20, .78, ell(dq, float2(.265, .358), float2(.046, .079)));
            sheltered = max(ear, smoothstep(.455, .515, uv.y + .14 * dq.x));
            s.x *= 1 - .50 * ear;
            low = mix(low, float3(lum(low)), .30 * cheek);
            float3 balance = pow(clamp(1 / max(low, .1), .55, 1.8), float3(mix(mix(same, .95, dl), 1., sheltered)));
            ra *= balance;
            // Keep the older photograph at the sockets, clear of the new creases.
            float old = P.face.y * fm * smoothstep(1., .55, ell(dq, float2(.070, .277), float2(.046, .039)));
            if (old > .01) {
                float3 rc = T.t[P.tex.z].sample(sRep, uv, gradient2d(gx, gy)).rgb;
                float4 nc = T.t[P.tex.w].sample(sRep, uv, gradient2d(gx, gy));
                bump += (nc.xy * 2 - 1) * old * 1.5;
                ra *= mix(1., clamp(lum(rc) / .345, .55, 1.25), old * .7);
            }
            ra = mix(ra, float3(.90), .55 * smoothstep(.53, .66, uv.y)); float L = lum(ra), brow = smoothstep(1.1, .7, min(ell(uv, float2(.425, .252), float2(.075, .028)), ell(uv, float2(.575, .252), float2(.075, .028)))) * (P.more.z > 0 ? smoothstep(.2645, .2575, uv.y) : smoothstep(.0060, -.0050, uv.y - mix(.2660, .2600, smoothstep(.036, .066, dq.x)))) * smoothstep(mix(.80, .70, P.hair.w), mix(.42, .36, P.hair.w), L);
            brow *= 1 - fold;
            { float sock = smoothstep(1.15, .70, ell(dq, float2(.072, .280), float2(.060, .042))) * (1 - brow) * mix(.30, 1., smoothstep(.70, 1.25, ell(dq, float2(.0745, .2835), float2(.040, .0150)))); ra = mix(ra, pow(max(ra, .004), float3(.66, .58, .58)), sock * .60); }      // the brown shade that the photographs have under the brows and round the eyes: brow and lids throw their own
            // the scalp: skin with a dot of hair colour for every root, which thin out over the last centimetre
            float2 q1 = float2(o.x + o.z * .7, o.y + o.z * .3); float nape = smoothstep(-.045, -.070, o.y - P.eyeL.y) * smoothstep(-.10, -.13, o.z - P.eyeL.z), in1 = smoothstep(mix(-.004, -.001, nape), mix(.015, .021, nape), ln + (vnoise(q1 * 170) - .5) * mix(.009, .002, nape) + (vnoise(q1 * 620) - .5) * .004); float dots = 1 - smoothstep(.7, 2.5, dist), rt = vnoise(float2(o.x + o.z * .6, o.y + o.z * .5) * 1250);
            if (sc != 0 && sc != 4) s.ao *= 1 - .20 * smoothstep(-.012, .002, ln); if (sc == 4) hair = smoothstep(0., .02, ln) * smoothstep(.70, .34, L); else if (in1 > .001) { float cov = sc == 0 ? .08 : (sc == 5 ? .90 : (sc == 3 ? .84 : .86)); if (sc == 1 || sc == 2) { float up = o.y - P.eyeL.y, patch = vnoise(q1 * 60) - .5; cov = mix(.42, .92, smoothstep(.002, .034, ln)) * mix(.52, 1., smoothstep(-.070, .045, up + patch * .012)) * (1 + .16 * patch); cov = mix(cov, max(cov, .80), .6 * smoothstep(.16, .04, lum(P.skin.rgb))); } if (sc == 2) cov *= mix(.72, 1., smoothstep(-.065, .015, o.y - P.eyeL.y)) /* cut shorter towards the ears and the neck */; float k = saturate(in1 * cov + (rt - .5) * 1.1 * dots * in1 * (sc == 0 ? .25 : (sc == 1 || sc == 2 ? mix(.6, .15, smoothstep(.004, .016, ln)) : 1.))); float3 hc = silver(P.hair.rgb * .92 + float3(.0080, .0064, .0058), P.hair.w, .3) * mix(.86, .96, P.hair.w); if (sc == 1 || sc == 2) hc *= mix(1., mix(.62, 1.02, rt), smoothstep(.006, .020, ln) * dots); { float3 to = max(hc / max(P.skin.rgb, .02), .012); ra = sc == 0 ? mix(ra * mix(1., .84, in1 * .15), to, k) : pow(max(ra, .01), float3(1 - k)) * pow(to, float3(k)); }      /* like a thin layer of dye: from skin through brown to the colour of the hair, never through grey */ if (sc != 0) scalp = k; if (sc == 1 || sc == 2) s.ao *= mix(1., .82, smoothstep(.004, .022, ln)); gl -= .06 * in1 * (sc == 0 ? 0. : 1.); }
            if (sc == 0 || sc == 3) { float top = smoothstep(-.01, .03, T.t[P.maps.z].sample(sLin, uv).r) * (sc == 0 ? 1. : 0.) + smoothstep(.17, .10, uv.y); top = saturate(top); ra *= 1 + top * (.13 * (vnoise(o.xz * 95 + o.y * 60) - .5) + .08 * (vnoise(o.xz * 230 + o.y * 170) - .5)); gl += .05 * top; }
            bool street = (P.maps.w & 16) != 0;
            if (street) {
                // Hair shadows cross the temple. Keep the warm skin wrap and the red penumbra from adding up there.
                s.y = smoothstep(.106, .138, dq.x) * smoothstep(.212, .166, dq.x) * smoothstep(.090, .034, abs(dq.y - .255));
                s.x *= 1 - s.y;
                zn.r *= 1 - .80 * s.y;
                ra = mix(ra, float3(lum(ra)), .55 * s.y * (1 - scalp));
                // Remove the photographed crease and its baked shadow together.
                corner = smoothstep(1.3, .45, ell(dq, float2(.048, .408), float2(.013, .014))) * (1 - smoothstep(.09, .37, P.face.y));
                zn.b = mix(zn.b, 1., corner);
                ra = mix(ra, max(ra, float3(.86, .80, .79)), .86 * corner);
                L = lum(ra);
                bump *= 1 - .85 * corner;
            }
            // The skin map fills in the lips. Take their mean from the actual photographs.
            float rim = 0;
            float3 px = dfdx(in.wp), py = dfdy(in.wp);
            if (street && dq.x < .055 && abs(dq.y - .407) < .027) {
                // Measure the blend along the stretched skin at constant u.
                float span = length(py * gx.x - px * gy.x) * F.out.z;
                float rate = abs(gx.x * gy.y - gx.y * gy.x) / max(span, 1.e-12);
                float x = dq.x / .0445, arch = x * x;
                float bow = .390 + .016 * arch - .002 * smoothstep(.012, 0., abs(dq.x - .012));
                float edge = min(dq.y - bow, .425 - .019 * arch - dq.y);
                float fade = dq.y < .405 ? clamp(.0014 * rate, .0015, .008) : clamp(.00125 * rate, .0018, .006);
                // On the women's chart the first row above the bow covers much more skin than the red below.
                if (P.more.z <= 0 && dq.y < bow) fade = clamp(.00345 * rate, .0015, .0047);
                rim = smoothstep(-fade, fade, edge) * smoothstep(.046, .041, dq.x);
                float dimple = smoothstep(1., 0., ell(dq, float2(.046, .406), float2(.007, .005)));
                zn.b *= 1 - .23 * dimple;
                bump *= 1 - .65 * smoothstep(2 * fade, 0., abs(edge)) * smoothstep(.048, .039, dq.x);
            } else if (!street) {
                float thin = dq.y > .36 ? in.bend : 0.;
                rim = smoothstep(1.10, .70, ell(dq, float2(0, .4075 - .0025 * thin), float2(.049, .0205 * (1 - thin))));
            }
            if (rim > 0) {
                float3 mean = T.t[m.alb].sample(sLin, uv, level(4)).rgb * P.headA.rgb;
                if (wB > .01) mean = mix(mean, T.t[P.tex.x].sample(sLin, uv, level(4)).rgb * P.headB.rgb, wB);
                float capped = min(L, min(lum(mean * balance), mix(1., .66, rim)));
                lp = street ? rim : rim * smoothstep(1., .80, capped);
                ra *= mix(1., capped / max(L, .001), lp);
                ra = mix(ra, mix(capped, .74, .45) * mix(float3(1.13, .72, .77), float3(1.04, .85, .92), dk), lp * .88);
                if (street) ra = mix(ra, mix(capped, .78, .40) * float3(1.02, .88, .91), lp * .62);
                ra = mix(ra, ra * P.lip.rgb, lp * P.lip.w);
                gl += (street ? .16 + .22 * P.lip.w : .40) * lp;
            }
            ring = zn.a * step(uv.y, .335) * (street ? .025 + .38 * hash1(P.tune.y * 1.93) + .53 * P.face.y : .05 + .25 * hash1(in.who * 1.93) + .45 * P.face.y);
            float jaw = zn.a * step(.335, uv.y), st = P.face.x * jaw; ra *= mix(float3(1), float3(.80, .85, .91), st * .55); ra = mix(ra, min(ra, P.hair.rgb * 1.5 / max(P.skin.rgb, .02) + .06), saturate(st * po.a * 1.5));      // a shaved beard: bluish under the skin, and a dot for every root
            if (P.headA.w > .01) { float2 d = float2(abs(uv.x - .5), uv.y); float mo = 1 - smoothstep(.75, 1.10, ell(d, float2(0, .379), float2(.056, .014))), bd = smoothstep(.352, .432, d.y + d.x * .30 + .10 * smoothstep(.165, .205, d.x) + (vnoise(uv * float2(46, 60) + 5) - .5) * .022) * smoothstep(.545, .470, d.y + d.x * .30) * (1 - smoothstep(.204, .236, d.x)) * (1 - .40 * smoothstep(.09, .19, d.x)); bd = max(mo, bd) * smoothstep(.90, 1.12, pow(d.x / .050, 1.35) + pow(abs(d.y - .407) / .0200, 1.35));
                float str = mix(.55, vnoise(float2(uv.x * 520, uv.y * 190)) * .6 + vnoise(uv * 90) * .5, mix(1., .38, near)) /* close by the hairs themselves are there, this is only the skin under them */; float k = saturate(bd * P.headA.w * 1.35 - (1 - bd) * str * .6) * mix(.60, .92, smoothstep(3.5, 13., dist)); float gb = saturate(P.hair.w * 1.25) * mix(.72, .60 + .24 * vnoise(float2(uv.x * 700, uv.y * 260) + 40), near); float3 bc = mix(P.hair.rgb * (.7 + .7 * str), float3(.40, .385, .365) * (.6 + .6 * str), gb), to = max(bc / max(P.skin.rgb, .02), .012); ra = mix(pow(max(ra, .01), float3(1 - k)) * pow(to, float3(k)), mix(ra, to, k), P.hair.w); bump *= 1 - k * .4; gl -= .30 * k; fur = k; }
            // The photograph carries its own dark brow. Lift that ink too while the individual hairs are visible.
            float paint = mix(browPaint, 1., smoothstep(3.5, 9., dist));
            ra = mix(ra, max(ra, float3(.77, .70, .67)), brow * (1 - paint));
            bump *= 1 - brow * (1 - paint);
            brow0 = brow * paint; gl -= .25 * brow0; if (hair > .01 || brow > .01) { float3 hc = P.hair.rgb * mix(.35, 1.4, saturate(L * 1.3)) + P.skin.rgb * .10 * brow; float gs = vnoise(float2(uv.x * 620, uv.y * 70)) * .6 + vnoise(uv * float2(150, 40)) * .4; hc *= .75 + .5 * gs; hc = mix(hc, float3(.34, .33, .32) * (.6 + .7 * gs), P.hair.w * mix(1., smoothstep(.75, .35, gs), .35) * (1 - brow)); float2 bq = float2(abs(uv.x - .5), uv.y); float str2 = vnoise(float2(dot(bq, float2(.88, -.47)) * 95, dot(bq, float2(.47, .88)) * 760)) * .7 + vnoise(float2(dot(bq, float2(.94, -.34)) * 130 + 7, dot(bq, float2(.34, .94)) * 1250)) * .3; float one = mix(.55, smoothstep(.30, .66, str2), near); hc *= mix(1., .80 + .5 * str2, brow); if (brow > .01 && P.hair.w > .05) {      /* an old brow: single hairs, some white and some still dark, on skin that shows between them */ float who = vnoise(float2(dot(bq, float2(.88, -.47)) * 60 + 9, dot(bq, float2(.47, .88)) * 1700)), wh = smoothstep(.10, -.10, who - mix(.15, .75, P.hair.w)); float3 old = mix(P.hair.rgb * .55 + .012, float3(.34, .31, .28), mix(P.hair.w * .7, wh, near * .7)); hc = mix(hc, old, saturate(P.hair.w * 1.6)); }
                ra = mix(ra, hc / max(P.skin.rgb, .02), max(hair, brow0 * mix(mix(.24, .10, P.hair.w), mix(.84, .72, P.hair.w), one))); }
        }
        // blood takes green and blue out of the skin, unevenly; dark skin hides most of it. Where a joint bends, dark skin is darker still
        float4 ln4 = float4(.502, .502, 1, .5); float furr = 0;
        if (near > 0 && kind == P_FACE) {
            ln4 = T.t[uint(P.tune.w)].sample(sLin, uv, gradient2d(gx, gy));
            float strength = near * (1 - fur);
            furr = 1.15 * P.face.y * strength * (1 - corner);
            // The same map has a spare strip below the neck for the permanent ridges.
            float a = abs(uv.x - .5);
            // The existing age map has four fine lines at each outer canthus.
            float crow = smoothstep(.095, .111, a) * smoothstep(.165, .14, a) * smoothstep(.043, .02, abs(uv.y - .287));
            furr += crow * in.bend * strength * (.68 - .35 * P.face.y);
            if (uv.y > .28 && uv.y < .444 && (a < .065 || (a > .20 && a < .32))) {
                float2 rim = T.t[uint(P.tune.w)].sample(sLin, uv + float2(.125, .546875), gradient2d(gx, gy)).xy;
                // Soften the scanned ridge where the colour blends into the skin.
                float ridge = a < .065 ? smoothstep(.374, .389, uv.y) * ((P.maps.w & 16) ? 1. : saturate(3.3 * in.bend)) : 0.;
                bump += (rim * 2 - 1.004) * strength * (1.1 / 1.15) * (1 - .68 * ridge);
                // Fine creases above the lip change the normal only.
                if (a < .055 && uv.y > .374 && uv.y < .402) ln4.b = 1;
            }
        }
        float mott = vnoise(o.xy * 55 + o.z * 40), slow = vnoise(o.xy * 21 - o.z * 17 + in.who); float blood = zn.r * (.45 + .9 * P.face.z) * (.55 + .9 * slow) + (slow - .5) * .16 + (mott - .5) * .12 + (ln4.a - .5) * near * (.30 + 1.1 * zn.r) + .085 * (1 - dk); blood *= 1 - .75 * sheltered; s.alb = P.skin.rgb * pow(max(ra, .004), float3(P.skin.w)) * (.97 + .07 * mott) * exp(-blood * mix(float3(.02, .62, .50), float3(.22, .42, .34), dk)) * (1 - ring * mix(float3(.25, .28, .19), float3(.35), dk)) * (1 + (ln4.a - .5) * .16 * near) * (1 - .55 * (1 - ln4.b) * min(furr, 1.));
        if (near > 0 && kind != P_MOUTH) { float me = in.who * 7.31, fr = smoothstep(.62, .9, hash1(me)) * (1 - dk) * smoothstep(.2, .35, lum(P.skin.rgb)); float2 mq = kind == P_FACE ? uv * float2(.42, .52) : uv * .9;
            bool individual = kind == P_FACE && (P.maps.w & 16) != 0;
            if (individual) {
                me = P.tune.y * 4.71;
                fr = smoothstep(.53, .96, hash1(me)) * (1.12 - .78 * dk) * (1 - .32 * P.face.y);
            }
            // freckles on some fair faces, spots of age on old ones, and a few moles on everybody
            if (max(fr, P.face.y) > .05) { float big = smoothstep(.3, .6, P.face.y), sp = vnoise(mq * mix(760., 330., big) + me) * .60 + vnoise(mq * mix(1500., 800., big) - me) * .40; float much = fr * saturate(.15 + 1.6 * zn.r + .4 * zn.g) + P.face.y * .5; s.alb *= mix(float3(1), float3(.80, .66, .55), saturate(much) * .75 * smoothstep(.62, .78, sp + .10 * (slow - .5)) * near); }
            if (kind == P_FACE) for (int i = 0; i < 2; i++) { float2 h = float2(hash1(me + i * 3.7 + 1), hash1(me + i * 5.3 + 2)); float2 c = float2(.35 + .30 * h.x, .30 + .24 * h.y); float e = length((uv - c) * float2(.42, .52)), rr = .0004 + .0007 * hash1(me + i * 9.1); float amount = individual ? smoothstep(.12, .75, h.y + .23 * P.face.y) : 1.; s.alb *= mix(float3(1), float3(.55, .42, .37), smoothstep(rr * 1.5, rr * .5, e) * near * amount); } }
        if (kind == P_MOUTH) {
            // Both bows in the photograph and the separate upper teeth recede into the same shadow.
            float lu = lum(a.rgb), tv = (uv.y - .809) / .066, tq = tv * tv;
            float wh = sub == 1 ? 0. : max(smoothstep(.0085, .0125, uv.x - .020 * tq) * smoothstep(.044, .038, uv.x - .020 * tq),
                smoothstep(.140, .134, uv.x + .020 * tq) * smoothstep(.100, .107, uv.x + .020 * tq)) * smoothstep(1.25, 1.1, abs(tv)) * smoothstep(.05, .13, lu);
            float depth = smoothstep(.005, .026, P.eyeL.z + (P.more.z <= 0 ? .030 : .038) - o.z);
            float3 enamel = float3(.58, .52, .44) * mix(.86, .36, depth) * float3(1., .98, .93);
            if (sub == 2) { wh = 1 - in.col.g; s.alb = mix(float3(.19, .054, .045), enamel, wh) * in.col.r; }
            else {
                s.alb = mix(a.rgb * float3(.62, .42, .38) + float3(.03, .006, .005), enamel * clamp(.58 + .72 * lu, .58, 1.), wh);
                if (sub == 0) s.alb *= mix(.10, 1., in.col.r);
            }
            // Where a separate arch is present, the old upper island is lining, including its photograph.
            if (sub == 0 && in.col.b > .5 && uv.x > min(.085, .099 - .020 * tq) && uv.x < .15 && abs(tv) < 1.35) {
                s.alb = float3(.055, .012, .011) * mix(.10, 1., in.col.r);
                wh = 0;
                bump = 0;
            }
            s.x = 0; s.ao = mix(.90 - .12 * wh, .12, depth); ro = 0; gl = mix(.10, .26, wh); bump *= .3;
            if (P.maps.w & 16) {
                // Light reflected from the lips reaches the lining under the incisors.
                s.alb = max(s.alb, float3(.110, .024, .021));
                s.ao = max(s.ao, mix(.48, .62, wh));
            }
        }
        // Oil and fine relief lose their sharp highlights together as the face recedes.
        float oily = saturate(zn.g * (.65 + .6 * hash1(in.who * 2.17))), rain = F.env.y * (1 - in.room.z) * saturate(.35 + n.y) * (kind == P_MOUTH ? 0. : 1.);
        if (kind != P_MOUTH) s.ao = pow(max(s.ao, .02), 1.1) * mix(1., zn.b, .85) * mix(1., ln4.b, .7 * min(furr, 1.)) * (1 - .45 * max(brow0, fur));
        if (fold > 0) {
            float x = abs(uv.x - .5) - .066, y = (uv.y - .266 - 8 * x * x) / .0022;
            s.ao = mix(s.ao, .94 - .11 * exp(-y * y), fold);
        }
        float gain = .11, floorR = .47, grain = kind == P_MOUTH ? 0. : 1., slope = 1;
        if (kind == P_FACE) {
            float shade = (.32 * (1 - s.ao) + .18 * sheltered * smoothstep(.90, .40, s.ao)) * (1 - .85 * dk);      /* dark skin without its colour looks like ash */
            s.alb = mix(s.alb, float3(lum(s.alb)), shade * (1 - max(max(hair, scalp), fur)) * (1 - lp));
            // Preserve the skin tone when limiting the brightest parts of a fair face.
            s.alb *= mix(1., .62 / max(.62, s.alb.r), fair);
            gain = mix(.11, .26 - .052 * fair, detail); floorR = mix(.47, mix(mix(.47, .36 + .052 * fair, oily), .34, lp), detail);
            float2 q = float2(abs(uv.x - .5), uv.y);
            float lid = smoothstep(.85, 1.22, ell(q, float2(.071, .283), float2(.052, .024)));
            grain = detail * (1 - lp) * lid * mix(.62, 1., smoothstep(1.2, .64, ell(q, float2(.033, .337), float2(.086, .052))));
            // Compare the area on the resting head with the area in the 16 mm tile. Leave the stubble at its original scale.
            float2 dx = dfdx(uv) * float2(.42, .52), dy = dfdy(uv) * float2(.42, .52);
            float3 x = dfdx(o), y = dfdy(o);
            if (grain > 0) {
                float inv = 1 / max(abs(dx.x * dy.y - dx.y * dy.x), 1e-12);
                float scale = sqrt(length(cross(x, y)) * inv), fine = smoothstep(1., 2., scale);
                float3 u = (x * dy.y - y * dx.y) * inv, v = (y * dx.x - x * dy.x) * inv;
                grain *= 1 - smoothstep(10., 26., dot(u, u) + dot(v, v));
                if (fine > 0 && grain > 0) {
                    float3 small = T.t[P.maps.w >> 20].sample(sRep, uv * per * 2, gradient2d(gx * per * 2, gy * per * 2)).rgb;
                    // Twice the frequency gives twice the slope for the same pit depth.
                    po.rgb = mix(po.rgb, float3(2 * small.xy - .502, small.z), fine);
                }
                slope = (1 + .26 * fair) / max(scale, .8);
            }
        }
        float pit = (1 - po.b) * grain;
        // The blue channel holds roughness. On the heads it clusters near .80.
        float dry = kind == P_FACE ? .57 + .18 * (ro - .80) : .60 - (ro - .30) * .22;
        s.rough = clamp(dry - gl * .55 - gain * oily + .06 * pit - .12 * rain, floorR, .78);
        if (kind == P_HAND) s.rough += .03;
        float2 g2 = bump * 1.15 + (po.xy * 2 - 1.004) * (grain * slope * poreDepth * (.42 + .06 * zn.g) * (1 - .6 * ring)) + (ln4.xy * 2 - 1.004) * furr * 1.1;
        g2 *= 1 - .92 * fold;
        n = normalize(fr * float3(g2.x, -g2.y, 1)); if (!all(isfinite(n))) n = normalize(in.n); s.alb *= mix(1., poreShade, pit * near);
        // the back of a hand: veins and sinews that stand out more with age, small folds across the joints
        if (kind == P_HAND && sub != 3 && near > 0) { float3 q = o - P.eyeL.xyz * float3(0, 1, 0), nr = cross(dfdx(o), dfdy(o)); nr *= sign(dot(nr.x * in.rx + nr.y * in.ry + nr.z * cross(in.rx, in.ry), n)) / max(length(nr), 1e-9); float sd = sign(o.x); float3 al = normalize(float3(sd * .62, -.78, 0)), ac = float3(0, 0, 1); float2 w = float2(dot(q, ac), dot(q, al)); float back = smoothstep(.05, .55, dot(nr, float3(sd * .72, .60, .30))) * near * (1 - smoothstep(.02, .30, in.bend));
            float2 h = w / float2(.060, .120) + hash1(in.who * 3.1); float4 ve = T.t[uint(P.tune.w)].sample(sLin, float2(0, .75) + clamp(fract(h), .004, .996) * .25, gradient2d(float2(dot(dfdx(o), ac), dot(dfdx(o), al)) / float2(.24, .48) * F.out.z, float2(dot(dfdy(o), ac), dot(dfdy(o), al)) / float2(.24, .48) * F.out.z));
            float amp = (.12 + .55 * P.face.y + (P.more.z > 0 ? .16 : 0.)) * back; float2 g = (ve.xy * 2 - 1.004) * amp; s.alb *= mix(float3(1), float3(.86, .93, .95), ve.z * saturate(amp * 1.6));
            float cr = in.bend * smoothstep(.03, .05, in.col.g) * smoothstep(.0007, .0002, length(dfdx(o))) * smoothstep(-.2, .4, dot(nr, float3(sd * .72, .60, .30))), ph = w.y * 3900 + 3 * ve.z + 90 * w.x; g.y += cos(ph) * .34 * cr; s.alb *= 1 - .16 * cr * smoothstep(-.2, -.9, sin(ph));
            float3 gw = (in.rx * al.x + in.ry * al.y) * g.y + cross(in.rx, in.ry) * g.x; n = normalize(n - (gw - n * dot(gw, n))); if (!all(isfinite(n))) n = normalize(in.n); }
        if (hair > .5) { s.ty = 12; s.rough = .60; float3 dn = normalize(-in.ry - n * dot(-in.ry, n) + in.rx * .02); float3x3 B = basis(n); s.x = fract(atan2(dot(dn, B[1]), dot(dn, B[0])) / PI + 1); s.y = .55; }
        else if (scalp > .55) { s.ty = 12; s.rough = .74; s.x = .5; s.y = int(P.body.w) == 5 || int(P.body.w) == 3 ? .85 : mix(.6, .95, smoothstep(.10, .40, lum(silver(P.hair.rgb, P.hair.w, .3)))); }
        s.n = n; return s; }
    if (kind == P_HARD) { s.alb = in.col; s.n = n; s.ty = 0; s.rough = sub == 0 ? .5 : (sub == 1 ? .28 : (sub == 2 ? .45 : .06)); s.x = sub == 1 || sub == 3 ? 1 : 0; if (sub == 3) s.alb = (in.col * 2.4 + .034) * (1 + 1.5 * smoothstep(.1, -1., uv.y)) /* tinted glass, paler towards the lower edge */; if (sub == 2) { float f = vnoise(uv * 300); s.n = bumpBy(n, in.wp, f, .0002 * near); s.rough += .1 * f; if (o.y < .05) { float g = smoothstep(.046, .004, o.y) * (.45 + .55 * vnoise(float2(o.x * 90 + in.who, o.z * 70))); s.alb = mix(s.alb, float3(.130, .115, .092), g * .62); s.ao *= mix(1., .45, smoothstep(.022, .002, o.y)); } } return s; }        // the rubber of a shoe is grey where it meets the street, and lies in its own shade there
    if (kind == P_CLOTH) {
        float4 w = P.wear[sub & 7]; float L = max(lum(a.rgb) * w.w, .015); int pat = int(P.face.w); L = mix(L, 1., smoothstep(.22, .60, lum(w.rgb)) * .35); if (sub < 2 && L < .80) { float x = abs(o.x), pit = smoothstep(.07, .12, x) * smoothstep(.98, 1.10, o.y) * smoothstep(1.47, 1.40, o.y) * smoothstep(.08, .28, lum(w.rgb)); L = mix(L, .80 - (.80 - L) * .22, pit); }  /* below the armpit the scan is black with its own shadow: with the arm away, that is a burn on a pale jacket */ if (pat >= 16 && sub == 0) L = mix(1., L, smoothstep(.85, 1.05, ell(uv, float2(.495, .548), float2(.078, .072)))); pat &= 15;
        if (pat > 0 && sub < 2) { float3 q = o; if (sub == 1 || abs(o.x) > .21) q.y = dot(o, float3(sign(o.x) * -.62, .78, 0)); float fw = length(fwidth(q)); Weave k = weave(uint(pat - 1), float2(o.x + o.z * .8, q.y), fw); w.rgb = mix(w.rgb, P.wear[7].rgb, k.second) * k.c; } s.alb = w.rgb * mix(L, sqrt(L), .15); s.rough = clamp(nm.z * m.rough * 2, .30, .95); n = normalize(fr * float3(bump.x * 1.45, -bump.y * 1.45, 1)); if (!all(isfinite(n))) n = normalize(in.n);
        if (sub == 2 && o.y < .17) s.alb = mix(s.alb, float3(.150, .135, .112), smoothstep(.17, .035, o.y) * (.10 + .30 * vnoise(float2(atan2(o.x, o.z) * 9 + in.who, o.y * 60))) * .8);        // hems pick up the dust of the street
        s.x = .45; if (near > 0) { float t = vnoise(float2(o.x + o.z, o.y) * 1100) + .7 * vnoise(float2(o.x - o.z, o.y) * float2(500, 1300)); n = bumpBy(n, in.wp, t, .00016 * near); s.alb *= 1 + (t - .85) * .16 * near; } s.n = n; }
    else { float2 w = uv; float fw = max(length(gx), length(gy)); Weave k = weave(sub, w, fw); float3 c2 = P.wear[7].rgb * P.wear[7].w; bool denim = (in.cut >> 5) == 5; if (sub == 14) c2 = denim && in.col.b > in.col.r ? float3(.27, .165, .075) : in.col * 1.22; s.alb = mix(in.col, c2, k.second) * k.c;       // the seams of a blue denim jacket have ochre thread
        float cr = creases(w, in.seed + in.who * .37), hang = smoothstep(.86, 1.04, o.y) * smoothstep(30., 10., dist);        // what hangs free below the waist has its folds sewn in
       
        // the slope of the weave along the cloth's own two directions, over at least a pixel: it cannot break up into dots the way a difference between pixels does
        if (fw < .011) { float e = max(fw * .8, .00022), kk = k.amp / e; float2 g = float2(weave(sub, w + float2(e, 0), fw).h - k.h, weave(sub, w + float2(0, e), fw).h - k.h) * kk; const float e2 = .004; g += float2(creases(w + float2(e2, 0), in.seed + in.who * .37) - cr, creases(w + float2(0, e2), in.seed + in.who * .37) - cr) / e2 * hang; g *= min(1., 1.1 / max(length(g), 1e-4)); float3 q = n - sign(dot(cross(dfdx(in.wp), dfdy(in.wp)), n)) * (fr[0] * g.x + fr[1] * g.y); if (all(isfinite(q))) n = normalize(q); }
        s.rough = mix(k.rough, min(k.rough + .08, .95), smoothstep(.0006, .004, fw)); s.x = k.sheen; s.n = n; }
    if ((in.cut & 31) == 3) {      // an apron: pressed into squares in the cupboard, and what the day has left on it. uv: metres from its middle, and below its strings
        float2 q = uv, c = float2(abs(q.x) < .29 ? q.x - round(q.x / .19) * .19 : 1, q.y > .01 ? q.y - .075 - round((q.y - .075) / .20) * .20 : 1) / .0045; float seed = in.who * 3.7, far = smoothstep(16., 5., dist); float2 g = -c * exp(-c * c) * .30 * far, sc = float2(.86, 1.05), at = float2(q.x * sc.x + .5 + in.who * .37, clamp(.40 + q.y * sc.y, .02, .97));
        float4 fm = T.t[uint(P.tune.z) + 12].sample(sRep, at, gradient2d(gx * sc, gy * sc)); g += (fm.xy - .502) * 4 * .62; s.ao *= 1 - .75 * (1 - fm.z); s.alb *= 1 - .14 * (1 - fm.z); float3 z = s.n - sign(dot(cross(dfdx(in.wp), dfdy(in.wp)), s.n)) * (fr[0] * g.x + fr[1] * g.y); if (all(isfinite(z))) s.n = normalize(z);
        uint soil = in.cut >> 5; if (soil) { const float3 inks[6] = { 0, float3(.60, .57, .52), float3(.30, .165, .055), float3(.13, .022, .014), float3(.105, .078, .050), float3(.150, .085, .042) }; float2 h = float2((abs(q.x) - .14) / .085, (q.y - .13) / .12); float hands = exp(-dot(h, h)), n1 = vnoise(q * 13 + seed), n2 = vnoise(q * 47 + seed * 1.7), sm = vnoise(q * float2(60, 14) + seed), low = smoothstep(-.35, .30, q.y);
            float m = smoothstep(.62, 1.35, hands * .55 + n1 * .55 + n2 * .20 + sm * .30 - (soil == 5 ? .22 : 0.)) * mix(.45, 1., low);
            float2 cell = q * 26 + seed, id = floor(cell); float h1 = hash2(id), h2 = hash2(id + 17.3), h3 = hash2(id + 41.7); float r = .05 + .26 * h3 * h3 * h3, drop = h1 > (soil == 5 ? .90 : .80) ? smoothstep(r, r * .55, length((fract(cell) - .5 - (float2(h2, h3) - .5) * .5) * float2(1, .8 + .3 * h2))) * low * (.4 + .6 * h2) * smoothstep(12., 4., dist) : 0;
            if (soil == 1) { float2 h3 = float2(q.x, q.y - .25) / float2(.17, .10); m = (.75 * hands + .40 * exp(-dot(h3, h3)) + .45 * smoothstep(.30, .46, q.y)) * (.25 + .75 * sm) * mix(.75, .35 + .9 * vnoise(q * float2(1100, 900)), smoothstep(5., 1.5, dist)); drop *= smoothstep(.55, .75, n1); }      // flour is a fine dust round the pocket, where hands are wiped, and along the hem
            float a = saturate(m * (soil == 1 ? .055 : (soil == 3 ? .60 : (soil == 5 ? .04 : .32))) + drop * (soil == 1 ? .06 : .45)); s.alb = mix(s.alb, inks[soil] * (.8 + .4 * n2), a); s.rough = min(s.rough + .1 * a, 1.); }
        s.alb *= .95 + .08 * vnoise(q * 6 + seed); }
    else if ((in.cut & 3) == 3) {       // the upper of a shoe: creases where the foot bends, dust over the sole. uv.x is the share of its length
        float t = uv.x, l = uv.y * 40 + in.who * 3.1, hi = smoothstep(.034, .056, o.y), k = 0; for (int i = 0; i < 4; i++) { float c = .575 + .042 * i + .010 * sin(uv.y * 55 + i * 2.1 + in.who), d = (t - c) / .0072; k += -d * exp(-d * d) * (.55 + .45 * sin(l + i * 1.7)); } float3 g = in.rx * 0 + fr[0] * (k * .62 * hi * smoothstep(14., 5., dist)); float3 q = s.n - sign(dot(cross(dfdx(in.wp), dfdy(in.wp)), s.n)) * g; if (all(isfinite(q))) s.n = normalize(q);
        float dirt = smoothstep(.060, .024, o.y + .012 * vnoise(o.xz * 90)) * (.5 + .6 * vnoise(float2(o.x + o.z, o.y) * 160)); s.alb = mix(s.alb, float3(.16, .14, .115), dirt * .34); s.rough = max(s.rough, .5 + .3 * dirt); }
    else if (in.cut & 3) {      // folds: tilt the cloth, keep light out of their valleys, and rub off what sticks out
        Fold f = foldAt(T, uint(P.tune.z), kind == P_CLOTH && sub == 2, in.cut, uint(P.tune.y), o, dfdx(o) * F.out.z, dfdy(o) * F.out.z, in.bend, P.more.z > 0); if (kind != P_CLOTH && o.y < 1.10) longFolds(f, o, in.who); float k = float(in.cut >> 2 & 7) / 5, worn = float(in.cut >> 5) / 7; float3 g = f.g * k, w = in.rx * g.x + in.ry * g.y + cross(in.rx, in.ry) * g.z; s.n = normalize(s.n - (w - s.n * dot(w, s.n)));
        // light: valleys lose the sky, not their colour; ridges are rubbed pale only where a cloth fades (denim, leather)
        float in1 = (1 - f.open) * min(k, 1.2), up = (f.out - .5) * 32 * k; float pale = smoothstep(.03, .35, lum(s.alb)); s.ao *= 1 - min(mix(1.45, 1.05, pale) * in1, mix(.85, .50, pale)) /* pale cloth lights its own folds */; s.alb *= 1 - mix(.22, .12, pale) * in1; s.alb = mix(s.alb, s.alb * 1.42 + .008, f.fade * worn * .60);
        if (worn > .01) { float th = vnoise(o.xy * float2(700, 240) + o.z * 300) * smoothstep(9., 2., dist) + .5 * smoothstep(2., 9., dist); s.alb = mix(s.alb, s.alb * 1.18 + .004, saturate(smoothstep(3., 9., up) * worn * (.35 + .9 * th))); } }
    // what a jacket, a coat or an apron hangs over lies in its shade: softly, over the width of a hand, and never black. Where a coat stands open in front and an apron behind, the sky gets in
    if (kind == P_CLOTH && sub == 2 && P.more.y > 0) { float d = P.more.y - o.y, side = o.z / max(length(o.xz), .02), bare = P.more.w > 0 ? smoothstep(.10, .60, side) * P.more.w : smoothstep(-.10, -.60, side) * -P.more.w; s.ao *= mix(mix(.60, 1., smoothstep(-.03, .13, d)), 1., bare); }
    return s;
}
/// rain, not on those who stand inside a shop
static void rained(thread PS& s, PVO in, constant Frame& F, float dist) {
    float3 o = in.ax; uint kind = in.kind >> 4, sub = in.kind & 15;
    float wet = F.env.y * (1 - in.room.z); if (wet > .01 && kind != P_EYE && kind != P_LASH && kind != P_MOUTH) { float3 wn = in.n; float up = saturate(wn.y * .9 + .42), px = 0, few = .62; bool skin = s.ty == 10;
        if (skin) { s.alb *= mix(1., .86, wet * up); s.rough = mix(s.rough, .28, wet * (.35 + .65 * up)); px = 165; few = .55; }
        else if (s.ty == 12) { s.alb *= mix(1., .55, wet); s.rough = mix(s.rough, .34, wet * .7); }
        else if (kind == P_HARD || (kind == P_MADE && sub == 5)) { s.rough = mix(s.rough, .22, wet * up * .7); s.alb *= mix(1., .8, wet * up); px = 170; few = .5; }
        else {      // cloth drinks it: shoulders, sleeves and hood first, and what splashes up from the pavement; the edge of the dark patch is as ragged as on real cloth
            float top = smoothstep(.95, 1.45, o.y), hem = smoothstep(.46, .05, o.y), rag = vn3((o + o.yzx * .6) * 12) * .62 + (dist < 7 ? vn3((o.zxy * .7 + o) * 45) * .38 : .19), m = smoothstep(.34, .62, max(up * (.34 + .78 * top), hem * .95) + (rag - .5) * .60);
            s.alb *= mix(1., mix(.74, .40, m), wet); s.rough = mix(s.rough, .56, wet * m * .7); s.x *= 1 - wet * (.35 + .5 * m); }
        if (px > 0 && dist < 5) { float4 b = beads(o, px, few); if (b.w > 0) { float3 w = in.rx * b.x + in.ry * b.y + cross(in.rx, in.ry) * b.z; float k = b.w * wet * saturate(up * 1.6) * smoothstep(5., 2., dist); s.n = normalize(s.n + w * .85 * k); s.rough = mix(s.rough, .16, k); s.alb *= 1 - (.10 + .34 * w.y) * k /* a drop is a lens: dark above, light below */; } } }
}
fragment GOut fsPerson(PVO in [[stage_in]], bool front [[front_facing]], constant Frame& F [[buffer(2)]], constant Material* M [[buffer(3)]], device const Tex& T [[buffer(6)]], device const Person* Q [[buffer(9)]]) {
    float al; if (!front && FC_CUT && (in.kind >> 4) == P_MADE) in.n = -in.n; PS s = personSurface(in, front, F, M, T, Q[in.who], al); if (F.env.y > .01) rained(s, in, F, length(in.wp - F.cam.xyz)); if (FC_CUT) { if (al < .06 + .88 * ign(in.pos.xy, F.idx.x)) discard_fragment(); }
    GOut o; o.alb = float4(saturate(s.alb), saturate(s.ao)); o.nrm = float4(octE(s.n) * .5 + .5, s.rough, s.x); o.mot = moved(in.pos.xy, in.prv, F); float3 shop = in.room.x > 0 ? shopLamp(in.room.y, F.expo.y) * s.alb * (in.room.x * (.70 + .42 * s.n.y) * saturate(s.ao)) : 0; o.emi = float4(shop, 1); if (in.room.x > .99) { s.ty = 14; s.x = s.y = 0; o.nrm.w = 0; }      // inside a shop some way off: the lamplight above is all there is, like the walls behind
    o.misc = float4(s.ty == 0 ? 1. / 255 : 0, s.y, 0, (float(s.ty) + .5) / 255 * 8); return o;
}

// ---- how a person takes light
struct PLit { float3 d, s; };
/// x and y are the two numbers a surface keeps for itself: skin (thinness, -), eye (iris, lid), hair (which way strands run, depth in the hair), cloth (fuzz, -)
static PLit personLit(int ty, float3 alb, float3 n, float3 v, float3 l, float rough, float x, float y) {
    PLit o; float nx = dot(n, l), nl = saturate(nx), nv = saturate(dot(n, v)) + 1e-4; float3 h = normalize(v + l); float nh = saturate(dot(n, h)), vh = saturate(dot(v, h));
    if (ty == 10) { float3 w = mix(float3(.150, .072, .045), float3(.085), y); float3 k = saturate((nx + w) / (1 + w)); k = mix(k, k * k, .30); o.d = alb * k / PI; float oil = smoothstep(.68, .47, rough), a = max(rough * rough * .52, .05), a2 = min(rough * rough * 1.5, 1.); o.s = (D_GGX(a * a, nh) * V_Smith(a, nv, nl) * mix(.08, .34, oil) + D_GGX(a2 * a2, nh) * V_Smith(a2, nv, nl) * .82) * F_Sch(float3(.028), vh) * nl; }
    else if (ty == 11) { float k = mix(saturate((nx + .35) / 1.35), saturate(nx * .45 + .55), x); o.d = alb * k * y / PI; float a = .010; o.s = D_GGX(a * a * 1.6, nh) * V_Smith(a, nv, nl) * F_Sch(float3(.028), vh) * nl * smoothstep(.12, .45, y); }
    else if (ty == 12) { float3x3 B = basis(n); float3 t = B[0] * cos(x * PI) + B[1] * sin(x * PI); if (t.y > 0) t = -t; float sh = (rough - .45) * .5; float t1 = dot(normalize(t + n * (.11 + sh)), h), t2 = dot(normalize(t + n * (-.17 + sh)), h); float matt = smoothstep(.60, .69, rough), e = mix(saturate(nx * .7 + .3), saturate(nx * .86 + .14), matt); float tl = dot(t, l), dk = sqrt(max(0., 1 - tl * tl));
        o.d = alb * mix(saturate(nx * .62 + .38), dk, .35) * e / PI * y; o.s = (.018 * pow(sqrt(max(0., 1 - t1 * t1)), 80.) * smoothstep(.62, .36, rough) + (alb * mix(.42, .85, smoothstep(.015, .10, lum(alb))) * mix(1., .50, smoothstep(.525, .540, rough)) + .0012) /* or black hair turns grey in the sun */ * pow(sqrt(max(0., 1 - t2 * t2)), 24.)) * e * y * (1 - .78 * matt); float3 lit = pow(max(alb, 1e-4), float3(.60)) * float3(1.12, .90, .66); float back = saturate(-dot(v, l)); o.s += lit * (pow(back, 6.) * 1.5 + back * .10) * (.12 + .88 * pow(saturate(1 - nv), 1.4)) /* nv can be a hair above 1, and the power of a negative number is a white dot */ * y * (1 - .6 * matt); }
    else { o.d = alb * mix(nl, saturate((nx + .12) / 1.12), x * .6) / PI; float a = max(rough * rough, .03); o.s = D_GGX(a * a, nh) * V_Smith(a, nv, nl) * F_Sch(float3(rough > .7 ? .014 : .035), vh) * nl; if (x > 0) { float sn = sqrt(max(0., 1 - nh * nh)); o.s += (alb * .55 + .0035) * x * 5.3 * pow(sn, 3.3) / (2 * PI) / (4 * (nl + nv - nl * nv) + .02) * nl; } }
    return o;
}
/// what hair mirrors of the sky and the street: not a patch as on a ball but two bands across the strands, one white towards the root and one in the colour of the hair towards the tip
static float3 hairSky(texture2d<float> env, float3 n, float3 v, float3 alb, float rough, float x, float y) {
    float3x3 B = basis(n); float3 t = B[0] * cos(x * PI) + B[1] * sin(x * PI); if (t.y > 0) t = -t; float matt = smoothstep(.60, .69, rough); float3 m = normalize(mix(n, v, .35)); m = normalize(m - t * dot(m, t) + n * .02); float3 r1 = reflect(-v, normalize(m + t * .10)), r2 = reflect(-v, normalize(m - t * .16));
    float3 a = env.sample(sLin, dirSky(r1), level(2.4)).rgb * smoothstep(-.25, .30, r1.y), b = env.sample(sLin, dirSky(r2), level(3.6)).rgb * smoothstep(-.35, .30, r2.y); return (a * .030 * smoothstep(.62, .36, rough) + b * (alb * .60 + .0022)) * y * (1 - .72 * matt); }
/// fine shadows that the shadow map is too coarse for: under a nose, a chin, a collar, a lock of hair
template<int N = 9> static float personShade(constant Frame& F, depth2d<float> dep, float3 p, float3 n, float3 l, float rot, int ty) {
    float len = ty == 11 ? .022 : .085; float3 o = p + n * (ty == 12 ? .012 : .0035); float4 a = F.vpNJ * float4(o, 1), b = F.vpNJ * float4(o + l * len, 1); float s = 1;
    for (int i = 0; i < N; i++) { float t = (i + rot) / N; t = t * mix(.5, 1., t); float4 q = mix(a, b, t); float2 u = q.xy / q.w * float2(.5, -.5) + .5; if (any(u < 0) || any(u > 1)) break; float z = dep.read(uint2(u * F.res.xy)); if (z <= 0) continue; float d = q.w - .12 / z; if (d > .0025 + .0012 * q.w && d < .06) { s = ty == 12 ? .55 : smoothstep(.75, 1., t) * .8; break; } }
    return s;
}
/// light that comes through ears, nostrils and fingers from behind
static float3 personGlow(constant Frame& F, depth2d_array<float> sm, float3 p, float3 n, float3 v, float3 l, float thin) {
    float b = saturate(dot(-n, l) * .75 + .25); if (b <= 0 || thin < .1) return 0; return float3(.90, .27, .13) * thin * b * (.35 + .65 * pow(saturate(-dot(v, l)), 2.)) * shadowFast(F, sm, p + l * .045) / PI * .27; }
/// skin in shade stays warm: light that got lost in a fold has passed through skin on its way
static float3 personOcc(int ty, float ao, float3 alb) { return ty == 10 ? pow(float3(max(ao, .02)), float3(.97, .99, 1.00)) : float3(ao); }
/// the filters make the bounced light the same all round a head. Most of it comes from above, some from the houses, least from the ground: that is what shows a face in the shade
static inline float personSky(float3 n) { return mix(.70, 1.38, smoothstep(-.95, .95, n.y)); }
/// at night the filters lose most of what lamps, windows and the wet road throw back at somebody standing before them: people would be black cut-outs. `night` and `wet` 0...1
constant float personFillFull = .80;       // keep the old lift on the lit side and in the distance
constant float personFillShade = .22;      // lower: the far cheek is darker
static inline float personFill(float3 n, float night, float wet, float lift = personFillFull) { return 1 + night * (lift + wet * (.75 - .55 * n.y)); }
/// at the edge of a shadow red light has travelled a little further under the skin than green and blue
static inline float3 personEdge(float s) { return pow(float3(s), float3(.74, .97, 1.05)); }
/// what skin and eyes mirror when no lamp or sun is in it: the sky where it stands above the roofs, below that the street, which is as bright as the light it sends. `irr` is that light, `occ` how much of the sky the place sees
static float3 personShine(int ty, texture2d<float> env, float3 irr, float occ, float3 n, float3 v, float rough, float ao, float lid) {
    float nv = max(dot(n, v), 0.); float3 r = reflect(-v, n);
    if (ty == 11) {
        float3 q = normalize(cross(v, float3(0, 1, 0))); float a = dot(r, q) - .10;
        float up = smoothstep(.04, .27, r.y) * smoothstep(.74, .48, r.y) * max(smoothstep(.49, .21, abs(a)) * smoothstep(.0, .085, abs(a + .04)), .30 * smoothstep(1., .5, abs(a)));
        float3 sky = env.sample(sLin, dirSky(normalize(float3(r.x, max(r.y, .3), r.z))), level(1.5)).rgb * mix(occ, 1., .6);
        return (sky * up * 2.1 * sqrt(lid) + irr * .24 * lid) * (.025 + .4 * pow(1 - nv, 5.)); }
    float up = smoothstep(.02, .60, r.y), so = saturate(pow(nv + ao, exp2(-16 * rough - 1)) - 1 + ao); float3 sky = env.sample(sLin, dirSky(r), level(rough * 4)).rgb * mix(occ, 1., .4); return mix(irr * .90, sky, up) * envBRDF(float3(.028), rough, max(nv, .46)) * so * ao; }      // no bright rim: at the edge of a face the down on the skin scatters it, and hair and collar stand in its way
