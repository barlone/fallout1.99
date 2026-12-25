// Sounds are computed, so their basic health can be checked without listening.
// With a folder as an argument also writes them there as WAV files.
#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdint>
#include <cstdio>
#include <fstream>
#include <string>

#include "ash/sound.h"

using namespace ash;
static int failures = 0;
#define CHECK(x, name) \
    do { \
        if (!(x)) { \
            ++failures; \
            std::printf("FAIL %s:%d  %s  (%s)\n", __FILE__, __LINE__, #x, name); \
        } \
    } while (0)

static void save(const std::string& path, const std::vector<float>& s)
{
    std::ofstream f(path, std::ios::binary);
    auto u32 = [&](std::uint32_t v) { f.write(reinterpret_cast<const char*>(&v), 4); };
    auto u16 = [&](std::uint16_t v) { f.write(reinterpret_cast<const char*>(&v), 2); };
    const auto bytes = static_cast<std::uint32_t>(s.size() * 2);
    f.write("RIFF", 4); u32(36 + bytes); f.write("WAVEfmt ", 8); u32(16); u16(1); u16(1);
    u32(kSoundRate); u32(kSoundRate * 2); u16(2); u16(16); f.write("data", 4); u32(bytes);
    for (const float v : s) u16(static_cast<std::uint16_t>(static_cast<std::int16_t>(std::lround(v * 32767.0f))));
}

int main(int argc, char** argv)
{
    const auto start = std::chrono::steady_clock::now();
    double seconds = 0;
    for (const SoundInfo& info : soundList()) {
        const char* n = info.name.c_str();
        std::vector<float> first;
        for (int k = 0; k < info.variants; ++k) {
            const auto s = makeSound(info.name, k);
            CHECK(s.size() > kSoundRate / 50, n);
            if (s.empty()) continue;
            seconds += static_cast<double>(s.size()) / kSoundRate;
            float peak = 0, jump = 0;
            double sum = 0, power = 0;
            bool sane = true;
            for (std::size_t i = 0; i < s.size(); ++i) {
                sane = sane && std::isfinite(s[i]);
                peak = std::max(peak, std::abs(s[i]));
                if (i) jump = std::max(jump, std::abs(s[i] - s[i - 1]));
                sum += s[i];
                power += static_cast<double>(s[i]) * s[i];
            }
            const double count = static_cast<double>(s.size());
            CHECK(sane, n);
            CHECK(peak <= 1.0f, n);
            CHECK(std::abs(sum / count) < 0.01, n);
            if (info.loop) {
                CHECK(std::sqrt(power / count) > 0.07 && std::sqrt(power / count) < 0.11, n);
                CHECK(std::abs(s.front() - s.back()) <= jump, n); // no click at the seam
                CHECK(s.size() > 4 * kSoundRate, n);
            } else {
                CHECK(peak > 0.85f, n);
                CHECK(std::abs(s.front()) < 0.05f && std::abs(s.back()) < 0.01f, n);
                // Nothing important is cut off by the end.
                double tail = 0;
                const std::size_t last = s.size() / 20;
                for (std::size_t i = s.size() - last; i < s.size(); ++i) tail += static_cast<double>(s[i]) * s[i];
                CHECK(tail < power * 0.01, n);
            }
            if (k == 0) first = s;
            else CHECK(s != first, n);
            if (argc > 1) save(std::string(argv[1]) + "/" + info.name + "_" + std::to_string(k) + ".wav", s);
        }
        CHECK(makeSound(info.name, 0) == first, n); // the same every time
        CHECK(makeSound(info.name, info.variants).empty(), n);
    }
    CHECK(makeSound("no such sound", 0).empty(), "unknown");
    const double spent = std::chrono::duration<double>(std::chrono::steady_clock::now() - start).count();
    std::printf("%zu sounds, %.0f s of audio, %.2f s to compute (first takes twice)\n", soundList().size(), seconds, spent);
    if (failures == 0) std::printf("sound: all checks passed\n");
    return failures ? 1 : 0;
}
