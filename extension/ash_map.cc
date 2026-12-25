// Thin bridge between the core and Godot; no game rules live here.
#include <cmath>
#include <cstdint>
#include <gdextension_interface.h>
#include <godot_cpp/classes/ref_counted.hpp>
#include <godot_cpp/classes/ref.hpp>
#include <godot_cpp/core/class_db.hpp>
#include <godot_cpp/core/defs.hpp>
#include <godot_cpp/godot.hpp>
#include <godot_cpp/variant/typed_array.hpp>

#include "ash/game.h"
#include "ash/sound.h"

using namespace godot;

class AshMap : public RefCounted {
    GDCLASS(AshMap, RefCounted)

    ash::Map map_;

public:
    const ash::Map& core() const { return map_; }
    static Vector2 v2(ash::Point p) { return Vector2(static_cast<real_t>(p.x), static_cast<real_t>(p.z)); }
    static ash::Point pt(Vector2 v) { return { v.x, v.y }; }
    static String str(const std::string& s) { return String::utf8(s.c_str(), static_cast<int64_t>(s.size())); }

protected:
    static void _bind_methods()
    {
        ClassDB::bind_method(D_METHOD("parse", "text"), &AshMap::parse);
        ClassDB::bind_method(D_METHOD("info"), &AshMap::info);
        ClassDB::bind_method(D_METHOD("wall_boxes"), &AshMap::wall_boxes);
        ClassDB::bind_method(D_METHOD("roofs"), &AshMap::roofs);
        ClassDB::bind_method(D_METHOD("props"), &AshMap::props);
        ClassDB::bind_method(D_METHOD("lights"), &AshMap::lights);
        ClassDB::bind_method(D_METHOD("lamp_light", "pixels_per_metre", "under_roof"), &AshMap::lamp_light);
        ClassDB::bind_method(D_METHOD("ground_contact", "pixels_per_metre"), &AshMap::ground_contact);
        ClassDB::bind_method(D_METHOD("ground_weights", "pixels_per_metre"), &AshMap::ground_weights);
        ClassDB::bind_static_method("AshMap", D_METHOD("crack_relief", "size", "cells", "seed"), &AshMap::crack_relief);
        ClassDB::bind_static_method("AshMap", D_METHOD("sound_list"), &AshMap::sound_list);
        ClassDB::bind_static_method("AshMap", D_METHOD("sound_rate"), &AshMap::sound_rate);
        ClassDB::bind_static_method("AshMap", D_METHOD("sound", "name", "variant"), &AshMap::sound);
        ClassDB::bind_method(D_METHOD("find_path", "from", "to"), &AshMap::find_path);
        ClassDB::bind_method(D_METHOD("snap", "point"), &AshMap::snap);
        ClassDB::bind_method(D_METHOD("is_blocked", "point"), &AshMap::is_blocked);
    }

public:
    // Empty string on success, otherwise the error text.
    String parse(const String& text)
    {
        const CharString utf8 = text.utf8();
        return str(map_.parse({ utf8.get_data(), static_cast<std::size_t>(utf8.length()) }));
    }

    Dictionary info() const
    {
        Dictionary d;
        d["name"] = str(map_.name);
        d["size"] = Vector2(static_cast<real_t>(map_.cols()), static_cast<real_t>(map_.rows() * ash::kRowStep));
        d["spawn"] = v2(map_.spawn);
        return d;
    }

    TypedArray<Dictionary> wall_boxes() const
    {
        TypedArray<Dictionary> out;
        for (const ash::WallBox& b : map_.wallBoxes()) {
            Dictionary d;
            d["style"] = str(map_.walls[b.wall].style);
            d["a"] = v2(b.a);
            d["b"] = v2(b.b);
            d["y0"] = b.y0;
            d["y1"] = b.y1;
            d["thickness"] = map_.walls[b.wall].thickness;
            out.push_back(d);
        }
        return out;
    }

    TypedArray<Dictionary> roofs() const
    {
        TypedArray<Dictionary> out;
        for (const ash::Roof& r : map_.roofs) {
            Dictionary d;
            d["style"] = str(r.style);
            d["rect"] = Rect2(static_cast<real_t>(r.x), static_cast<real_t>(r.z), static_cast<real_t>(r.w), static_cast<real_t>(r.h));
            d["y"] = r.y;
            out.push_back(d);
        }
        return out;
    }

    TypedArray<Dictionary> props() const
    {
        TypedArray<Dictionary> out;
        for (const ash::Prop& p : map_.props) {
            Dictionary d;
            d["kind"] = str(p.kind);
            d["at"] = v2(p.at);
            d["yaw"] = p.yaw;
            d["scale"] = p.scale;
            out.push_back(d);
        }
        return out;
    }

