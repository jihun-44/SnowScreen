#include "snow.hpp"
#include <algorithm>
#include <cmath>

namespace snow {
namespace {
constexpr float depth = 12, gravity = 700, grainMass = 1.3f;
constexpr int maxFlakes = 7000;
// pt/s²: starts sliding / whole cap goes / dropped from under it
constexpr float slip = 5000, fling = 24000, lift = 12000, friction = 900, maxSlide = 200;
constexpr float pi = 3.14159265358979f;
constexpr size_t stashLimit = 100;
}

uint64_t SplitMix64::next() {
    state += 0x9E3779B97F4A7C15ull;
    uint64_t z = state;
    z = (z ^ (z >> 30)) * 0xBF58476D1CE4E5B9ull;
    z = (z ^ (z >> 27)) * 0x94D049BB133111EBull;
    return z ^ (z >> 31);
}

// ---- pile ----

static std::vector<float> ceiling(float width, float maxDepth, SplitMix64& rng) {
    int n = std::max(0, int(width / Pile::column));
    float p = rng.unit() * 7, q = rng.unit() * 7;
    std::vector<float> cap(n);
    for (int c = 0; c < n; ++c) {
        float t = std::min(1.f, (std::min(c, n - 1 - c) * Pile::column + 1) / 40);
        float wave = 0.8f + 0.12f * std::sin(c * 0.035f + p) + 0.08f * std::sin(c * 0.09f + q);
        cap[c] = maxDepth * std::sqrt(t * (2 - t)) * wave;
    }
    return cap;
}

Pile::Pile(float width, float maxDepth, SplitMix64& rng) : cap(ceiling(width, maxDepth, rng)) { h.assign(cap.size(), 0); }

float Pile::mass() const { float m = 0; for (float v : h) m += v; return m; }

float Pile::slope(int c) const {
    if (h.empty()) return 0;
    int last = int(h.size()) - 1;
    return (h[std::min(std::max(c + 4, 0), last)] - h[std::min(std::max(c - 4, 0), last)]) / (8 * column);
}

void Pile::deposit(int at) {
    int n = int(h.size());
    if (n == 0) return;
    int c = std::min(std::max(at, 0), n - 1);
    // slide downhill while the slope is steeper than snow can hold
    for (int i = 0; i < 16; ++i) {
        if (c > 0 && h[c] - h[c - 1] > 1.2f) --c;
        else if (c < n - 1 && h[c] - h[c + 1] > 1.2f) ++c;
        else break;
    }
    static const float kernel[5] = {0.12f, 0.3f, 0.45f, 0.3f, 0.12f};
    for (int i = 0; i < 5; ++i) {
        int k = c + i - 2;
        if (k >= 0 && k < n) h[k] = std::max(h[k], std::min(cap[k], h[k] + kernel[i]));
    }
}

void Pile::slump(int from, int to, int passes) {
    int a = std::max(from, 0), b = std::min(to, int(h.size()) - 1);
    if (a >= b) return;
    for (int pass = 0; pass < passes; ++pass)
        for (int k = a; k < b; ++k) {
            float d = h[k] - h[k + 1], extra = std::fabs(d) - 1.6f;
            if (extra > 0) {
                float move = (d > 0 ? extra : -extra) / 2;
                h[k] -= move;
                h[k + 1] += move;
            }
        }
}

void Pile::add(float m, int c, float radius) {
    int half = std::max(3, int(std::lround(radius * 1.4f / column)));
    int lo = std::max(0, c - half), hi = std::min(int(h.size()) - 1, c + half);
    if (lo > hi) return;
    auto weight = [&](int k) { return 1 + std::cos(pi * float(k - c) / float(half + 1)); };
    float total = 0;
    for (int k = lo; k <= hi; ++k) total += weight(k);
    for (int k = lo; k <= hi; ++k) h[k] += m * weight(k) / total;
    int a = std::max(0, lo - half), b = std::min(int(h.size()) - 1, hi + half);
    slump(a, b, 8);
    // shortcut: an overfull pile just drops the excess; pour it onward if that ever shows
    for (int k = a; k <= b; ++k) h[k] = std::min(h[k], cap[k] * 1.3f + 4);
}

void Pile::fill(float ratio) {
    for (size_t c = 0; c < h.size(); ++c) h[c] = cap[c] * ratio * (0.9f + 0.1f * std::sin(c * 0.13f));
}

void Pile::resize(float width, float maxDepth, SplitMix64& rng) {
    std::vector<float> old = h;
    cap = ceiling(width, maxDepth, rng);
    h.assign(cap.size(), 0);
    if (old.empty()) return;
    for (size_t i = 0; i < h.size(); ++i) {
        float at = std::min(std::max((i + 0.5f) / h.size() * old.size() - 0.5f, 0.f), float(old.size() - 1));
        size_t k = size_t(at), next = std::min(k + 1, old.size() - 1);
        h[i] = old[k] + (old[next] - old[k]) * (at - k);
    }
}

// ---- flakes ----

Flake Flake::grain(SplitMix64& rng) {
    Flake f;
    f.z = std::pow(rng.unit(), 1.6f);   // depth: far flakes are small, faint and slow
    float roll = rng.unit();
    f.kind = f.z > 0.5f && roll < 0.3f ? Kind::crystal
           : f.z > 0.3f && roll < 0.45f ? Kind::star
           : f.z > 0.35f && roll < 0.75f ? Kind::soft : Kind::dot;
    float slow = f.kind == Kind::crystal || f.kind == Kind::star ? 0.8f : 1;   // flat flakes float
    f.fall = (16 + f.z * 48 + rng.unit() * 10) * slow;
    f.phase = rng.unit() * 7;
    f.frequency = 0.8f + rng.unit() * 1.8f;
    f.spin = (rng.unit() - 0.5f) * 1.4f;
    return f;
}

// ---- window ----

void Window::slide(float dt) {
    if (slideSpeed == 0 && std::fabs(slideOffset) < 1) return;
    int n = int(pile.h.size());
    slideOffset += slideSpeed * dt / Pile::column;
    float whole = std::trunc(slideOffset);
    slideOffset -= whole;
    int k = std::min(std::max(int(whole), -n), n);
    auto& h = pile.h;
    if (k > 0) {
        for (int c = n - k; c < n; ++c) over[1] += h[c];
        std::move_backward(h.begin(), h.end() - k, h.end());
        std::fill(h.begin(), h.begin() + k, 0.f);
    } else if (k < 0) {
        for (int c = 0; c < -k; ++c) over[0] += h[c];
        std::move(h.begin() - k, h.end(), h.begin());
        std::fill(h.end() + k, h.end(), 0.f);
    }
    if (k != 0) pile.slump(0, n - 1, 3);
    float speed = std::max(0.f, std::fabs(slideSpeed) - friction * dt);
    slideSpeed = slideSpeed < 0 ? -speed : speed;
}

void Window::creep(float dx, float distance) {
    if (distance <= 0) return;
    int n = int(pile.h.size());
    float part = std::min(0.5f, distance * 0.0008f);
    slideOffset -= dx * 0.1f / Pile::column;
    for (int d = 0; d < std::min(24, n); ++d)
        for (int side = 0; side < 2; ++side) {
            int c = side == 1 ? n - 1 - d : d;
            float out = pile.h[c] * part;
            pile.h[c] -= out;
            over[side] += out;
        }
}

void Window::clearSnow() {
    std::fill(pile.h.begin(), pile.h.end(), 0.f);
    over[0] = over[1] = 0;
}

void Window::rest(Vec origin) {
    previous = origin;
    velocity = {};
    slideSpeed = slideOffset = 0;
}

// ---- world ----

World::World(float w, float h, float top, uint64_t seed, Amount a)
    : width(w), height(h), topInset(top), rng(seed), amount(a) { fillSky(); }

void World::step(float dt) {
    time += dt;
    finishClosing();
    for (size_t i = 0; i < windows.size(); ++i) move(i, dt);
    blowAway(dt);
    spawn(dt);
    dropLumps(dt);
    moveFlakes(dt);
    for (auto& window : windows) window.previous = {window.frame.x, window.frame.y};
}

void World::setPilesSnow(bool on) {
    pilesSnow = on;
    if (on) return;
    for (auto& w : windows) w.clearSnow();
    for (auto& w : stash) w.clearSnow();
    for (auto& c : closing) c.window.clearSnow();
    lumps.clear();
    flakes.erase(std::remove_if(flakes.begin(), flakes.end(), [](const Flake& f) { return f.riding; }), flakes.end());
}

bool World::isCovered(float x, float y, size_t above) const {
    for (size_t i = above + 1; i < windows.size(); ++i)
        if (windows[i].frame.contains(x, y)) return true;
    return false;
}

// ---- motion ----

void World::move(size_t i, float dt) {
    Window& window = windows[i];
    Vec moved{window.frame.x - window.previous.x, window.frame.y - window.previous.y};
    float k = std::min(1.f, dt * 12);
    Vec velocity{window.velocity.x + (moved.x / dt - window.velocity.x) * k,
                 window.velocity.y + (moved.y / dt - window.velocity.y) * k};
    Vec change{velocity.x - window.velocity.x, velocity.y - window.velocity.y};
    float acceleration = std::hypot(change.x, change.y) / dt;

    if (std::fabs(change.x / dt) > fling || change.y / dt > lift) {
        // from where the window was: the snow is left behind, even when the window teleports
        Vec from = window.previous;
        crumble(i, window.velocity, 0.12f, &from);
        window.slideSpeed = 0;
    } else if (acceleration > slip) {
        // inertia: only the part of the jolt that friction can't hold
        float push = change.x * (1 - slip / acceleration);
        window.slideSpeed = std::min(std::max(window.slideSpeed - push, -maxSlide), maxSlide);
    }
    window.velocity = velocity;
    window.creep(moved.x, std::hypot(moved.x, moved.y));
    window.slide(dt);
    shed(i, dt);
}

void World::crumble(size_t index, Vec velocity, float spread, const Vec* from) {
    Vec origin = from ? *from : Vec{windows[index].frame.x, windows[index].frame.y};
    int count = int(windows[index].pile.h.size());
    for (int c = 0; c < count;) {
        int n = 3 + int(rng.unit() * 4);
        float m = 0;
        for (int k = c; k < std::min(count, c + n); ++k) {
            m += windows[index].pile.h[k];
            windows[index].pile.h[k] = 0;
        }
        if (m > 3) {
            Vec position{origin.x + (c + n / 2.f) * Pile::column, origin.y - m / n / 2};
            Vec drifting{velocity.x + (rng.unit() - 0.5f) * 24, velocity.y};
            addLump(position, m, drifting, rng.unit() * spread);
        }
        c += n;
    }
}

void World::addLump(Vec position, float m, Vec velocity, float wait) {
    Lump lump;
    lump.pos = position; lump.vel = velocity; lump.mass = m; lump.wait = wait;
    lump.radius = std::sqrt(m * Pile::column / pi);
    int count = std::min(36, 6 + int(m / 3));
    for (int i = 0; i < count; ++i) {
        float a = rng.unit() * 7;
        float d = std::sqrt(rng.unit()) * 1.1f;
        float size = 1.5f + rng.unit() * 2.5f;
        lump.bits.push_back({std::cos(a) * d, std::sin(a) * d * 0.75f, size});
    }
    lumps.push_back(std::move(lump));
}

// there is no wall at the window's edge: snow piled steeper than it can hold there flows over
void World::shed(size_t i, float dt) {
    Window& window = windows[i];
    int n = int(window.pile.h.size());
    bool flowed = false;
    for (int side = 0; side < 2; ++side)
        for (int d = 0; d < std::min(24, n); ++d) {
            int c = side == 1 ? n - 1 - d : d;
            float extra = window.pile.h[c] - (7 + d * 2.2f) * depth / 38;
            if (extra <= 0) continue;
            float out = extra * std::min(1.f, dt * 7);
            window.pile.h[c] -= out;
            window.over[side] += out;
            flowed = true;
        }
    if (flowed) window.pile.slump(0, n - 1, 1);

    for (int side = 0; side < 2; ++side) {
        while (window.over[side] >= grainMass) {
            window.over[side] -= grainMass;
            if (int(flakes.size()) >= maxFlakes) continue;
            Flake grain = Flake::grain(rng);
            float out = side == 1 ? 1.f : -1.f;
            float edge = side == 1 ? window.frame.x + window.frame.w : window.frame.x;
            grain.kind = Kind::dot;
            grain.loose = true;
            grain.pos.x = edge + out * (1 + rng.unit() * 5);
            grain.pos.y = window.frame.y - rng.unit() * 6;
            grain.vel.x = window.velocity.x * 0.4f + out * (8 + rng.unit() * 30);
            grain.vel.y = rng.unit() * 30;
            flakes.push_back(grain);
        }
    }
}

void World::dropLumps(float dt) {
    size_t kept = 0;
    for (size_t i = 0; i < lumps.size(); ++i) {
        Lump& lump = lumps[i];
        bool keepIt = true;
        lump.wait -= dt;
        if (lump.wait <= 0) {
            lump.age += dt;
            float oldBottom = lump.pos.y + lump.radius * 0.5f;
            lump.vel.y = std::min(lump.vel.y + gravity * dt, 520.f);
            lump.vel.x *= std::exp(-0.5f * dt);
            if (gust > 0) lump.vel.x += 400 * dt;
            lump.pos.x += lump.vel.x * dt;
            lump.pos.y += lump.vel.y * dt;
            if (lump.vel.y > 0 && land(lump, oldBottom)) keepIt = false;
            else keepIt = lump.pos.y < height && lump.pos.x > -80 && lump.pos.x < width + 80;
        }
        if (keepIt) {
            if (kept != i) lumps[kept] = std::move(lumps[i]);
            ++kept;
        }
    }
    lumps.resize(kept);
}

// puts a falling clod onto the first window top it crossed this step
bool World::land(const Lump& lump, float oldBottom) {
    float bottom = lump.pos.y + lump.radius * 0.5f;
    for (size_t i = windows.size(); i-- > 0;) {
        Window& window = windows[i];
        int c = int(std::floor((lump.pos.x - window.frame.x) / Pile::column));
        if (window.underTop || c < 0 || c >= int(window.pile.h.size())) continue;
        float top = window.pile.h[c];
        if (!(oldBottom <= window.previous.y - top && bottom >= window.frame.y - top) ||
            isCovered(lump.pos.x, window.frame.y - 1, i)) continue;
        window.pile.add(lump.mass, c, lump.radius);
        int powderCount = int(std::ceil(std::min(14.f, lump.radius)));
        for (int k = 0; k < powderCount; ++k) {
            Flake powder = Flake::grain(rng);
            powder.pos.x = lump.pos.x + (rng.unit() - 0.5f) * lump.radius * 2;
            powder.pos.y = window.frame.y - top;
            powder.vel.x = (rng.unit() - 0.5f) * 90;
            powder.vel.y = -30 - rng.unit() * 60;
            powder.loose = true;
            powder.isGhost = true;
            powder.ghost = 0.45f;
            powder.kind = Kind::dot;
            powder.z = 0.3f;
            flakes.push_back(powder);
        }
        return true;
    }
    return false;
}

// ---- falling snow ----

float World::breeze(float y, float t) {
    return 20 * std::sin(t / 5.3f) + 13 * std::sin(t / 1.9f + 1.3f) + 7 * std::sin(t / 0.73f + 4) + 12 * std::sin(y / 95 + t / 1.4f);
}

float World::drift(float y, float z, float t) { return breeze(y, t) * (0.35f + z); }

int World::airborneTarget() const {
    float density = amount == Amount::light ? 0.25f : amount == Amount::normal ? 0.6f : 1.5f;
    return std::min(int(width * density), maxFlakes);
}

// drops the surplus evenly across the sky, so turning the amount down shows at once
void World::thinOut() {
    long airborne = std::count_if(flakes.begin(), flakes.end(), [](const Flake& f) { return !f.loose; });
    long target = airborneTarget();
    if (airborne <= target) return;
    long seen = 0, kept = 0;
    flakes.erase(std::remove_if(flakes.begin(), flakes.end(), [&](const Flake& f) {
        if (f.loose) return false;
        ++seen;
        if (kept >= seen * target / airborne) return true;
        ++kept;
        return false;
    }), flakes.end());
}

void World::fillSky() {
    flakes.clear();
    for (int i = 0, n = airborneTarget(); i < n; ++i) {
        Flake f = Flake::grain(rng);
        f.pos.x = rng.unit() * width;
        f.pos.y = rng.unit() * height;
        f.vel = {0, 20};
        flakes.push_back(f);
    }
}

// fresh snow falls from the top; it reaches in from the sides only when the breeze sways it there
void World::spawn(float dt) {
    if (!spawnsSnow) return;
    int target = airborneTarget();
    int airborne = int(std::count_if(flakes.begin(), flakes.end(), [](const Flake& f) { return !f.loose; }));
    float n = dt * target * 0.4f;
    while (n > rng.unit() && airborne < target) {
        Flake f = Flake::grain(rng);
        f.pos.x = rng.unit() * width;
        f.pos.y = -5 - rng.unit() * 30;
        f.vel = {0, 20};
        flakes.push_back(f);
        n -= 1;
        ++airborne;
    }
}

void World::moveFlakes(float dt) {
    size_t kept = 0;
    for (size_t i = 0; i < flakes.size(); ++i) {
        Flake f = flakes[i];
        if (advance(f, dt)) flakes[kept++] = f;
    }
    flakes.resize(kept);
}

// moves one flake; false once it has settled or left the screen
bool World::advance(Flake& f, float dt) {
    if (f.riding) {
        if (gust <= 0)
            for (size_t i = 0; i < windows.size(); ++i)
                if (windows[i].id == f.ride.window && !windows[i].underTop) return ride(f, i, dt);
        f.riding = false;
    }
    float oldY = f.pos.y;
    float wind = drift(oldY, f.z, time);
    float sway = std::sin(time * f.frequency + f.phase);
    if (f.loose) {
        f.vel.y = std::min(f.vel.y + gravity * dt, 90 + f.fall * 2.6f);
        f.vel.x += (wind + sway * 25 - f.vel.x) * std::min(1.f, dt * 1.8f);
    } else {
        float k = std::min(1.f, dt * 2.5f);
        f.vel.x += (wind + sway * (8 + f.z * 18) - f.vel.x) * k;
        f.vel.y += (f.fall * (1 + 0.3f * std::cos(time * f.frequency * 1.7f + f.phase)) - f.vel.y) * k;
    }
    if (gust > 0) f.vel.x += 700 * dt;
    f.pos.x += f.vel.x * dt;
    f.pos.y += f.vel.y * dt;
    if (f.pos.x < -80 || f.pos.x > width + 80) return false;
    if (f.isGhost) {
        f.ghost -= dt;
        return f.ghost > 0;
    }
    if (gust <= 0 && pilesSnow)
        for (size_t i = windows.size(); i-- > 0;) {
            int result = touch(f, i, oldY);
            if (result >= 0) return result == 1;
        }
    return f.pos.y < height;
}

int World::touch(Flake& f, size_t i, float oldY) {
    Window& window = windows[i];
    // cheap rejection first: this runs for every flake against every window, every frame
    if (oldY > window.previous.y || f.pos.y < window.frame.y - 40 || f.pos.x < window.frame.x) return -1;
    float at = f.pos.x - window.frame.x;
    int c = int(std::floor(at / Pile::column));
    if (window.underTop || c < 0 || c >= int(window.pile.h.size())) return -1;
    float top = window.pile.h[c];
    if (!(oldY <= window.previous.y - top && f.pos.y >= window.frame.y - top) ||
        isCovered(f.pos.x, window.frame.y - 1, i)) return -1;
    // the fuller or steeper the spot, the more likely the grain slides on instead of staying
    float full = top / window.pile.cap[c];
    bool steep = std::fabs(window.pile.slope(c)) > 0.35f && full > 0.3f;
    if (rng.unit() < (steep ? 0.8f : (full - 0.45f) / 0.35f)) {
        float direction = at < window.frame.w / 2 ? -1.f : 1.f;
        f.riding = true;
        f.ride = {window.id, at, direction * 25, direction, 6};
        f.loose = true;
        f.pos.y = window.frame.y - top - 1;
        return 1;
    }
    // fresh snow settles at half speed; snow that already lay somewhere keeps all of itself
    if (f.loose || rng.unit() < 0.5f) window.pile.deposit(c);
    return 0;
}

// a grain riding the slope toward an edge
bool World::ride(Flake& f, size_t i, float dt) {
    Window& window = windows[i];
    Ride& r = f.ride;
    int n = int(window.pile.h.size());
    float slope = window.pile.slope(int(std::floor(r.at / Pile::column)));
    r.speed = (r.speed + (r.direction * 70 - slope * 450) * dt) * std::exp(-1.4f * dt);
    r.at += r.speed * dt;
    if (r.at < 0 || r.at >= n * Pile::column) {   // over the edge: fall from here
        f.pos.x = r.at < 0 ? window.frame.x - 2 : window.frame.x + window.frame.w + 2;
        f.vel = {r.speed, 15};
        f.riding = false;
        return true;
    }
    int c = int(r.at / Pile::column);
    f.pos = {window.frame.x + r.at, window.frame.y - window.pile.h[c] - 1};
    r.time -= dt;
    if (r.time > 0) return true;
    window.pile.deposit(c);
    return false;
}

// ---- clearing ----

void World::sweep(Vec cursor, float dx) {
    const float radius = 26;
    for (size_t i = 0; i < windows.size(); ++i) {
        Rect frame = windows[i].frame;
        for (int c = 0; c < int(windows[i].pile.h.size()); ++c) {
            float x = frame.x + c * Pile::column, d = std::fabs(x - cursor.x);
            if (d > radius || isCovered(x, frame.y - 1, i)) continue;
            float bottom = cursor.y + std::sqrt(radius * radius - d * d);
            float top = frame.y - windows[i].pile.h[c];
            if (bottom > top && cursor.y - radius < frame.y) scrape(i, c, bottom - top, {dx * 8, -20});
        }
    }
}

void World::blowAway(float dt) {
    if (gust <= 0) return;
    gust -= dt;
    for (size_t i = 0; i < windows.size(); ++i)
        for (int c = 0; c < int(windows[i].pile.h.size()); ++c)
            if (rng.unit() < dt * 14) scrape(i, c, 6, {220 + rng.unit() * 200, -60});
}

// takes snow off one column and throws it as grains
void World::scrape(size_t i, int c, float amountToCut, Vec velocity) {
    float cut = std::min(windows[i].pile.h[c], amountToCut);
    if (cut <= 0) return;
    windows[i].pile.h[c] -= cut;
    Rect frame = windows[i].frame;
    float n = cut / 3;
    while (n > rng.unit()) {
        n -= 1;
        if (int(flakes.size()) >= maxFlakes) continue;
        Flake grain = Flake::grain(rng);
        grain.kind = Kind::dot;
        grain.loose = true;
        grain.pos.x = frame.x + c * Pile::column;
        grain.pos.y = frame.y - windows[i].pile.h[c] - rng.unit() * cut;
        grain.vel.x = velocity.x + (rng.unit() - 0.5f) * 90;
        grain.vel.y = velocity.y - rng.unit() * 70;
        flakes.push_back(grain);
    }
}

// ---- keeping up with real windows ----

static std::vector<Window>::iterator findId(std::vector<Window>& list, uint64_t id) {
    return std::find_if(list.begin(), list.end(), [&](const Window& w) { return w.id == id; });
}

void World::keep(const Window& window) {
    auto old = findId(stash, window.id);
    if (old != stash.end()) stash.erase(old);
    stash.push_back(window);
    if (stash.size() > stashLimit) stash.erase(stash.begin(), stash.end() - stashLimit);
}

bool World::sync(const std::vector<Snapshot>& snapshots, bool spaceChanged, bool afterGap) {
    std::vector<Window> gone;
    for (auto& w : windows)
        if (std::none_of(snapshots.begin(), snapshots.end(), [&](const Snapshot& s) { return s.id == w.id; })) gone.push_back(w);
    if (spaceChanged || settling) {
        // a desktop switch or a pause: nothing was closed, keep the snow
        for (auto& c : closing) keep(c.window);
        for (auto& w : gone) keep(w);
        closing.clear();
    } else if (gone.size() == 1) {
        // probably closed or minimised, but news of a desktop switch can still be on its way
        closing.push_back({gone[0], time + 0.25f});
    } else {
        for (auto& w : gone) keep(w);
    }

    bool moved = false;
    std::vector<Window> next;
    std::vector<size_t> newlyUnderTop;
    for (auto& snapshot : snapshots) {
        Rect frame = snapshot.frame;
        Vec origin{frame.x, frame.y};
        Window window;
        auto known = findId(windows, snapshot.id);
        auto leaving = std::find_if(closing.begin(), closing.end(), [&](const Closing& c) { return c.window.id == snapshot.id; });
        if (known != windows.end()) {
            window = *known;
            if (!(window.frame == frame)) moved = true;
            if (settling) {
                window.rest(origin);
            } else if (afterGap) {
                // too far for steady motion stays a throw; anything less just loosens a little snow
                float dx = origin.x - window.previous.x, dy = origin.y - window.previous.y;
                float distance = std::hypot(dx, dy);
                if (distance < 200) {
                    window.creep(dx, distance);
                    window.previous = origin;
                }
            }
        } else if (leaving != closing.end()) {
            window = leaving->window;
            closing.erase(leaving);
            window.rest(origin);
        } else if (auto stored = findId(stash, snapshot.id); stored != stash.end()) {
            window = *stored;
            stash.erase(stored);
            window.rest(origin);
        } else {
            window.id = snapshot.id;
            window.frame = frame;
            window.pile = Pile(frame.w, depth, rng);
            window.previous = origin;
        }
        if (window.frame.w != frame.w || window.frame.h != frame.h) {
            if (window.frame.w != frame.w) window.pile.resize(frame.w, depth, rng);
            window.rest(origin);
        }
        window.frame = frame;
        bool under = frame.y <= topInset + 1;
        if (under && !window.underTop) newlyUnderTop.push_back(next.size());
        window.underTop = under;
        next.push_back(std::move(window));
    }
    windows = std::move(next);
    for (size_t i : newlyUnderTop) crumble(i, {0, 0}, 0.35f);
    settling = false;
    return moved;
}

// no desktop switch was announced in time: these windows really closed, so their snow falls
void World::finishClosing() {
    for (size_t i = 0; i < closing.size();) {
        if (closing[i].deadline > time) { ++i; continue; }
        windows.push_back(closing[i].window);
        crumble(windows.size() - 1, {0, 0}, 0.35f);
        windows.pop_back();
        closing.erase(closing.begin() + i);
    }
}

bool Polling::shouldRead(double now, bool pointerDown) {
    if (pointerDown && !wasDown) quickUntil = now + 0.5;
    wasDown = pointerDown;
    if (!(now < quickUntil || now - lastRead >= 0.199)) return false;
    stale = now - lastRead > 0.05;
    lastRead = now;
    return true;
}

bool hidesAllSnow(const std::vector<Snapshot>& windows, Rect usable, float topInset) {
    auto hidden = [&](float x, float y, size_t from) {
        for (size_t i = from; i < windows.size(); ++i)
            if (windows[i].frame.contains(x, y)) return true;
        return false;
    };
    if (windows.empty()) return false;
    // inset by 12pt: tiled windows may keep a thin margin to the screen edge
    Rect inner{usable.x + 12, usable.y + 12, usable.w - 24, usable.h - 24};
    for (int column = 0; column <= 24; ++column)
        for (int row = 0; row <= 16; ++row)
            if (!hidden(inner.x + inner.w * column / 24, inner.y + inner.h * row / 16, 0)) return false;
    for (size_t i = 0; i < windows.size(); ++i) {
        const Rect& f = windows[i].frame;
        if (f.y <= topInset + 1) continue;
        float left = std::max(f.x, usable.x), right = std::min(f.x + f.w, usable.x + usable.w);
        for (float x = left + 1; x < right; x += 20)
            if (!hidden(x, f.y - 1, i + 1)) return false;
    }
    return true;
}

bool hasFullScreen(const std::vector<Snapshot>& windows, Rect screen) {
    return std::any_of(windows.begin(), windows.end(), [&](const Snapshot& s) {
        const Rect& f = s.frame;
        return f.x <= screen.x + 1 && f.y <= screen.y + 1 && f.x + f.w >= screen.x + screen.w - 1 &&
               f.y + f.h >= screen.y + screen.h - 1;
    });
}

}  // namespace snow
