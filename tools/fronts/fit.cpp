// Solve once in camera space. No surveyed opening positions enter the fit.
#include "camera.hpp"
#include <memory>

namespace plates {
struct Patch {
    Wall wall;
    double start, bottom, scale;
    int nx, ny;
    vector<float> pixels;
    vector<unsigned char> sky;
    double valid = 0;
    Patch(const Photo &photo, Pose c, Wall wall, double ppm, double margin) : wall(wall), bottom(-margin), scale(ppm) {
        double t = wall.along(c.p), d = wall.distance(c.p);
        start = max(-margin, t - 3.5 * d - margin);
        double end = min(wall.w + margin, t + 3.5 * d + margin);
        nx = max(0, int((end - start) * scale));
        ny = int((min(wall.h, 40.) + 2 * margin) * scale);
        Frame frame(c);
        pixels.reserve(nx * ny);
        if (ppm == 16) sky.reserve(nx * ny);
        for (int i = 0; i < nx; i++) {
            Point q = wall.at(start + i / scale) - c.p;
            for (int j = 0; j < ny; j++) {
                Pixel p = photo.sample(frame.ray(q, bottom + j / scale - c.eye));
                pixels.push_back(p.a ? p.grey() : -1);
                valid += bool(p.a);
                if (ppm == 16) sky.push_back(p.a && (p.grey() > 228 || (p.b > 165 && p.b > p.r + 22 && p.g >= p.r)));
            }
        }
    }
    float get(int x, int y) const { return (unsigned)x < nx && (unsigned)y < ny ? pixels[x * ny + y] : -1; }
};

// A straight image segment and the optical centre define a plane. The
// vanishing direction of its family must lie in that plane, independent of GPS.
struct Line {
    Ray n;
    Point dir;
    bool vertical;
    double weight;
    double residual(const Frame &f) const {
        Ray r = vertical ? f.ray({0, 0}, 1) : f.ray(dir, 0);
        return (n.right * r.right + n.up * r.up + n.forward * r.forward) / rad;
    }
};
void lines(vector<Line> &out, const Patch &a, Pose c, bool vertical) {
    int w = vertical ? a.ny : a.nx, h = vertical ? a.nx : a.ny;
    auto pixel = [&](int x, int y) { return vertical ? a.get(y, x) : a.get(x, y); };
    // Link signed gradient maxima, allowing a missed sample and dropping
    // tracks whose straight-line residual exceeds one pixel.
    vector<float> edge(w * h), offset(w * h);
    for (int x = 1; x < w - 1; x++) {
        vector<double> g(h);
        for (int y = 1; y < h - 1; y++) {
            for (int dx = -1; dx <= 1; dx++) {
                double u = pixel(x + dx, y - 1), v = pixel(x + dx, y + 1);
                if (u >= 0 && v >= 0) g[y] += (v - u) / 3;
            }
        }
        for (int y = 2; y < h - 2; y++) {
            double s = g[y] > 0 ? 1 : -1;
            double l = s * g[y - 1], m = s * g[y], r = s * g[y + 1];
            if (m >= 12 && m > l && m >= r) {
                edge[x * h + y] = g[y];
                offset[x * h + y] = .5 * (r - l) / (2 * m - l - r);
            }
        }
    }
    Frame frame(c);
    auto ray = [&](double x, double y) {
        if (vertical) swap(x, y);
        return frame.ray(a.wall.at(a.start + x / a.scale) - c.p, a.bottom + y / a.scale - c.eye);
    };
    for (int x = 1; x < w - 18; x++)
        for (int y = 2; y < h - 2; y++) {
            if (!edge[x * h + y]) continue;
            double sign = edge[x * h + y] > 0 ? 1 : -1;
            double sx = 0, sy = 0, sxx = 0, sxy = 0, b = y, m = 0, strength = 0;
            int count = 0, last = 0;
            for (int k = 0; x + k < w && k <= last + 2; k++) {
                double pred = b + m * k, err = 1.25, py = 0;
                int found = -1;
                for (int j = max(2, int(pred) - 1); j <= min(h - 3, int(pred) + 2); j++) {
                    int i = (x + k) * h + j;
                    double e = abs(j + offset[i] - pred);
                    if (edge[i] * sign > 0 && e < err) {
                        found = i;
                        err = e;
                        py = j + offset[i];
                    }
                }
                if (found < 0) continue;
                strength += min(65.f, abs(edge[found]));
                edge[found] = 0;
                last = k;
                count++;
                sx += k;
                sy += py;
                sxx += k * k;
                sxy += k * py;
                if (count >= 3) m = clamp((sxy * count - sx * sy) / (sxx * count - sx * sx), -.6, .6);
                b = (sy - m * sx) / count;
            }
            if (count < 17 || abs(m) > .55) continue;
            Ray r = ray(x, b), s = ray(x + last, b + m * last);
            Ray n{r.up * s.forward - s.up * r.forward, r.forward * s.right - s.forward * r.right,
                  r.right * s.up - s.right * r.up};
            double len = sqrt(sq(n.right) + sq(n.up) + sq(n.forward));
            double span = len / sqrt((sq(r.right) + sq(r.up) + sq(r.forward)) * (sq(s.right) + sq(s.up) + sq(s.forward)));
            if (span < .028) continue;
            out.push_back(
                {{n.right / len, n.up / len, n.forward / len}, a.wall.u, vertical, min(span, .35) * sqrt(strength / 1000)});
        }
}
double attitude(const Photo &photo, Pose &c, const vector<Wall> &walls) {
    vector<Line> all;
    for (Wall w : walls) {
        Patch a(photo, c, w, 22, 1);
        if (a.valid < 800) continue;
        lines(all, a, c, true);
        lines(all, a, c, false);
    }
    Pose start = c;
    auto score = [&](Pose q, double sigma) {
        Frame frame(q);
        double value = 0;
        for (const Line &l : all)
            value += l.weight / (1 + sq(l.residual(frame) / sigma));
        return value - .08 * (sq((q.pitch - start.pitch) / 2) + sq((q.roll - start.roll) / 2) + sq((q.yaw - start.yaw) / 7));
    };
    for (double step : {1., .35, .12, .04}) {
        double sigma = max(.22, step * 1.5), best = score(c, sigma);
        for (int pass = 0; pass < 3; pass++) {
            Pose prev = c;
            for (int i = -4; i <= 4; i++)
                for (int j = -4; j <= 4; j++) {
                    Pose q = prev;
                    q.roll += i * step;
                    q.pitch += j * step;
                    double v = score(q, sigma);
                    if (v > best) {
                        c = q;
                        best = v;
                    }
                }
            prev = c;
            for (int k = -16; k <= 16; k++) {
                Pose q = prev;
                q.yaw += k * step;
                if (abs(q.yaw - start.yaw) > 38) continue;
                double v = score(q, sigma);
                if (v > best) {
                    c = q;
                    best = v;
                }
            }
        }
    }
    double total = 0, hit = 0;
    Frame final(c);
    for (auto &l : all)
        if (!l.vertical) {
            total += l.weight;
            hit += l.weight / (1 + sq(l.residual(final) / .65));
        }
    return hit / (total + .25);
}

// Once the rotation is known a move of the eye acts on each rectified
// wall by uniform scaling and translation. Build 1-D evidence just once.
struct Profile {
    Wall wall;
    double distance, centre, start, bottom, weight;
    static constexpr int ppm = 16;
    vector<double> corners, foot, roof, symmetry;
    Profile(const Patch &a, Pose c)
        : wall(a.wall), distance(wall.distance(c.p)), centre(wall.along(c.p)), start(a.start), bottom(a.bottom - c.eye),
          weight(0), corners(a.nx), foot(a.ny), roof(a.ny), symmetry(a.nx) {
        int visible = 0;
        for (int x = 3; x < a.nx - 3; x++) {
            double contrast = 0, net = 0, pier = 0, breaks = 0;
            int n = 0;
            for (int j = 0; j < 64; j++) {
                int y = round((wall.h * (.16 + .75 * j / 64) - a.bottom) * ppm);
                double l = a.get(x - 2, y), r = a.get(x + 2, y);
                if (l < 0 || r < 0) continue;
                n++;
                double d = clamp(r - l, -55., 55.);
                contrast += abs(d);
                net += d;
                double u = a.get(x - 11, y), v = a.get(x + 11, y);
                if (u >= 0 && v >= 0) {
                    pier += clamp((l + r - u - v) * .5, -45., 45.);
                    // Ledges that stop at a join have different vertical
                    // gradients on either side. Continuous ones cancel.
                    double below = a.get(x - 5, y - 2), above = a.get(x - 5, y + 2);
                    double low = a.get(x + 5, y - 2), high = a.get(x + 5, y + 2);
                    if (min({below, above, low, high}) >= 0) breaks += min(50., abs((above - below) - (high - low)));
                }
            }
            if (n > 12) {
                corners[x] = clamp((contrast + .55 * abs(net) + .77 * pier + .48 * breaks) / max(n, 35), 0., 45.);
                if (a.start + x / double(ppm) >= 0 && a.start + x / double(ppm) < wall.w) visible++;
            }
        }
        weight = sqrt(min(1., visible / (ppm * 8.)));
        for (int y = 3; y < a.ny - 3; y++) {
            double edge = 0, net = 0, sky = 0;
            int n = 0;
            for (int i = 0; i < 70; i++) {
                int x = round((wall.w * (i + .5) / 70 - start) * ppm);
                double l = a.get(x, y - 2), r = a.get(x, y + 2);
                if (l < 0 || r < 0) continue;
                n++;
                double d = clamp(r - l, -65., 65.);
                edge += abs(d);
                net += d;
                // Look for persistent sky above the roof, discounting
                // isolated reflections in panes and pale render.
                if (y + 24 < a.ny) {
                    int k = x * a.ny + y;
                    if (a.sky[k + 5] && a.sky[k + 14] && a.sky[k + 24] && !a.sky[k - 4]) sky += 36;
                }
            }
            foot[y] = (edge + .55 * abs(net)) / max(n, 34);
            roof[y] = (edge + .55 * abs(net) + sky) / max(n, 34);
        }
        // A mirrored run of upper windows is useful only if its two
        // halves actually correlate. Asymmetric houses get no penalty.
        if (wall.w >= 4 && wall.h >= 6 && weight > .6) {
            int mid = int((wall.w / 2 - start) * ppm);
            int half = int(wall.w * .48 * ppm);
            for (int i = max(0, mid - 4 * ppm); i < min(a.nx, mid + 4 * ppm); i++) {
                double dot = 0, ll = 0, rr = 0;
                int count = 0;
                for (int j = 0; j < 16; j++) {
                    int y = int((wall.h * (.31 + .59 * j / 16) - a.bottom) * ppm);
                    for (int dx = 5; dx < half; dx += 4) {
                        double a0 = a.get(i - dx - 4, y), a1 = a.get(i - dx + 4, y);
                        double b0 = a.get(i + dx + 4, y), b1 = a.get(i + dx - 4, y);
                        if (min({a0, a1, b0, b1}) < 0) continue;
                        double l = clamp(a0 - a1, -60., 60.), r = clamp(b0 - b1, -60., 60.);
                        ll += l * l;
                        rr += r * r;
                        dot += l * r;
                        count++;
                    }
                }
                if (count > half * 2 && min(ll, rr) > count * 80) symmetry[i] = 42 * max(0., dot / sqrt(ll * rr) - .18);
            }
        }
        // At large changes in scale the two photos may suggest different
        // solutions. Favour eaves close to the first sustained band of sky.
        int skyLine = 0;
        for (int y = a.ny - 1; y >= 0; y--) {
            int blue = 0, seen = 0;
            for (int i = 0; i < 40; i++) {
                int x = round((wall.w * (i + .5) / 40 - start) * ppm);
                if (a.get(x, y) < 0) continue;
                blue += a.sky[x * a.ny + y];
                seen++;
            }
            if (seen >= 15 && blue >= .62 * seen) skyLine = y;
            if (skyLine - y > 6) break;
        }
        if (skyLine > 0 && skyLine < a.ny - 12 && (skyLine / double(ppm) + a.bottom) > .43 * wall.h) {
            for (int y = 0; y < a.ny; y++) {
                double delta = (skyLine - y) / double(ppm);
                roof[y] += 26 / (1 + sq((delta - .8) / 1.9));
                if (delta < -.5 || delta > 5) roof[y] *= .45;
            }
        }
        spread(symmetry, 5);
        spread(corners, 5);
        spread(foot, 4);
        spread(roof, 19);
    }
    static void spread(vector<double> &a, int radius) {
        auto b = a;
        for (int i = 0; i < a.size(); i++) {
            for (int j = max(0, i - radius); j <= min(int(a.size()) - 1, i + radius); j++)
                a[i] = max(a[i], b[j] * (1 - .85 * sq((i - j) / double(radius))));
        }
    }
    double score(Point p, double eye) const {
        double d = wall.distance(p);
        if (d < 1 || d < distance * .48) return -50 * weight;
        double k = distance / d, t = wall.along(p);
        auto at = [](const vector<double> &a, double x) {
            int i = int(round(x * ppm));
            return (unsigned)i < a.size() ? a[i] : 0.;
        };
        double ends = at(corners, centre - t * k - start) + at(corners, centre + (wall.w - t) * k - start);
        double base = at(foot, -eye * k - bottom);
        double crown = at(roof, (wall.h - eye) * k - bottom);
        double axis = at(symmetry, centre + (wall.w * .5 - t) * k - start);
        return weight * (.74 * ends + .78 * min(48., base) + .61 * min(80., crown) + axis);
    }
};

void rough() {
    Photo photo(cin, true);
    Pose c;
    if (!(cin >> c)) throw runtime_error("missing pose");
    vector<Wall> walls;
    Wall wall;
    while (cin >> wall)
        if (wall.distance(c.p) > 1) walls.push_back(wall);
    Pose start = c;
    double support = attitude(photo, c, walls);
    vector<Profile> profiles;
    for (auto w : walls) {
        Patch a(photo, c, w, Profile::ppm, 5);
        if (a.valid > 800) {
            profiles.emplace_back(a, c);
            if (profiles.back().weight < .12) profiles.pop_back();
        }
    }
    double best = -1e9;
    for (double step : {.20, .05, .015}) {
        Pose prev = c;
        int m = step > .1 ? 16 : 5;
        for (int i = -m; i <= m; i++)
            for (int j = -m; j <= m; j++) {
                auto p = prev.p + Point{i * step, j * step};
                double shift = (p - start.p).length();
                if (shift > 3.7) continue;
                for (int k = -5; k <= 5; k++) {
                    double eye = prev.eye + k * step * .5;
                    double s = -5 * sq(shift) - 7 * sq((eye - start.eye) / .25);
                    for (auto &profile : profiles)
                        s += profile.score(p, eye);
                    if (s > best) {
                        c.p = p;
                        c.eye = eye;
                        best = s;
                    }
                }
            }
    }
    cout << setprecision(10) << c.p.x << " " << c.p.z << " " << c.yaw << " " << c.eye << " " << c.pitch << " " << c.roll
         << " " << support << " " << profiles.size() << " " << best << endl;
}

struct Shot {
    Pose start, nominal, fit;
    double support;
    Point tangent{};
    vector<Profile> profiles;
    double evidence(Pose c) const {
        double shift = (c.p - start.p).length();
        if (shift > 4.3 || abs(c.eye - start.eye) > .62) return -1e6;
        double value = -4 * sq(shift) - 10 * sq((c.eye - start.eye) / .18) - 14 * sq((c.p - start.p).dot(tangent));
        double score = 0;
        for (const auto &p : profiles)
            score += p.score(c.p, c.eye);
        value += score / sqrt(max(1., profiles.size() / 2.));
        return value;
    }
    void read(const Photo &photo) {
        double eye, yaw, peers, roughEye, roughSupport;
        int n;
        if (!(cin >> start >> eye >> yaw >> peers >> nominal.yaw >> roughEye >> nominal.pitch >> nominal.roll >>
              roughSupport >> n))
            throw runtime_error("bad drive prior");
        start.eye = eye;
        nominal.p = start.p;
        nominal.eye = eye;
        // A first pass finds the basin even for panoramas with a large seam
        // error. Redetect lines in the levelled view to remove selection bias.
        double weight = peers ? clamp(.9 - roughSupport, .16, .75) : 0;
        nominal.yaw += clamp(start.yaw + yaw - nominal.yaw, -14., 14.) * weight;
        vector<Wall> walls;
        for (int i = 0; i < n; i++) {
            Wall w;
            if (!(cin >> w)) throw runtime_error("bad survey geometry");
            if (w.distance(start.p) > 1) walls.push_back(w);
        }
        support = attitude(photo, nominal, walls);
        for (auto w : walls) {
            Patch a(photo, nominal, w, Profile::ppm, 5);
            if (a.valid < 800) continue;
            profiles.emplace_back(a, nominal);
            if (profiles.back().weight < .12) profiles.pop_back();
        }
        // At grazing incidence a small error in heading moves a distant
        // corner several metres. Keep the GPS prior stronger along streets
        // where both ends of the nearest facade are seen obliquely.
        double nearest = 1e6;
        for (const auto &p : profiles) {
            double t = p.centre;
            if (t < 0 || t > p.wall.w || p.distance >= nearest) continue;
            nearest = p.distance;
            double reach = min(t, p.wall.w - t) / p.distance;
            tangent = p.wall.u * clamp((reach - .35) / 1.25, 0., 1.);
        }
        fit = nominal;
    }
    // Move a point in a rectified preview back onto the plane after a
    // change in the centre of projection.
    Point transfer(Wall w, Point feature, Pose c) const {
        double k = w.distance(c.p) / w.distance(nominal.p);
        return {w.along(c.p) + (feature.x - w.along(nominal.p)) * k, c.eye + (feature.z - nominal.eye) * k};
    }
};

struct Match {
    Point a, b;
    double similarity;
};

// Compare mean-subtracted patches. Reject both repeated bays and patches
// with no texture. Return subpixel peaks in metres on the nominal planes.
double correlation(const Patch &a, int ax, int ay, const Patch &b, int bx, int by, int radius, int stride) {
    if (ax < radius || ay < radius || bx < radius || by < radius || ax + radius >= a.nx || ay + radius >= a.ny ||
        bx + radius >= b.nx || by + radius >= b.ny)
        return -1;
    double sa = 0, sb = 0, aa = 0, bb = 0, ab = 0;
    for (int i = -radius; i <= radius; i += stride) {
        auto p = &a.pixels[(ax + i) * a.ny + ay], q = &b.pixels[(bx + i) * b.ny + by];
        for (int j = -radius; j <= radius; j += stride) {
            if (p[j] < 0 || q[j] < 0) return -1;
            sa += p[j];
            sb += q[j];
            aa += p[j] * p[j];
            bb += q[j] * q[j];
            ab += p[j] * q[j];
        }
    }
    double n = sq(2 * radius / stride + 1);
    aa -= sa * sa / n;
    bb -= sb * sb / n;
    if (min(aa, bb) < sq(10) * n) return -1;
    return (ab - sa * sb / n) / sqrt(aa * bb);
}
vector<Match> match(const Patch &a, const Patch &b, bool audit = false) {
    vector<Match> result;
    int radius = audit ? 10 : 6, stride = 2;
    double ppm = a.scale;
    double spacing = audit ? max(1.7, sqrt(a.wall.w * a.wall.h / 100.)) : max(1.28, sqrt(a.wall.w * a.wall.h / 95.));
    for (double x = spacing * .5; x < a.wall.w; x += spacing)
        for (double y = 1.8; y < min(a.wall.h, 29.); y += spacing) {
            int ax = round((x - a.start) * ppm), ay = round((y - a.bottom) * ppm);
            int bx = round((x - b.start) * ppm), by = round((y - b.bottom) * ppm);
            if (a.get(ax, ay) < 0) continue;
            auto test = [&](int i, int j) { return correlation(a, ax, ay, b, bx + i, by + j, radius, stride); };
            int dx = 0, dy = 0;
            double high = .54, second = 0;
            int reach = int(ppm * (audit ? 2.8 : 3.9)), vertical = min(reach, int((.85 + .30 * abs(y - 2)) * ppm));
            int step = audit ? 2 : 1;
            for (int i = -reach; i <= reach; i += step)
                for (int j = -vertical; j <= vertical; j += step) {
                    double score = test(i, j);
                    bool far = abs(i - dx) + abs(j - dy) > radius;
                    if (score > high) {
                        if (far) second = max(second, high);
                        dx = i;
                        dy = j;
                        high = score;
                    } else if (far)
                        second = max(second, score);
                }
            if (audit) {
                int ix = dx, iy = dy;
                for (int i = ix - 2; i <= ix + 2; i++)
                    for (int j = iy - 2; j <= iy + 2; j++) {
                        double score = test(i, j);
                        if (score > high) {
                            dx = i;
                            dy = j;
                            high = score;
                        }
                    }
            }
            if (high < (audit ? .78 : .69) || high - second < .028) continue;
            // In the audit, check a second, much wider neighbourhood. This
            // rejects matches to identical shutters on different windows.
            if (audit && correlation(a, ax, ay, b, bx + dx, by + dy, 26, 4) < .68) continue;
            auto sub = [&](double l, double r) { return clamp(.5 * (r - l) / max(.001, 2 * high - r - l), -.5, .5); };
            double u = dx + sub(test(dx - 1, dy), test(dx + 1, dy));
            double v = dy + sub(test(dx, dy - 1), test(dx, dy + 1));
            result.push_back(
                {{a.start + ax / ppm, a.bottom + ay / ppm}, {b.start + (bx + u) / ppm, b.bottom + (by + v) / ppm}, high});
        }
    return result;
}

struct Tie {
    int a, b;
    double continuity;
    Wall w;
    vector<Match> points;
    // Consensus of pairs under a scale and translation, the only changes
    // allowed by moving the eye with the rotation held fixed.
    void connect(const Patch &first, const Patch &second) {
        auto candidates = match(first, second);
        double best = 0;
        for (const auto &m : candidates)
            for (const auto &n : candidates) {
                Point u = m.a - n.a, v = m.b - n.b;
                double length = u.dot(u);
                if (length < 5) continue;
                double k = u.dot(v) / length;
                if (k < .6 || k > 1.65) continue;
                Point t = (m.b + n.b - (m.a + n.a) * k) * .5;
                vector<Match> good;
                double value = 0;
                for (auto &q : candidates) {
                    auto d = q.a * k + t - q.b;
                    double e = d.dot(d);
                    if (e < sq(.29)) {
                        value += q.similarity / (1 + e / sq(.18));
                        good.push_back(q);
                    }
                }
                // Repeated windows can support a whole-bay mismatch. Relative
                // positions on a continuous drive break ties between such peaks.
                if (continuity) value /= 1 + .11 * sq(t.x + (k - 1) * w.w / 2);
                if (value > best && good.size() >= 5) {
                    best = value;
                    points = std::move(good);
                }
            }
    }
    double cost(const vector<Shot> &shots, double width) const {
        double loss = 0;
        for (auto &m : points) {
            Point p = shots[a].transfer(w, m.a, shots[a].fit), q = shots[b].transfer(w, m.b, shots[b].fit);
            auto d = p - q;
            loss += log1p(d.dot(d) / sq(width));
        }
        // Relative GPS is often better than absolute GPS on a single pass.
        Point move = (shots[a].fit.p - shots[a].start.p) - (shots[b].fit.p - shots[b].start.p);
        double drive = log1p(move.dot(move) / sq(.45)) + sq((shots[a].fit.eye - shots[b].fit.eye) / .19);
        return 62 * loss / max(9., double(points.size())) + continuity * 15 * drive;
    }
};

void bundle() {
    int count;
    if (!(cin >> count) || count < 1) throw runtime_error("missing photo group");
    vector<Shot> shots(count);
    vector<unique_ptr<Photo>> images;
    for (auto &s : shots) {
        images.emplace_back(make_unique<Photo>(cin, true));
        s.read(*images.back());
    }
    vector<Tie> ties;
    Tie t;
    while (cin >> t.a >> t.b >> t.continuity >> t.w) {
        auto &a = shots.at(t.a);
        auto &b = shots.at(t.b);
        if (min(t.w.distance(a.start.p), t.w.distance(b.start.p)) < 1) continue;
        t.points.clear();
        t.connect(Patch(*images[t.a], a.nominal, t.w, 8, 4), Patch(*images[t.b], b.nominal, t.w, 8, 4));
        if (!t.points.empty() || t.continuity > 0) ties.push_back(t);
    }
    images.clear();
    // Broad independent search, then anneal the robust reprojection cost.
    // Move linked cameras together as well to avoid locking in a common
    // offset merely because their relative registration is already good.
    for (double step : {.2, .18, .09, .045, .025, .012}) {
        double width = max(.075, step * 3);
        for (int j = 0; j < count; j++) {
            auto &s = shots[j];
            Pose old = s.fit, best = old;
            auto value = [&]() {
                double score = s.evidence(s.fit);
                if (step != .2)
                    for (auto &e : ties)
                        if (e.a == j || e.b == j) score -= e.cost(shots, width);
                return score;
            };
            double high = value();
            int m = step == .2 ? 16 : step == .18 ? 11 : 5;
            for (int x = -m; x <= m; x++)
                for (int z = -m; z <= m; z++)
                    for (int y = -4; y <= 4; y++) {
                        s.fit.p = old.p + Point{x * step, z * step};
                        s.fit.eye = old.eye + y * step * .38;
                        double score = value();
                        if (score > high) {
                            high = score;
                            best = s.fit;
                        }
                    }
            s.fit = best;
        }
        if (ties.empty() || step == .2) continue;
        auto value = [&]() {
            double score = 0;
            for (auto &s : shots)
                score += s.evidence(s.fit);
            for (auto &e : ties)
                score -= e.cost(shots, width);
            return score;
        };
        double high = value();
        Point delta{};
        for (int x = -5; x <= 5; x++)
            for (int z = -5; z <= 5; z++) {
                Point d{x * step, z * step};
                for (auto &s : shots)
                    s.fit.p = s.fit.p + d;
                double score = value();
                if (score > high) {
                    high = score;
                    delta = d;
                }
                for (auto &s : shots)
                    s.fit.p = s.fit.p - d;
            }
        for (auto &s : shots)
            s.fit.p = s.fit.p + delta;
    }
    for (int i = 0; i < count; i++) {
        auto &s = shots[i];
        auto c = s.fit;
        double agreement = 0;
        for (auto &e : ties)
            if (e.a == i || e.b == i) {
                agreement = max(agreement, min(1., e.points.size() / 12.) * exp(-e.cost(shots, .25) / 55));
            }
        double confidence = clamp(.06 + .62 * s.support + .27 * agreement + .045 * min(3, int(s.profiles.size())) -
                                      .04 * (c.p - s.start.p).length(),
                                  .04, .96);
        cout << setprecision(10) << c.p.x << " " << c.p.z << " " << c.yaw << " " << c.eye << " " << c.pitch << " " << c.roll
             << " " << confidence << " " << s.support << " " << agreement << endl;
    }
}

// Re-intersect a measured ray with the same plane using the recorded
// camera. The two poses are compared on exactly the same image features.
Point recorded(Wall w, Point q, Pose from, Pose to) {
    Ray r = Frame(from).ray(w.at(q.x) - from.p, q.z - from.eye);
    Frame f(to);
    double up = f.cr * r.up + f.sr * r.right;
    Point d = f.right * (r.right * f.cr - r.up * f.sr) + f.forward * (r.forward * f.cp - up * f.sp);
    double k = -w.distance(to.p) / w.u.left().dot(d);
    if (k <= 0) return {NAN, NAN};
    return {w.along(to.p + d * k), to.eye + k * (r.forward * f.sp + up * f.cp)};
}
void audit() {
    Wall w;
    Pose a, b, c, d;
    if (!(cin >> w >> a >> b >> c >> d)) throw runtime_error("missing audit views");
    Photo x(cin, true), y(cin, true);
    for (const auto &m : match(Patch(x, b, w, 16, 3), Patch(y, d, w, 16, 3), true)) {
        Point v = recorded(w, m.a, b, a) - recorded(w, m.b, d, c), u = m.a - m.b;
        if (isfinite(v.x) && isfinite(v.z))
            cout << abs(v.x) << " " << abs(v.z) << " " << abs(u.x) << " " << abs(u.z) << '\n';
    }
}
} // namespace plates
