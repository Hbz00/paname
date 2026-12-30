#include "camera.hpp"
#include <CoreText/CoreText.h>
#include <fstream>
#include <memory>

namespace plates {
void rough();
void bundle();
void audit();
constexpr Pixel paper{22, 32, 44, 255}, ink{235, 244, 247, 255}, mark{255, 190, 61, 255};
constexpr int leftMargin = 34, lowerMargin = 29;

struct Run {
    vector<Wall> walls;
    double w = 0, h;
    explicit Run(istream &in) {
        int n;
        in >> n;
        for (int i = 0; i < n; i++) {
            Wall q;
            if (!(in >> q)) throw runtime_error("bad run");
            walls.push_back(q);
            w += q.w;
            h = q.h;
        }
        if (walls.empty()) throw runtime_error("missing geometry");
    }
    pair<Point, Point> at(double s) const {
        for (const Wall &wall : walls) {
            if (s <= wall.w || &wall == &walls.back()) return {wall.at(s), wall.u};
            s -= wall.w;
        }
        throw runtime_error("empty run");
    }
};
struct View {
    Pose pose;
    double confidence;
    unique_ptr<Photo> photo;
    int index, mask;
    Frame frame;
    View(Pose c, int i, istream &in) : pose(c), index(i), frame(c) {
        in >> confidence >> mask;
        photo = make_unique<Photo>(in);
    }
    Point project(Point p, double y) const { return photo->project(frame.ray(p - pose.p, y - pose.eye)); }
    double quality(const Run &r, double s) const {
        auto [q, u] = r.at(s);
        Point d = pose.p - q;
        double range = d.length(), cosine = d.dot(u.left()) / range;
        if (!(cosine > .05)) return 0;
        int total = 0, leaves = 0, base = 0, blank = 0, details = 0, clipped = 0;
        for (int y = 0; y < 32; y++)
            for (int x = -4; x <= 4; x++) {
                double h = (y + .5) * r.h / 32;
                auto ray = frame.ray(u * (x * .19) - d, h - pose.eye);
                auto p = photo->sample(ray);
                if (!p.a) continue;
                total++;
                clipped += p.grey() < 15 || p.grey() > 247;
                leaves += p.g > p.r * 1.06 && p.g > p.b * 1.14 && p.g > 40;
                auto t = photo->sample(frame.ray(u * (x * .19 + .085) - d, h - pose.eye));
                auto v = photo->sample(frame.ray(u * (x * .19) - d, h + .085 - pose.eye));
                int contrast = abs(t.grey() - p.grey()) + abs(v.grey() - p.grey());
                if (contrast > 22) details++;
                if (h < 3.3) {
                    base++;
                    blank += contrast <= 5;
                }
            }
        double clear = 1. - (.96 * leaves + .7 * clipped) / max(1., double(total));
        double texture = .75 + .25 * min(1., details / 55.);
        double vehicle = 1. - .36 * clamp((blank / double(max(base, 1)) - .48) * 2., 0., 1.);
        double density = photo->focal * cosine / range;
        int sample = clamp(int(s * 7 / r.w), 0, 6);
        double sight = (mask & (1 << sample)) ? 1 : .27;
        return sight * clear * clear * vehicle * texture * (total / 288.) * sqrt(cosine) * min(1., sqrt(density / 90.)) *
               (.65 + .35 * confidence);
    }
};

unsigned char byte(double x) {
    return (unsigned char)clamp(round(x), 0., 255.);
}
// Integrate over the projected pixel parallelogram. Subdivide separately in
// each direction (a tall facade can have very anisotropic footprints).
Pixel filter(const Photo &src, Point p, Point u, Point v) {
    p = p - Point{.5, .5};
    int nx = clamp(int(ceil(u.length())), 1, 9), ny = clamp(int(ceil(v.length())), 1, 9);
    using Channels = float __attribute__((ext_vector_type(4)));
    auto channels = [](Pixel p) -> Channels { return {float(p.r), float(p.g), float(p.b), float(p.a)}; };
    Channels color{};
    for (int j = 0; j < ny; j++)
        for (int i = 0; i < nx; i++) {
            auto q = p + u * ((i + .5) / nx - .5) + v * ((j + .5) / ny - .5);
            int x = floor(q.x), y = floor(q.z);
            float fx = q.x - x, fy = q.z - y;
            const Image &patch =
                src.tile[src.size && x >= 0 && y >= 0 && x < src.w && y < src.h ? (y / src.size) * 16 + x / src.size : 0];
            int a = src.size ? x % src.size : x, b = src.size ? y % src.size : y;
            Channels l, r;
            if (x >= 0 && y >= 0 && x + 1 < src.w && y + 1 < src.h && a + 1 < patch.w && b + 1 < patch.h) {
                const Pixel *t = &patch.data[b * patch.w + a];
                l = channels(t[0]) * (1 - fx) + channels(t[1]) * fx;
                r = channels(t[patch.w]) * (1 - fx) + channels(t[patch.w + 1]) * fx;
            } else {
                l = channels(src.get(x, y)) * (1 - fx) + channels(src.get(x + 1, y)) * fx;
                r = channels(src.get(x, y + 1)) * (1 - fx) + channels(src.get(x + 1, y + 1)) * fx;
            }
            color += l * (1 - fy) + r * fy;
        }
    if (color.w < .001f) return {};
    color *= 255.f / color.w;
    return {byte(color.x), byte(color.y), byte(color.z), 255};
}

struct Panel {
    double start, top, ppm;
    int w, h;
    double sx(double s) const { return (s - start) * ppm; }
    double sy(double y) const { return (top - y) * ppm; }
    double metres(int x) const { return start + (x + .5) / ppm; }
    double height(int y) const { return top - (y + .5) / ppm; }
};
Image rectify(const View &v, const Panel &p, const Run &r) {
    Image raw(p.w, p.h);
    double sum = 0, n = 0;
    // Project neighbouring columns once. Amortise trigonometry across short
    // vertical spans, shortening them at close range where curvature is high.
    vector<Point> here(p.h + 1), next(p.h + 1);
    auto project = [&](int x, vector<Point> &column) {
        auto q = r.at(p.metres(x)).first;
        int step = clamp(int((q - v.pose.p).length() * p.ppm / 85), 1, 10);
        if (!v.photo->sphere) step = 1;
        column[0] = v.project(q, p.height(0));
        for (int k = 0; k < p.h; k += step) {
            int end = min(k + step, p.h);
            auto b = v.project(q, p.height(end));
            auto d = b - column[k];
            if (v.photo->sphere && abs(d.x) > v.photo->w / 2) d.x -= copysign(v.photo->w, d.x);
            for (int i = k + 1; i < end; i++) {
                column[i] = column[k] + d * ((i - k) / double(end - k));
                if (column[i].x < 0) column[i].x += v.photo->w;
                if (column[i].x >= v.photo->w) column[i].x -= v.photo->w;
            }
            column[end] = b;
        }
    };
    project(0, next);
    for (int x = 0; x < p.w; x++) {
        swap(here, next);
        project(x + 1, next);
        auto [q, u] = r.at(p.metres(x));
        if ((v.pose.p - q).dot(u.left()) <= 0) continue;

        for (int y = 0; y < p.h; y++) {
            Point a = here[y], dx = next[y] - a, dy = here[y + 1] - a;
            if (v.photo->sphere) {
                for (auto d : {&dx, &dy}) {
                    if (abs(d->x) > v.photo->w / 2) d->x -= copysign(v.photo->w, d->x);
                }
            }
            if (a.z >= 0 && a.z < v.photo->h && a.x >= 0 && a.x <= v.photo->w && dx.length() < 256 && dy.length() < 256) {
                Pixel c = filter(*v.photo, a, dx, dy);
                raw.at(x, y) = c;
                if (c.a && p.height(y) > 1 && p.height(y) < r.h) {
                    sum += c.grey();
                    n++;
                }
            }
        }
    }
    double lift = clamp((150 - sum / max(1., n)) / 100., 0., .68);
    Image result = raw;
    for (int y = 1; y < p.h - 1; y++)
        for (int x = 1; x < p.w - 1; x++) {
            auto c = raw.at(x, y);
            if (!c.a) continue;
            double lum = c.grey();
            double blur =
                (raw.at(x - 1, y).grey() + raw.at(x + 1, y).grey() + raw.at(x, y - 1).grey() + raw.at(x, y + 1).grey()) *
                .25;
            double add = lift * lum * (1 - lum / 255) + clamp((lum - blur) * .56, -16., 16.);
            result.at(x, y) = {byte(c.r + add), byte(c.g + add), byte(c.b + add), 255};
        }
    return result;
}

// Rasterise the actual check mesh, retaining visible region boundaries.
Image game(const string &file, const Panel &p, Image &overlay) {
    ifstream in(file);
    if (!in) throw runtime_error("missing game mesh");
    Image img(p.w, p.h, {157, 181, 199, 255});
    vector<double> depth(p.w * p.h, -1e6);
    vector<int> layer(p.w * p.h, -1);
    int kind;
    double red, green, blue;
    while (in >> kind >> red >> green >> blue) {
        double x[3], y[3], z[3];
        for (int k = 0; k < 3; k++) {
            if (!(in >> x[k] >> y[k] >> z[k])) throw runtime_error("bad mesh");
            x[k] = p.sx(x[k]);
            y[k] = p.sy(y[k]);
        }
        double det = (x[1] - x[0]) * (y[2] - y[0]) - (x[2] - x[0]) * (y[1] - y[0]);
        if (abs(det) < 1e-6) continue;
        Pixel c{byte(255 * sqrt(red)), byte(255 * sqrt(green)), byte(255 * sqrt(blue)), 255};
        for (int j = max(0, int(*min_element(y, y + 3))); j <= min(p.h - 1, int(*max_element(y, y + 3))); j++) {
            for (int i = max(0, int(*min_element(x, x + 3))); i <= min(p.w - 1, int(*max_element(x, x + 3))); i++) {
                double a = i + .5 - x[0], b = j + .5 - y[0];
                double u = (a * (y[2] - y[0]) - b * (x[2] - x[0])) / det;
                double v = (b * (x[1] - x[0]) - a * (y[1] - y[0])) / det;
                if (u < 0 || v < 0 || u + v > 1) continue;
                double d = kind ? (1 - u - v) * z[0] + u * z[1] + v * z[2] : -1e4;
                int k = j * p.w + i;
                if (d < depth[k]) continue;
                depth[k] = d;
                img.data[k] = c;
                layer[k] = kind;
            }
        }
    }
    for (int y = 1; y < p.h; y++)
        for (int x = 1; x < p.w; x++) {
            int k = y * p.w + x;
            for (int j : {k - 1, k - p.w}) {
                if (max(layer[k], layer[j]) < 1) continue;
                if (layer[k] == layer[j] && abs(img.data[k].grey() - img.data[j].grey()) < 9 &&
                    abs(depth[k] - depth[j]) < .015)
                    continue;
                bool iron = max(layer[k], layer[j]) == 2;
                overlay.data[k] = iron ? Pixel{255, 72, 200, 255} : Pixel{28, 255, 233, 255};
                auto &q = overlay.data[j];
                q = {byte(q.r * .42), byte(q.g * .42), byte(q.b * .42), 255};
            }
        }
    return img;
}

void draw(Image &out, Image &image, int ox, int oy, const Panel &p, const Run &r, const vector<int> &joins) {
    ox += leftMargin;
    for (int y = 0; y < p.h; y++)
        for (int x = 0; x < p.w; x++) {
            Pixel q = image.at(x, y);
            out.at(x + ox, y + oy) = q.a ? q : Pixel{7, 11, 16, 255};
        }
    auto context = out.canvas();
    auto font = CTFontCreateWithName(CFSTR("HelveticaNeue-Medium"), 13, nullptr);
    auto colour = CGColorCreateGenericRGB(.93, .96, .97, 1);
    const void *keys[] = {kCTFontAttributeName, kCTForegroundColorAttributeName};
    const void *values[] = {font, colour};
    auto attrs = CFDictionaryCreate(nullptr, keys, values, 2, nullptr, nullptr);
    auto label = [&](int n, int x, int y) {
        auto s = CFStringCreateWithFormat(nullptr, nullptr, CFSTR("%d"), n);
        auto text = CFAttributedStringCreate(nullptr, s, attrs);
        auto line = CTLineCreateWithAttributedString(text);
        double width = CTLineGetTypographicBounds(line, nullptr, nullptr, nullptr);
        CGContextSetTextPosition(context, round(ox + x - width / 2), out.h - oy - y);
        CTLineDraw(line, context);
        CFRelease(line);
        CFRelease(text);
        CFRelease(s);
    };
    auto rect = [&](int x, int y, int w, int h, Pixel c) {
        CGContextSetRGBFillColor(context, c.r / 255., c.g / 255., c.b / 255., 1);
        CGContextFillRect(context, CGRectMake(ox + x, out.h - oy - y - h, w, h));
    };
    for (int i = ceil(p.start); i <= p.start + p.w / p.ppm; i++) {
        int x = round(p.sx(i));
        if (x < 10 || x >= p.w - 11) continue;
        rect(x, p.h, 1, 7, ink);
        if (p.ppm >= 29 || !(i % 2)) label(i, x, p.h + 22);
    }
    for (int i = 0; i <= p.top; i++) {
        int y = round(p.sy(i));
        if (y < 9) continue;
        rect(-7, y, 7, 1, ink);
        if (p.ppm >= 24 || !(i % 2)) label(i, -20, y + 5);
    }
    for (double s : {0., r.w}) {
        int x = round(p.sx(s));
        if (x < 0 || x >= p.w) continue;
        rect(x, 0, 2, 17, mark);
        rect(x, p.h - 12, 2, 21, mark);
    }
    for (double s : {0., r.h}) {
        int y = round(p.sy(s));
        rect(-8, y, 21, 2, mark);
        rect(p.w - 13, y, 13, 2, mark);
    }
    for (auto x : joins) {
        rect(x, 0, 2, 8, ink);
        rect(x, p.h - 8, 2, 8, ink);
    }
    CFRelease(attrs);
    CGColorRelease(colour);
    CFRelease(font);
    CGContextRelease(context);
}

// How well the edges in the game lie on edges in the photograph. They are tried at their place and moved aside: a front that was measured
// well fits best where it is, and clearly better than elsewhere. Prints for upright and level edges how much stronger the photograph is
// there than on average, the best such value and how far away it lies; then the tint of the wall in both.
void rate(Image &photo, Image &game, const Panel &p, const Run &r) {
    const int x0 = max(2, int(p.sx(0))), x1 = min(p.w - 3, int(p.sx(r.w)));
    const int y0 = max(2, int(p.sy(r.h - .3))), y1 = min(p.h - 3, int(p.sy(3.4)));
    auto change = [](Image &m, int x, int y, bool level) {
        int sum = 0;
        for (int k = -1; k <= 1; k++)
            sum += level ? m.at(x + k, y + 1).grey() - m.at(x + k, y - 1).grey() : m.at(x + 1, y + k).grey() - m.at(x - 1, y + k).grey();
        return min(48., abs(sum) / 3.);
    };
    for (bool level : {false, true}) {
        vector<pair<int, int>> edge;
        for (int y = y0; y < y1; y++)
            for (int x = x0; x < x1; x++) {
                int j = game.at(x, y).grey() - (level ? game.at(x, y - 1) : game.at(x - 1, y)).grey();
                if (abs(j) > 40) edge.push_back({x, y});
            }
        int reach = int((level ? 1.2 : 1.4) * p.ppm), here = max(1, int(.14 * p.ppm));
        double all = 0, home = 0, best = 0, at = 0;
        for (int d = -reach; d <= reach; d++) {
            double sum = 0, n = 0;
            for (auto [x, y] : edge) {
                int a = level ? x : x + d, b = level ? y + d : y;
                if (a < 2 || b < 2 || a > p.w - 3 || b > p.h - 3 || !photo.at(a, b).a) continue;
                sum += change(photo, a, b, level);
                n++;
            }
            double mean = n > 0 ? sum / n : 0;
            all += mean / (2 * reach + 1);
            if (abs(d) <= here) home = max(home, mean);
            if (mean > best) {
                best = mean;
                at = d / p.ppm;
            }
        }
        all = max(all, .5);
        cout << " " << edge.size() / p.ppm << " " << home / all << " " << best / all << " " << at;
    }
    vector<double> tint[4];
    for (int y = y0; y < y1; y += 2)
        for (int x = x0; x < x1; x += 2) {
            Pixel a = photo.at(x, y), b = game.at(x, y);
            if (!a.a || b.grey() < 130) continue;
            tint[0].push_back(a.r / max(1., double(a.g)));
            tint[1].push_back(a.b / max(1., double(a.g)));
            tint[2].push_back(b.r / max(1., double(b.g)));
            tint[3].push_back(b.b / max(1., double(b.g)));
        }
    for (auto &t : tint) {
        if (!t.empty()) nth_element(t.begin(), t.begin() + t.size() / 2, t.end());
        cout << " " << (t.empty() ? 1 : t[t.size() / 2]);
    }
}

void render(bool rating) {
    string prefix, mesh;
    cin >> quoted(prefix) >> quoted(mesh);
    Run run(cin);
    int count;
    cin >> count;
    vector<View> views;
    for (int i = 0; i < count; i++) {
        Pose c;
        if (!(cin >> c)) throw runtime_error("bad pose");
        views.emplace_back(c, i, cin);
    }
    int parts = ceil(run.w / 26);
    bool proof = !mesh.empty();
    for (int part = 0; part < parts; part++) {
        double lo = part * run.w / parts, hi = (part + 1) * run.w / parts;
        double start = lo - 1.5, end = hi + 1.5, top = run.h + 5;
        int bins = max(1, int(ceil(hi - lo)));
        vector<vector<double>> scores(count);
        vector<double> total(count);
        for (int i = 0; i < count; i++) {
            for (int j = 0; j < bins; j++) {
                double s = lo + (j + .5) * (hi - lo) / bins;
                scores[i].push_back(views[i].quality(run, s));
                total[i] += scores[i].back() / bins;
            }
        }
        vector<int> order(count);
        iota(order.begin(), order.end(), 0);
        stable_sort(order.begin(), order.end(), [&](int a, int b) { return total[a] > total[b]; });
        if (total[order[0]] <= .001) throw runtime_error("no coverage in part " + to_string(part + 1));
        int panels = 1;
        if (parts == 1) {
            while (panels < count && panels < 3 && ((panels + 1) * (leftMargin + 45 * (end - start)) <= 1568) &&
                   total[order[panels]] > .48 * total[order[0]])
                panels++;
        }
        double ppm = min(
            {100., (1568. / panels - leftMargin) / (end - start), (1568. / (proof ? 2 : 1) - lowerMargin) / (top + .55)});
        if (rating) {
            panels = 1;
            ppm = 16;
        }
        Panel p{start, top, ppm, int((end - start) * ppm), int((top + .55) * ppm)};
        Image out(panels * (p.w + leftMargin), (proof ? 2 : 1) * (p.h + lowerMargin), paper);
        cout << part + 1 << " " << ppm;
        for (int j = 0; j < panels; j++) {
            int i = order[j];
            auto image = rectify(views[i], p, run);
            vector<int> joins;
            cout << " " << i << " " << total[i];
            if (panels == 1 && count > 1) {
                // Switch only for a sustained gain. Leave the seam visible
                // rather than making double windows by blending two cameras.
                vector<int> choice(p.w, i);
                int prev = i;
                int last = -p.w;
                for (int x = 0; x < p.w; x++) {
                    int b = clamp(int((p.metres(x) - lo) / (hi - lo) * bins), 0, bins - 1);
                    int best = prev;
                    for (int k : order) {
                        double gain = 0;
                        for (int t = max(0, b - 1); t <= min(bins - 1, b + 1); t++)
                            gain += scores[k][t] - 1.38 * scores[best][t];
                        if ((gain > .24 && x - last > 3 * p.ppm && scores[best][b] < .40) ||
                            (scores[best][b] < .01 && scores[k][b] > .04))
                            best = k;
                    }
                    if (best != prev) last = x;
                    choice[x] = best;

                    prev = best;
                }
                double improvement = 0;
                for (int b = 0; b < bins; b++) {
                    int x = clamp(int(p.sx(lo + (hi - lo) * (b + .5) / bins)), 0, p.w - 1);
                    improvement += scores[choice[x]][b] - scores[i][b];
                }
                if (improvement < total[i] * bins * .10) fill(choice.begin(), choice.end(), i);
                for (int k : order)
                    if (k != i && find(choice.begin(), choice.end(), k) != choice.end()) {
                        auto other = rectify(views[k], p, run);
                        // Move joins up to one metre to a vertical strip of low
                        // disagreement. Never warp one camera to hide a seam.
                        for (int x = 1; x < p.w; x++) {
                            if (choice[x - 1] == choice[x] || (choice[x - 1] != k && choice[x] != k)) continue;
                            int a = choice[x - 1], b = choice[x], cut = x;
                            double low = 1e9;
                            int radius = int(p.ppm);
                            for (int j = max(1, x - radius); j <= min(x + radius, p.w - 1); j++) {
                                double cost = 4 * abs(j - x) / p.ppm;
                                for (int y = 0; y < p.h; y += 5) {
                                    auto q = image.at(j, y), t = other.at(j, y);
                                    cost += (q.a && t.a ? min(80, abs(q.grey() - t.grey())) : 90) * 5. / p.h;
                                }
                                if (cost < low) {
                                    low = cost;
                                    cut = j;
                                }
                            }
                            fill(choice.begin() + min(cut, x), choice.begin() + max(cut, x), cut < x ? b : a);
                            x = max(x, cut);
                        }
                        cout << " " << k << " " << total[k];
                        for (int x = 0; x < p.w; x++)
                            for (int y = 0; y < p.h; y++) {
                                auto q = other.at(x, y);
                                if (q.a && (choice[x] == k || !image.at(x, y).a)) image.at(x, y) = q;
                            }
                    }
                for (int x = 1; x < p.w; x++)
                    if (choice[x - 1] != choice[x]) joins.push_back(x);
            }
            if (rating) {
                Image lines = image;
                auto drawn = game(mesh, p, lines);
                rate(image, drawn, p, run);
                continue;
            }
            int ox = j * (p.w + leftMargin);
            if (proof) {
                auto lower = game(mesh, p, image);
                draw(out, lower, ox, p.h + lowerMargin, p, run, {});
            }
            draw(out, image, ox, 0, p, run, joins);
        }
        if (!rating) out.save(prefix + (parts > 1 ? "-" + to_string(part + 1) : "") + ".jpg");
        cout << endl;
    }
}

// Does the front in the game have the windows of the photograph? The panes the game draws are laid over up to three photographs and moved as
// a whole (2.2 m aside, 1.5 m up or down, a tenth wider or narrower), because a camera is rarely known better than that. Prints for each
// photograph: its index, quality and share of leaves, the number of panes, how many of them have an edge on all four sides at their own
// place and at the best place, and that place: metres aside, metres up, stretch.
void match() {
    string prefix, mesh;
    cin >> quoted(prefix) >> quoted(mesh);
    Run run(cin);
    int count;
    cin >> count;
    vector<View> views;
    for (int i = 0; i < count; i++) {
        Pose c;
        if (!(cin >> c)) throw runtime_error("bad pose");
        views.emplace_back(c, i, cin);
    }
    const double ppm = 20, top = run.h + 2;
    Panel p{-2.5, top, ppm, int((run.w + 5) * ppm), int((top + .5) * ppm)};
    Image lines(p.w, p.h), drawn = game(mesh, p, lines);
    // panes, with the bars between them filled in
    vector<int> pane(p.w * p.h);
    for (int y = 0; y < p.h; y++)
        for (int x = 0, last = -99; x < p.w; x++) {
            Pixel c = drawn.at(x, y);
            if (c.b < c.r + 12 || c.grey() < 45 || c.grey() > 110 || p.height(y) > run.h || p.height(y) < 3) continue;
            if (x - last <= 4)
                for (int k = last + 1; k < x; k++) pane[y * p.w + k] = 1;
            pane[y * p.w + x] = 1;
            last = x;
        }
    struct Box {
        int a, b, c, d;
    };
    vector<Box> boxes;
    for (int s = 0; s < p.w * p.h; s++) {
        if (pane[s] != 1) continue;
        Box q{p.w, 0, p.h, 0};
        vector<int> todo{s};
        pane[s] = 2;
        int area = 0;
        while (!todo.empty()) {
            int k = todo.back(), x = k % p.w, y = k / p.w;
            todo.pop_back();
            area++;
            q = {min(q.a, x), max(q.b, x + 1), min(q.c, y), max(q.d, y + 1)};
            for (int j : {k - 1, k + 1, k - p.w, k + p.w})
                if (j >= 0 && j < p.w * p.h && pane[j] == 1) {
                    pane[j] = 2;
                    todo.push_back(j);
                }
        }
        int w = q.b - q.a, h = q.d - q.c;
        if (w >= 9 && h >= 12 && w < 90 && area > w * h * .6) boxes.push_back(q);
    }
    vector<pair<double, int>> order;
    for (int i = 0; i < count; i++) {
        double q = 0;
        for (int j = 0; j < 12; j++) q += views[i].quality(run, (j + .5) * run.w / 12) / 12;
        order.push_back({-q, i});
    }
    sort(order.begin(), order.end());
    for (int n = 0; n < min(count, 3); n++) {
        auto [q, i] = order[n];
        if (-q < .22 || -q < -.45 * order[0].first) break;
        Image photo = rectify(views[i], p, run);
        // sums of the change across (down each column) and of the change downwards (along each row), so that a side costs two look-ups
        const int W = p.w, H = p.h;
        vector<double> across(W * (H + 1)), down((W + 1) * H);
        double sum = 0, sum2 = 0, all = 0, leaves = 0;
        auto change = [&](int x, int y, bool level) {
            if (x < 2 || y < 2 || x >= W - 2 || y >= H - 2 || !photo.at(x - 2, y).a || !photo.at(x + 1, y).a || !photo.at(x, y - 2).a || !photo.at(x, y + 1).a) return 0.;
            auto g = [&](int d) { return level ? photo.at(x, y + d).grey() : photo.at(x + d, y).grey(); };
            return min(48., max({abs(g(1) - g(-1)), abs(g(0) - g(-2)), abs(g(0) - g(-1))}) * 1.);
        };
        for (int y = 0; y < H; y++)
            for (int x = 0; x < W; x++) {
                double a = change(x, y, false), d = change(x, y, true);
                across[(y + 1) * W + x] = across[y * W + x] + a;
                down[y * (W + 1) + x + 1] = down[y * (W + 1) + x] + d;
                if (p.metres(x) < 0 || p.metres(x) > run.w || p.height(y) < 3.2 || p.height(y) > run.h) continue;
                Pixel c = photo.at(x, y);
                sum += a;
                sum2 += d;
                all++;
                leaves += c.g > c.r + 3 && c.g > c.b + 14;
            }
        if (all < 1) continue;
        double plainA = max(.8, sum / all), plainD = max(.8, sum2 / all);
        auto lie = [&](double dx, double dy, double stretch, double &strength) {
            int good = 0;
            strength = 0;
            for (auto &b : boxes) {
                double middle = W / 2.;
                int x0 = int(lround(middle + (b.a - middle) * stretch + dx)), x1 = int(lround(middle + (b.b - middle) * stretch + dx));
                int y0 = int(lround(b.c - dy)), y1 = int(lround(b.d - dy));
                if (x0 < 0 || y0 < 0 || x1 >= W || y1 >= H) continue;
                auto side = [&](int x) { return (across[y1 * W + x] - across[y0 * W + x]) / (y1 - y0) / plainA; };
                auto edge = [&](int y) { return (down[y * (W + 1) + x1] - down[y * (W + 1) + x0]) / (x1 - x0) / plainD; };
                double u = min(side(x0), side(x1)), v = max(edge(y0), edge(y1));
                strength += min(3., u) + .6 * min(3., v);
                good += u > 1.35 && v > 1.2;
            }
            return good;
        };
        double best = -1, s = 0, at[3]{0, 0, 1};
        for (double stretch : {.92, .96, 1., 1.04, 1.08})
            for (int dy = -30; dy <= 30; dy += 2)
                for (int dx = -44; dx <= 44; dx++) {
                    lie(dx, dy, stretch, s);
                    if (s > best) {
                        best = s;
                        at[0] = dx;
                        at[1] = dy;
                        at[2] = stretch;
                    }
                }
        double home = 0, h = 0;
        for (int dx = -3; dx <= 3; dx++)
            for (int dy = -3; dy <= 3; dy += 3) home = max(home, double(lie(dx, dy, 1, h)));
        int found = lie(at[0], at[1], at[2], s);
        cout << i << " " << -q << " " << leaves / all << " " << boxes.size() << " " << home << " " << found << " " << at[0] / ppm << " " << at[1] / ppm << " " << at[2] << endl;
    }
}
} // namespace plates
int main(int argc, char **argv) {
    try {
        if (argc == 2 && std::string(argv[1]) == "fit")
            plates::rough();
        else if (argc == 2 && std::string(argv[1]) == "bundle")
            plates::bundle();
        else if (argc == 2 && std::string(argv[1]) == "audit")
            plates::audit();
        else if (argc == 2 && std::string(argv[1]) == "match")
            plates::match();
        else
            plates::render(argc == 2 && std::string(argv[1]) == "rate");
    } catch (const std::exception &e) {
        std::cerr << e.what() << std::endl;
        return 1;
    }
}
