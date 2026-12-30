// Metric coordinates are east, south and up. Source coordinates count from
// the top left, with the first pixel centre at (0.5, 0.5).
#pragma once
#include <CoreGraphics/CoreGraphics.h>
#include <ImageIO/ImageIO.h>
#ifdef USE_TURBOJPEG
#include <fstream>
#include <turbojpeg.h>
#endif
#include <algorithm>
#include <array>
#include <cmath>
#include <iomanip>
#include <iostream>
#include <numeric>
#include <string>
#include <vector>

namespace plates {
using namespace std;
constexpr double rad = M_PI / 180;
inline double sq(double a) {
    return a * a;
}
struct Point {
    double x, z;
    Point operator+(Point p) const { return {x + p.x, z + p.z}; }
    Point operator-(Point p) const { return {x - p.x, z - p.z}; }
    Point operator*(double n) const { return {n * x, n * z}; }
    double dot(Point p) const { return x * p.x + z * p.z; }
    Point left() const { return {-z, x}; }
    double length() const { return hypot(x, z); }
};
struct Wall {
    Point a, u;
    double w, h;
    double along(Point p) const { return (p - a).dot(u); }
    double distance(Point p) const { return (p - a).dot(u.left()); }
    Point at(double s) const { return a + u * s; }
};
inline istream &operator>>(istream &in, Wall &w) {
    Point b;
    if (in >> w.a.x >> w.a.z >> b.x >> b.z >> w.h) {
        w.w = (b - w.a).length();
        if (w.w < .001) throw runtime_error("empty wall");
        w.u = (b - w.a) * (1 / w.w);
    }
    return in;
}

struct Pixel {
    unsigned char r, g, b, a;
    int grey() const { return (r + 2 * g + b) / 4; }
};
struct Image {
    int w = 0, h = 0;
    vector<Pixel> data;
    Image() = default;
    Image(int w, int h, Pixel p = {}) : w(w), h(h), data(w * h, p) {}
    Pixel &at(int x, int y) { return data[y * w + x]; }
    CGContextRef canvas() {
        auto space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
        auto c = CGBitmapContextCreate(data.data(), w, h, 8, w * 4, space, kCGImageAlphaPremultipliedLast);
        CGColorSpaceRelease(space);
        if (!c) throw runtime_error("cannot allocate canvas");
        return c;
    }
    static CFURLRef url(const string &path) {
        return CFURLCreateFromFileSystemRepresentation(nullptr, (const UInt8 *)path.data(), path.size(), false);
    }
    void read(const string &path, int size) {
#ifdef USE_TURBOJPEG
        // Decode previews at reduced DCT resolution. No intermediate full
        // panorama, even when the source is a single large JPEG.
        ifstream in(path, ios::binary | ios::ate);
        auto length = in.tellg();
        if (length <= 0 || length > 128 * 1024 * 1024) throw runtime_error("invalid file " + path);
        vector<unsigned char> jpeg(length);
        in.seekg(0);
        in.read((char *)jpeg.data(), length);
        auto decoder = tj3Init(TJINIT_DECOMPRESS);
        if (!decoder) throw runtime_error("JPEG decoder unavailable");
        auto check = [&](int status) {
            if (!status) return;
            string error = tj3GetErrorStr(decoder);
            tj3Destroy(decoder);
            throw runtime_error(path + " " + error);
        };
        check(tj3DecompressHeader(decoder, jpeg.data(), jpeg.size()));
        w = tj3Get(decoder, TJPARAM_JPEGWIDTH);
        h = tj3Get(decoder, TJPARAM_JPEGHEIGHT);
        int divisor = 1;
        while (w > size + size / 3 && divisor < 8) {
            divisor *= 2;
            w = (w + 1) / 2;
            h = (h + 1) / 2;
        }
        if (w < 1 || h < 1 || int64_t(w) * h > 80000000) {
            tj3Destroy(decoder);
            throw runtime_error("invalid image dimensions");
        }
        check(tj3SetScalingFactor(decoder, {1, divisor}));
        data.resize(w * h);
        check(tj3Decompress8(decoder, jpeg.data(), jpeg.size(), (unsigned char *)data.data(), 0, TJPF_RGBA));
        tj3Destroy(decoder);
#else
        auto file = url(path);
        auto src = CGImageSourceCreateWithURL(file, nullptr);
        CFRelease(file);
        if (!src) throw runtime_error("missing " + path);
        auto n = CFNumberCreate(nullptr, kCFNumberIntType, &size);
        const void *keys[] = {kCGImageSourceCreateThumbnailFromImageAlways, kCGImageSourceThumbnailMaxPixelSize};
        const void *values[] = {kCFBooleanTrue, n};
        auto options = CFDictionaryCreate(nullptr, keys, values, 2, nullptr, nullptr);
        auto image = CGImageSourceCreateThumbnailAtIndex(src, 0, options);
        bool ok = image && CGImageSourceGetStatusAtIndex(src, 0) == kCGImageStatusComplete;
        CFRelease(options);
        CFRelease(n);
        CFRelease(src);
        if (!ok) {
            if (image) CGImageRelease(image);
            throw runtime_error("unreadable " + path);
        }
        w = CGImageGetWidth(image);
        h = CGImageGetHeight(image);
        data.resize(w * h);
        auto c = canvas();
        CGContextDrawImage(c, CGRectMake(0, 0, w, h), image);
        CGContextRelease(c);
        CGImageRelease(image);
#endif
    }
    void save(const string &path) {
        auto c = canvas();
        auto image = CGBitmapContextCreateImage(c);
        auto file = url(path);
        auto dst = CGImageDestinationCreateWithURL(file, CFSTR("public.jpeg"), 1, nullptr);
        if (!dst) throw runtime_error("cannot write " + path);
        double quality = .93;
        auto n = CFNumberCreate(nullptr, kCFNumberDoubleType, &quality);
        const void *key = kCGImageDestinationLossyCompressionQuality;
        const void *val = n;
        auto opts = CFDictionaryCreate(nullptr, &key, &val, 1, nullptr, nullptr);
        CGImageDestinationAddImage(dst, image, opts);
        bool ok = CGImageDestinationFinalize(dst);
        CFRelease(opts);
        CFRelease(n);
        CFRelease(dst);
        CFRelease(file);
        CGImageRelease(image);
        CGContextRelease(c);
        if (!ok) throw runtime_error("cannot save " + path);
    }
};

struct Pose {
    Point p;
    double yaw, eye, pitch, roll;
};
inline istream &operator>>(istream &in, Pose &c) {
    return in >> c.p.x >> c.p.z >> c.yaw >> c.eye >> c.pitch >> c.roll;
}
struct Ray {
    double right, up, forward;
};
struct Frame {
    Point right, forward;
    double cp, sp, cr, sr;
    explicit Frame(Pose c)
        : right{cos(c.yaw * rad), sin(c.yaw * rad)}, forward{right.z, -right.x}, cp(cos(c.pitch * rad)),
          sp(sin(c.pitch * rad)), cr(cos(c.roll * rad)), sr(sin(c.roll * rad)) {}
    Ray ray(Point p, double y) const {
        double f = forward.dot(p), r = right.dot(p), u = y * cp - f * sp;
        return {r * cr + u * sr, u * cr - r * sr, f * cp + y * sp};
    }
};
struct Photo {
    Image tile[128];
    int w, h, size;
    double focal;
    bool sphere;
    explicit Photo(istream &in, bool preview = false) {
        string path;
        int count, width;
        double fov;
        if (!(in >> quoted(path) >> fov >> width >> count)) throw runtime_error("bad photo");
        sphere = fov == 360;
        size = 0;
        if (count) {
            size = preview ? 192 : 768;
            w = 16 * size;
            h = 8 * size;
            for (int i = 0; i < count; i++) {
                int x, y;
                if (!(in >> x >> y) || x < 0 || x >= 16 || y < 0 || y >= 8) throw runtime_error("bad tile index");
                auto &t = tile[y * 16 + x];
                t.read(path + "/" + to_string(x) + "_" + to_string(y) + ".jpg", size);
                if (t.w != size || t.h != size) throw runtime_error("wrong tile dimensions");
            }
        } else {
            tile[0].read(path, min(width, preview ? 3072 : 12288));
            w = tile[0].w;
            h = tile[0].h;
        }
        focal = w / (sphere ? 2 * M_PI : 2 * tan(fov * rad / 2));
    }
    Point project(Ray r) const {
        if (sphere)
            return {w * .5 + focal * atan2(r.right, r.forward), h * (.5 - atan2(r.up, hypot(r.right, r.forward)) / M_PI)};
        if (r.forward <= .01) return {-1e5, -1e5};
        return {w * .5 + focal * r.right / r.forward, h * .5 - focal * r.up / r.forward};
    }
    Pixel get(int x, int y) const {
        if (sphere) {
            if (x < 0) x += w;
            if (x >= w) x -= w;
        }
        if ((unsigned)x >= w || (unsigned)y >= h) return {};
        if (!size) return tile[0].data[y * w + x];
        auto &t = tile[(y / size) * 16 + x / size];
        if (!t.w) return {};
        return t.data[(y % size) * size + x % size];
    }
    Pixel sample(Ray r) const {
        auto q = project(r);
        return get(floor(q.x), floor(q.z));
    }
};
} // namespace plates
