// Every sound of the game is computed here; there are no recordings.
#pragma once
#include <string>
#include <string_view>
#include <vector>

namespace ash {

inline constexpr int kSoundRate = 44100;

struct SoundInfo {
    std::string name;
    int variants; // takes that differ slightly, so that repeated sounds do not tire
    bool loop; // the end runs into the beginning without a seam
};

const std::vector<SoundInfo>& soundList();

// Mono samples within -1..1, always the same for the same name and variant. Empty for an unknown name.
// Single sounds are brought to a common peak, loops to a common average level.
std::vector<float> makeSound(std::string_view name, int variant);

}
