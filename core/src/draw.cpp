#include "snow.hpp"
#include <algorithm>
#include <cmath>
#include <utility>

namespace snow {
namespace {

Sprite spriteFor(const Flake& f, float time) {
    float z = f.z;
    float size = f.kind == Kind::dot ? 0.8f + z * 1.3f : f.kind == Kind::soft ? 2 + z * 2.8f
               : f.kind == Kind::star ? 3 + z * 2.5f : 4.5f + z * 4.5f;
    bool spins = f.kind == Kind::star || f.kind == Kind::crystal;
    return {f.pos.x, f.pos.y, size, spins ? f.phase + time * f.spin : 0, 0.35f + 0.65f * z, uint32_t(f.kind)};
}

// the outline of one pile as triangles, white at the crest and #cfdcf0 at the window's edge
void addPile(const Window& window, DrawList& list, WindowDraw& d) {
    std::vector<Solid>& out = list.solids;
    const auto& h = window.pile.h;
    int n = int(h.size());
    if (n == 0) return;
    // average neighbours for drawing only, so the outline has no teeth
    auto at = [&](int c) {
        float sum = 0;
        for (int k = -3; k <= 3; ++k) sum += h[std::max(0, std::min(n - 1, c + k))];
        return sum / 7;
    };
    float x = window.frame.x, y = window.frame.y, base = y + 1, tallest = 0;
    std::vector<Vec> top;
    Vec start{x, base};
    for (int c = 0; c < n; c += 2) {
        float v = at(c), next = at(std::min(n - 1, c + 2));
        tallest = std::max(tallest, v);
        Vec control{x + c * Pile::column, y - v};
        Vec end{x + (c + 1) * Pile::column, y - (v + next) / 2};
        for (int step = 0; step < 4; ++step) {
            float t = step / 4.f, u = 1 - t;
            top.push_back({start.x * u * u + control.x * 2 * u * t + end.x * t * t,
                           start.y * u * u + control.y * 2 * u * t + end.y * t * t});
        }
        start = end;
    }
    top.push_back(start);
    top.push_back({x + n * Pile::column, base});
    if (tallest < 0.3f) return;
    d.crest = y - tallest;
    d.outlineStart = uint32_t(list.outline.size());
    list.outline.push_back({x, base});
    list.outline.insert(list.outline.end(), top.begin() + 1, top.end());
    d.outlineCount = uint32_t(list.outline.size()) - d.outlineStart;
    auto vertex = [&](Vec p) {
        float t = std::min(std::max((p.y - (y - tallest)) / tallest, 0.f), 1.f);
        auto mix = [t](float low) { return 1 - t + low * t; };
        out.push_back({p.x, p.y, mix(207 / 255.f), mix(220 / 255.f), mix(240 / 255.f), 1});
    };
    for (size_t i = 0; i + 1 < top.size(); ++i) {
        Vec a = top[i], b = top[i + 1], floorA{a.x, base}, floorB{b.x, base};
        vertex(a); vertex(b); vertex(floorB);
        vertex(a); vertex(floorB); vertex(floorA);
    }
}

float distanceToSegment(float px, float py, float ax, float ay, float bx, float by) {
    float dx = bx - ax, dy = by - ay, length = dx * dx + dy * dy;
    float t = length > 0 ? std::min(std::max(((px - ax) * dx + (py - ay) * dy) / length, 0.f), 1.f) : 0;
    return std::hypot(px - ax - dx * t, py - ay - dy * t);
}

}  // namespace

void buildDrawList(const World& world, DrawList& out) {
    out.behind.clear(); out.riders.clear(); out.solids.clear(); out.outline.clear(); out.windows.clear();
    // a clod is a loose bunch of powder that opens up as it falls
    for (const Lump& lump : world.lumps) {
        float open = 1 + lump.age * 1.6f, tall = open * (1 + std::min(0.8f, lump.age * 2));
        float alpha = std::max(0.55f, 1 - lump.age * 0.5f);
        for (const auto& bit : lump.bits)
            out.behind.push_back({lump.pos.x + bit[0] * open * lump.radius, lump.pos.y + bit[1] * tall * lump.radius,
                                  bit[2], 0, alpha, uint32_t(Kind::dot)});
    }
    for (const Flake& f : world.flakes)
        if (!f.riding) out.behind.push_back(spriteFor(f, world.time));
    for (const Window& window : world.windows) {
        WindowDraw d;
        d.frame = window.frame;
        d.pileStart = uint32_t(out.solids.size());
        d.riderStart = uint32_t(out.riders.size());
        addPile(window, out, d);
        for (const Flake& f : world.flakes)
            if (f.riding && f.ride.window == window.id) out.riders.push_back(spriteFor(f, world.time));
        d.pileCount = uint32_t(out.solids.size()) - d.pileStart;
        d.riderCount = uint32_t(out.riders.size()) - d.riderStart;
        out.windows.push_back(d);
    }
}

// the four flake shapes: two soft dots, six plain arms, six branched arms
std::vector<uint8_t> sprite(Kind kind) {
    std::vector<uint8_t> pixels(spriteSize * spriteSize * 4);
    struct Segment { float ax, ay, bx, by; };
    std::vector<Segment> segments;
    float lineWidth = kind == Kind::star ? 6.f : 3.5f;
    if (kind == Kind::star || kind == Kind::crystal)
        for (int arm = 0; arm < 6; ++arm) {
            float a = arm * 3.14159265358979f / 3, c = std::cos(a), s = std::sin(a);
            auto add = [&](float x0, float y0, float x1, float y1) {
                segments.push_back({x0 * c - y0 * s, x0 * s + y0 * c, x1 * c - y1 * s, x1 * s + y1 * c});
            };
            add(0, 0, 0, -28);
            if (kind == Kind::crystal)
                for (auto [at, length] : {std::pair<float, float>{11, 7}, {20, 5}}) {
                    add(-length, -at - length, 0, -at);
                    add(0, -at, length, -at - length);
                }
        }
    for (int row = 0; row < spriteSize; ++row)
        for (int column = 0; column < spriteSize; ++column) {
            float x = column + 0.5f - 32, y = row + 0.5f - 32, alpha = 0;
            if (segments.empty()) {
                float core = kind == Kind::dot ? 0.65f : 0.25f, r = std::hypot(x, y) / 32, mid = 208 / 255.f;
                alpha = r < core ? 1 + (mid - 1) * r / core : r < 1 ? mid * (1 - (r - core) / (1 - core)) : 0;
            } else {
                for (const Segment& s : segments)
                    alpha = std::max(alpha, std::min(std::max(lineWidth / 2 + 0.5f - distanceToSegment(x, y, s.ax, s.ay, s.bx, s.by), 0.f), 1.f));
            }
            uint8_t v = uint8_t(std::lround(alpha * 255));
            std::fill_n(&pixels[(row * spriteSize + column) * 4], 4, v);
        }
    return pixels;
}

}  // namespace snow
