#pragma once
// A location: ground, walls with openings, props and lights.
// Loaded from a plain-text .ashmap file; see docs/map-format.md.
#include <cstdint>
#include <string>
#include <string_view>
#include <utility>
#include <vector>

#include "ash/hex.h"

namespace ash {

enum class Ground : std::uint8_t { Salt, Clay, Boards, Tile, Brine };

struct Area {
    Ground ground = Ground::Salt;
    bool round = false;
    double x = 0, z = 0, w = 0, h = 0;
    bool contains(Point p) const;
};

struct Opening {
    double at = 0; // metres from the start of the wall to the middle of the opening
    double width = 0;
    double bottom = 0, top = 0;
};

struct Wall {
    std::string style;
    Point a, b;
    double height = 0, thickness = 0.3;
    std::vector<Opening> openings;
};

// A straight piece of wall ready to be drawn.
struct WallBox {
    int wall = 0;
    Point a, b;
    double y0 = 0, y1 = 0;
};

struct Roof {
    std::string style;
    double x = 0, z = 0, w = 0, h = 0, y = 0;
};

struct Prop {
    std::string kind;
    Point at;
    double yaw = 0, scale = 1, radius = 0;
};

struct Light {
    Point at;
    double y = 0, range = 0, energy = 0;
    double r = 1, g = 1, b = 1;
};

struct Foe {
    std::string kind;
    Point at;
    std::string tag; // optional; the story counts the dead by it
};

struct Person {
    std::string id, name;
    Point at;
    double yaw = 0;
};

// Things that lie in or on a prop, or simply on the ground.
struct Cache {
    std::string name;
    Point at;
    std::vector<std::pair<std::string, int>> items;
};

class Map {
public:
    // Returns an empty string on success, otherwise "line N: what is wrong".
    std::string parse(std::string_view text);

    int cols() const { return cols_; }
    int rows() const { return rows_; }
    bool inside(Hex h) const { return h.col >= 0 && h.row >= 0 && h.col < cols_ && h.row < rows_; }
    bool blocked(Hex h) const { return !inside(h) || blocked_[index(h)]; }
    // Can one walk from h to its neighbour? False if a wall stands between them.
    bool canStep(Hex h, int direction) const;
    Ground groundAt(Point p) const;
    // Shortest walk including both ends; empty when there is none.
    // `taken` marks hexes held by others (row * cols + col); the start is always allowed.
    std::vector<Hex> findPath(Hex from, Hex to, const std::vector<std::uint8_t>* taken = nullptr) const;
    // Does a wall stand between two points at chest height? Doors and windows let the look through.
    bool sightBlocked(Point a, Point b) const;
    // Does a wall keep one from reaching across? Only doors let through.
    bool reachBlocked(Point a, Point b) const;
    std::vector<WallBox> wallBoxes() const;
    // RGBA8 weights of clay, boards, tile and brine; the rest is salt.
    std::vector<std::uint8_t> groundWeights(int pixelsPerMetre, int& width, int& height) const;

    // 0..255 darkness of the ground close to walls and standing props, same size as the weights.
    std::vector<std::uint8_t> groundContact(int pixelsPerMetre, int& width, int& height) const;

    // Light of the fixed lamps on the ground, RGB8 as sqrt(light / kLampScale), same size as the weights.
    // Walls and props stop it, doors and windows let it through. Lamps under a roof and in the open
    // are kept apart, because they burn at different hours.
    static constexpr double kLampScale = 1.5;
    std::vector<std::uint8_t> lampLight(int pixelsPerMetre, bool underRoof, int& width, int& height) const;

    std::string name;
    Point spawn;
    std::vector<Area> areas;
    std::vector<Wall> walls;
    std::vector<Roof> roofs;
    std::vector<Prop> props;
    std::vector<Light> lights;
    std::vector<Foe> foes;
    std::vector<Person> people;
    std::vector<Cache> caches;

private:
    int index(Hex h) const { return h.row * cols_ + h.col; }
    struct Segment {
        Point a, b;
        double thickness;
    };
    void buildCollision();

    int cols_ = 0, rows_ = 0;
    std::vector<std::uint8_t> blocked_;
    std::vector<Segment> opaque_, solid_;
    std::vector<std::uint8_t> steps_; // bit per direction
};

// Tileable picture of polygonal cracks: 0 on a crack, up to 255 inside a plate.
std::vector<std::uint8_t> crackTexture(int size, int cells, std::uint32_t seed);

// The same cracks as three bytes per pixel: slope along x and z (128 is level) and height.
std::vector<std::uint8_t> crackRelief(int size, int cells, std::uint32_t seed);

} // namespace ash