    TypedArray<Dictionary> lights() const
    {
        TypedArray<Dictionary> out;
        for (const ash::Light& l : map_.lights) {
            Dictionary d;
            d["at"] = Vector3(static_cast<real_t>(l.at.x), static_cast<real_t>(l.y), static_cast<real_t>(l.at.z));
            d["range"] = l.range;
            d["energy"] = l.energy;
            d["color"] = Color(static_cast<float>(l.r), static_cast<float>(l.g), static_cast<float>(l.b));
            out.push_back(d);
        }
        return out;
    }

    Dictionary ground_weights(int pixels_per_metre) const
    {
        int width = 0, height = 0;
        const auto pixels = map_.groundWeights(CLAMP(pixels_per_metre, 1, 16), width, height);
        PackedByteArray bytes;
        bytes.resize(static_cast<int64_t>(pixels.size()));
        memcpy(bytes.ptrw(), pixels.data(), pixels.size());
        Dictionary d;
        d["width"] = width;
        d["height"] = height;
        d["pixels"] = bytes;
        return d;
    }

    PackedByteArray ground_contact(int pixels_per_metre) const
    {
        int width = 0, height = 0;
        const auto pixels = map_.groundContact(CLAMP(pixels_per_metre, 1, 16), width, height);
        PackedByteArray bytes;
        bytes.resize(static_cast<int64_t>(pixels.size()));
        memcpy(bytes.ptrw(), pixels.data(), pixels.size());
        return bytes;
    }

    PackedByteArray lamp_light(int pixels_per_metre, bool under_roof) const
    {
        int width = 0, height = 0;
        const auto pixels = map_.lampLight(CLAMP(pixels_per_metre, 1, 16), under_roof, width, height);
        PackedByteArray bytes;
        bytes.resize(static_cast<int64_t>(pixels.size()));
        memcpy(bytes.ptrw(), pixels.data(), pixels.size());
        return bytes;
    }

    static PackedByteArray crack_relief(int size, int cells, int seed)
    {
        const auto pixels = ash::crackRelief(CLAMP(size, 16, 2048), CLAMP(cells, 5, 64), static_cast<std::uint32_t>(seed));
        PackedByteArray bytes;
        bytes.resize(static_cast<int64_t>(pixels.size()));
        memcpy(bytes.ptrw(), pixels.data(), pixels.size());
        return bytes;
    }

    static TypedArray<Dictionary> sound_list()
    {
        TypedArray<Dictionary> out;
        for (const ash::SoundInfo& s : ash::soundList()) {
            Dictionary d;
            d["name"] = str(s.name);
            d["variants"] = s.variants;
            d["loop"] = s.loop;
            out.push_back(d);
        }
        return out;
    }

    static int sound_rate() { return ash::kSoundRate; }

    // 16-bit mono samples; touches no engine state, so it may run on any thread.
    static PackedByteArray sound(const String& name, int variant)
    {
        const CharString utf8 = name.utf8();
        const auto samples = ash::makeSound({ utf8.get_data(), static_cast<std::size_t>(utf8.length()) }, variant);
        PackedByteArray bytes;
        bytes.resize(static_cast<int64_t>(samples.size() * 2));
        uint8_t* out = bytes.ptrw();
        for (std::size_t i = 0; i < samples.size(); ++i) {
            const auto v = static_cast<std::uint16_t>(static_cast<std::int16_t>(std::lround(samples[i] * 32767.0f)));
            out[i * 2] = static_cast<uint8_t>(v & 0xff);
            out[i * 2 + 1] = static_cast<uint8_t>(v >> 8);
        }
        return bytes;
    }

    PackedVector2Array find_path(Vector2 from, Vector2 to) const
    {
        PackedVector2Array out;
        for (const ash::Hex h : map_.findPath(ash::hexAt(pt(from)), ash::hexAt(pt(to)))) out.push_back(v2(ash::center(h)));
        return out;
    }

    Vector2 snap(Vector2 p) const { return v2(ash::center(ash::hexAt(pt(p)))); }
    bool is_blocked(Vector2 p) const { return map_.blocked(ash::hexAt(pt(p))); }
};

class AshGame : public RefCounted {
    GDCLASS(AshGame, RefCounted)

    Ref<AshMap> map_; // keeps the map alive while the game points at it
    ash::Game game_;

