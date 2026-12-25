// Console tests for the core; no engine needed.
#include <cstdio>
#include <fstream>
#include <iterator>
#include <set>
#include <string>

#include "ash/map.h"

using namespace ash;
static int failures = 0;
#define CHECK(x) \
    do { \
        if (!(x)) { \
            ++failures; \
            std::printf("FAIL %s:%d  %s\n", __FILE__, __LINE__, #x); \
        } \
    } while (0)

static bool startsWith(const std::string& s, const char* p) { return s.rfind(p, 0) == 0; }

static std::set<int> reachable(const Map& m, Hex from)
{
    std::set<int> seen { from.row * m.cols() + from.col };
    std::vector<Hex> todo { from };
    while (!todo.empty()) {
        const Hex h = todo.back();
        todo.pop_back();
        for (int d = 0; d < 6; ++d)
            if (m.canStep(h, d))
                if (const Hex n = neighbor(h, d); seen.insert(n.row * m.cols() + n.col).second) todo.push_back(n);
    }
    return seen;
}

int main(int argc, char** argv)
{
    // Grid
    for (int row = 0; row < 30; ++row) {
        for (int col = 0; col < 30; ++col) {
            const Hex h { col, row };
            const Point c = center(h);
            CHECK(hexAt(c) == h);
            CHECK(hexAt({ c.x + 0.3, c.z + 0.2 }) == h);
            for (int d = 0; d < 6; ++d) {
                const Hex n = neighbor(h, d);
                const Point p = center(n);
                CHECK(std::abs(std::hypot(p.x - c.x, p.z - c.z) - 1) < 1e-9);
                CHECK(distance(h, n) == 1);
                CHECK(neighbor(n, (d + 3) % 6) == h);
            }
        }
    }
    CHECK(distance({ 0, 0 }, { 5, 0 }) == 5);
    CHECK(distance({ 0, 0 }, { 0, 4 }) == 4);

    // Walls: a closed room is unreachable, a door opens it, a window does not.
    Map m;
    const std::string base = "size 20 20\nspawn 2 2\nroom adobe 6 6 6 6 2.8\n";
    const Hex in = hexAt({ 9, 9 });
    CHECK(m.parse(base).empty());
    CHECK(m.findPath(hexAt(m.spawn), in).empty());
    CHECK(m.wallBoxes().size() == 4);
    CHECK(m.parse(base + "window 6 9 1.6\n").empty());
    CHECK(m.findPath(hexAt(m.spawn), in).empty());
    CHECK(m.wallBoxes().size() == 7);
    for (const char* door : { "door 6 9 1.6\n", "door 12 8.3 1.6\n", "door 9 6 1.6\n", "door 8.4 12 1.6\n" }) {
        CHECK(m.parse(base + door).empty());
        const auto path = m.findPath(hexAt(m.spawn), in);
        CHECK(!path.empty() && path.front() == hexAt(m.spawn) && path.back() == in);
        for (std::size_t i = 1; i < path.size(); ++i) CHECK(distance(path[i - 1], path[i]) == 1);
    }

    // Open ground: the path is as short as the distance.
    CHECK(m.parse("size 20 20\nspawn 2 2\n").empty());
    CHECK(static_cast<int>(m.findPath({ 1, 1 }, { 15, 12 }).size()) == distance({ 1, 1 }, { 15, 12 }) + 1);

    // Cracks: the picture tiles, so the wrap-around step is no rougher than any other.
    const int n = 128;
    const auto cracks = crackTexture(n, 8, 7);
    int seam = 0, inner = 0;
    for (int y = 0; y < n; ++y) {
        seam = std::max(seam, std::abs(cracks[y * n] - cracks[y * n + n - 1]));
        for (int x = 1; x < n; ++x) inner = std::max(inner, std::abs(cracks[y * n + x] - cracks[y * n + x - 1]));
    }
    CHECK(seam <= inner && inner < 80);

    // Errors name the line.
    CHECK(startsWith(m.parse("size 20 20\nspawn 2 2\nfoo 1\n"), "line 3:"));
    CHECK(startsWith(m.parse("size 20 20\nspawn 2 2\ndoor 5 5 1\n"), "line 3:"));
    CHECK(startsWith(m.parse("size 20 20\nspawn 2\n"), "line 2:"));
    CHECK(!m.parse("spawn 2 2\n").empty());
    CHECK(!m.parse("size 20 20\n").empty());

    // Lamp light: strongest below the lamp, stopped by a wall, let out through a door.
    {
        int w = 0, h = 0;
        auto at = [&](const std::vector<std::uint8_t>& px, double x, double z) { return (int)px[(static_cast<std::size_t>((z + 0.5) * 4) * w + static_cast<std::size_t>((x + 0.5) * 4)) * 3]; };
        const std::string lamp = base + "light 9 9 2.3 7 2 1 1 1\n";
        CHECK(m.parse(lamp).empty());
        CHECK(m.lampLight(4, true, w, h).size() == static_cast<std::size_t>(w) * h * 3);
        auto px = m.lampLight(4, false, w, h); // no roof, so the lamp counts as standing in the open
        CHECK(at(px, 9, 9) > 150);
        CHECK(at(px, 9, 9) > at(px, 11, 9));
        CHECK(at(px, 9, 13.5) == 0);
        CHECK(at(m.lampLight(4, true, w, h), 9, 9) == 0);
        CHECK(m.parse(lamp + "door 9 12 1.6\nroof adobe 6 6 6 6 2.85\n").empty());
        px = m.lampLight(4, true, w, h);
        CHECK(at(px, 9, 13.5) > 10);
        CHECK(at(px, 13.5, 9) == 0);
        CHECK(at(m.lampLight(4, false, w, h), 9, 9) == 0);
    }

    // Every shipped map parses and every roofed building can be entered.
    for (int i = 1; i < argc; ++i) {
        std::ifstream f(argv[i], std::ios::binary);
        const std::string text { std::istreambuf_iterator<char>(f), {} };
        const std::string error = m.parse(text);
        if (!error.empty()) std::printf("%s: %s\n", argv[i], error.c_str());
        CHECK(error.empty());
        const auto seen = reachable(m, hexAt(m.spawn));
        int cut = 0, open = 0;
        for (int row = 0; row < m.rows(); ++row)
            for (int col = 0; col < m.cols(); ++col)
                if (!m.blocked({ col, row })) seen.count(row * m.cols() + col) ? ++open : ++cut;
        for (const Roof& r : m.roofs) {
            int inside = 0;
            for (const int id : seen) {
                const Point p = center({ id % m.cols(), id / m.cols() });
                inside += p.x > r.x && p.x < r.x + r.w && p.z > r.z && p.z < r.z + r.h;
            }
            CHECK(inside > r.w * r.h * 0.4);
        }
        std::printf("%s: %d walls, %d wall boxes, %d props, %d reachable hexes, %d cut off\n", argv[i],
            (int)m.walls.size(), (int)m.wallBoxes().size(), (int)m.props.size(), open, cut);
        CHECK(cut <= 5);
    }
    std::printf(failures ? "%d check(s) failed\n" : "all checks passed\n", failures);
    return failures != 0;
}
