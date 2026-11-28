// Port of the Swift checks. Plain asserts: no test framework to install on any platform.
#include "snow.hpp"
#include <algorithm>
#include <cmath>
#include <cstdio>
#include <functional>
#include <vector>

using namespace snow;

static int failures = 0;
#define CHECK(x) do { if (!(x)) { std::printf("FAIL %s:%d  %s\n", __func__, __LINE__, #x); ++failures; } } while (0)

static void run(World& w, int steps, float dt = 1.f / 60) { for (int i = 0; i < steps; ++i) w.step(dt); }
static Snapshot snap(uint64_t id, float x = 300, float y = 400, float w = 300, float h = 200) { return {id, {x, y, w, h}}; }
static float mass(const World& w) { float m = 0; for (auto& win : w.windows) m += win.pile.mass(); return m; }
static int airborne(const World& w) { int n = 0; for (auto& f : w.flakes) n += !f.loose; return n; }
static World quiet(uint64_t seed = 7) { World w(1000, 800, 0, seed); w.spawnsSnow = false; w.flakes.clear(); return w; }
static World snowy(std::vector<Snapshot> s, float topInset = 0) {
    World w(1000, 800, topInset, 3); w.spawnsSnow = false; w.flakes.clear(); w.sync(s);
    for (auto& win : w.windows) win.pile.fill(1);
    run(w, 120); return w;
}

static void pile() {
    SplitMix64 rng(1);
    Pile p(200, 12, rng);
    for (int i = 0; i < 20000; ++i) p.deposit(int(rng.unit() * p.h.size()));
    for (size_t c = 0; c < p.h.size(); ++c) CHECK(p.h[c] >= 0 && p.h[c] <= p.cap[c]);
    CHECK(p.mass() > 0);
    Pile q(200, 12, rng); q.h[50] = 100; q.slump(0, int(q.h.size()) - 1, 200);
    CHECK(std::fabs(q.mass() - 100) < 0.01f);
    for (size_t c = 1; c < q.h.size(); ++c) CHECK(std::fabs(q.h[c] - q.h[c - 1]) <= 1.7f);
    for (float width : {0.f, 1.f, 3.f, 5.f, 9.f}) {
        Pile n(width, 12, rng); n.deposit(0); n.slump(0, int(n.h.size()) - 1, 3); n.fill(1);
        n.resize(300, 12, rng); CHECK(n.h.size() == 150 && n.cap.size() == 150);
        n.resize(width, 12, rng); CHECK(n.h.size() == size_t(width / 2));
    }
}

static float lostAfterDrag(float speed, float seconds) {
    World w = quiet(); Snapshot s = snap(1, 10, 400, 213, 200); w.sync({s}); w.windows[0].pile.fill(1); run(w, 120);
    float before = w.windows[0].pile.mass();
    for (int i = 0; i < int(std::lround(seconds * 60)); ++i) { s.frame.x += speed / 60; w.sync({s}); w.step(1.f / 60); }
    run(w, 60);
    return 1 - w.windows[0].pile.mass() / before;
}
static void motion() {
    CHECK(lostAfterDrag(0, 1) < 0.01f);
    float slow = lostAfterDrag(60, 1), fast = lostAfterDrag(900, 0.35f), fling = lostAfterDrag(2200, 0.15f);
    std::printf("lost slow %.3f fast %.3f fling %.3f\n", slow, fast, fling);
    CHECK(slow >= 0.01f && slow <= 0.12f);
    CHECK(fast >= 0.25f && fast <= 0.50f);
    CHECK(fling >= 0.90f);
    World w = quiet(); Snapshot s = snap(1, 300, 400, 213, 200); w.sync({s}); w.windows[0].pile.fill(1);
    for (int turn = 0; turn < 20; ++turn) for (int i = 0; i < 12; ++i) { s.frame.x += (turn % 2 ? -2000.f : 2000.f) / 60; w.sync({s}); w.step(1.f / 60); }
    for (float v : w.windows[0].pile.h) CHECK(std::isfinite(v) && v >= 0);
    World c = quiet(); c.sync({snap(1, 200, 600, 400, 100), snap(2, 300, 300, 200, 100)}); c.windows[1].pile.fill(1);
    float dropped = c.windows[1].pile.mass(); c.crumble(1, {0, 0}, 0.2f); c.windows.erase(c.windows.begin() + 1); run(c, 240);
    CHECK(c.windows[0].pile.mass() >= 0.85f * dropped);
}