    static ash::Hex hex(Vector2 v) { return ash::hexAt(AshMap::pt(v)); }
    static PackedVector2Array points(const std::vector<ash::Hex>& path)
    {
        PackedVector2Array out;
        for (const ash::Hex h : path) out.push_back(AshMap::v2(ash::center(h)));
        return out;
    }

protected:
    static void _bind_methods()
    {
        ClassDB::bind_method(D_METHOD("setup", "map", "units", "seed"), &AshGame::setup);
        ClassDB::bind_method(D_METHOD("units"), &AshGame::units);
        ClassDB::bind_method(D_METHOD("weapons", "unit"), &AshGame::weapons);
        ClassDB::bind_method(D_METHOD("in_combat"), &AshGame::in_combat);
        ClassDB::bind_method(D_METHOD("current"), &AshGame::current);
        ClassDB::bind_method(D_METHOD("order"), &AshGame::order);
        ClassDB::bind_method(D_METHOD("peace_path", "from", "to"), &AshGame::peace_path);
        ClassDB::bind_method(D_METHOD("place_hero", "at"), &AshGame::place_hero);
        ClassDB::bind_method(D_METHOD("hero_noticed", "at"), &AshGame::hero_noticed);
        ClassDB::bind_method(D_METHOD("can_ambush", "target"), &AshGame::can_ambush);
        ClassDB::bind_method(D_METHOD("start_combat"), &AshGame::start_combat);
        ClassDB::bind_method(D_METHOD("rest", "health"), &AshGame::rest);
        ClassDB::bind_method(D_METHOD("reach", "unit"), &AshGame::reach);
        ClassDB::bind_method(D_METHOD("load_story", "text"), &AshGame::load_story);
        ClassDB::bind_method(D_METHOD("people"), &AshGame::people);
        ClassDB::bind_method(D_METHOD("load_items", "text"), &AshGame::load_items);
        ClassDB::bind_method(D_METHOD("bag"), &AshGame::bag);
        ClassDB::bind_method(D_METHOD("count", "item"), &AshGame::count);
        ClassDB::bind_method(D_METHOD("armor"), &AshGame::armor);
        ClassDB::bind_method(D_METHOD("equip", "item", "slot"), &AshGame::equip);
        ClassDB::bind_method(D_METHOD("use", "item"), &AshGame::use);
        ClassDB::bind_method(D_METHOD("containers"), &AshGame::containers);
        ClassDB::bind_method(D_METHOD("can_search", "from", "container"), &AshGame::can_search);
        ClassDB::bind_method(D_METHOD("search_path", "from", "container"), &AshGame::search_path);
        ClassDB::bind_method(D_METHOD("take", "container", "item"), &AshGame::take);
        ClassDB::bind_method(D_METHOD("can_talk", "from", "person"), &AshGame::can_talk);
        ClassDB::bind_method(D_METHOD("talk_path", "from", "person"), &AshGame::talk_path);
        ClassDB::bind_method(D_METHOD("talk", "person"), &AshGame::talk);
        ClassDB::bind_method(D_METHOD("talking"), &AshGame::talking);
        ClassDB::bind_method(D_METHOD("talk_text"), &AshGame::talk_text);
        ClassDB::bind_method(D_METHOD("replies"), &AshGame::replies);
        ClassDB::bind_method(D_METHOD("reply", "index"), &AshGame::reply);
        ClassDB::bind_method(D_METHOD("leave_talk"), &AshGame::leave_talk);
        ClassDB::bind_method(D_METHOD("journal"), &AshGame::journal);
        ClassDB::bind_method(D_METHOD("story_var", "name"), &AshGame::story_var);
        ClassDB::bind_method(D_METHOD("move", "to"), &AshGame::move);
        ClassDB::bind_method(D_METHOD("aim", "target", "weapon"), &AshGame::aim);
        ClassDB::bind_method(D_METHOD("attack", "target", "weapon"), &AshGame::attack);
        ClassDB::bind_method(D_METHOD("guard"), &AshGame::guard);
        ClassDB::bind_method(D_METHOD("end_turn"), &AshGame::end_turn);
        ClassDB::bind_method(D_METHOD("play_turn"), &AshGame::play_turn);
        ClassDB::bind_method(D_METHOD("take_events"), &AshGame::take_events);
    }

public:
    String setup(const Ref<AshMap>& map, const String& units, int64_t seed)
    {
        ERR_FAIL_COND_V(map.is_null(), "no map");
        map_ = map;
        const CharString utf8 = units.utf8();
        return AshMap::str(game_.setup(map->core(), { utf8.get_data(), static_cast<std::size_t>(utf8.length()) }, static_cast<std::uint32_t>(seed)));
    }

