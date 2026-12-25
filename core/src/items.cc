#include "ash/items.h"

#include <algorithm>
#include <sstream>
#include <stdexcept>

namespace ash {

std::string Items::parse(std::string_view text)
{
    *this = Items();
    std::istringstream in { std::string(text) };
    std::string line;
    int number = 0;
    try {
        while (std::getline(in, line)) {
            ++number;
            if (const auto hash = line.find('#'); hash != std::string::npos) line.erase(hash);
            std::istringstream s(line);
            std::string word;
            if (!(s >> word)) continue;
            auto rest = [&] {
                std::string out;
                std::getline(s >> std::ws, out);
                while (!out.empty() && (out.back() == '\r' || out.back() == ' ')) out.pop_back();
                if (out.empty()) throw std::runtime_error("text is missing");
                return out;
            };
            if (word == "about") {
                if (all.empty()) throw std::runtime_error("about before any item");
                all.back().about = rest();
                continue;
            }
            if (word == "begin") {
                std::string id;
                int count = 0;
                if (!(s >> id >> count) || count < 1 || !find(id)) throw std::runtime_error("begin: known item and amount");
                begin.push_back({ id, count });
                continue;
            }
            Item i;
            if (!(s >> i.id)) throw std::runtime_error("'" + word + "' needs an id");
            if (find(i.id)) throw std::runtime_error("item '" + i.id + "' is repeated");
            bool good = true;
            if (word == "weapon") {
                i.kind = Item::Kind::Weapon;
                Weapon& w = i.weapon;
                good = (s >> w.cost >> w.range >> w.accuracy >> w.falloff >> w.minDamage >> w.maxDamage >> w.ammo) && w.cost > 0 && w.range > 0 && w.minDamage >= 0 && w.maxDamage >= w.minDamage;
                if (w.ammo == "-") w.ammo.clear();
            } else if (word == "armor") {
                i.kind = Item::Kind::Armor;
                good = (s >> i.armor) && i.armor > 0;
            } else if (word == "remedy") {
                i.kind = Item::Kind::Remedy;
                good = (s >> i.cost >> i.heal) && i.cost > 0 && i.heal > 0;
            } else if (word != "thing") {
                throw std::runtime_error("unknown word '" + word + "'");
            }
            if (!good) throw std::runtime_error("wrong numbers for '" + i.id + "'");
            i.name = rest();
            i.weapon.name = i.name;
            all.push_back(i);
        }
        for (const Item& i : all)
            if (!i.weapon.ammo.empty() && !find(i.weapon.ammo)) throw std::runtime_error("unknown ammo '" + i.weapon.ammo + "'");
    } catch (const std::runtime_error& e) {
        return "line " + std::to_string(number) + ": " + e.what();
    }
    return {};
}

const Item* Items::find(const std::string& id) const
{
    const auto i = std::find_if(all.begin(), all.end(), [&](const Item& item) { return item.id == id; });
    return i == all.end() ? nullptr : &*i;
}

} // namespace ash
