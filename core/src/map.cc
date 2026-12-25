#include "ash/map.h"

#include <algorithm>
#include <queue>
#include <sstream>
#include <stdexcept>

namespace ash {
namespace {

constexpr double kBodyRadius = 0.3; // nobody stands closer than this to a wall
constexpr double kStepOver = 0.3; // openings starting below this height can be walked through
constexpr double kHeadroom = 1.9;
constexpr double kEyeLevel = 1.3;

double length(const Wall& w) { return std::hypot(w.b.x - w.a.x, w.b.z - w.a.z); }

Point along(const Wall& w, double t)
{
    const double k = t / length(w);
    return { w.a.x + (w.b.x - w.a.x) * k, w.a.z + (w.b.z - w.a.z) * k };
}

double distanceToSegment(Point p, Point a, Point b)
{
    const double dx = b.x - a.x, dz = b.z - a.z;
    const double len2 = dx * dx + dz * dz;
    const double t = len2 > 0 ? std::clamp(((p.x - a.x) * dx + (p.z - a.z) * dz) / len2, 0.0, 1.0) : 0.0;
    return std::hypot(a.x + dx * t - p.x, a.z + dz * t - p.z);
}

double side(Point a, Point b, Point p) { return (b.x - a.x) * (p.z - a.z) - (b.z - a.z) * (p.x - a.x); }

bool crosses(Point a, Point b, Point c, Point d)
{
    return side(a, b, c) * side(a, b, d) <= 0 && side(c, d, a) * side(c, d, b) <= 0;
}

bool passable(const Opening& o) { return o.bottom <= kStepOver && o.top - o.bottom >= kHeadroom; }

Ground parseGround(const std::string& s)
{
    if (s == "salt") return Ground::Salt;
    if (s == "clay") return Ground::Clay;
    if (s == "boards") return Ground::Boards;
    if (s == "tile") return Ground::Tile;
    if (s == "brine") return Ground::Brine;
    throw std::runtime_error("unknown ground '" + s + "'");
}

} // namespace

bool Area::contains(Point p) const
{
    if (!round) return p.x >= x && p.x < x + w && p.z >= z && p.z < z + h;
    const double dx = (p.x - x - w / 2) / (w / 2), dz = (p.z - z - h / 2) / (h / 2);
    return dx * dx + dz * dz < 1;
}

std::string Map::parse(std::string_view text)
{
    *this = Map();
    std::istringstream in { std::string(text) };
    std::string line;
    int number = 0;
    bool haveSpawn = false;

    try {
        while (std::getline(in, line)) {
            ++number;
            if (const auto hash = line.find('#'); hash != std::string::npos) line.erase(hash);
            std::istringstream s(line);
            std::string word;
            if (!(s >> word)) continue;

            auto text1 = [&] {
                std::string v;
                if (!(s >> v)) throw std::runtime_error("'" + word + "' needs more values");
                return v;
            };
            auto num = [&] {
                double v = 0;
                if (!(s >> v) || !std::isfinite(v)) throw std::runtime_error("'" + word + "' expects a number");
                return v;
            };
            auto positive = [&] {
                const double v = num();
                if (v <= 0) throw std::runtime_error("'" + word + "' expects a positive size");
                return v;
            };
            auto addWall = [&](const std::string& style, Point a, Point b, double height) {
                if (std::hypot(b.x - a.x, b.z - a.z) < 0.1) throw std::runtime_error("wall is too short");
                walls.push_back({ style, a, b, height, 0.3, {} });
            };
            auto addOpening = [&](double bottom, double top) {
                const Point p { num(), num() };
                const double width = positive();
                for (Wall& w : walls) {
                    if (distanceToSegment(p, w.a, w.b) > 0.2) continue;
                    const double at = std::hypot(p.x - w.a.x, p.z - w.a.z);
                    if (at - width / 2 < 0 || at + width / 2 > length(w)) continue;
                    for (const Opening& o : w.openings)
                        if (std::abs(o.at - at) < (o.width + width) / 2) throw std::runtime_error("openings overlap");
                    w.openings.push_back({ at, width, bottom, std::min(top, w.height) });
                    std::sort(w.openings.begin(), w.openings.end(), [](auto& l, auto& r) { return l.at < r.at; });
                    return;
                }
                throw std::runtime_error("no wall here for '" + word + "'");
            };

            if (word == "name") {
                std::getline(s >> std::ws, name);
            } else if (word == "size") {
                cols_ = static_cast<int>(num());
                rows_ = static_cast<int>(num());
                if (cols_ < 4 || rows_ < 4 || cols_ > 400 || rows_ > 400) throw std::runtime_error("size must be 4..400");
            } else if (word == "area" || word == "pool") {
                Area a;
                a.ground = parseGround(text1());
                a.round = word == "pool";
                a.x = num(), a.z = num(), a.w = positive(), a.h = positive();
                areas.push_back(a);
            } else if (word == "wall") {
                const std::string style = text1();
                const double x1 = num(), z1 = num(), x2 = num(), z2 = num();
                addWall(style, { x1, z1 }, { x2, z2 }, positive());
            } else if (word == "room") {
                const std::string style = text1();
                const double x = num(), z = num(), w = positive(), h = positive(), height = positive();
                addWall(style, { x, z }, { x + w, z }, height);
                addWall(style, { x + w, z }, { x + w, z + h }, height);
                addWall(style, { x, z + h }, { x + w, z + h }, height);
                addWall(style, { x, z }, { x, z + h }, height);
            } else if (word == "door") {
                addOpening(0, 2.2);
            } else if (word == "window") {
                addOpening(0.95, 2.0);
            } else if (word == "roof") {
                Roof r;
                r.style = text1();
                r.x = num(), r.z = num(), r.w = positive(), r.h = positive(), r.y = positive();
                roofs.push_back(r);
            } else if (word == "prop") {
                Prop p;
                p.kind = text1();
                p.at.x = num(), p.at.z = num(), p.yaw = num(), p.scale = positive(), p.radius = num();
                props.push_back(p);
            } else if (word == "light") {
                Light l;
                l.at.x = num(), l.at.z = num(), l.y = num(), l.range = positive(), l.energy = num();
                l.r = num(), l.g = num(), l.b = num();
                lights.push_back(l);
            } else if (word == "foe") {
                Foe f;
                f.kind = text1();
                f.at.x = num(), f.at.z = num();
                s >> f.tag;
                s.clear();
                foes.push_back(f);
            } else if (word == "cache") {
                Cache c;
                c.at.x = num(), c.at.z = num();
                for (std::string id = text1(); id != ":"; id = text1()) {
                    const double count = num();
                    if (count < 1 || count != std::floor(count)) throw std::runtime_error("cache expects whole amounts");
                    c.items.push_back({ id, static_cast<int>(count) });
                }
                std::getline(s >> std::ws, c.name);
                while (!c.name.empty() && (c.name.back() == '\r' || c.name.back() == ' ')) c.name.pop_back();
                if (c.name.empty() || c.items.empty()) throw std::runtime_error("cache needs items and a name");
                s.clear();
                caches.push_back(c);
            } else if (word == "person") {
                Person p;
                p.id = text1();
                p.at.x = num(), p.at.z = num(), p.yaw = num();
                std::getline(s >> std::ws, p.name);
                while (!p.name.empty() && (p.name.back() == '\r' || p.name.back() == ' ')) p.name.pop_back();
                if (p.name.empty()) throw std::runtime_error("person needs a name");
                s.clear();
                people.push_back(p);
            } else if (word == "spawn") {
                spawn.x = num(), spawn.z = num();
                haveSpawn = true;
            } else {
                throw std::runtime_error("unknown word '" + word + "'");
            }
            std::string rest;
            if (s >> rest) throw std::runtime_error("unexpected '" + rest + "'");
        }
        if (cols_ == 0) throw std::runtime_error("'size' is missing");
        if (!haveSpawn) throw std::runtime_error("'spawn' is missing");
        buildCollision();
        if (blocked(hexAt(spawn))) throw std::runtime_error("'spawn' is blocked");
    } catch (const std::runtime_error& e) {
        return "line " + std::to_string(number) + ": " + e.what();
    }
    return {};
}

void Map::buildCollision()
{
    // The wall pieces that remain once the openings accepted by `open` are removed.
    auto pieces = [&](std::vector<Segment>& out, auto open) {
        for (const Wall& w : walls) {
            double from = 0;
            for (const Opening& o : w.openings) {
                if (!open(o)) continue;
                if (o.at - o.width / 2 > from) out.push_back({ along(w, from), along(w, o.at - o.width / 2), w.thickness });
                from = o.at + o.width / 2;
            }
            if (from < length(w)) out.push_back({ along(w, from), w.b, w.thickness });
        }
    };
    std::vector<Segment>& solid = solid_;
    solid.clear();
    pieces(solid, passable);
    opaque_.clear();
    pieces(opaque_, [](const Opening& o) { return o.bottom < kEyeLevel && o.top > kEyeLevel; });

    blocked_.assign(static_cast<std::size_t>(cols_) * rows_, 0);
    steps_.assign(blocked_.size(), 0);
    for (int row = 0; row < rows_; ++row) {
        for (int col = 0; col < cols_; ++col) {
            const Hex h { col, row };
            const Point c = center(h);
            bool stop = groundAt(c) == Ground::Brine;
            for (const Segment& s : solid)
                stop = stop || distanceToSegment(c, s.a, s.b) < s.thickness / 2 + kBodyRadius * 0.5;
            for (const Prop& p : props)
                stop = stop || std::hypot(c.x - p.at.x, c.z - p.at.z) < p.radius;
            blocked_[index(h)] = stop;
        }
    }
    for (int row = 0; row < rows_; ++row) {
        for (int col = 0; col < cols_; ++col) {
            const Hex h { col, row };
            if (blocked(h)) continue;
            for (int d = 0; d < 6; ++d) {
                const Hex n = neighbor(h, d);
                if (blocked(n)) continue;
                const Point a = center(h), b = center(n);
                const bool cut = std::any_of(solid.begin(), solid.end(), [&](const Segment& s) { return crosses(a, b, s.a, s.b); });
                if (!cut) steps_[index(h)] |= static_cast<std::uint8_t>(1 << d);
            }
        }
    }
}

bool Map::canStep(Hex h, int direction) const
{
    return inside(h) && direction >= 0 && direction < 6 && (steps_[index(h)] >> direction & 1);
}

Ground Map::groundAt(Point p) const
{
    for (auto a = areas.rbegin(); a != areas.rend(); ++a)
        if (a->contains(p)) return a->ground;
    return Ground::Salt;
}

bool Map::sightBlocked(Point a, Point b) const
{
    return std::any_of(opaque_.begin(), opaque_.end(), [&](const Segment& s) { return crosses(a, b, s.a, s.b); });
}

bool Map::reachBlocked(Point a, Point b) const
{
    return std::any_of(solid_.begin(), solid_.end(), [&](const Segment& s) { return crosses(a, b, s.a, s.b); });
}

std::vector<Hex> Map::findPath(Hex from, Hex to, const std::vector<std::uint8_t>* taken) const
{
    if (blocked(from) || blocked(to) || (taken && !(from == to) && (*taken)[index(to)])) return {};
    struct Node {
        int estimate;
        double bend; // prefers the route closest to a straight line among equally short ones
        int id;
        bool operator<(const Node& o) const { return estimate != o.estimate ? estimate > o.estimate : bend > o.bend; }
    };
    const Point start = center(from), goal = center(to);
    std::vector<int> cost(blocked_.size(), -1), previous(blocked_.size(), -1);
    std::priority_queue<Node> open;
    cost[index(from)] = 0;
    open.push({ distance(from, to), 0, index(from) });
    while (!open.empty()) {
        const Node node = open.top();
        open.pop();
        const Hex h { node.id % cols_, node.id / cols_ };
        if (node.estimate > cost[node.id] + distance(h, to)) continue;
        if (h == to) break;
        for (int d = 0; d < 6; ++d) {
            if (!canStep(h, d)) continue;
            const Hex n = neighbor(h, d);
            const int next = cost[node.id] + 1, id = index(n);
            if (taken && (*taken)[id]) continue;
            if (cost[id] >= 0 && cost[id] <= next) continue;
            cost[id] = next;
            previous[id] = node.id;
            open.push({ next + distance(n, to), distanceToSegment(center(n), start, goal), id });
        }
    }
    if (cost[index(to)] < 0) return {};
    std::vector<Hex> path;
    for (int id = index(to); id >= 0; id = previous[id]) path.push_back({ id % cols_, id / cols_ });
    std::reverse(path.begin(), path.end());
    return path;
}

std::vector<WallBox> Map::wallBoxes() const
{
    std::vector<WallBox> out;
    for (int i = 0; i < static_cast<int>(walls.size()); ++i) {
        const Wall& w = walls[i];
        // Ends stick out by half the thickness so that corners close.
        double from = -w.thickness / 2;
        for (const Opening& o : w.openings) {
            const double l = o.at - o.width / 2, r = o.at + o.width / 2;
            if (l > from) out.push_back({ i, along(w, from), along(w, l), 0, w.height });
            if (o.bottom > 0) out.push_back({ i, along(w, l), along(w, r), 0, o.bottom });
            if (o.top < w.height) out.push_back({ i, along(w, l), along(w, r), o.top, w.height });
            from = r;
        }
        out.push_back({ i, along(w, from), along(w, length(w) + w.thickness / 2), 0, w.height });
    }
    return out;
}

std::vector<std::uint8_t> Map::groundWeights(int ppm, int& width, int& height) const
{
    width = (cols_ + 1) * ppm;
    height = static_cast<int>(std::ceil((rows_ + 1) * kRowStep)) * ppm;
    std::vector<std::uint8_t> out(static_cast<std::size_t>(width) * height * 4, 0);
    for (int y = 0; y < height; ++y) {
        for (int x = 0; x < width; ++x) {
            const Ground g = groundAt({ (x + 0.5) / ppm - 0.5, (y + 0.5) / ppm - 0.5 });
            if (g != Ground::Salt) out[(static_cast<std::size_t>(y) * width + x) * 4 + static_cast<int>(g) - 1] = 255;
        }
    }
    return out;
}

std::vector<std::uint8_t> Map::groundContact(int ppm, int& width, int& height) const
{
    width = (cols_ + 1) * ppm;
    height = static_cast<int>(std::ceil((rows_ + 1) * kRowStep)) * ppm;
    std::vector<double> dark(static_cast<std::size_t>(width) * height, 0);
    // Darkens the surroundings of a shape given by its distance function.
    auto stamp = [&](double x0, double z0, double x1, double z1, double reach, double strength, auto gap) {
        const int left = std::max(0, static_cast<int>((x0 - reach + 0.5) * ppm)), right = std::min(width - 1, static_cast<int>((x1 + reach + 0.5) * ppm));
        const int top = std::max(0, static_cast<int>((z0 - reach + 0.5) * ppm)), bottom = std::min(height - 1, static_cast<int>((z1 + reach + 0.5) * ppm));
        for (int y = top; y <= bottom; ++y)
            for (int x = left; x <= right; ++x) {
                const double t = std::clamp(1 - gap(Point { (x + 0.5) / ppm - 0.5, (y + 0.5) / ppm - 0.5 }) / reach, 0.0, 1.0);
                double& d = dark[static_cast<std::size_t>(y) * width + x];
                d = std::max(d, strength * t * t);
            }
    };
    for (const Segment& s : solid_)
        stamp(std::min(s.a.x, s.b.x), std::min(s.a.z, s.b.z), std::max(s.a.x, s.b.x), std::max(s.a.z, s.b.z), 0.95, 0.85,
            [&](Point p) { return std::max(0.0, distanceToSegment(p, s.a, s.b) - s.thickness / 2); });
    for (const Prop& p : props)
        if (p.radius > 0) {
            const double r = p.radius * 0.8;
            stamp(p.at.x - r, p.at.z - r, p.at.x + r, p.at.z + r, 0.6, 0.8, [&](Point q) { return std::max(0.0, std::hypot(q.x - p.at.x, q.z - p.at.z) - r); });
        }
    std::vector<std::uint8_t> out(dark.size());
    std::transform(dark.begin(), dark.end(), out.begin(), [](double d) { return static_cast<std::uint8_t>(std::lround(d * 255)); });
    return out;
}

std::vector<std::uint8_t> Map::lampLight(int ppm, bool underRoof, int& width, int& height) const
{
    width = (cols_ + 1) * ppm;
    height = static_cast<int>(std::ceil((rows_ + 1) * kRowStep)) * ppm;
    std::vector<float> sum(static_cast<std::size_t>(width) * height * 3, 0.f);
    struct Block { // a wall box in its own axes
        Point a, u;
        double length, half, y0, y1;
    };
    struct Post {
        Point at;
        double r, top;
    };
    const auto boxes = wallBoxes();
    // Share of the way from s to t that lies inside [lo, hi] on one axis.
    auto clip = [](double s, double t, double lo, double hi, double& in, double& out) {
        const double d = t - s;
        if (std::abs(d) < 1e-9) return s > lo && s < hi;
        const double p = (lo - s) / d, q = (hi - s) / d;
        in = std::max(in, std::min(p, q));
        out = std::min(out, std::max(p, q));
        return in < out;
    };
    for (const Light& lamp : lights) {
        const bool roofed = std::any_of(roofs.begin(), roofs.end(), [&](const Roof& r) { return lamp.at.x >= r.x && lamp.at.x < r.x + r.w && lamp.at.z >= r.z && lamp.at.z < r.z + r.h; });
        if (roofed != underRoof) continue;
        // Chosen by eye, so that lit ground matches the walls that the renderer lights itself.
        const double tint[3] = { std::pow(lamp.r, 1.5), std::pow(lamp.g, 1.5), std::pow(lamp.b, 1.5) };
        std::vector<Block> blocks;
        for (const WallBox& b : boxes) {
            if (distanceToSegment(lamp.at, b.a, b.b) > lamp.range) continue;
            const double length = std::hypot(b.b.x - b.a.x, b.b.z - b.a.z);
            if (length < 1e-6) continue;
            blocks.push_back({ b.a, { (b.b.x - b.a.x) / length, (b.b.z - b.a.z) / length }, length, walls[b.wall].thickness / 2, b.y0, b.y1 });
        }
        std::vector<Post> posts;
        for (const Prop& p : props) {
            const double far = std::hypot(p.at.x - lamp.at.x, p.at.z - lamp.at.z);
            if (p.radius > 0 && far > 0.8 && far < lamp.range) posts.push_back({ p.at, p.radius * 0.7, 0.8 * p.scale });
        }
        auto lit = [&](double lx, double lz, Point p) {
            for (const Block& b : blocks) {
                const double su = (lx - b.a.x) * b.u.x + (lz - b.a.z) * b.u.z, sv = (lz - b.a.z) * b.u.x - (lx - b.a.x) * b.u.z;
                const double tu = (p.x - b.a.x) * b.u.x + (p.z - b.a.z) * b.u.z, tv = (p.z - b.a.z) * b.u.x - (p.x - b.a.x) * b.u.z;
                double in = 0, out = 1;
                if (clip(su, tu, 0, b.length, in, out) && clip(sv, tv, -b.half, b.half, in, out) && clip(lamp.y, 0.01, b.y0, b.y1, in, out)) return false;
            }
            for (const Post& post : posts) {
                // Where the ray comes below the top of the prop, it must pass outside of it.
                const double t = 1 - post.top / lamp.y;
                const Point low { lx + (p.x - lx) * t, lz + (p.z - lz) * t };
                if (distanceToSegment(post.at, low, p) < post.r) return false;
            }
            return true;
        };
        const int left = std::max(0, static_cast<int>((lamp.at.x - lamp.range + 0.5) * ppm)), right = std::min(width - 1, static_cast<int>((lamp.at.x + lamp.range + 0.5) * ppm));
        const int top = std::max(0, static_cast<int>((lamp.at.z - lamp.range + 0.5) * ppm)), bottom = std::min(height - 1, static_cast<int>((lamp.at.z + lamp.range + 0.5) * ppm));
        // Five points of the lamp give shadows a soft edge.
        constexpr double spread[5][2] = { { 0, 0 }, { 0.14, 0.05 }, { -0.05, 0.14 }, { -0.14, -0.05 }, { 0.05, -0.14 } };
        for (int y = top; y <= bottom; ++y)
            for (int x = left; x <= right; ++x) {
                const Point p { (x + 0.5) / ppm - 0.5, (y + 0.5) / ppm - 0.5 };
                const double d = std::sqrt((p.x - lamp.at.x) * (p.x - lamp.at.x) + (p.z - lamp.at.z) * (p.z - lamp.at.z) + lamp.y * lamp.y);
                if (d >= lamp.range) continue;
                // The falloff the renderer uses for its own lamps, times the angle to level ground.
                const double q = std::pow(d / lamp.range, 4), fall = (1 - q) * (1 - q) / d * (lamp.y / d);
                int seen = 0;
                for (const auto& s : spread) seen += lit(lamp.at.x + s[0], lamp.at.z + s[1], p);
                const double v = lamp.energy * fall * seen / 5;
                float* out = &sum[(static_cast<std::size_t>(y) * width + x) * 3];
                for (int k = 0; k < 3; ++k) out[k] += static_cast<float>(v * tint[k]);
            }
    }
    std::vector<std::uint8_t> out(sum.size());
    std::transform(sum.begin(), sum.end(), out.begin(), [](float v) { return static_cast<std::uint8_t>(std::lround(255 * std::sqrt(std::min(1.0, v / kLampScale)))); });
    return out;
}

std::vector<std::uint8_t> crackRelief(int size, int cells, std::uint32_t seed)
{
    const auto flat = crackTexture(size, cells, seed);
    // Plates are nearly level and fall off steeply at the rim.
    auto level = [&](int x, int y) {
        const double h = flat[static_cast<std::size_t>((y + size) % size) * size + (x + size) % size] / 255.0;
        return 1 - std::exp(-h * 9);
    };
    std::vector<std::uint8_t> out(flat.size() * 3);
    auto pack = [](double v) { return static_cast<std::uint8_t>(std::lround(std::clamp(v, -1.0, 1.0) * 127 + 128)); };
    for (int y = 0; y < size; ++y)
        for (int x = 0; x < size; ++x) {
            const std::size_t i = static_cast<std::size_t>(y) * size + x;
            out[i * 3] = pack((level(x + 1, y) - level(x - 1, y)) * 3);
            out[i * 3 + 1] = pack((level(x, y + 1) - level(x, y - 1)) * 3);
            out[i * 3 + 2] = flat[i];
        }
    return out;
}

std::vector<std::uint8_t> crackTexture(int size, int cells, std::uint32_t seed)
{
    // One jittered point per cell; indices wrap around, so opposite edges match exactly.
    std::vector<Point> points;
    std::uint32_t state = seed | 1;
    auto random = [&] {
        state ^= state << 13;
        state ^= state >> 17;
        state ^= state << 5;
        return (state >> 8) / 16777216.0;
    };
    for (int i = 0; i < cells * cells; ++i) {
        const double x = random(), z = random();
        points.push_back({ 0.1 + 0.8 * x, 0.1 + 0.8 * z });
    }
    std::vector<std::uint8_t> out(static_cast<std::size_t>(size) * size);
    for (int y = 0; y < size; ++y) {
        for (int x = 0; x < size; ++x) {
            const double u = (x + 0.5) * cells / size, v = (y + 0.5) * cells / size;
            const int cu = static_cast<int>(u), cv = static_cast<int>(v);
            Point near[25];
            int count = 0, first = 0;
            for (int dv = -2; dv <= 2; ++dv) {
                for (int du = -2; du <= 2; ++du) {
                    const int px = (cu + du + cells) % cells, pz = (cv + dv + cells) % cells;
                    const Point& p = points[static_cast<std::size_t>(pz) * cells + px];
                    near[count] = { cu + du + p.x - u, cv + dv + p.z - v };
                    if (std::hypot(near[count].x, near[count].z) < std::hypot(near[first].x, near[first].z)) first = count;
                    ++count;
                }
            }
            double edge = 1; // distance to the closest border between two plates
            const Point a = near[first];
            for (int i = 0; i < count; ++i) {
                if (i == first) continue;
                const double dx = near[i].x - a.x, dz = near[i].z - a.z;
                edge = std::min(edge, ((a.x + near[i].x) * dx + (a.z + near[i].z) * dz) / 2 / std::hypot(dx, dz));
            }
            out[static_cast<std::size_t>(y) * size + x] = static_cast<std::uint8_t>(std::clamp(edge * 2, 0.0, 1.0) * 255);
        }
    }
    return out;
}

} // namespace ash
