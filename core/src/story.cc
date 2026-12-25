#include "ash/story.h"

#include <algorithm>
#include <sstream>
#include <stdexcept>
#include <utility>

namespace ash {
namespace {

int number(const std::string& s)
{
    std::size_t used = 0;
    int v = 0;
    try {
        v = std::stoi(s, &used);
    } catch (const std::exception&) {
        used = 0;
    }
    if (s.empty() || used != s.size()) throw std::runtime_error("'" + s + "' is not a number");
    return v;
}

// Splits "salt>=5" into its name, operator and value.
template <class T>
T expression(const std::string& s, const std::map<std::string, char>& operators)
{
    const auto at = s.find_first_of("=!<>+-");
    if (at == std::string::npos || at == 0) throw std::runtime_error("cannot read '" + s + "'");
    for (const std::size_t n : { std::size_t(2), std::size_t(1) })
        if (const auto op = operators.find(s.substr(at, n)); op != operators.end() && op->first.size() == n) return { s.substr(0, at), op->second, number(s.substr(at + n)) };
    throw std::runtime_error("cannot read '" + s + "'");
}

std::vector<Story::Test> conditions(std::istringstream& s)
{
    std::vector<Story::Test> out;
    if ((s >> std::ws).peek() != '[') return out;
    s.get();
    std::string inside;
    if (!std::getline(s, inside, ']') || s.eof()) throw std::runtime_error("']' is missing");
    std::istringstream words(inside);
    for (std::string w; words >> w;) out.push_back(expression<Story::Test>(w, { { "=", '=' }, { "!=", '!' }, { ">=", '>' }, { "<=", '<' } }));
    return out;
}

std::string rest(std::istringstream& s)
{
    std::string out;
    std::getline(s >> std::ws, out);
    while (!out.empty() && (out.back() == '\r' || out.back() == ' ')) out.pop_back();
    if (out.empty()) throw std::runtime_error("text is missing");
    return out;
}

} // namespace

std::string Story::parse(std::string_view source)
{
    *this = Story();
    std::istringstream in { std::string(source) };
    std::string line;
    int at = 0;
    Talk* talk = nullptr;
    Node* node = nullptr;
    Errand* errand = nullptr;
    try {
        while (std::getline(in, line)) {
            ++at;
            if (const auto hash = line.find('#'); hash != std::string::npos) line.erase(hash);
            std::istringstream s(line);
            std::string word, id;
            if (!(s >> word)) continue;
            auto name = [&] {
                if (!(s >> id)) throw std::runtime_error("'" + word + "' needs a name");
                return id;
            };
            auto need = [&](const void* owner, const char* what) {
                if (!owner) throw std::runtime_error("'" + word + "' outside of " + what);
            };
            if (word == "talk") {
                if (talks_.count(name())) throw std::runtime_error("talk '" + id + "' is repeated");
                talk = &talks_[id];
                node = nullptr;
                errand = nullptr;
            } else if (word == "start") {
                need(talk, "a talk");
                Line l;
                l.when = conditions(s);
                l.target = name();
                talk->starts.push_back(l);
            } else if (word == "node") {
                need(talk, "a talk");
                if (name() == "end" || talk->nodes.count(id)) throw std::runtime_error("node '" + id + "' is repeated or reserved");
                node = &talk->nodes[id];
                node->line = at;
            } else if (word == "say") {
                need(node, "a node");
                Line l;
                l.when = conditions(s);
                l.text = rest(s);
                node->says.push_back(l);
            } else if (word == "do") {
                need(node, "a node");
                for (std::string w; s >> w;) node->changes.push_back(expression<Change>(w, { { "=", '=' }, { "+=", '+' }, { "-=", '-' } }));
            } else if (word == "reply") {
                need(node, "a node");
                Line l;
                l.when = conditions(s);
                l.target = name();
                l.text = rest(s);
                node->replies.push_back(l);
            } else if (word == "errand") {
                Errand e;
                e.id = name();
                e.title = rest(s);
                errands_.push_back(e);
                errand = &errands_.back();
                talk = nullptr;
                node = nullptr;
            } else if (word == "stage" || word == "done") {
                need(errand, "an errand");
                Line l;
                l.when = conditions(s);
                l.text = rest(s);
                l.done = word == "done";
                errand->stages.push_back(l);
            } else {
                throw std::runtime_error("unknown word '" + word + "'");
            }
        }
        for (const auto& [id, t] : talks_) {
            at = t.nodes.empty() ? 0 : t.nodes.begin()->second.line;
            if (t.starts.empty() || !t.starts.back().when.empty()) throw std::runtime_error("the last start of talk '" + id + "' must have no condition");
            for (const Line& l : t.starts)
                if (!t.nodes.count(l.target)) throw std::runtime_error("talk '" + id + "' starts at unknown node '" + l.target + "'");
            for (const auto& [key, n] : t.nodes) {
                at = n.line;
                if (n.says.empty() || n.replies.empty()) throw std::runtime_error("node '" + key + "' needs a say and a reply");
                for (const Line& l : n.replies)
                    if (l.target != "end" && !t.nodes.count(l.target)) throw std::runtime_error("reply leads to unknown node '" + l.target + "'");
            }
        }
    } catch (const std::runtime_error& e) {
        return "line " + std::to_string(at) + ": " + e.what();
    }
    return {};
}

int Story::var(const std::string& name) const
{
    const auto v = state.vars.find(name);
    return v == state.vars.end() ? 0 : v->second;
}

void Story::add(const std::string& name, int value) { state.vars[name] += value; }

int Story::take(const std::string& name)
{
    const int v = var(name);
    state.vars.erase(name);
    return v;
}

bool Story::holds(const std::vector<Test>& when) const
{
    return std::all_of(when.begin(), when.end(), [&](const Test& t) {
        const int v = var(t.var);
        switch (t.op) {
        case '!': return v != t.value;
        case '>': return v >= t.value;
        case '<': return v <= t.value;
        default: return v == t.value;
        }
    });
}

bool Story::start(const std::string& talk)
{
    const auto t = talks_.find(talk);
    if (talking() || t == talks_.end()) return false;
    for (const Line& l : t->second.starts) {
        if (!holds(l.when)) continue;
        state.talk = talk;
        enter(l.target);
        return true;
    }
    return false;
}

void Story::enter(const std::string& node)
{
    state.node = node;
    for (const Change& c : current().changes) {
        int& v = state.vars[c.var];
        v = c.op == '+' ? v + c.value : c.op == '-' ? v - c.value : c.value;
    }
}

std::string Story::text() const
{
    std::string out;
    if (!talking()) return out;
    for (const Line& l : current().says) {
        if (!holds(l.when)) continue;
        if (!out.empty()) out += "\n";
        out += l.text;
    }
    return out;
}

std::vector<const Story::Line*> Story::replies() const
{
    std::vector<const Line*> out;
    if (!talking()) return out;
    for (const Line& l : current().replies)
        if (holds(l.when)) out.push_back(&l);
    return out;
}

bool Story::choose(std::size_t reply)
{
    const auto open = replies();
    if (reply >= open.size()) return false;
    const std::string target = open[reply]->target;
    if (target == "end") leave();
    else enter(target);
    return true;
}

std::vector<Story::Entry> Story::journal() const
{
    std::vector<Entry> out;
    for (const Errand& e : errands_)
        for (const Line& l : e.stages)
            if (holds(l.when)) {
                out.push_back({ e.id, e.title, l.text, l.done });
                break;
            }
    return out;
}

} // namespace ash
