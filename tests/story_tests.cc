// Walks through every possible order of conversations and kills.
#include <algorithm>
#include <cstdio>
#include <fstream>
#include <iterator>
#include <map>
#include <set>
#include <string>
#include <vector>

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

static void language()
{
    Story s;
    const std::string good = "talk a\nstart [x>=2] two\nstart one\nnode one\nsay [x=0] zero\nsay always\ndo x+=1\nreply [x<=1] one again\nreply end bye\nnode two\nsay two\nreply end bye\n"
                             "errand e Title\nstage [x=1] go\ndone [x>=2] ok\n";
    CHECK(s.parse(good).empty());
    CHECK(!s.start("b") && s.journal().empty());
    CHECK(s.start("a") && s.talking() && !s.start("a"));
    CHECK(s.text() == "always"); // changes come first, so x is already 1
    CHECK(s.replies().size() == 2 && s.journal().size() == 1 && !s.journal()[0].done);
    CHECK(s.choose(0) && s.var("x") == 2 && s.replies().size() == 1);
    CHECK(!s.choose(1) && s.choose(0) && !s.talking());
    CHECK(s.journal()[0].done && s.start("a") && s.text() == "two");
    CHECK(s.take("x") == 2 && s.var("x") == 0);
    for (const char* bad : { "say x\n", "talk a\nstart one\n", "talk a\nstart [x=1] one\nnode one\nsay x\nreply end x\n", "talk a\nstart one\nnode one\nsay x\nreply two x\n",
             "talk a\nstart one\nnode one\nsay [x=1 x\nreply end x\n", "talk a\nstart one\nnode one\nsay [x~1] x\nreply end x\n", "talk a\nstart one\nnode one\nsay x\ndo x=a\nreply end x\n",
             "talk a\nstart one\nnode one\nreply end x\n", "talk a\ntalk a\n", "nonsense\n" })
        CHECK(!s.parse(bad).empty());
}

static void places()
{
    const char* kinds = "unit hero 30 8 10 1 0 Hero\n";
    const std::string base = "size 30 20\nspawn 5 5.196\nperson ann 6 5.196 0 Ann\n";
    Map m;
    Game g;
    CHECK(g.story.parse("talk ann\nstart one\nnode one\nsay hi\ndo heal+=5\nreply end bye\n").empty());
    CHECK(m.parse(base).empty() && g.setup(m, kinds, 1).empty());
    CHECK(g.canTalk({ 5, 6 }, 0) && g.canTalk({ 4, 6 }, 0) && !g.canTalk({ 3, 6 }, 0) && !g.canTalk({ 5, 6 }, 1));
    CHECK(g.peacePath({ 5, 6 }, { 6, 6 }).empty()); // people are not walked through
    CHECK(g.talkPath({ 1, 6 }, 0).size() == 4 && g.talk(0) && !g.talk(0) && g.story.var("heal") == 0 && g.reply(0));
    // Through a window one can look but not talk.
    CHECK(m.parse(base + "wall adobe 5.5 0 5.5 12 2.8\nwindow 5.5 5.2 1.4\n").empty() && g.setup(m, kinds, 1).empty());
    CHECK(g.sees({ 5, 6 }, { 6, 6 }) && !g.canTalk({ 5, 6 }, 0) && g.talkPath({ 5, 6 }, 0).size() > 3);
}