static void flakes() {
    World w(1000, 800, 0, 1);
    CHECK(w.flakes.size() == 600);
    CHECK(std::count_if(w.flakes.begin(), w.flakes.end(), [](const Flake& f) { return f.pos.y > 400; }) >= 200);
    w.flakes.clear();
    for (int i = 0; i < 600; ++i) { size_t before = w.flakes.size(); w.spawn(1.f / 60);
        for (size_t k = before; k < w.flakes.size(); ++k) CHECK(w.flakes[k].pos.y < 0 && w.flakes[k].pos.x >= 0 && w.flakes[k].pos.x <= 1000); }
    float lo = 0, hi = 0, sum = 0;
    for (int i = 0; i < 600; ++i) { float v = World::drift(400, 1, i / 10.f); lo = std::min(lo, v); hi = std::max(hi, v); sum += v; }
    CHECK(lo < -20 && hi > 20 && lo >= -75 && hi <= 75 && std::fabs(sum / 600) < 12);
    World m(1000, 800, 0, 2); run(m, 3600); CHECK(m.flakes.size() >= 350 && m.flakes.size() <= 650);
    World n = quiet(11); n.sync({snap(1, 300, 500, 300, 100)});
    for (int i = 0; i < 200; ++i) { Flake f = Flake::grain(n.rng); f.z = 0.95f; f.pos = {310.f + i, 470}; n.flakes.push_back(f); }
    run(n, 1200); CHECK(n.windows[0].pile.mass() > 0);
    World hidden(1000, 800, 0, 11); hidden.sync({snap(1, 300, 500, 200, 100), snap(2, 280, 480, 240, 100)}); run(hidden, 3600);
    CHECK(hidden.windows[0].pile.mass() == 0 && hidden.windows[1].pile.mass() > 0);
    World thin(1000, 800, 0, 11); thin.sync({snap(1, 300, 500, 300, 100)}); run(thin, 180 * 60);
    auto& p = thin.windows[0].pile;
    for (size_t c = 0; c < p.h.size(); ++c) CHECK(p.h[c] <= p.cap[c] * 1.3f + 4 && p.h[c] <= 14);
    CHECK(p.mass() > 0);
    CHECK(thin.flakes.size() <= 7000 && thin.flakes.size() > 100);
    for (auto& f : thin.flakes) CHECK(f.pos.x >= -80 && f.pos.x <= 1080 && f.pos.y < 800);
}

static void syncing() {
    { World w = snowy({snap(1, 0), snap(2, 500)}); w.sync({snap(1, 0)}); run(w, 18); CHECK(!w.lumps.empty()); CHECK(w.windows.size() == 1); }
    { std::vector<Snapshot> all{snap(1, 0, 400, 200), snap(2, 300, 400, 200), snap(3, 600, 400, 200)}; World w = snowy(all); float m = mass(w);
      w.sync({}); CHECK(w.lumps.empty() && w.windows.empty()); w.sync(all); CHECK(mass(w) == m); }
    { World w = snowy({snap(1)}); float m = mass(w); w.sync({}, true); CHECK(w.lumps.empty()); w.sync({snap(1)}, true); CHECK(mass(w) == m); }
    { World w = snowy({snap(1)}); w.sync({snap(1, 450, 400, 150)}); run(w, 1); CHECK(w.lumps.empty()); CHECK(w.windows[0].pile.h.size() == 75); }
    { World w = snowy({snap(1, 0, 400, 150)}); float m = mass(w); w.sync({snap(1, 800, 400, 150)}); run(w, 180); CHECK(mass(w) < 0.1f * m); }
    { World w = snowy({snap(1, 0, 400, 150), snap(2, 400, 400, 150)}); float m = w.windows[0].pile.mass(); w.settle(); w.sync({snap(1, 800, 400, 150)}); run(w, 1);
      CHECK(w.lumps.empty()); CHECK(std::fabs(w.windows[0].pile.mass() - m) < 0.01f * m); }
    { World w(1000, 800, 25, 4); w.sync({snap(1, 300, 25, 600)}); run(w, 3600); CHECK(mass(w) == 0); }
    { World w = snowy({snap(1, 300, 60)}, 25); w.sync({snap(1, 300, 25)}); size_t n = w.lumps.size(); CHECK(n > 0); w.sync({snap(1, 300, 25)}); CHECK(w.lumps.size() == n && mass(w) == 0); }
    { World w(1000, 800, 0, 5); for (int i = 0; i < 600; ++i) { float width = i % 2 ? 2000 : 80;
        w.sync({snap(1, -500, 400, width), snap(2, 990, 400, width), snap(3, 300, 900, width)}); run(w, 1); }
      for (auto& win : w.windows) for (float v : win.pile.h) CHECK(std::isfinite(v)); }
    Rect screen{0, 0, 1000, 800};
    CHECK(hasFullScreen({snap(1, 0, 0, 1000, 800)}, screen));
    CHECK(!hasFullScreen({snap(1, 0, 25, 1000, 775)}, screen));
    { World w = snowy({snap(1, 100, 400, 400)}); CHECK(!w.sync({snap(1, 100, 400, 400)})); CHECK(w.sync({snap(1, 110, 400, 400)})); }
    { World w = snowy({snap(1, 0, 400, 400)}); float m = mass(w); w.sync({snap(1, 600, 400, 400)}, false, true); run(w, 90, 1.f / 30); CHECK(mass(w) < 0.1f * m); }
    { World w = snowy({snap(1)}); float m = mass(w); w.sync({}); run(w, 3, 1.f / 30); w.sync({}, true); run(w, 30, 1.f / 30); CHECK(w.lumps.empty()); w.sync({snap(1)}, true); CHECK(mass(w) == m); }
    { World w = snowy({snap(1)}); w.sync({}); w.sync({}); run(w, 12, 1.f / 30); CHECK(!w.lumps.empty() && w.windows.empty()); }
}