    TypedArray<Dictionary> units() const
    {
        TypedArray<Dictionary> out;
        for (const ash::Unit& u : game_.units()) {
            Dictionary d;
            d["kind"] = AshMap::str(u.kind->id);
            d["name"] = AshMap::str(u.kind->name);
            d["at"] = AshMap::v2(ash::center(u.at));
            d["health"] = u.health;
            d["max_health"] = u.kind->health;
            d["actions"] = u.actions;
            d["max_actions"] = u.kind->actions;
            d["guarding"] = u.guarding;
            out.push_back(d);
        }
        return out;
    }

    TypedArray<Dictionary> weapons(int unit) const
    {
        TypedArray<Dictionary> out;
        ERR_FAIL_INDEX_V(unit, static_cast<int>(game_.units().size()), out);
        for (const ash::Weapon& w : game_.weapons(unit)) {
            Dictionary d;
            d["name"] = AshMap::str(w.name);
            d["cost"] = w.cost;
            d["range"] = w.range;
            d["min_damage"] = w.minDamage;
            d["max_damage"] = w.maxDamage;
            d["ammo"] = AshMap::str(w.ammo);
            out.push_back(d);
        }
        return out;
    }

    String load_story(const String& text)
    {
        const CharString utf8 = text.utf8();
        return AshMap::str(game_.story.parse({ utf8.get_data(), static_cast<std::size_t>(utf8.length()) }));
    }

    String load_items(const String& text)
    {
        const CharString utf8 = text.utf8();
        return AshMap::str(game_.items.parse({ utf8.get_data(), static_cast<std::size_t>(utf8.length()) }));
    }

    Dictionary describe(const ash::Item& i, int amount) const
    {
        static const char* kinds[] = { "thing", "weapon", "armor", "remedy" };
        Dictionary d;
        d["id"] = AshMap::str(i.id);
        d["name"] = AshMap::str(i.name);
        d["about"] = AshMap::str(i.about);
        d["kind"] = kinds[static_cast<int>(i.kind)];
        d["count"] = amount;
        d["slot"] = game_.slot(i.id);
        d["armor"] = i.armor;
        d["heal"] = i.heal;
        d["cost"] = i.kind == ash::Item::Kind::Weapon ? i.weapon.cost : i.cost;
        d["range"] = i.weapon.range;
        d["min_damage"] = i.weapon.minDamage;
        d["max_damage"] = i.weapon.maxDamage;
        return d;
    }

    TypedArray<Dictionary> bag() const
    {
        TypedArray<Dictionary> out;
        for (const ash::Item& i : game_.items.all)
            if (const int n = game_.count(i.id); n > 0) out.push_back(describe(i, n));
        return out;
    }

    int count(const String& item) const { return game_.count(item.utf8().get_data()); }
    int armor() const { return game_.units().empty() ? 0 : game_.armor(0); }
    bool equip(const String& item, int slot) { return game_.equip(item.utf8().get_data(), slot); }
    bool use(const String& item) { return game_.use(item.utf8().get_data()); }

    TypedArray<Dictionary> containers() const
    {
        TypedArray<Dictionary> out;
        for (const ash::Container& c : game_.containers()) {
            TypedArray<Dictionary> inside;
            for (const auto& [id, amount] : c.items)
                if (const ash::Item* i = game_.items.find(id)) inside.push_back(describe(*i, amount));
            Dictionary d;
            d["name"] = AshMap::str(c.name);
            d["at"] = AshMap::v2(ash::center(c.at));
            d["unit"] = c.unit;
            d["items"] = inside;
            out.push_back(d);
        }
        return out;
    }

    bool can_search(Vector2 from, int container) const { return map_.is_valid() && game_.canSearch(hex(from), container); }
    PackedVector2Array search_path(Vector2 from, int container) const { return map_.is_valid() ? points(game_.searchPath(hex(from), container)) : PackedVector2Array(); }
    bool take(int container, const String& item) { return map_.is_valid() && game_.take(container, item.utf8().get_data()); }

    TypedArray<Dictionary> people() const
    {
        TypedArray<Dictionary> out;
        ERR_FAIL_COND_V(map_.is_null(), out);
        for (const ash::Person& p : map_->core().people) {
            Dictionary d;
            d["id"] = AshMap::str(p.id);
            d["name"] = AshMap::str(p.name);
            d["at"] = AshMap::v2(ash::center(ash::hexAt(p.at)));
            d["yaw"] = p.yaw;
            out.push_back(d);
        }
        return out;
    }

