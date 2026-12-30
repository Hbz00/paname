// Damage.write: twelve header rows, then current and previous strikes. See Clearance in DentTest.swift.
constant uint dentHeader = 12, dentStride = 10;
static inline float dentRoom(float3 p, float4 core, float4 tyre) {
    float x = abs(p.x), cabin = max(x - core.x, max(core.y - p.z, p.z - core.z));
    float dz = min(abs(p.z - tyre.z), abs(p.z - tyre.w)), dy = p.y - tyre.y;
    float wheel = max(tyre.x - x, length(float2(dy - clamp(dy, -.11, .15), dz)) - core.w);
    return max(0., min(cabin, wheel) - .004);
}
// Unroll the nose onto the bonnet. A fold has a finite length and a shorter fork off one shoulder.
static inline float2 dentPlane(float3 d, float3 b) {
    return float2(dot(d.xz, float2(-b.z, b.x)), d.y + .68 * dot(d, b));
}
static inline float3 dentFold(float2 p, float4 f) {
    float t = dot(p, f.xy), h = abs(f.w);
    float y = dot(p, float2(-f.y, f.x)) * rsqrt(dot(f.xy, f.xy)) + (f.z - .08) * .65 + sq(t - .46) * f.w * .72;
    float envelope = smoothstep(.012, .26, t) * (1 - smoothstep(.55, 1., t));
    float fork = t - (.23 + h);
    float split = abs(y - sign(f.w) * fork * (.18 + 2 * h));
    float main = 1 - smoothstep(0., f.z, abs(y)), branch = 1 - smoothstep(0., f.z * .68, split);
    float lift = main + .52 * branch * smoothstep(0., .17, fork);
    return float3(lift * envelope * h, abs(y), envelope);
}
// Clearance.bonnetFold in DentTest.swift. Each section starts at the local shut line.
static inline float3 bonnetFold(float3 p, uint tag, float4 a, float4 seed, float4 lobes, float k, device const float4* D) {
    float4 nose = D[6]; float len = nose.y - nose.x;
    float side = abs(a.x) > .08 ? sign(a.x) : sign(seed.w);
    float u = p.x * side, x = abs(u), phase = (seed.z - .081) * 22;
    float reach = mix(1., smoothstep(0., .051, u), smoothstep(.28, .52, abs(a.x)));
    float h = min(x * 20, 15.); uint i = min(14u, uint(h)), j = i + 1;
    float edge = mix(D[8 + i / 4][i % 4], D[8 + j / 4][j % 4], h - i);
    float back = max(0., edge - p.z - .005);
    float width = len < .5 ? .78 : nose.z < .5 ? .605 : .68;
    float panel = reach * (1 - smoothstep(width - .11, width, x)) * smoothstep(0., .10, p.z - nose.x);
    float span = smoothstep(.055, .197, edge - D[1].z) * panel;
    float crest = len * (len < .5 ? .298 : .32) + min(.031, len * .056) * sin(12 * u + .65 * phase);
    float t = min(1., back / crest), roof = max(0., min(t, 1 - (back - crest) / (len * (.18 + .19 * k))));
    float high = mix(.071, .116, smoothstep(-.19, .18, u)) * (1 - .13 * smoothstep(.18, .33, x));
    // Dent.buckles stores both ends and up to three crests in millimetres.
    uint ends = uint(lobes.w);
    float left = (float(ends >> 13) - 1024) * .001, right = (float((ends >> 2) & 2047) - 1024) * .001;
    float lo = 0, hi = 0, crease = 0, tallest = 0;
    #pragma unroll
    for (uint j = 0; j < 3; ++j) {
        uint bits = uint(lobes[j]);
        float centre = (float(bits >> 7) - 1024) * .001, height = float(bits & 127) * .001;
        if (!bits) continue;
        tallest = max(tallest, height);
        if (centre <= p.x) {
            left = centre; lo = height;
        } else if (hi == 0) {
            right = centre; hi = height;
        }
        float drift = (centre < 0 ? -.18 : .18) * back;
        crease += (.006 + .08 * height) * (1 - smoothstep(0., .088, abs(p.x - centre - drift)));
    }
    // Split the run at the trough in proportion to the two heights.
    float lip;
    if (min(lo, hi) == 0) {
        lip = mix(lo, hi, smoothstep(left, right, p.x));
    } else {
        float valley = mix(left, right, lo / (lo + hi)), low = max(.0135, max(.37 * min(lo, hi), .26 * max(lo, hi)));
        lip = p.x < valley ? mix(lo, low, smoothstep(left, valley, p.x)) : mix(low, hi, smoothstep(valley, right, p.x));
    }
    float ridge = lip / .09, carry = sq(1 - t) * (1 - smoothstep(0., .12, back));
    float trail = smoothstep(0., .09, back) * (1 - smoothstep(.14, min(.42, len * .75), back));
    float rise = lip * mix(.055 / tallest, 1., smoothstep(.3, 1., k)) * carry + crease * trail;
    float lift = (high * roof * span + rise * (.44 + .56 * k) * smoothstep(0., .10, p.z - nose.x)) * k;
    float retreat = (.063 + .046 * ridge + .008 * sin(18 * u + phase) * roof) * (1 - .68 * t);
    float push = retreat * (1 - smoothstep(crest, crest + .19 * len, back)) * k;
    if (tag == 8 || tag == 9) {
        float sink = smoothstep(0., .14, k) * smoothstep(0., .025, max(span, ridge)) * (1 - smoothstep(.36, .55, back / len));
        return float3(0, tag == 8 ? lift : -.023 * sink, -push * span - .041 * sink);
    }
    return float3(0, lift, -push * span);
}
static inline float clipGap(float u, float k, float width) {
    return .029 * k * saturate(1 - (width - u) / .56);
}
// See Clearance.frontFold and plateFold in DentTest.swift.
static inline float3 frontFold(float3 p, uint tag, float4 a, float4 b, float3 move, device const float4* D) {
    float4 nose = D[6]; float side = a.x < 0 ? -1 : 1, force = b.w / sq(b.z), k = saturate((force - .030) / .217);
    float recess = p.x * side > 0 ? .062 : .012;
    if (tag == 2 && p.z > 0) return float3(0, 0, -recess * k);
    if (k == 0) return dot(move, b.xyz) < 0 ? float3(0) : move;
    float x = abs(p.x), u = p.x * side;
    float f = smoothstep(.030, .061, force) * smoothstep(0., .098, distance(a.xyz, p)), along = smoothstep(.04, .35, p.z - D[2].z);
    float top = smoothstep(-.055, .034, p.y - nose.z), high = smoothstep(-.46, -.08, p.z - nose.y);
    float socket = 1 - smoothstep(.085, .285, distance(float3(x, p.yz), D[3].xyz));
    float push = mix(high * .056, recess, socket);
    move = mix(move, float3(0, 0, -push * k), max(top * high, socket) * f);
    float height = p.y - nose.z, gap = clipGap(u, k, nose.w);
    float lower = max(0., u - .235) * .120 * k;
    float drop = mix(gap, lower, smoothstep(.026, .088, -height)) * (1 - smoothstep(-.016, .016, height));
    move.y = mix(move.y, -drop, f * along * (1 - smoothstep(.018, .046, height)));
    move.z -= .043 * smoothstep(0., .006, gap) * (1 - smoothstep(.014, .058, abs(height))) * along * f;
    float swell = smoothstep(-.23, -.085, u - nose.w) * along * smoothstep(-.18, 0., p.y - nose.z);
    move.x = mix(move.x, side * .038 * k, swell * f);
    if (tag == 4 && u > 0) move.z = -.0029 * k;
    if (tag == 5 && p.z > nose.y) {
        float snap = (1 - smoothstep(.012, .145, x)) * k;
        move.z -= .044 * snap;
        move.y -= (p.x < 0 ? .024 : .007) * snap;
    }
    return move;
}
static inline float3 plateFold(float3 p, uint tag, float4 a, float4 b, float4 info, float3 move, device const float4* D) {
    float s = p.z > 0 ? 1 : -1;
    if (b.z * s > -.60) return move;
    float4 mount = D[7]; float3 centre = p.z > 0 ? float3(0, info.z, mount.x) : float3(mount.z, info.w, mount.y);
    float3 q = p - centre;
    float band = max(abs(q.x) - .28, max(abs(q.y) - .070, abs(q.z) - .072));
    float seat = 1 - smoothstep(0., .082, band);
    if (D[6].z < .5 && D[0].z == 0 && p.z > 0 && q.y > 0) {
        float bridge = (1 - smoothstep(.095, .588, abs(q.x))) * (1 - smoothstep(.14, .282, q.y));
        seat = mix(seat, bridge * smoothstep(-.255, -.154, q.z), smoothstep(.065, .124, q.y));
    }
    if (seat == 0) return move;
    float weight = 1 - smoothstep(.06, .84, distance_squared(centre, a.xyz) / sq(a.w));
    float reserve = tag == 3 || tag == 6 ? .048 : 0;
    float depth = min(b.w, max(0., dentRoom(centre, D[1], D[2]) - reserve)) * weight;
    float bend = q.x * (.12 * a.x + .34 * q.x);
    float clear = tag == 6 ? .111 : tag == 3 ? .074 : 0;
    float z = s * ((tag == 6 ? .0035 : 0.) - depth * (.99 - bend - clear));
    return mix(move, float3(0, 0, z), seat);
}
static inline uint dentTag(PV v) { return 255 - (v.col >> 24); }
static inline float3 dentOffset(float3 p, device const float4* D, uint role, uint tag, bool old, thread uint& mask) {
    float4 h = D[0]; uint count = uint(old ? h.y : h.x);
    device const float4* list = D + dentHeader + (old ? dentStride * uint(h.x) : 0);
    float3 total = 0; float best = 3.24; mask = 0;
    float room = h.z == 2 ? .124 : min(.30, dentRoom(p, D[1], D[2]));
    for (uint i = 0; i < count; ++i) {
        device const float4* strike = list + dentStride * i;
        float4 a = strike[0], b = strike[1]; float3 d = p - a.xyz; float q = dot(d, d) / sq(a.w);
        bool near = q < best;
        if (near) { best = q; mask = i | 56; }   // 7 means glass only
        if (h.z == 2) {
            if (near && abs(d.y) < .21) mask = i | 48;
            float k = smoothstep(.005, .13, b.w);
            if (role == 2 && a.z > -.12 && p.x * (a.x < 0 ? -1 : 1) > .15)
                total += float3(-sign(p.x) * .052, -.061, -.09) * k * smoothstep(1.08, 1.21, p.y);
            if (role == 3 && a.z > .4 && abs(p.x) < .07)
                total += float3(.027, .038, -.028) * k * smoothstep(.64, .81, p.z) * smoothstep(.29, .36, p.y);
            continue;
        }
        bool nose = h.z == 0 && b.z < -.70 && a.z > D[2].z && p.z > 0;
        if (nose && (tag == 1 || tag == 8 || tag == 9)) {
            float k = saturate((b.w / sq(b.z) - .030) / .217);
            if (k > 0) total += bonnetFold(p, tag, a, strike[4], strike[9], k, D);
            continue;
        }
        // A badge spanning a torn seam loses both clips. The sports badge sits on continuous paint.
        if (nose && tag == 10 && D[6].z > .5 && b.w > .030 * sq(b.z)) {
            mask = 128; return 0;
        }
        if (q >= 1. && !nose && tag != 6 && tag != 3) continue;
        float3 delta = 0;
        float2 uv = dentPlane(d, b.xyz);
        float fold = 0, closest = .095;
        if (near && abs(d.y) < .31) mask = i | 48;
        for (uint j = 0; j < (q < 1 ? uint(strike[3].x) : 0u); ++j) {
            float4 f = strike[4 + j]; float3 g = dentFold(uv, f);
            fold += g.x;
            if (near && g.y < closest && abs(f.w) > f.z * 1.12 && b.w > .04) {
                mask = i | ((j + 1) << 3); closest = g.y;
            }
        }
        fold = min(.24, fold);
        float bowl = 1 - smoothstep(.055, .74, q), rim = smoothstep(.55, .76, q) * (1 - smoothstep(.76, 1., q));
        float hard = smoothstep(.085, .21, b.w), end = smoothstep(.5, .92, abs(b.z));
        // Limit side depth before multiplying by the bowl, so it does not bottom out flat across both doors.
        float depth = mix(min(room, b.w), b.w, end);
        float crush = tag == 7 ? .99 - fold * end : .89 + .10 * end - fold;
        delta += b.xyz * (depth * (bowl * crush - .042 * rim));
        delta.y -= depth * (1 - end) * bowl * clamp(d.y, -.35, .35) * .43;
        if (h.z == 0 && b.z < 0) delta.y += b.w * bowl * end * smoothstep(.015, .22, d.y) * (.39 - fold);
        float loose = smoothstep(-.16, .31, p.x * (a.x < 0 ? -1 : 1));
        delta.y -= b.w * bowl * end * hard * loose * (1 - smoothstep(-.17, .01, d.y)) * .34;
        if (nose) delta = frontFold(p, tag, a, b, delta, D);
        total += plateFold(p, tag, a, b, strike[3], delta, D);
    }
    float inv = rsqrt(max(1e-16, dot(total, total)));
    if ((tag == 1 || tag == 8) && total.y > 0 && p.z + total.z > D[7].w) {
        float wheel = length(float2(p.y + min(total.y, .118) - D[2].y - .15, p.z + total.z - D[2].z));
        if (abs(p.x + total.x) < D[2].x || wheel > D[1].w + .004) {
            total *= min(1., .30 * inv);
            total.y = min(total.y, p.z < D[7].w + .22 ? .118 : .137);
            return total;
        }
    }
    return total * min(1., room * inv);
}
static inline float3 dentOffset(float3 p, device const float4* D, uint role, uint tag, bool old) {
    uint unused; return dentOffset(p, D, role, tag, old, unused);
}
static inline float3 dentOrigin(device const float4* D, uint role) {
    if (role == 0) return 0;
    if (role == 1) return D[5].xyz;
    return float3(0, D[2].yz);
}
static inline float3 dentShadow(PV v, uint id, device const float4* rows) {
    uint role = (id >> 1) & 3; device const float4* D = rows + ((id >> 3) & 65535);
    uint mask;
    float3 move = dentOffset(float3(v.p) + dentOrigin(D, role), D, role, dentTag(v), false, mask);
    return mask == 128 ? -float3(v.p) : move;
}
// Take the two directional derivatives in the tangent plane, including the crease and the stops.
static inline float3 dentNormal(float3 p, float3 n, float3 move, device const float4* D, uint role, uint tag) {
    if (all(move == 0)) return n;
    // Clearance.normal. Give the sports nose one continuous bend across the badge and both shoulders.
    float blend = 0; float3 bow = n;
    if (D[6].z < .5 && D[0].z == 0 && tag == 0 && p.z > 1.87 && p.y > .39 && abs(p.x) < .65) {
        float slope = 0;
        for (uint i = 0; i < uint(D[0].x); ++i) {
            device const float4* a = D + dentHeader + dentStride * i;
            if (a[1].z >= -.70) continue;
            float w = 1 - smoothstep(.06, .84, distance_squared(float3(0, a[3].z, D[7].x), a[0].xyz) / sq(a[0].w));
            slope += a[1].w * w * (.12 * a[0].x + .68 * p.x);
        }
        bow = normalize(n - float3(n.z * clamp(slope, -.28, .28), 0, 0));
        blend = smoothstep(1.87, 1.96, p.z) * smoothstep(.39, .455, p.y) * (1 - smoothstep(.43, .65, abs(p.x)));
        if (blend == 1) return bow;
    }
    float3 u = normalize(cross(n, abs(n.y) < .9 ? float3(0, 1, 0) : float3(1, 0, 0))) * .002, v = cross(n, u);
    float3 x = u + (dentOffset(p + u, D, role, tag, false) - move), y = v + (dentOffset(p + v, D, role, tag, false) - move);
    float3 w = cross(x, y) * 250000.;
    float z = dot(w, n); w += n * (max(max(z, .15), .68 * length(w - n * z)) - z);
    return blend == 0 ? normalize(w) : normalize(mix(normalize(w), bow, blend));
}
static inline bool darkLamp(float3 p, device const float4* D) {
    uint bit = (p.z < 0 ? 2 : 0) + (p.x > 0 ? 1 : 0);
    if (!(uint(D[0].w) & (1u << bit))) return false;
    float3 q = D[p.z < 0 ? 4 : 3].xyz;
    return abs(p.z) > abs(q.z) - .52 && p.y < q.y + .58;
}
static inline float brokenLens(float3 p, device const float4* D) {
    if (!darkLamp(p, D)) return 2;
    float3 q = D[p.z < 0 ? 4 : 3].xyz;
    return length((float3(abs(p.x), p.yz) - q) / float3(.30, .155, .31));
}
static inline float threadCover(float d, float width, float pixel) {
    return saturate(min(width, .5 * (width + pixel) - abs(d)) / pixel);
}
// Five triangles grow in from alternating sides of the curved rim. The two cut edges catch the light.
static inline float lampGlass(float3 p, float2 uv, device const float4* D, bool draw, float pixel) {
    if (darkLamp(p, D)) {
        if (p.x < 0) uv.x = 1 - uv.x;
        if (p.z < 0) uv.y = 1 - uv.y;
        const float4 chips[5] = {float4(.016, .181, .133, .43), float4(.192, .345, .236, -.28),
                                 float4(.375, .489, .471, .22), float4(.538, .777, .688, -.51),
                                 float4(.798, .981, .829, .36)};
        float4 c = chips[min(4, int(uv.x >= .19) + int(uv.x >= .36) + int(uv.x >= .51) + int(uv.x >= .79))];
        float t = (c.w < 0 ? 1 - uv.y : uv.y) / abs(c.w);
        float2 e = mix(c.xy, c.zz, t);
        float gap = min(uv.x - e.x, e.y - uv.x);
        if (gap < 0 || t > 1) return -1;
        if (!draw) return 0;
        return .91 * (1 - smoothstep(.0003, .0016 + pixel * .36, gap * .24));
    }
    if (!draw) return 0;
    float3 centre = D[p.z < 0 ? 4 : 3].xyz; centre.x *= sign(p.x);
    for (uint i = 0; i < uint(D[0].x); ++i) {
        device const float4* a = D + dentHeader + dentStride * i;
        if (a[1].w < .009 || distance(a[0].xyz, centre) > a[0].w + .24) continue;
        float line = uv.y - .32 - uv.x * .57 + .22 * abs(uv.x - .38) + .04 * sin(uv.x * 31);
        return .72 * threadCover(line * .095, .0011, pixel);
    }
    return 0;
}
// Both glass passes need the same holes. Measure hairlines in metres and integrate them over a pixel.
static inline float fracture(float3 p, float2 uv, float tag, device const float4* D, uint mask, bool draw, float pixel) {
    if (D[0].z == 2) return 0;
    if (round(tag * 255) == 2) return lampGlass(p, uv, D, draw, pixel);
    if (!mask) return 0;
    device const float4* strike = D + dentHeader + dentStride * (mask & 7);
    float4 a = strike[0]; float depth = strike[1].w;
    if (depth < .073 || distance_squared(a.xyz, p) > sq(a.w * 1.72)) return 0;
    bool side = abs(p.x) > D[1].x * .89 && p.z > D[1].y && p.z < D[1].z;
    float2 q = float2(side ? p.z - a.z : p.x - clamp(a.x, -.72 * D[1].x, .72 * D[1].x), p.y - strike[3].y);
    if (side && depth > .12 && length(q) < a.w * .84 + .065 * (hash2(floor(q * 75)) - .5)) return -1;
    if (!draw || p.y < strike[3].y - .24) return 0;
    if (!side && D[0].z == 0) q.y *= 1.62;
    float r = length(q), strength = smoothstep(.073, .21, depth);
    if (r > .48 * strength) return 0;
    float dust = hash2(floor(q * 530));
    float centre = (1 - smoothstep(.009, .013 + .006 * dust, r)) * (.66 + .34 * dust);
    if (r < .001) return centre;
    float sector = (atan2(q.y, q.x) + PI) * (19. / (2 * PI));
    float2 seed = hash22(float2(floor(sector), a.x * 31 + a.z * 17));
    float bend = (seed.y - .5) * (.24 * max(0., r - .032) - .43 * max(0., r - .091) + .29 * max(0., r - .15));
    float gap = (fract(sector) - .21 - .58 * seed.x) * (2 * PI / 19.) * r + bend;
    float reach = (.055 + .41 * seed.y * seed.y) * strength;
    float ray = threadCover(gap, .00030 + .00066 * seed.x, pixel) * (1 - smoothstep(.71 * reach, reach, r));
    float arc = 0;
    if (seed.x < .33) {
        float radius = .037 + .102 * seed.y;
        arc = threadCover(r - radius + .005 * fract(sector), .00046, pixel) * smoothstep(.07, .38, fract(sector));
    }
    return max(centre, .58 * max(ray, arc) * strength * (1 - smoothstep(.002, .009, pixel)));
}
// DentCache.blocks prefixes each mask with the number of records preceding it.
static inline uint dentIndex(uint2 block, uint i) {
    uint bit = 1u << (i & 31);
    return (block.x & bit) ? block.y + popcount(block.x & (bit - 1)) : 0;
}
static inline uint2 dentRecord(device const uint2* cache, uint i) {
    uint at = dentIndex(cache[i >> 5], i);
    return at ? cache[at] : uint2(0);
}
// Keep 12 bits on each horizontal axis, 11 on height, 11 and 10 for the normal and eight for surface flags.
kernel void bakeDent(device const PV* V [[buffer(0)]], device const float4* D [[buffer(1)]],
                     device uint2* cache [[buffer(2)]], constant uint2* blocks [[buffer(3)]],
                     constant uint2& base [[buffer(4)]], uint j [[thread_position_in_grid]]) {
    uint i = j + base.x * 32, role = base.y;
    uint2 block = blocks[j >> 5];
    if ((j & 31) == 0) cache[i >> 5] = block;
    uint at = dentIndex(block, i);
    if (!at) return;
    PV v = V[i]; float3 p = float3(v.p) + dentOrigin(D, role); uint mask;
    float3 move = dentOffset(p, D, role, dentTag(v), false, mask), n = dentNormal(p, unpackN(v.n), move, D, role, dentTag(v));
    if (length_squared(move) > .000016) mask |= 64;
    uint3 m = uint3(int3(round(move * float3(6800, 3400, 6800)))) & uint3(4095, 2047, 4095);
    uint2 o = uint2(round((octE(n) + 1) * float2(1023.5, 511.5)));
    cache[at] = uint2(m.x | (m.z << 12) | (mask << 24), m.y | (o.x << 11) | (o.y << 22));
}
static inline float3 bakedMove(uint2 w) {
    return float3(int(w.x << 20) >> 20, int(w.y << 21) >> 21, int(w.x << 8) >> 20) / float3(6800, 3400, 6800);
}
static inline float3 bakedNormal(uint2 w) {
    return octD(float2((w.y >> 11) & 2047, w.y >> 22) / float2(1023.5, 511.5) - 1);
}
