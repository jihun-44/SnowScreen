// The snow simulation, shared by Windows and Android. A C++ port of Sources/SnowCore (macOS/iPad):
// change both together. Units are the platform's layout points, origin top-left, y down.
#pragma once
#include <array>
#include <cstdint>
#include <limits>
#include <vector>

namespace snow {

struct Vec { float x = 0, y = 0; };
struct Rect {
    float x = 0, y = 0, w = 0, h = 0;
    bool contains(float px, float py) const { return px >= x && px <= x + w && py >= y && py <= y + h; }
};
inline bool operator==(const Rect& a, const Rect& b) { return a.x == b.x && a.y == b.y && a.w == b.w && a.h == b.h; }

/// Seedable, so the checks see the same snow every run.
struct SplitMix64 {
    uint64_t state;
    explicit SplitMix64(uint64_t seed) : state(seed) {}
    uint64_t next();
    float unit() { return float(next() >> 40) * (1.0f / float(1 << 24)); }   // 0..<1
};

/// Snow lying on one window top: a height per column, under a ceiling that tapers at both ends.
struct Pile {
    static constexpr float column = 2;
    std::vector<float> h, cap;
    Pile() = default;
    Pile(float width, float depth, SplitMix64& rng);
    float mass() const;
    float slope(int c) const;
    void deposit(int c);
    void slump(int from, int to, int passes);
    void add(float mass, int c, float radius);
    void fill(float ratio);
    void resize(float width, float depth, SplitMix64& rng);
};

enum class Kind : uint32_t { dot, soft, star, crystal };
struct Ride { uint64_t window = 0; float at = 0, speed = 0, direction = 0, time = 0; };

struct Flake {
    Vec pos, vel;
    float z = 0, fall = 0, phase = 0, frequency = 0, spin = 0;
    Kind kind = Kind::dot;
    bool loose = false, isGhost = false, riding = false;
    float ghost = 0;
    Ride ride;
    static Flake grain(SplitMix64& rng);
};

/// A clod of snow; its mass is conserved, so more snow means bigger clods.
struct Lump {
    Vec pos, vel;
    float mass = 0, radius = 0, wait = 0, age = 0;
    std::vector<std::array<float, 3>> bits;   // x, y offset in radii; dot size
};

struct Snapshot { uint64_t id; Rect frame; };

struct Window {
    uint64_t id = 0;
    Rect frame;
    Pile pile;
    Vec previous, velocity;
    bool underTop = false;                     // no room above it, so it catches nothing
    float slideSpeed = 0, slideOffset = 0;
    float over[2] = {0, 0};                    // snow waiting to pour off the left and right edge
    void slide(float dt);
    void creep(float dx, float distance);
    void clearSnow();
    void rest(Vec origin);
};

enum class Amount { light, normal, heavy };

class World {
public:
    float width, height, topInset;
    std::vector<Window> windows;               // back to front
    std::vector<Flake> flakes;
    std::vector<Lump> lumps;
    float time = 0;
    bool spawnsSnow = true;
    SplitMix64 rng;

    World(float width, float height, float topInset, uint64_t seed, Amount amount = Amount::normal);
    void step(float dt);
    /// Takes the latest window list (back to front); true if a known window moved.
    bool sync(const std::vector<Snapshot>& snapshots, bool spaceChanged = false, bool afterGap = false);
    void settle() { settling = true; }
    void sweep(Vec cursor, float dx);
    void blow() { gust = 2.5f; }
    void setAmount(Amount a) { amount = a; thinOut(); }
    void setPilesSnow(bool on);
    void spawn(float dt);
    void crumble(size_t index, Vec velocity, float spread, const Vec* from = nullptr);
    bool isCovered(float x, float y, size_t above) const;
    static float breeze(float y, float time);
    static float drift(float y, float z, float time);

private:
    Amount amount;
    bool pilesSnow = true, settling = false;
    float gust = 0;
    std::vector<Window> stash;
    struct Closing { Window window; float deadline; };
    std::vector<Closing> closing;

    int airborneTarget() const;
    void thinOut();
    void fillSky();
    void move(size_t i, float dt);
    void shed(size_t i, float dt);
    void addLump(Vec position, float mass, Vec velocity, float wait);
    void dropLumps(float dt);
    bool land(const Lump& lump, float oldBottom);
    void moveFlakes(float dt);
    bool advance(Flake& f, float dt);
    int touch(Flake& f, size_t i, float oldY);   // -1: did not cross; 0: gone; 1: lives on
    bool ride(Flake& f, size_t i, float dt);
    void blowAway(float dt);
    void scrape(size_t i, int c, float amount, Vec velocity);
    void keep(const Window& window);
    void finishClosing();
};

/// Listing windows is costly, so it is done every frame only while windows are moving.
struct Polling {
    double lastRead = -std::numeric_limits<double>::infinity();
    double quickUntil = -std::numeric_limits<double>::infinity();
    bool wasDown = false, stale = true;
    void force() { lastRead = -std::numeric_limits<double>::infinity(); }
    void noteMovement(double now) { quickUntil = now + 0.5; }
    bool isQuick(double now) const { return now < quickUntil; }
    bool shouldRead(double now, bool pointerDown);
};

/// True when windows cover the whole usable area and no window top that can hold snow shows.
bool hidesAllSnow(const std::vector<Snapshot>& windows, Rect usable, float topInset);
bool hasFullScreen(const std::vector<Snapshot>& windows, Rect screen);

// ---- drawing: both shells draw exactly this ----

struct Sprite { float x, y, size, angle, alpha; uint32_t kind; };
struct Solid { float x, y, r, g, b, a; };      // premultiplied colour
struct WindowDraw {
    Rect frame;
    uint32_t pileStart = 0, pileCount = 0, riderStart = 0, riderCount = 0;
    uint32_t outlineStart = 0, outlineCount = 0;   // the pile's closed outline, for path-based renderers
    float crest = 0;                               // y of the pile's highest point
};
/// Order: `behind` sprites; then per window (back to front) erase its frame, its pile, its riders.
struct DrawList {
    std::vector<Sprite> behind, riders;
    std::vector<Solid> solids;                 // triangles
    std::vector<Vec> outline;
    std::vector<WindowDraw> windows;
};
void buildDrawList(const World& world, DrawList& out);

constexpr int spriteSize = 64;
/// RGBA, premultiplied white, `spriteSize` square.
std::vector<uint8_t> sprite(Kind kind);

}  // namespace snow