    bool can_talk(Vector2 from, int person) const { return map_.is_valid() && game_.canTalk(hex(from), person); }
    PackedVector2Array talk_path(Vector2 from, int person) const { return map_.is_valid() ? points(game_.talkPath(hex(from), person)) : PackedVector2Array(); }
    bool talk(int person) { return map_.is_valid() && game_.talk(person); }
    bool talking() const { return game_.story.talking(); }
    String talk_text() const { return AshMap::str(game_.story.text()); }
    PackedStringArray replies() const
    {
        PackedStringArray out;
        for (const auto* line : game_.story.replies()) out.push_back(AshMap::str(line->text));
        return out;
    }
    bool reply(int index) { return index >= 0 && game_.reply(static_cast<std::size_t>(index)); }
    void leave_talk() { game_.story.leave(); }

    TypedArray<Dictionary> journal() const
    {
        TypedArray<Dictionary> out;
        for (const auto& e : game_.story.journal()) {
            Dictionary d;
            d["id"] = AshMap::str(e.id);
            d["title"] = AshMap::str(e.title);
            d["text"] = AshMap::str(e.text);
            d["done"] = e.done;
            out.push_back(d);
        }
        return out;
    }
    int story_var(const String& name) const { return game_.story.var(name.utf8().get_data()); }

    bool in_combat() const { return game_.inCombat(); }
    int current() const { return game_.current(); }
    PackedInt32Array order() const
    {
        PackedInt32Array out;
        for (const int i : game_.order()) out.push_back(i);
        return out;
    }

    PackedVector2Array peace_path(Vector2 from, Vector2 to) const { return points(game_.peacePath(hex(from), hex(to))); }
    void place_hero(Vector2 at) { game_.placeHero(hex(at)); }
    bool hero_noticed(Vector2 at) const { return game_.heroNoticed(hex(at)); }
    bool can_ambush(int target) const { return game_.canAmbush(target); }
    void start_combat() { game_.startCombat(); }
    void rest(int health) { game_.rest(health); }

    // Hex centres the unit can walk to, with the cost in z.
    PackedVector3Array reach(int unit) const
    {
        PackedVector3Array out;
        ERR_FAIL_INDEX_V(unit, static_cast<int>(game_.units().size()), out);
        const auto cost = game_.reach(unit);
        const int cols = map_->core().cols();
        for (int i = 0; i < static_cast<int>(cost.size()); ++i) {
            if (cost[i] < 1) continue;
            const Vector2 p = AshMap::v2(ash::center({ i % cols, i / cols }));
            out.push_back(Vector3(p.x, p.y, static_cast<real_t>(cost[i])));
        }
        return out;
    }

    bool move(Vector2 to) { return game_.move(hex(to)); }

    Dictionary aim(int target, int weapon) const
    {
        static const char* reasons[] = { "", "нет боя", "не хватает действий", "слишком далеко", "не видно цели", "нельзя", "нет гарпунов" };
        int chance = 0;
        bool cover = false;
        const ash::Aim result = game_.aim(target, weapon, chance, cover);
        Dictionary d;
        d["chance"] = chance;
        d["cover"] = cover;
        d["problem"] = String::utf8(reasons[static_cast<int>(result)]);
        return d;
    }

    bool attack(int target, int weapon) { return game_.attack(target, weapon); }
    bool guard() { return game_.guard(); }
    bool end_turn() { return game_.endTurn(); }
    void play_turn() { game_.playTurn(); }

    TypedArray<Dictionary> take_events()
    {
        static const char* names[] = { "start", "turn", "move", "attack", "death", "guard", "end", "remedy" };
        TypedArray<Dictionary> out;
        for (const ash::Event& e : game_.takeEvents()) {
            Dictionary d;
            d["type"] = names[static_cast<int>(e.type)];
            d["unit"] = e.unit;
            d["target"] = e.target;
            d["weapon"] = e.weapon;
            d["value"] = e.value;
            d["hit"] = e.hit;
            d["path"] = points(e.path);
            out.push_back(d);
        }
        return out;
    }
};

static void initialize(ModuleInitializationLevel level)
{
    if (level != MODULE_INITIALIZATION_LEVEL_SCENE) return;
    GDREGISTER_CLASS(AshMap);
    GDREGISTER_CLASS(AshGame);
}
static void terminate(ModuleInitializationLevel) { }

extern "C" GDExtensionBool GDE_EXPORT ash_library_init(GDExtensionInterfaceGetProcAddress get_proc_address,
    GDExtensionClassLibraryPtr library, GDExtensionInitialization* initialization)
{
    GDExtensionBinding::InitObject init(get_proc_address, library, initialization);
    init.register_initializer(initialize);
    init.register_terminator(terminate);
    init.set_minimum_library_initialization_level(MODULE_INITIALIZATION_LEVEL_SCENE);
    return init.init();
}