static float lostMovingByItself(float speed) {
    World w = snowy({snap(1, 100, 400, 400)}); Polling polling; float before = mass(w), x = 100;
    for (int frame = 0; frame < 90; ++frame) {
        double now = 100 + frame / 30.0;
        if (frame >= 7 && frame < 37) x += speed / 30;
        if (polling.shouldRead(now, false) && w.sync({snap(1, x, 400, 400)}, false, polling.stale)) polling.noteMovement(now);
        w.step(1.f / 30);
    }
    return 1 - mass(w) / before;
}

static int reads(Polling& p, double from, double seconds, bool down) {
    int n = 0; for (int f = 0; f < int(seconds * 60); ++f) n += p.shouldRead(from + f / 60.0, down); return n;
}
static void polling() {
    float gentle = lostMovingByItself(200), brisk = lostMovingByItself(400);
    CHECK(gentle > 0.01f && gentle < 0.15f); CHECK(brisk < 0.30f);
    { Polling p; int n = reads(p, 100, 1, false); CHECK(n >= 4 && n <= 6); }
    { Polling p; int n = 0; for (int f = 0; f < 60; ++f) { double now = 100 + f / 60.0; if (p.shouldRead(now, true)) { ++n; p.noteMovement(now); } } CHECK(n == 60); }
    { Polling p; CHECK(reads(p, 100, 0.5, true) == 30); CHECK(reads(p, 101, 1, true) <= 6); }
    { Polling p; p.noteMovement(101); CHECK(reads(p, 101, 0.4, false) == 24); CHECK(reads(p, 102, 1, false) <= 6); }
    { Polling p; p.shouldRead(100, false); p.force(); CHECK(p.shouldRead(100.001, false)); }
}

static void clearing() {
    { World w = quiet(9); w.sync({snap(1)}); w.windows[0].pile.fill(1); auto before = w.windows[0].pile.h; w.sweep({450, 395}, 10); auto& after = w.windows[0].pile.h;
      CHECK(after[75] < before[75]); CHECK(std::equal(after.begin(), after.begin() + 30, before.begin())); CHECK(std::equal(after.end() - 30, after.end(), before.end() - 30)); CHECK(!w.flakes.empty()); }
    { World w = quiet(9); w.sync({snap(1), snap(2, 250, 380, 400, 100)}); w.windows[0].pile.fill(1); auto before = w.windows[0].pile.h; w.sweep({450, 395}, 10); CHECK(w.windows[0].pile.h == before); }
    { World w = quiet(9); w.sync({snap(1)}); w.windows[0].pile.fill(1); float m = mass(w); w.blow(); run(w, 180); CHECK(mass(w) < 0.1f * m); }
}

