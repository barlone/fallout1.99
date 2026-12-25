#pragma once
// Hex grid: pointy-top hexes, odd rows shifted right by half a step.
// Neighbouring centres are exactly 1 metre apart.
#include <array>
#include <cmath>
#include <cstdlib>

namespace ash {

inline constexpr double kRowStep = 0.86602540378443865; // sqrt(3) / 2

struct Point {
    double x = 0;
    double z = 0;
};

struct Hex {
    int col = 0;
    int row = 0;
    bool operator==(const Hex&) const = default;
};

inline Point center(Hex h)
{
    return { h.col + ((h.row & 1) ? 0.5 : 0.0), h.row * kRowStep };
}

// Nearest hex centre to a point on the ground.
inline Hex hexAt(Point p)
{
    const int guess = static_cast<int>(std::lround(p.z / kRowStep));
    Hex best;
    double bestDistance = 1e300;
    for (int row = guess - 1; row <= guess + 1; ++row) {
        const Hex h { static_cast<int>(std::lround(p.x - ((row & 1) ? 0.5 : 0.0))), row };
        const Point c = center(h);
        const double d = (c.x - p.x) * (c.x - p.x) + (c.z - p.z) * (c.z - p.z);
        if (d < bestDistance) {
            bestDistance = d;
            best = h;
        }
    }
    return best;
}

// Directions run clockwise on screen, starting from east: E, SE, SW, W, NW, NE.
inline Hex neighbor(Hex h, int direction)
{
    static constexpr int even[6][2] = { { 1, 0 }, { 0, 1 }, { -1, 1 }, { -1, 0 }, { -1, -1 }, { 0, -1 } };
    static constexpr int odd[6][2] = { { 1, 0 }, { 1, 1 }, { 0, 1 }, { -1, 0 }, { 0, -1 }, { 1, -1 } };
    const auto& d = (h.row & 1) ? odd[direction] : even[direction];
    return { h.col + d[0], h.row + d[1] };
}

inline int distance(Hex a, Hex b)
{
    const int aq = a.col - (a.row - (a.row & 1)) / 2;
    const int bq = b.col - (b.row - (b.row & 1)) / 2;
    const int dq = aq - bq;
    const int dr = a.row - b.row;
    return (std::abs(dq) + std::abs(dr) + std::abs(dq + dr)) / 2;
}

} // namespace ash
