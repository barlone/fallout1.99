#pragma once
// What can be carried. Amounts live in the story variables as item_<id>, and the place where
// a thing is worn as slot_<id>, so conversations can check, give and take things directly.
#include <string>
#include <string_view>
#include <utility>
#include <vector>

namespace ash {

struct Weapon {
    std::string name;
    int cost = 0; // action points per use
    int range = 1; // hexes
    int accuracy = 0; // percent at point-blank
    int falloff = 0; // percent lost per hex after the first
    int minDamage = 0, maxDamage = 0;
    std::string ammo; // item spent by every use, if any
};

struct Item {
    enum class Kind { Thing, Weapon, Armor, Remedy };
    Kind kind = Kind::Thing;
    std::string id, name, about;
    Weapon weapon;
    int armor = 0;
    int cost = 0, heal = 0; // remedies: action points in combat, health restored
};

using Amounts = std::vector<std::pair<std::string, int>>;

struct Items {
    std::vector<Item> all;
    Amounts begin; // what the hero starts with; weapons and armor are put on

    // Returns an empty string on success, otherwise "line N: what is wrong".
    std::string parse(std::string_view text);
    const Item* find(const std::string& id) const;
};

} // namespace ash