int main(int argc, char** argv)
{
    language();
    places();
    if (argc != 5) return failures != 0;
    Map map;
    CHECK(map.parse(read(argv[1])).empty());
    Game game;
    Story& s = game.story;
    if (const auto e = s.parse(read(argv[3])); !e.empty()) {
        std::printf("story, %s\n", e.c_str());
        return 1;
    }
    if (const auto e = game.items.parse(read(argv[4])); !e.empty()) {
        std::printf("items, %s\n", e.c_str());
        return 1;
    }
    if (const auto e = game.setup(map, read(argv[2]), 1); !e.empty()) {
        std::printf("%s\n", e.c_str());
        return 1;
    }

    // Everyone can be reached and has something to say; talking heals only up to the limit.
    std::set<std::string> foes;
    for (const Foe& f : map.foes) foes.insert("dead_" + f.tag);
    for (int i = 0; i < static_cast<int>(map.caches.size()); ++i) {
        const auto path = game.searchPath(game.units()[0].at, i);
        CHECK(!path.empty() && game.canSearch(path.back(), i));
    }
    for (int i = 0; i < static_cast<int>(map.people.size()); ++i) {
        const auto path = game.talkPath(game.units()[0].at, i);
        CHECK(s.has(map.people[i].id) && !path.empty() && game.canTalk(path.back(), i));
        // The way to a peaceful conversation must not lead past a foe.
        for (const Hex h : path) CHECK(!game.heroNoticed(h));
    }
    CHECK(s.talks().size() == map.people.size());

    // Every variable that is read must be written somewhere.
    std::set<std::string> written, readVars, unseenNodes;
    for (const auto& f : foes) written.insert(f);
    for (const Unit& u : game.units())
        for (const Drop& d : u.kind->drops) written.insert("item_" + d.item);
    std::set<const Story::Line*> unseenReplies;
    auto reads = [&](const std::vector<Story::Line>& lines) {
        for (const auto& l : lines)
            for (const auto& t : l.when) readVars.insert(t.var);
    };
    for (const auto& [id, t] : s.talks()) {
        reads(t.starts);
        for (const auto& [name, n] : t.nodes) {
            unseenNodes.insert(id + "/" + name);
            for (const auto& c : n.changes) {
                written.insert(c.var);
                if (c.var.rfind("item_", 0) == 0) CHECK(game.items.find(c.var.substr(5)));
            }
            for (const auto& l : n.replies) unseenReplies.insert(&l);
            reads(n.says);
            reads(n.replies);
        }
    }
    for (const auto& v : readVars)
        if (!written.count(v)) {
            std::printf("variable '%s' is read but never set\n", v.c_str());
            CHECK(false);
        }

    // All states between conversations, with links back to find those that cannot be finished.
    // Each conversation is walked through completely from every such state.
    std::map<std::map<std::string, int>, int> known;
    std::vector<const std::map<std::string, int>*> states;
    std::vector<std::vector<int>> from;
    std::size_t lines = 0;
    auto tidy = [&] {
        // Things no conversation asks about only multiply the states.
        s.take("heal");
        std::erase_if(s.state.vars, [&](const auto& v) {
            const bool idle = v.first.rfind("item_", 0) == 0 && !readVars.count(v.first);
            CHECK(idle || v.second >= 0);
            return v.second == 0 || idle;
        });
    };
    auto visit = [&](int parent) {
        tidy();
        const auto [it, fresh] = known.emplace(s.state.vars, static_cast<int>(states.size()));
        if (fresh) {
            states.push_back(&it->first);
            from.emplace_back();
        }
        if (parent >= 0 && (from[it->second].empty() || from[it->second].back() != parent)) from[it->second].push_back(parent);
    };
    // A conversation depends only on the variables it mentions, so equal cases are walked once
    // and their outcomes are applied to every state that shares them.
    using Vars = std::map<std::string, int>;
    std::map<std::string, std::set<std::string>> mentions;
    for (const auto& [id, t] : s.talks()) {
        auto add = [&, &names = mentions[id]](const std::vector<Story::Line>& all) {
            for (const auto& l : all)
                for (const auto& test : l.when) names.insert(test.var);
        };
        add(t.starts);
        for (const auto& [name, n] : t.nodes) {
            add(n.says);
            add(n.replies);
            for (const auto& c : n.changes) mentions[id].insert(c.var);
        }
    }
    std::map<std::pair<std::string, Vars>, std::vector<Vars>> outcomes;
    auto converse = [&](std::vector<Vars>& results) {
        std::vector<Story::State> seen;
        std::vector<std::vector<int>> back;
        std::vector<int> ends;
        auto step = [&](int previous) {
            if (!s.talking()) {
                tidy();
                results.push_back(s.state.vars);
                ends.push_back(previous);
                return;
            }
            tidy();
            auto at = std::find(seen.begin(), seen.end(), s.state) - seen.begin();
            if (at == static_cast<std::ptrdiff_t>(seen.size())) {
                seen.push_back(s.state);
                back.emplace_back();
            }
            if (previous >= 0) back[at].push_back(previous);
        };
        step(-1);
        for (std::size_t i = 0; i < seen.size(); ++i) {
            const Story::State state = seen[i];
            s.state = state;
            unseenNodes.erase(state.talk + "/" + state.node);
            const auto open = s.replies();
            CHECK(!open.empty() && !s.text().empty());
            for (std::size_t r = 0; r < open.size(); ++r) {
                unseenReplies.erase(open[r]);
                s.state = state;
                s.choose(r);
                step(static_cast<int>(i));
            }
        }
        lines += seen.size();
        // Every point of the conversation leads to its end.
        std::vector<char> closes(seen.size(), 0);
        while (!ends.empty()) {
            const int i = ends.back();
            ends.pop_back();
            if (i < 0 || closes[i]) continue;
            closes[i] = 1;
            ends.insert(ends.end(), back[i].begin(), back[i].end());
        }
        CHECK(std::count(closes.begin(), closes.end(), 0) == 0);
    };
    s.state = {};
    visit(-1);
    for (int i = 0; i < static_cast<int>(states.size()) && states.size() < 2'000'000; ++i) {
        for (const auto& t : s.talks()) {
            Vars own, others;
            for (const auto& v : *states[i]) (mentions[t.first].count(v.first) ? own : others).insert(v);
            const auto [it, fresh] = outcomes.try_emplace({ t.first, own });
            if (fresh) {
                s.state = { own, {}, {} };
                CHECK(s.start(t.first));
                converse(it->second);
                std::sort(it->second.begin(), it->second.end());
                it->second.erase(std::unique(it->second.begin(), it->second.end()), it->second.end());
            }
            for (const Vars& result : it->second) {
                s.state = { others, {}, {} };
                s.state.vars.insert(result.begin(), result.end());
                visit(i);
            }
        }
        for (std::size_t f = 1; f < game.units().size(); ++f) {
            s.state = { *states[i], {}, {} };
            const Unit& foe = game.units()[f];
            const std::string mark = "killed_" + std::to_string(f);
            if (s.var(mark)) continue;
            s.add(mark, 1);
            s.add("dead_" + foe.tag, 1);
            // The least one can count on.
            for (const Drop& d : foe.kind->drops)
                if (d.chance == 100) s.add("item_" + d.item, d.least);
            visit(i);
        }
    }
    for (const auto& n : unseenNodes) std::printf("node never shown: %s\n", n.c_str());
    for (const auto* l : unseenReplies) std::printf("reply never offered: %s\n", l->text.c_str());
    CHECK(unseenNodes.empty() && unseenReplies.empty());

    // From any point the player can still finish all errands.
    std::vector<char> good(states.size(), 0);
    std::vector<int> queue;
    std::size_t errands = 0;
    for (int i = 0; i < static_cast<int>(states.size()); ++i) {
        s.state = { *states[i], {}, {} };
        const auto j = s.journal();
        errands = std::max(errands, j.size());
        if (j.size() == 5 && std::all_of(j.begin(), j.end(), [](auto& e) { return e.done; })) good[i] = 1, queue.push_back(i);
    }
    while (!queue.empty()) {
        const int i = queue.back();
        queue.pop_back();
        for (const int p : from[i])
            if (!good[p]) good[p] = 1, queue.push_back(p);
    }
    const auto stuck = std::count(good.begin(), good.end(), 0);
    CHECK(errands == 5 && stuck == 0);
    std::printf("%zu story states, %zu different lines of talk, %zu errands, %d stuck\n", states.size(), lines, errands, static_cast<int>(stuck));
    std::printf(failures ? "%d check(s) failed\n" : "all checks passed\n", failures);
    return failures != 0;
}
