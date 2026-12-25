#pragma once
// Conversations and errands. The script is plain text (see docs/story-format.md);
// everything that happened is kept in named integer variables.
#include <map>
#include <string>
#include <string_view>
#include <vector>

namespace ash {

class Story {
public:
    struct Test {
        std::string var;
        char op = '='; // '=', '!', '>' (at least), '<' (at most)
        int value = 0;
    };
    struct Change {
        std::string var;
        char op = '='; // '=', '+', '-'
        int value = 0;
    };
    struct Line {
        std::vector<Test> when;
        std::string target, text;
        bool done = false; // for errands: this stage closes the errand
    };
    struct Node {
        std::vector<Line> says, replies;
        std::vector<Change> changes;
        int line = 0;
    };
    struct Talk {
        std::vector<Line> starts;
        std::map<std::string, Node> nodes;
    };
    struct Errand {
        std::string id, title;
        std::vector<Line> stages;
    };
    struct State {
        std::map<std::string, int> vars;
        std::string talk, node; // empty outside a conversation
        auto operator<=>(const State&) const = default;
    };
    struct Entry {
        std::string id, title, text;
        bool done = false;
    };

    // Returns an empty string on success, otherwise "line N: what is wrong".
    std::string parse(std::string_view text);

    int var(const std::string& name) const;
    void add(const std::string& name, int value);
    int take(const std::string& name); // reads a variable and clears it

    bool has(const std::string& talk) const { return talks_.count(talk) != 0; }
    bool start(const std::string& talk);
    bool talking() const { return !state.node.empty(); }
    std::string text() const;
    std::vector<const Line*> replies() const;
    bool choose(std::size_t reply);
    void leave() { state.talk.clear(), state.node.clear(); }
    std::vector<Entry> journal() const;

    const std::map<std::string, Talk>& talks() const { return talks_; }

    State state;

private:
    bool holds(const std::vector<Test>& when) const;
    const Node& current() const { return talks_.at(state.talk).nodes.at(state.node); }
    void enter(const std::string& node);

    std::map<std::string, Talk> talks_;
    std::vector<Errand> errands_;
};

} // namespace ash
