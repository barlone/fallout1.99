#include "ash/game.h"

#include <algorithm>
#include <queue>
#include <sstream>
#include <stdexcept>
#include <utility>

namespace ash {
namespace {
constexpr int kJoinRange = 12; // foes this close to the hero join a starting fight
constexpr int kEscapeRange = 16; // further away and out of sight, the hero has escaped
}

std::string Game::setup(const Map& map, std::string_view text, std::uint32_t seed)
{
    Story kept = std::move(story);
    Items things = std::move(items);
    *this = Game();
    story = std::move(kept);
    items = std::move(things);
    map_ = &map;
    state_ = seed ? seed : 1;
    std::istringstream in { std::string(text) };
    std::string line;
    int number = 0;
    UnitKind* kind = nullptr;
    try {
        while (std::getline(in, line)) {
            ++number;
            if (const auto hash = line.find('#'); hash != std::string::npos) line.erase(hash);
            std::istringstream s(line);
            std::string word;
            if (!(s >> word)) continue;
            auto name = [&](std::string& out) {
                std::getline(s >> std::ws, out);
                while (!out.empty() && (out.back() == '\r' || out.back() == ' ')) out.pop_back();
                if (out.empty()) throw std::runtime_error("name is missing");
            };
            if (word == "unit") {
                UnitKind k;
                if (!(s >> k.id >> k.health >> k.actions >> k.initiative >> k.armor >> k.sight)) throw std::runtime_error("unit: id health actions initiative armor sight name");
                if (k.health < 1 || k.actions < 1 || k.armor < 0) throw std::runtime_error("unit numbers out of range");
                name(k.name);
                if (kinds_.count(k.id)) throw std::runtime_error("unit '" + k.id + "' is repeated");
                kind = &(kinds_[k.id] = k);
            } else if (word == "weapon") {
                if (!kind) throw std::runtime_error("weapon before any unit");
                Weapon w;
                if (!(s >> w.cost >> w.range >> w.accuracy >> w.falloff >> w.minDamage >> w.maxDamage)) throw std::runtime_error("weapon: cost range accuracy falloff min max name");
                if (w.cost < 1 || w.range < 1 || w.minDamage < 0 || w.maxDamage < w.minDamage) throw std::runtime_error("weapon numbers out of range");
                name(w.name);
                kind->weapons.push_back(w);
            } else if (word == "drop") {
                if (!kind) throw std::runtime_error("drop before any unit");
                Drop d;
                if (!(s >> d.item >> d.least >> d.most >> d.chance) || d.least < 1 || d.most < d.least || d.chance < 1 || d.chance > 100) throw std::runtime_error("drop: item least most chance");
                if (!items.find(d.item)) throw std::runtime_error("unknown item '" + d.item + "'");
                kind->drops.push_back(d);
            } else {
                throw std::runtime_error("unknown word '" + word + "'");
            }
        }
    } catch (const std::runtime_error& e) {
        return "units, line " + std::to_string(number) + ": " + e.what();
    }

    auto add = [&](const std::string& id, Hex at, bool hero, const std::string& tag) -> std::string {
        const auto k = kinds_.find(id);
        if (k == kinds_.end()) return "unknown unit '" + id + "'";
        if (map.blocked(at) || occupied(-1)[index(at)]) return "no room for '" + id + "' at column " + std::to_string(at.col) + ", row " + std::to_string(at.row);
        units_.push_back({ &k->second, at, k->second.health, 0, hero, false, false, tag });
        return {};
    };
    if (auto e = add("hero", hexAt(map.spawn), true, {}); !e.empty()) return e;
    for (const Foe& f : map.foes)
        if (auto e = add(f.kind, hexAt(f.at), false, f.tag); !e.empty()) return e;
    for (const Person& p : map.people)
        if (map.blocked(hexAt(p.at)) || std::any_of(units_.begin(), units_.end(), [&](const Unit& u) { return u.at == hexAt(p.at); })) return "no room for '" + p.id + "'";
    for (const Cache& c : map.caches) {
        for (const auto& [id, amount] : c.items)
            if (!items.find(id)) return "cache '" + c.name + "' holds unknown item '" + id + "'";
        containers_.push_back({ c.name, hexAt(c.at), -1, c.items });
    }
    int next = 1;
    for (const auto& [id, amount] : items.begin) {
        give(id, amount);
        const Item& i = *items.find(id);
        if (i.kind == Item::Kind::Armor) equip(id, kArmorSlot);
        if (i.kind == Item::Kind::Weapon && next <= 2) equip(id, next++);
    }
    refreshGear();
    return {};
}

int Game::random(int from, int to)
{
    state_ ^= state_ << 13;
    state_ ^= state_ >> 17;
    state_ ^= state_ << 5;
    return from + static_cast<int>((state_ >> 4) % static_cast<std::uint32_t>(to - from + 1));
}

std::vector<std::uint8_t> Game::occupied(int except) const
{
    std::vector<std::uint8_t> out(static_cast<std::size_t>(map_->cols()) * map_->rows(), 0);
    for (int i = 0; i < static_cast<int>(units_.size()); ++i)
        if (i != except && units_[i].alive()) out[index(units_[i].at)] = 1;
    for (const Person& p : map_->people) out[index(hexAt(p.at))] = 1;
    return out;
}

bool Game::sees(Hex a, Hex b) const { return !map_->sightBlocked(center(a), center(b)); }

// ---- peace ----

std::vector<Hex> Game::peacePath(Hex from, Hex to) const
{
    const auto taken = occupied(0);
    return map_->findPath(from, to, &taken);
}

bool Game::heroNoticed(Hex h) const
{
    return units_[0].alive() && std::any_of(units_.begin() + 1, units_.end(), [&](const Unit& u) {
        return u.alive() && distance(u.at, h) <= u.kind->sight && sees(u.at, h);
    });
}

bool Game::canAmbush(int target) const
{
    if (combat_ || !units_[0].alive() || target < 1 || target >= static_cast<int>(units_.size())) return false;
    const Unit& t = units_[target];
    return t.alive() && distance(t.at, units_[0].at) <= kJoinRange && sees(units_[0].at, t.at);
}

void Game::startCombat()
{
    if (combat_ || !units_[0].alive()) return;
    const Hex h = units_[0].at;
    bool any = false;
    for (std::size_t i = 1; i < units_.size(); ++i) {
        Unit& u = units_[i];
        u.fighting = u.alive() && distance(u.at, h) <= std::max(kJoinRange, u.kind->sight);
        any = any || u.fighting;
    }
    if (!any) return;
    units_[0].fighting = true;
    combat_ = true;
    round_ = 0;
    events_.push_back({ Event::Type::Start });
    newRound();
}

void Game::rest(int health)
{
    if (!combat_ && units_[0].alive()) units_[0].health = std::min(units_[0].health + health, units_[0].kind->health);
}

// ---- people ----

bool Game::canTalk(Hex from, int person) const
{
    if (combat_ || !units_[0].alive() || person < 0 || person >= static_cast<int>(map_->people.size())) return false;
    return near(from, hexAt(map_->people[person].at));
}

std::vector<Hex> Game::talkPath(Hex from, int person) const
{
    if (person < 0 || person >= static_cast<int>(map_->people.size())) return {};
    return pathNear(from, hexAt(map_->people[person].at), [&](Hex h) { return canTalk(h, person); });
}

bool Game::near(Hex from, Hex at) const
{
    return map_->inside(from) && distance(from, at) <= 2 && !map_->reachBlocked(center(from), center(at));
}

template <class Fit>
std::vector<Hex> Game::pathNear(Hex from, Hex at, Fit fit) const
{
    if (fit(from)) return { from };
    std::vector<Hex> best;
    for (int row = at.row - 2; row <= at.row + 2; ++row)
        for (int col = at.col - 3; col <= at.col + 3; ++col) {
            const Hex h { col, row };
            if (!map_->inside(h) || !fit(h)) continue;
            auto path = peacePath(from, h);
            if (!path.empty() && (best.empty() || path.size() < best.size())) best = std::move(path);
        }
    return best;
}

bool Game::talk(int person)
{
    if (!canTalk(units_[0].at, person) || !story.start(map_->people[person].id)) return false;
    settle();
    return true;
}

bool Game::reply(std::size_t index)
{
    if (!story.choose(index)) return false;
    settle();
    return true;
}

void Game::settle()
{
    rest(story.take("heal"));
    for (const Item& i : items.all)
        if (count(i.id) <= 0) story.take("slot_" + i.id); // given away while worn
    refreshGear();
}

// ---- things ----

void Game::give(const std::string& item, int amount)
{
    story.add("item_" + item, amount);
    if (count(item) <= 0) story.take("item_" + item), story.take("slot_" + item);
}

void Game::refreshGear()
{
    gear_.clear();
    if (items.all.empty()) return;
    const Weapon fists { "Кулаки", 3, 1, 75, 0, 1, 3, {} };
    gear_.assign(2, fists);
    for (const Item& i : items.all)
        if (const int s = slot(i.id); i.kind == Item::Kind::Weapon && (s == 1 || s == 2)) gear_[s - 1] = i.weapon;
}

int Game::armor(int unit) const
{
    int out = units_[unit].kind->armor;
    if (unit == 0)
        for (const Item& i : items.all)
            if (i.kind == Item::Kind::Armor && slot(i.id)) out += i.armor;
    return out;
}

bool Game::equip(const std::string& id, int to)
{
    const Item* i = items.find(id);
    if (!i || count(id) < 1 || !units_[0].alive() || to == slot(id)) return false;
    const bool weapon = i->kind == Item::Kind::Weapon;
    if (!weapon && i->kind != Item::Kind::Armor) return false;
    if (to != 0 && (weapon ? to != 1 && to != 2 : to != kArmorSlot)) return false;
    if (combat_) { // armor takes too long to change, a weapon only costs actions
        if (!weapon || current() != 0 || units_[0].actions < kSwapCost) return false;
        units_[0].actions -= kSwapCost;
    }
    const int before = slot(id);
    if (to != 0)
        for (const Item& other : items.all)
            if (slot(other.id) == to) {
                story.take("slot_" + other.id);
                if (before != 0) story.add("slot_" + other.id, before); // the two change places
            }
    story.take("slot_" + id);
    if (to != 0) story.add("slot_" + id, to);
    refreshGear();
    return true;
}

bool Game::use(const std::string& id)
{
    const Item* i = items.find(id);
    Unit& u = units_[0];
    if (!i || i->kind != Item::Kind::Remedy || count(id) < 1 || !u.alive() || u.health >= u.kind->health) return false;
    if (combat_) {
        if (current() != 0 || u.actions < i->cost) return false;
        u.actions -= i->cost;
    }
    Event e { Event::Type::Remedy, 0 };
    e.value = std::min(i->heal, u.kind->health - u.health);
    u.health += e.value;
    give(id, -1);
    if (combat_) events_.push_back(e);
    return true;
}

void Game::leaveBody(int unit)
{
    const Unit& u = units_[unit];
    Container c { u.kind->name, u.at, unit, {} };
    for (const Drop& d : u.kind->drops)
        if (random(1, 100) <= d.chance) c.items.push_back({ d.item, random(d.least, d.most) });
    // Half of what hit the target can be pulled out again.
    if (const int back = (u.lodged + 1) / 2) c.items.push_back({ u.lodgedItem, back });
    if (!c.items.empty()) containers_.push_back(std::move(c));
}

bool Game::canSearch(Hex from, int container) const
{
    if (combat_ || !units_[0].alive() || container < 0 || container >= static_cast<int>(containers_.size())) return false;
    return !containers_[container].items.empty() && near(from, containers_[container].at);
}

std::vector<Hex> Game::searchPath(Hex from, int container) const
{
    if (container < 0 || container >= static_cast<int>(containers_.size())) return {};
    return pathNear(from, containers_[container].at, [&](Hex h) { return canSearch(h, container); });
}

bool Game::take(int container, const std::string& item)
{
    if (!canSearch(units_[0].at, container)) return false;
    Amounts& in = containers_[container].items;
    const auto kept = std::stable_partition(in.begin(), in.end(), [&](const auto& i) { return !item.empty() && i.first != item; });
    if (kept == in.end()) return false;
    for (auto i = kept; i != in.end(); ++i) give(i->first, i->second);
    in.erase(kept, in.end());
    return true;
}

// ---- combat ----

void Game::newRound()
{
    ++round_;
    const Hex h = units_[0].at;
    bool pursued = false;
    order_.clear();
    for (int i = 0; i < static_cast<int>(units_.size()); ++i) {
        Unit& u = units_[i];
        if (!u.alive()) continue;
        if (i > 0) {
            const bool visible = sees(u.at, h);
            if (distance(u.at, h) <= u.kind->sight && visible) u.fighting = true; // latecomers
            if (u.fighting && (visible || distance(u.at, h) <= kEscapeRange)) pursued = true;
        }
        if (u.fighting) order_.push_back(i);
    }
    if (!pursued) return finish(0);
    std::stable_sort(order_.begin(), order_.end(), [&](int a, int b) { return units_[a].kind->initiative > units_[b].kind->initiative; });
    turn_ = 0;
    beginTurn();
}

void Game::beginTurn()
{
    Unit& u = units_[order_[turn_]];
    u.actions = u.kind->actions;
    u.guarding = false;
    Event e { Event::Type::Turn, order_[turn_] };
    e.value = round_;
    events_.push_back(e);
}

void Game::nextTurn()
{
    units_[order_[turn_]].actions = 0;
    do {
        ++turn_;
    } while (turn_ < order_.size() && !units_[order_[turn_]].alive());
    if (turn_ < order_.size()) beginTurn();
    else newRound();
}

void Game::finish(int outcome)
{
    combat_ = false;
    order_.clear();
    for (Unit& u : units_) u.fighting = u.guarding = false;
    Event e { Event::Type::End };
    e.value = outcome;
    events_.push_back(e);
}

std::vector<int> Game::reach(int unit) const
{
    const Unit& u = units_[unit];
    std::vector<int> cost(static_cast<std::size_t>(map_->cols()) * map_->rows(), -1);
    const auto taken = occupied(unit);
    std::queue<Hex> open;
    cost[index(u.at)] = 0;
    open.push(u.at);
    while (!open.empty()) {
        const Hex h = open.front();
        open.pop();
        const int next = cost[index(h)] + 1;
        if (next > u.actions) continue;
        for (int d = 0; d < 6; ++d) {
            if (!map_->canStep(h, d)) continue;
            const Hex n = neighbor(h, d);
            if (cost[index(n)] >= 0 || taken[index(n)]) continue;
            cost[index(n)] = next;
            open.push(n);
        }
    }
    return cost;
}

bool Game::move(Hex to)
{
    if (!combat_ || !map_->inside(to)) return false;
    const int id = current();
    Unit& u = units_[id];
    if (to == u.at) return false;
    const auto taken = occupied(id);
    auto path = map_->findPath(u.at, to, &taken);
    const int cost = static_cast<int>(path.size()) - 1;
    if (cost < 1 || cost > u.actions) return false;
    u.actions -= cost;
    u.at = to;
    Event e { Event::Type::Move, id };
    e.path = std::move(path);
    events_.push_back(std::move(e));
    return true;
}

bool Game::behindCover(Hex shooter, Hex target) const
{
    const Point a = center(shooter), b = center(target);
    const double length = std::hypot(b.x - a.x, b.z - a.z);
    if (length < 1.5) return false;
    // Something solid stands right in front of the target, on the line of fire.
    return std::any_of(map_->props.begin(), map_->props.end(), [&](const Prop& p) {
        if (p.radius < 0.5) return false;
        const double t = ((p.at.x - b.x) * (a.x - b.x) + (p.at.z - b.z) * (a.z - b.z)) / length;
        const double off = std::abs((p.at.x - b.x) * (a.z - b.z) - (p.at.z - b.z) * (a.x - b.x)) / length;
        return t > 0.2 && t < p.radius + 1.0 && t < length - 1.0 && off < p.radius;
    });
}

Aim Game::aimFrom(Hex from, int actions, int unit, int target, int weapon, int& chance, bool& cover) const
{
    chance = 0;
    cover = false;
    if (!combat_) return Aim::NotInCombat;
    const Unit& u = units_[unit];
    if (target < 0 || target >= static_cast<int>(units_.size()) || !units_[target].alive() || units_[target].hero == u.hero) return Aim::BadTarget;
    if (weapon < 0 || weapon >= static_cast<int>(weapons(unit).size())) return Aim::BadTarget;
    const Unit& t = units_[target];
    const Weapon& w = weapons(unit)[weapon];
    const int d = distance(from, t.at);
    if (d > w.range) return Aim::TooFar;
    if (!sees(from, t.at)) return Aim::NoSight;
    cover = behindCover(from, t.at);
    chance = std::clamp(w.accuracy + (u.hero ? story.var("hero_accuracy") : 0) - w.falloff * (d - 1) - (cover ? kCoverBonus : 0) - (t.guarding ? kGuardBonus : 0), 5, 95);
    if (u.hero && !w.ammo.empty() && count(w.ammo) < 1) return Aim::NoAmmo;
    return actions >= w.cost ? Aim::Ok : Aim::NoActions;
}

Aim Game::aim(int target, int weapon, int& chance, bool& cover) const
{
    chance = 0;
    cover = false;
    if (!combat_) return Aim::NotInCombat;
    const Unit& u = units_[current()];
    return aimFrom(u.at, u.actions, current(), target, weapon, chance, cover);
}

bool Game::attack(int target, int weapon)
{
    int chance = 0;
    bool cover = false;
    if (aim(target, weapon, chance, cover) != Aim::Ok) return false;
    const int id = current();
    Unit& u = units_[id];
    Unit& t = units_[target];
    const Weapon w = weapons(id)[weapon];
    u.actions -= w.cost;
    if (u.hero && !w.ammo.empty()) give(w.ammo, -1);
    Event e { Event::Type::Attack, id, target, weapon };
    e.hit = random(1, 100) <= chance;
    if (e.hit) {
        e.value = std::max(1, random(w.minDamage, w.maxDamage) - armor(target));
        if (u.hero && !w.ammo.empty()) ++t.lodged, t.lodgedItem = w.ammo;
        t.health = std::max(0, t.health - e.value);
    }
    events_.push_back(e);
    if (!t.alive()) {
        events_.push_back({ Event::Type::Death, target });
        if (!t.tag.empty()) story.add("dead_" + t.tag, 1);
        if (!t.hero) leaveBody(target);
        if (t.hero) finish(-1);
        else if (std::none_of(units_.begin() + 1, units_.end(), [](const Unit& f) { return f.alive() && f.fighting; })) finish(1);
    }
    return true;
}

bool Game::guard()
{
    if (!combat_ || units_[current()].actions < kGuardCost) return false;
    units_[current()].guarding = true;
    events_.push_back({ Event::Type::Guard, current() });
    nextTurn();
    return true;
}

bool Game::endTurn()
{
    if (!combat_) return false;
    nextTurn();
    return true;
}

void Game::playTurn()
{
    if (!combat_) return;
    const int id = current(), started = round_;
    const Unit& u = units_[id];
    while (combat_ && current() == id && round_ == started) {
        // Look for the spot and the blow with the best expected damage for this turn.
        const auto cost = reach(id);
        double best = 0;
        int bestCost = 0, bestTarget = -1, bestWeapon = -1;
        Hex bestHex = u.at;
        for (int i = 0; i < static_cast<int>(cost.size()); ++i) {
            if (cost[i] < 0) continue;
            const Hex h { i % map_->cols(), i / map_->cols() };
            const int left = u.actions - cost[i];
            for (int t = 0; t < static_cast<int>(units_.size()); ++t) {
                if (!units_[t].fighting) continue;
                for (int w = 0; w < static_cast<int>(weapons(id).size()); ++w) {
                    int chance = 0;
                    bool cover = false;
                    if (aimFrom(h, left, id, t, w, chance, cover) != Aim::Ok) continue;
                    const Weapon& weapon = weapons(id)[w];
                    const double damage = std::max(1.0, (weapon.minDamage + weapon.maxDamage) / 2.0 - armor(t));
                    const double score = chance * damage * (left / weapon.cost);
                    if (score > best || (score == best && cost[i] < bestCost)) {
                        best = score;
                        bestCost = cost[i];
                        bestTarget = t;
                        bestWeapon = w;
                        bestHex = h;
                    }
                }
            }
        }
        if (bestTarget >= 0) {
            if (bestCost > 0 ? !move(bestHex) : !attack(bestTarget, bestWeapon)) break;
            continue;
        }

        // Nothing in reach: walk towards the closest enemy, then brace.
        std::vector<Hex> route;
        const auto taken = occupied(id);
        for (const Unit& t : units_) {
            if (!t.alive() || !t.fighting || t.hero == u.hero) continue;
            for (int d = 0; d < 6; ++d) {
                if (!map_->canStep(t.at, d) || neighbor(t.at, d) == u.at) continue;
                auto path = map_->findPath(u.at, neighbor(t.at, d), &taken);
                if (!path.empty() && (route.empty() || path.size() < route.size())) route = std::move(path);
            }
        }
        const int steps = std::min(static_cast<int>(route.size()) - 1, u.actions);
        if (steps > 0 && move(route[steps])) continue;
        break;
    }
    if (combat_ && current() == id && round_ == started && !guard()) endTurn();
}

std::vector<Event> Game::takeEvents() { return std::exchange(events_, {}); }

} // namespace ash