static void settings() {
    CHECK(airborne(World(1000, 800, 0, 1, Amount::light)) == 250);
    CHECK(airborne(World(1000, 800, 0, 1, Amount::normal)) == 600);
    CHECK(airborne(World(1000, 800, 0, 1, Amount::heavy)) == 1500);
    { World w(1000, 800, 0, 1, Amount::heavy); w.setAmount(Amount::light); CHECK(airborne(w) == 250); }
    { World w(1000, 800, 0, 1, Amount::light); w.setAmount(Amount::heavy); CHECK(airborne(w) == 250); run(w, 3600); CHECK(airborne(w) >= 900 && airborne(w) <= 1500); }
    std::vector<Snapshot> two{snap(1, 200, 600, 400, 100), snap(2, 300, 300, 200, 100)};
    { World w(1000, 800, 0, 6); w.sync(two); w.setPilesSnow(false); run(w, 3600); CHECK(mass(w) == 0); for (auto& f : w.flakes) CHECK(!f.riding); }
    { World w(1000, 800, 0, 6); w.sync(two); for (auto& win : w.windows) win.pile.fill(1); w.crumble(1, {0, 0}, 0.2f); w.setPilesSnow(false); CHECK(mass(w) == 0 && w.lumps.empty()); run(w, 300); CHECK(mass(w) == 0); }
    { World w(1000, 800, 0, 6); w.sync(two); for (auto& win : w.windows) win.pile.fill(1); w.sync({}, true); w.setPilesSnow(false); w.sync(two, true); CHECK(mass(w) == 0); }
    { World w(1000, 800, 0, 6); w.sync(two); w.setPilesSnow(false); run(w, 300); w.setPilesSnow(true); run(w, 3600); CHECK(mass(w) > 0); }
}

static void covered() {
    Rect usable{0, 25, 1000, 700};
    auto c = [&](std::vector<Snapshot> s) { return hidesAllSnow(s, usable, 25); };
    CHECK(c({snap(1, 0, 25, 1000, 700)}));
    CHECK(c({snap(1, 0, 25, 500, 700), snap(2, 500, 25, 500, 700)}));
    CHECK(!c({})); CHECK(!c({snap(1, 100, 100, 400, 300)})); CHECK(!c({snap(1, 0, 25, 400, 700), snap(2, 600, 25, 400, 700)}));
    CHECK(!c({snap(1, 0, 25, 1000, 700), snap(2, 300, 300, 300, 200)}));
    CHECK(c({snap(2, 300, 300, 300, 200), snap(1, 0, 25, 1000, 700)}));
}

static void drawing() {
    for (int kind = 0; kind < 4; ++kind) {
        std::vector<uint8_t> px = sprite(Kind(kind));
        CHECK(px.size() == 64 * 64 * 4);
        auto alpha = [&](int x, int y) { return px[(y * 64 + x) * 4 + 3]; };
        CHECK(alpha(32, 32) > 200); CHECK(alpha(0, 0) == 0); CHECK(alpha(63, 63) == 0);
        for (size_t i = 0; i < px.size(); i += 4) CHECK(px[i] == px[i + 3]);   // premultiplied white
    }
    World w = quiet(); w.sync({snap(1), snap(2, 700, 500, 200, 100)}); w.windows[0].pile.fill(1);
    Flake f = Flake::grain(w.rng); f.pos = {10, 10}; w.flakes.push_back(f);
    DrawList d; buildDrawList(w, d);
    CHECK(d.behind.size() == 1); CHECK(d.windows.size() == 2);
    CHECK(d.windows[0].pileCount > 0 && d.windows[0].pileCount % 3 == 0); CHECK(d.windows[1].pileCount == 0);
    CHECK(d.solids.size() == size_t(d.windows[0].pileCount));
    CHECK(d.windows[0].outlineCount > 2 && d.windows[1].outlineCount == 0);
    CHECK(d.windows[0].crest < w.windows[0].frame.y && d.outline[d.windows[0].outlineStart].y == w.windows[0].frame.y + 1);
}

int main() {
    pile(); motion(); flakes(); syncing(); polling(); clearing(); settings(); covered(); drawing();
    std::printf("%s (%d failures)\n", failures ? "FAILED" : "all checks passed", failures);
    return failures ? 1 : 0;
}
