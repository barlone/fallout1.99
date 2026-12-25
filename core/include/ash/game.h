#pragma once
// Who is on the map and how they fight. Peace runs in real time and is driven from outside;
// combat is turn-based and lives entirely here. Results are computed at once and reported
// as events, so the picture may lag behind without ever blocking the rules.
#include <cstdint>
#include <map>
#include <string>
#include <string_view>
#include <vector>

#include "ash/items.h"
#include "ash/map.h"
#include "ash/story.h"

namespace ash {

struct Drop {
    std::string item;
    int least = 0, most = 0, chance = 100;
};

struct UnitKind {
    std::string id, name;
    int health = 0, actions = 0, initiative = 0, armor = 0;
    int sight = 0; // hexes at which it notices the hero
    std::vector<Weapon> weapons;
    std::vector<Drop> drops;
};

struct Unit {
    const UnitKind* kind = nullptr;
    Hex at;
    int health = 0, actions = 0;
    bool hero = false, fighting = false, guarding = false;
    std::string tag;
    int lodged = 0; // spent ammo stuck in the body
    std::string lodgedItem;
    bool alive() const { return health > 0; }
};

// A crate, a chest or a dead body that can be searched.
struct Container {
    std::string name;
    Hex at;
    int unit = -1;
    Amounts items;
};

struct Event {
    enum class Type { Start, Turn, Move, Attack, Death, Guard, End, Remedy };
    Type type = Type::Turn;
    int unit = -1, target = -1, weapon = -1;
    int value = 0; // damage, round number, or 1 / 0 / -1 for victory / escape / defeat
    bool hit = false;
    std::vector<Hex> path;
};

enum class Aim { Ok, NotInCombat, NoActions, TooFar, NoSight, BadTarget, NoAmmo };

class Game {
public:
    static constexpr int kGuardCost = 2;
    static constexpr int kGuardBonus = 20;
    static constexpr int kCoverBonus = 25;
    static constexpr int kSwapCost = 2; // taking another weapon in combat
    static constexpr int kArmorSlot = 3; // slots 1 and 2 hold weapons

    // Unit 0 is the hero. Returns an error text or an empty string.
    std::string setup(const Map& map, std::string_view kinds, std::uint32_t seed);

    const std::vector<Unit>& units() const { return units_; }
    bool inCombat() const { return combat_; }
    int current() const { return combat_ ? order_[turn_] : -1; }
    int round() const { return round_; }
    const std::vector<int>& order() const { return order_; }

    // Peace.
    std::vector<Hex> peacePath(Hex from, Hex to) const;
    void placeHero(Hex h) { units_[0].at = h; }
    bool heroNoticed(Hex h) const;
    bool canAmbush(int target) const; // may the hero open the fight against this one?
    void startCombat();
    void rest(int health);

    // People. They never fight, but nobody can walk through them.
    bool canTalk(Hex from, int person) const;
    std::vector<Hex> talkPath(Hex from, int person) const; // to the closest spot fit for talking
    bool talk(int person);
    bool reply(std::size_t index);
    // Things.
    Items items; // filled by the caller before setup
    int count(const std::string& item) const { return story.var("item_" + item); }
    int slot(const std::string& item) const { return story.var("slot_" + item); } // 0 when not worn
    void give(const std::string& item, int amount);
    bool equip(const std::string& item, int slot); // slot 0 takes it off
    bool use(const std::string& item);
    const std::vector<Weapon>& weapons(int unit) const { return unit == 0 && !gear_.empty() ? gear_ : units_[unit].kind->weapons; }
    int armor(int unit) const;

    const std::vector<Container>& containers() const { return containers_; }
    bool canSearch(Hex from, int container) const;
    std::vector<Hex> searchPath(Hex from, int container) const;
    bool take(int container, const std::string& item); // the whole stack; empty id takes everything

    Story story; // filled by the caller; deaths and rewards are recorded here

    // Combat; every action belongs to the unit whose turn it is.
    std::vector<int> reach(int unit) const; // cost per hex index, -1 when out of reach
    bool move(Hex to);
    Aim aim(int target, int weapon, int& chance, bool& cover) const;
    bool attack(int target, int weapon);
    bool guard();
    bool endTurn();
    void playTurn(); // the computer plays the whole turn

    bool sees(Hex a, Hex b) const;
    std::vector<Event> takeEvents();

private:
    int index(Hex h) const { return h.row * map_->cols() + h.col; }
    std::vector<std::uint8_t> occupied(int except) const;
    Aim aimFrom(Hex from, int actions, int unit, int target, int weapon, int& chance, bool& cover) const;
    bool behindCover(Hex shooter, Hex target) const;
    int random(int from, int to);
    void newRound();
    void beginTurn();
    void nextTurn();
    void finish(int outcome);
    bool near(Hex from, Hex at) const; // within arm's reach, walls considered
    template <class Fit> std::vector<Hex> pathNear(Hex from, Hex at, Fit fit) const;
    void refreshGear();
    void leaveBody(int unit);
    void settle(); // applies what a conversation gave to the hero

    const Map* map_ = nullptr;
    std::map<std::string, UnitKind> kinds_;
    std::vector<Unit> units_;
    std::vector<int> order_;
    std::vector<Event> events_;
    std::vector<Weapon> gear_; // the hero's two weapon slots; empty when items are not used
    std::vector<Container> containers_;
    std::size_t turn_ = 0;
    int round_ = 0;
    bool combat_ = false;
    std::uint32_t state_ = 1;
};

} // namespace ash
