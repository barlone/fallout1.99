// Combat rules, line of sight and balance, without the engine.
#include <algorithm>
#include <cstdio>
#include <fstream>
#include <iterator>
#include <set>
#include <string>

#include "ash/game.h"

using namespace ash;
static int failures = 0;
#define CHECK(x) \
    do { \
        if (!(x)) { \
            ++failures; \
            std::printf("FAIL %s:%d  %s\n", __FILE__, __LINE__, #x); \
        } \
    } while (0)

static std::string read(const char* path)
{
    std::ifstream f(path, std::ios::binary);
    return { std::istreambuf_iterator<char>(f), {} };
}

static const char* kKinds = "unit hero 30 8 10 1 0 Hero\nweapon 5 10 90 5 6 6 Bow\nweapon 3 1 90 0 4 4 Knife\n"
                            "unit rat 12 6 5 0 6 Rat\nweapon 3 1 80 0 3 3 Bite\n";

static void rules()
{
    Map m;
    Game g;
    int chance = 0;
    bool cover = false;

    CHECK(m.parse("size 30 20\nspawn 5 5.196\nfoe rat 11 5.196\n").empty());
    CHECK(g.setup(m, kKinds, 1).empty());
    CHECK(!g.move({ 6, 6 })); // no turns in peace
    CHECK(g.heroNoticed({ 5, 6 }) && !g.heroNoticed({ 4, 6 }));
    CHECK(g.canAmbush(1) && !g.canAmbush(0) && !g.canAmbush(2));
    g.startCombat();
    CHECK(g.inCombat() && g.current() == 0 && g.units()[0].actions == 8);
    CHECK(g.aim(1, 0, chance, cover) == Aim::Ok && chance == 90 - 5 * 5 && !cover);
    CHECK(g.aim(1, 1, chance, cover) == Aim::TooFar);
    CHECK(g.aim(0, 0, chance, cover) == Aim::BadTarget);
    CHECK(!g.move({ 11, 6 })); // taken
    CHECK(!g.move({ 5, 15 })); // too far
    CHECK(g.move({ 9, 6 }) && g.units()[0].actions == 4);
    CHECK(g.aim(1, 0, chance, cover) == Aim::NoActions && !g.attack(1, 0));
    CHECK(g.guard() && g.current() == 1);
    CHECK(g.aim(0, 0, chance, cover) == Aim::TooFar);
    g.playTurn(); // steps up and bites once
    CHECK(distance(g.units()[1].at, g.units()[0].at) == 1);
    CHECK(g.current() == 0 && g.round() == 2 && !g.units()[0].guarding);
    const auto events = g.takeEvents();
    CHECK(events.front().type == Event::Type::Start);
    CHECK(std::count_if(events.begin(), events.end(), [](auto& e) { return e.type == Event::Type::Attack; }) == 1);
    CHECK(g.takeEvents().empty());

    // Guarding lowers the chance.
    CHECK(g.endTurn() && g.guard());
    CHECK(g.aim(1, 1, chance, cover) == Aim::Ok && chance == 90 - Game::kGuardBonus);

    // A wall hides, a window does not; a crate gives cover only to the one behind it.
    const std::string wall = "size 30 20\nspawn 5 5.196\nfoe rat 9 5.196\nwall adobe 7 0 7 12 2.8\n";
    CHECK(m.parse(wall).empty() && g.setup(m, kKinds, 1).empty());
    CHECK(!g.heroNoticed({ 5, 6 }) && !g.canAmbush(1));
    CHECK(m.parse(wall + "window 7 5.2 1.4\n").empty() && g.setup(m, kKinds, 1).empty());
    CHECK(g.heroNoticed({ 5, 6 }));
    CHECK(m.parse("size 30 20\nspawn 5 5.196\nfoe rat 10 5.196\nprop crate 9 5.196 0 1 0.6\n").empty() && g.setup(m, kKinds, 1).empty());
    g.startCombat();
    CHECK(g.aim(1, 0, chance, cover) == Aim::Ok && cover && chance == 90 - 20 - Game::kCoverBonus);
    CHECK(g.move({ 5, 5 }) && g.move({ 5, 6 }) && g.endTurn());

    CHECK(!g.setup(m, "unit hero 1\n", 1).empty());
    CHECK(!g.setup(m, "weapon 1 1 1 1 1 1 x\n", 1).empty());
    CHECK(!g.setup(m, "unit hero 30 8 10 1 0 Hero\n", 1).empty()); // the rat is unknown
}

static void things()
{
    const std::string list = "weapon bow 5 10 95 0 6 6 arrow Bow\nweapon knife 3 1 90 0 4 4 - Knife\nweapon axe 4 1 80 0 9 9 - Axe\narmor coat 2 Coat\nremedy herb 3 10 Herb\nthing arrow Arrow\nabout Straight\n"
                             "begin bow 1\nbegin knife 1\nbegin arrow 2\n";
    const std::string kinds = "unit hero 30 8 10 1 0 Hero\nunit rat 6 6 5 0 6 Rat\nweapon 3 1 95 0 5 5 Bite\ndrop herb 2 2 100\n";
    Map m;
    CHECK(m.parse("size 30 20\nspawn 5 5.196\nfoe rat 9 5.196 cellar\nprop crate 5 6.928 0 1 0.4\ncache 5 6.928 axe 1 coat 1 : Crate\ncache 5 2.598 herb 1 : Shelf\nwall adobe 0 3.4 30 3.4 2.8\nwindow 5 3.4 1.4\n").empty());
    Game g;
    CHECK(!g.setup(m, kinds, 1).empty()); // items are unknown
    CHECK(g.items.parse(list).empty() && g.items.find("arrow")->about == "Straight");
    CHECK(g.setup(m, kinds, 3).empty());
    CHECK(g.count("arrow") == 2 && g.slot("bow") == 1 && g.slot("knife") == 2 && g.weapons(0)[0].name == "Bow");

    // Searching: within reach, never through a window, only what is there.
    CHECK(g.canSearch({ 5, 7 }, 0) && !g.canSearch({ 5, 3 }, 0) && !g.canSearch({ 5, 5 }, 1) && !g.canSearch({ 5, 7 }, 2));
    CHECK(g.canSearch(g.units()[0].at, 0) && !g.take(0, "bow") && g.take(0, "axe") && g.count("axe") == 1 && g.count("coat") == 0);
    CHECK(g.take(0, "") && g.count("coat") == 1 && !g.canSearch(g.units()[0].at, 0));

    // Wearing: a weapon swaps with the one in its slot.
    CHECK(!g.equip("axe", 3) && !g.equip("arrow", 1) && !g.equip("herb", 1));
    CHECK(g.equip("axe", 2) && g.slot("knife") == 0 && g.weapons(0)[1].name == "Axe");
    CHECK(g.equip("axe", 1) && g.slot("bow") == 2 && g.equip("axe", 2) && g.slot("bow") == 1);
    CHECK(g.armor(0) == 1 && g.equip("coat", 3) && g.armor(0) == 3 && g.equip("coat", 0) && g.armor(0) == 1);
    CHECK(!g.use("herb"));

    // Shooting spends arrows; a body gives half of them back along with its own things.
    int chance = 0;
    bool cover = false;
    g.startCombat();
    CHECK(g.current() == 0 && !g.equip("coat", 3) && !g.canSearch(g.units()[0].at, 1));
    CHECK(g.equip("knife", 2) && g.units()[0].actions == 8 - Game::kSwapCost && g.attack(1, 0) && g.count("arrow") == 1);
    while (g.inCombat() && g.count("arrow") > 0) g.current() == 0 && g.attack(1, 0) ? void() : g.current() == 0 ? void(g.endTurn()) : g.playTurn();
    if (g.inCombat()) {
        while (g.current() != 0) g.playTurn();
        CHECK(g.aim(1, 0, chance, cover) == Aim::NoAmmo);
        while (g.inCombat()) g.playTurn();
    }
    CHECK(g.units()[0].alive() && g.containers().size() == 3 && g.containers()[2].unit == 1);
    g.placeHero(g.units()[1].at);
    CHECK(g.take(2, "") && g.count("herb") == 2 && g.story.var("dead_cellar") == 1);
    const int health = g.units()[0].health;
    if (health < 30) CHECK(g.use("herb") && g.count("herb") == 1 && g.units()[0].health == std::min(30, health + 10));

    Items bad;
    for (const char* text : { "weapon x 1\n", "thing\n", "thing a A\nthing a A\n", "begin a 1\n", "about x\n", "armor a 0 A\n", "weapon a 1 1 1 1 1 1 dust A\n", "food a A\n" }) CHECK(!bad.parse(text).empty());
}

// Both sides are played by the computer; checks invariants and reports the balance.
static void battles(const Map& m, const std::string& kinds, const std::string& things, std::size_t foe)
{
    constexpr int kFights = 300;
    int wins = 0, rounds = 0, longest = 0, health = 0;
    for (int seed = 1; seed <= kFights; ++seed) {
        Game g;
        CHECK(g.items.parse(things).empty());
        const auto error = g.setup(m, kinds, static_cast<std::uint32_t>(seed) * 7919u);
        if (!error.empty()) {
            std::printf("%s\n", error.c_str());
            CHECK(false);
            return;
        }
        // Start at a random reachable spot on the edge of this foe's sight.
        const Unit& target = g.units()[foe];
        std::vector<Hex> spots;
        for (int row = 0; row < m.rows(); ++row)
            for (int col = 0; col < m.cols(); ++col)
                if (const Hex h { col, row }; distance(h, target.at) == target.kind->sight && g.sees(h, target.at) && !g.peacePath(g.units()[0].at, h).empty()) spots.push_back(h);
        CHECK(!spots.empty());
        if (spots.empty()) return;
        g.placeHero(spots[static_cast<std::size_t>(seed) * 31 % spots.size()]);
        CHECK(g.heroNoticed(g.units()[0].at));
        g.startCombat();
        CHECK(g.inCombat());
        int turns = 0;
        while (g.inCombat() && ++turns < 500) {
            CHECK(g.units()[g.current()].alive());
            g.playTurn();
            std::set<std::pair<int, int>> spots;
            for (const Unit& u : g.units()) {
                if (!u.alive()) continue;
                CHECK(spots.insert({ u.at.col, u.at.row }).second && !m.blocked(u.at));
                CHECK(u.actions >= 0);
                for (const Person& p : m.people) CHECK(!(u.at == hexAt(p.at)));
            }
        }
        CHECK(!g.inCombat());
        const auto events = g.takeEvents();
        CHECK(events.back().type == Event::Type::End);
        wins += events.back().value == 1;
        rounds += g.round();
        longest = std::max(longest, g.round());
        health += g.units()[0].health;
    }
    std::printf("foe %d: hero wins %d%%, %.1f rounds on average, %d at most, %.0f health left\n", (int)foe,
        wins * 100 / kFights, double(rounds) / kFights, longest, double(health) / kFights);
    CHECK(wins > kFights * 4 / 10); // a fair fight, never a hopeless one
}

int main(int argc, char** argv)
{
    rules();
    things();
    if (argc == 4) {
        Map m;
        const auto error = m.parse(read(argv[1]));
        CHECK(error.empty());
        for (std::size_t i = 1; i <= m.foes.size(); ++i) battles(m, read(argv[2]), read(argv[3]), i);
    }
    std::printf(failures ? "%d check(s) failed\n" : "all checks passed\n", failures);
    return failures != 0;
}
