#include "ash/sound.h"

#include <algorithm>
#include <array>
#include <cmath>
#include <cstdint>

namespace ash {
namespace {

constexpr double kPi = 3.14159265358979323846;
constexpr double kStep = 1.0 / kSoundRate;

struct Dice {
    std::uint64_t state;
    double unit()
    {
        state ^= state << 13;
        state ^= state >> 7;
        state ^= state << 17;
        return static_cast<double>(state >> 11) * 0x1.0p-53;
    }
    double noise() { return unit() * 2.0 - 1.0; }
    double in(double a, double b) { return a + (b - a) * unit(); }
};

// State-variable filter, all three outputs at once; stable while its frequency moves.
struct Filter {
    double k = 1, a1 = 1, a2 = 0, a3 = 0, one = 0, two = 0;
    double low = 0, band = 0, high = 0;
    void set(double hz, double q)
    {
        const double g = std::tan(kPi * std::clamp(hz, 10.0, 0.45 * kSoundRate) / kSoundRate);
        k = 1.0 / q;
        a1 = 1.0 / (1.0 + g * (g + k));
        a2 = g * a1;
        a3 = g * a2;
    }
    void run(double x)
    {
        const double v3 = x - two;
        const double v1 = a1 * one + a2 * v3;
        const double v2 = two + a2 * one + a3 * v3;
        one = 2.0 * v1 - one;
        two = 2.0 * v2 - two;
        low = v2;
        band = k * v1;
        high = x - k * v1 - v2;
    }
};

double mix(double a, double b, double t) { return a + (b - a) * t; }
double rise(double a, double b, double x)
{
    const double t = std::clamp((x - a) / (b - a), 0.0, 1.0);
    return t * t * (3.0 - 2.0 * t);
}

struct Mode {
    double hz, q, gain;
};

// How hard a foot presses over time: the heel lands, the sole rolls, the toe pushes off.
struct Foot {
    double toe_at, toe, heel_fall, roll;
    explicit Foot(Dice& dice)
        : toe_at(dice.in(0.085, 0.125)), toe(dice.in(0.35, 0.75)), heel_fall(dice.in(0.018, 0.032)), roll(dice.in(0.06, 0.16))
    {
    }
    double press(double t) const
    {
        const double heel = t < 0.003 ? t / 0.003 : std::exp(-(t - 0.003) / heel_fall);
        const double push = std::exp(-std::pow((t - toe_at) / (t < toe_at ? 0.026 : 0.034), 2.0));
        const double sole = t < toe_at ? roll * rise(0.0, 0.02, t) : 0.0;
        return heel + sole + toe * push;
    }
};

// A strip of samples on which a sound is put together.
struct Take {
    std::vector<float> s;
    Dice dice;

    double seconds() const { return static_cast<double>(s.size()) * kStep; }

    // Runs f(time from the start, share of the length) over a part of the strip and adds the result.
    template <class F> void add(double at, double length, F f)
    {
        const auto from = static_cast<std::size_t>(std::max(at, 0.0) * kSoundRate);
        const auto count = static_cast<std::size_t>(length * kSoundRate);
        for (std::size_t i = 0; i < count && from + i < s.size(); ++i)
            s[from + i] += static_cast<float>(f(static_cast<double>(i) * kStep, static_cast<double>(i) / static_cast<double>(count)));
    }

    // Noise around a frequency that slides from f0 to f1; swells for `attack`, then dies away.
    void breath(double at, double length, double gain, double f0, double f1, double q, double attack, double fall)
    {
        Filter filter;
        int tick = 0;
        add(at, length, [&](double t, double part) {
            if (tick++ % 16 == 0) filter.set(f0 * std::pow(f1 / f0, part), q);
            filter.run(dice.noise());
            return gain * filter.band * std::min(t / attack, 1.0) * std::exp(-std::max(t - attack, 0.0) / fall) * rise(1.0, 0.85, part);
        });
    }

    // Something struck: a sine that dies away, optionally sliding to another pitch.
    void ring(double at, double hz, double fall, double gain, double to = 0)
    {
        double phase = 0;
        const double end = to > 0 ? to : hz;
        const double attack = 0.0008;
        add(at, fall * 7.0, [&](double t, double) {
            phase += 2.0 * kPi * kStep * (end + (hz - end) * std::exp(-t / (fall * 0.7)));
            return gain * std::sin(phase) * std::min(t / attack, 1.0) * std::exp(-t / fall);
        });
    }

    // Many tiny knocks: crunching salt, rain, sparks. More of them near the start when `front` is large.
    void grains(double at, double length, int count, double lowest, double highest, double fall, double gain, double front = 1.0)
    {
        for (int i = 0; i < count; ++i) {
            const double when = at + length * std::pow(dice.unit(), front);
            const double loud = std::pow(dice.unit(), 2.0);
            ring(when, lowest * std::pow(highest / lowest, dice.unit()), fall * dice.in(0.5, 1.5), gain * loud * (dice.unit() < 0.5 ? -1 : 1));
        }
    }

    // Sizes of breaking grains: mostly small, now and then a big one.
    double heavy(double most) { return std::min(std::pow(dice.unit() + 1e-6, -0.55), most); }

    // One contact of a foot: a short push with some roughness, heard through whatever it shakes.
    void knock(double at, double width, double gain, const std::vector<Mode>& modes)
    {
        std::vector<Filter> body(modes.size());
        for (std::size_t i = 0; i < modes.size(); ++i) body[i].set(modes[i].hz, modes[i].q);
        const double rough = dice.in(0.5, 0.9);
        add(at, 0.34, [&](double t, double part) {
            const double push = t < width ? 0.5 - 0.5 * std::cos(2.0 * kPi * t / width) : 0.0;
            const double x = push * (1.0 + rough * dice.noise()) + 0.25 * rough * dice.noise() * std::exp(-t / (width * 1.5));
            double sum = 0;
            for (std::size_t i = 0; i < modes.size(); ++i) {
                body[i].run(x);
                // A narrow resonance passes less of a short push; bring all of them to a similar strength.
                sum += modes[i].gain * body[i].band * std::sqrt(modes[i].q);
            }
            return 3.0 * gain * sum * rise(1.0, 0.8, part);
        });
    }

    // Resonances of a boarded floor: many, uneven, the high ones die first.
    std::vector<Mode> plank(double lowest, int count)
    {
        std::vector<Mode> out;
        double hz = lowest * dice.in(0.93, 1.07);
        for (int i = 0; i < count; ++i) {
            const double fall = 0.015 * std::pow(hz / 150.0, -0.45);
            out.push_back({ hz, kPi * hz * fall, dice.in(0.25, 1.0) * (dice.unit() < 0.5 ? -1.0 : 1.0) * (i == 0 ? 0.5 : 1.0) });
            hz *= dice.in(1.16, 1.42);
        }
        return out;
    }

    // Material giving way under a foot: bursts of noise, as many as the foot presses, coloured by broad resonances.
    void crumble(const Foot& foot, double density, double shortest, double longest, double gain, const std::vector<Mode>& colour)
    {
        std::vector<double> x(s.size(), 0.0);
        for (std::size_t i = 0; i < x.size(); ++i) {
            const double press = foot.press(static_cast<double>(i) * kStep);
            if (dice.unit() >= density * press * kStep) continue;
            const double size = heavy(7.0) * std::sqrt(press), fall = dice.in(shortest, longest) * kSoundRate;
            for (std::size_t j = 0; j < static_cast<std::size_t>(fall * 6.0) + 2 && i + j < x.size(); ++j)
                x[i + j] += size * dice.noise() * std::exp(-static_cast<double>(j) / fall);
        }
        for (const Mode& m : colour) {
            Filter f;
            f.set(m.hz, m.q);
            for (std::size_t i = 0; i < x.size(); ++i) {
                f.run(x[i]);
                s[i] += static_cast<float>(gain * m.gain * f.band);
            }
        }
    }

    // Rounds off the loudest peaks and takes away the glassy top.
    void soften(double hz)
    {
        float peak = 1e-6f;
        for (const float v : s) peak = std::max(peak, std::abs(v));
        Filter f;
        f.set(hz, 0.6);
        for (float& v : s) {
            f.run(std::tanh(1.8 * v / peak));
            v = static_cast<float>(f.low);
        }
    }

    // A soft plucked tongue of metal, the voice of messages.
    void pluck(double at, double hz, double gain, double fall = 0.35)
    {
        ring(at, hz, fall, gain);
        ring(at, hz * 2.003, fall * 0.5, gain * 0.28);
        ring(at, hz * 5.42, fall * 0.12, gain * 0.16);
        breath(at, 0.02, gain * 0.25, 2600, 2600, 1.0, 0.001, 0.005);
    }

    // A dry throat: pulses through two resonances.
    void rasp(double at, double length, double gain, double from, double to, double mouth)
    {
        Filter a, b;
        a.set(mouth, 4.0);
        b.set(mouth * 2.3, 5.0);
        double phase = 0;
        add(at, length, [&](double, double part) {
            phase += kStep * mix(from, to, part) * (1.0 + 0.6 * dice.noise());
            double x = 0.10 * dice.noise();
            if (phase >= 1.0) {
                phase -= 1.0;
                x += 12.0 * dice.in(0.5, 1.0);
            }
            a.run(x);
            b.run(x);
            return gain * std::tanh(2.5 * (a.band + 0.6 * b.band)) * rise(0.0, 0.12, part) * rise(1.0, 0.55, part);
        });
    }
};

// A slow, never quite repeating sway within 0..1.
struct Sway {
    std::array<double, 4> rate, phase;
    Sway(Dice& dice, double slowest)
    {
        for (int i = 0; i < 4; ++i) {
            rate[i] = 2.0 * kPi * slowest * (1.0 + i * 0.83) * dice.in(0.85, 1.15);
            phase[i] = dice.in(0.0, 2.0 * kPi);
        }
    }
    double at(double t) const
    {
        double sum = 0;
        for (int i = 0; i < 4; ++i) sum += std::sin(rate[i] * t + phase[i]) / (1.0 + i * 0.6);
        return std::clamp(0.5 + sum * 0.24, 0.0, 1.0);
    }
};

struct Recipe {
    const char* name;
    int variants;
    bool loop;
    double seconds;
    void (*make)(Take&);
};

void gale(Take& t, double low, double high, double rumble, double whistle, double salt)
{
    const Sway gust(t.dice, 0.09), pitch(t.dice, 0.13), side(t.dice, 0.21);
    Filter body, deep, thin, dust;
    deep.set(110, 0.8);
    dust.set(5200, 0.7);
    double strength = 0, warm = 0;
    int tick = 0;
    t.add(0, t.seconds(), [&](double now, double) {
        if (tick++ % 64 == 0) {
            strength = 0.25 + 0.75 * gust.at(now);
            body.set(mix(low, high, 0.6 * strength + 0.4 * pitch.at(now)), 1.1);
            thin.set(mix(620, 1150, pitch.at(now)), 14.0);
        }
        const double white = t.dice.noise();
        warm = 0.97 * warm + 0.2 * white; // less hiss than white noise
        body.run(warm);
        deep.run(warm);
        thin.run(white);
        dust.run(white);
        return strength * body.band * 1.6 + rumble * deep.low * (0.5 + 0.5 * strength) + whistle * thin.band * strength * strength * side.at(now) + salt * dust.high * strength * strength * 0.25;
    });
}

void rainfall(Take& t, double hiss, int drops, double lowest, double highest, double fall)
{
    Filter wide;
    wide.set(3200, 0.5);
    const Sway swell(t.dice, 0.15);
    t.add(0, t.seconds(), [&](double now, double) {
        wide.run(t.dice.noise());
        return hiss * wide.band * (0.8 + 0.2 * swell.at(now));
    });
    t.grains(0, t.seconds(), static_cast<int>(drops * t.seconds()), lowest, highest, fall, 0.5);
}

const Recipe kRecipes[] = {
    // ---- under the feet ----
    { "step_salt", 10, false, 0.30, [](Take& t) {
         const Foot foot(t.dice);
         t.knock(0, 0.006, 0.28, { { t.dice.in(95, 125), 1.4, 0.8 }, { t.dice.in(210, 280), 1.8, 0.5 } });
         // Crust breaks in lumps, powder squeaks underneath.
         t.crumble(foot, 700, 0.0006, 0.0025, 0.8, { { t.dice.in(700, 950), 1.0, 0.7 }, { t.dice.in(1900, 2500), 0.9, 1.0 } });
         t.crumble(foot, 3800, 0.0002, 0.0007, 0.35, { { t.dice.in(3200, 4200), 0.7, 1.0 } });
         t.soften(6500);
     } },
    { "step_clay", 10, false, 0.28, [](Take& t) {
         const Foot foot(t.dice);
         t.knock(0, 0.006, 0.45, { { t.dice.in(90, 115), 1.2, 0.6 }, { t.dice.in(210, 270), 1.3, 0.9 }, { t.dice.in(430, 560), 1.1, 0.9 } });
         t.knock(foot.toe_at, 0.009, 0.16, { { t.dice.in(120, 160), 1.3, 1.0 }, { t.dice.in(300, 380), 1.2, 0.5 } });
         t.crumble(foot, 1500, 0.0004, 0.0020, 0.95, { { t.dice.in(420, 600), 0.8, 1.0 }, { t.dice.in(1300, 1700), 0.8, 0.5 } });
         t.soften(3800);
     } },
    { "step_wood", 10, false, 0.40, [](Take& t) {
         const Foot foot(t.dice);
         const auto plank = t.plank(125, 13);
         t.knock(0, 0.0020, 1.0, plank);
         // The toe lands on another spot of the same floor.
         t.knock(foot.toe_at, 0.0034, 0.40, t.plank(135, 13));
         t.crumble(foot, 900, 0.0002, 0.0010, 0.22, { { t.dice.in(1500, 2200), 0.7, 1.0 } });
         t.soften(4500);
     } },
    { "step_tile", 10, false, 0.30, [](Take& t) {
         const Foot foot(t.dice);
         t.knock(0, 0.0011, 0.6, { { t.dice.in(130, 170), 1.3, 0.8 }, { t.dice.in(480, 640), 1.3, 0.7 }, { t.dice.in(1300, 1700), 1.3, 1.1 }, { t.dice.in(2700, 3400), 1.1, 1.2 } });
         t.knock(foot.toe_at, 0.0014, 0.30, { { t.dice.in(260, 340), 1.4, 0.8 }, { t.dice.in(900, 1300), 1.2, 1.0 } });
         // Grains of salt between the sole and the tile.
         t.crumble(foot, 1300, 0.0002, 0.0008, 0.40, { { t.dice.in(2600, 3600), 0.8, 1.0 } });
         t.soften(7000);
     } },
    { "step_wet", 8, false, 0.40, [](Take& t) {
         const Foot foot(t.dice);
         t.crumble(foot, 2600, 0.0008, 0.0040, 0.7, { { t.dice.in(500, 750), 0.7, 0.8 }, { t.dice.in(1500, 2100), 0.6, 1.0 } });
         // Drops falling back: many, short and mostly faint, so that none stands out as a note.
         for (int i = 0; i < 40; ++i) {
             const double hz = t.dice.in(900, 3800);
             t.ring(0.02 + 0.28 * std::pow(t.dice.unit(), 1.5), hz, 1.6 / hz + 0.0008, 0.035 * t.heavy(3.5), hz * t.dice.in(1.05, 1.3));
         }
         t.soften(5500);
     } },
    { "step_claws", 8, false, 0.18, [](Take& t) {
         Foot foot(t.dice);
         for (int i = 0; i < 3; ++i)
             t.knock(i * 0.030 + t.dice.in(0, 0.014), 0.0010, t.dice.in(0.4, 1.0), { { t.dice.in(900, 1300), 2.5, 0.6 }, { t.dice.in(1900, 2700), 3.0, 1.0 }, { t.dice.in(3600, 4800), 2.5, 0.5 } });
         t.crumble(foot, 1300, 0.0002, 0.0010, 0.30, { { t.dice.in(2200, 3200), 0.8, 1.0 } });
         t.soften(7000);
     } },
    // ---- fight ----
    { "shot", 4, false, 0.75, [](Take& t) {
         // Compressed air behind a copper tube: a thump, a rush of air, a short ring of metal.
         t.ring(0, 230, 0.045, 0.50, 70);
         t.breath(0, 0.06, 2.4, 2600, 1200, 0.6, 0.0008, 0.012);
         t.breath(0.004, 0.70, 1.7, 4600, 900, 0.6, 0.004, 0.12);
         t.ring(0.004, 640, 0.09, 0.11);
         t.ring(0.004, 1385, 0.05, 0.07);
         t.ring(0.13, 2100, 0.006, 0.12);
     } },
    { "swing", 4, false, 0.34, [](Take& t) {
         Filter f;
         int tick = 0;
         const double top = t.dice.in(1000, 1500);
         t.add(0, 0.30, [&](double, double part) {
             const double swell = std::exp(-std::pow((part - 0.55) / 0.20, 2.0));
             if (tick++ % 16 == 0) f.set(mix(320, top, swell), 1.6);
             f.run(t.dice.noise());
             return f.band * swell * rise(0.0, 0.1, part) * rise(1.0, 0.9, part);
         });
     } },
    { "spit", 4, false, 0.42, [](Take& t) {
         t.breath(0, 0.16, 1.0, 700, 1700, 1.4, 0.03, 0.03);
         t.ring(0.02, 240, 0.03, 0.5, 520);
         for (int i = 0; i < 7; ++i) {
             const double hz = t.dice.in(350, 900);
             t.ring(0.04 + t.dice.in(0, 0.22), hz, 0.012, t.dice.in(0.10, 0.30), hz * 1.6);
         }
     } },
    { "bite", 4, false, 0.26, [](Take& t) {
         t.ring(0, 980, 0.006, 0.7);
         t.ring(0, 2250, 0.004, 0.5);
         t.ring(0, 260, 0.018, 0.5, 170);
         t.grains(0.004, 0.09, 26, 900, 3800, 0.0028, 0.6, 1.6);
     } },
    { "hit_soft", 4, false, 0.32, [](Take& t) {
         t.ring(0, 165, 0.034, 0.50, 70);
         t.breath(0, 0.14, 2.4, 620, 260, 0.7, 0.002, 0.028);
         t.breath(0.03, 0.14, 0.22, 2300, 1500, 0.8, 0.015, 0.03);
     } },
    { "hit_shell", 4, false, 0.36, [](Take& t) {
         t.ring(0, 190, 0.026, 0.40, 95);
         t.ring(0, t.dice.in(760, 900), 0.013, 0.45);
         t.ring(0.001, t.dice.in(1500, 1800), 0.008, 0.32);
         t.grains(0.0, 0.14, 48, 1100, 5200, 0.0032, 0.7, 2.0);
         t.grains(0.10, 0.14, 12, 2600, 7000, 0.004, 0.18);
     } },
    { "miss", 4, false, 0.40, [](Take& t) {
         t.ring(0, 140, 0.018, 0.25, 80);
         t.breath(0, 0.26, 1.4, 1800, 3600, 0.7, 0.003, 0.06);
         t.grains(0.02, 0.28, 40, 2200, 7500, 0.002, 0.45, 1.6);
     } },
    { "wake_gnawer", 3, false, 0.62, [](Take& t) {
         const double from = t.dice.in(62, 78);
         t.rasp(0, 0.24, 0.8, from, from * 1.4, 760);
         t.rasp(0.26, 0.34, 1.0, from * 1.5, from * 0.8, 900);
     } },
    { "wake_spitter", 3, false, 0.75, [](Take& t) {
         t.breath(0, 0.65, 1.1, 900, 2200, 2.0, 0.2, 0.18);
         for (int i = 0; i < 12; ++i) t.ring(0.05 + i * 0.042 + t.dice.in(0, 0.015), 330 + 22 * i, 0.016, t.dice.in(0.12, 0.45), 520 + 30 * i);
     } },
    { "death_gnawer", 3, false, 1.05, [](Take& t) {
         t.rasp(0, 0.70, 1.0, t.dice.in(95, 115), 26, 680);
         t.ring(0.46, 130, 0.04, 0.45, 65);
         t.breath(0.46, 0.2, 1.2, 700, 400, 0.7, 0.002, 0.04);
         t.grains(0.46, 0.30, 46, 1000, 4200, 0.0035, 0.5, 1.8);
     } },
    { "death_spitter", 3, false, 1.25, [](Take& t) {
         t.breath(0, 1.1, 1.6, 2400, 420, 1.1, 0.02, 0.34);
         for (int i = 0; i < 16; ++i) t.ring(0.04 + i * 0.055 + t.dice.in(0, 0.02), 560 - 24 * i, 0.018, 0.4 * (1.0 - i / 20.0), 300 - 10 * i);
         t.ring(0.45, 120, 0.05, 0.4, 60);
     } },
    { "death_hero", 1, false, 0.95, [](Take& t) {
         t.breath(0, 0.30, 0.9, 900, 500, 0.7, 0.08, 0.08);
         t.ring(0.30, 120, 0.05, 0.4, 62);
         t.breath(0.30, 0.16, 1.4, 520, 320, 0.7, 0.003, 0.035);
         t.ring(0.52, 105, 0.06, 0.5, 55);
         t.breath(0.52, 0.30, 1.8, 700, 1700, 0.7, 0.004, 0.07);
         t.grains(0.53, 0.28, 34, 1600, 5200, 0.002, 0.3, 1.6);
     } },
    { "guard", 3, false, 0.34, [](Take& t) {
         t.breath(0, 0.16, 0.7, 1100, 2100, 0.8, 0.05, 0.03);
         t.breath(0.14, 0.14, 0.9, 1500, 800, 0.8, 0.02, 0.03);
         t.ring(0.17, 190, 0.02, 0.5, 120);
     } },
    { "heal", 3, false, 0.75, [](Take& t) {
         for (int i = 0; i < 3; ++i) {
             const double at = 0.05 + i * 0.21;
             t.ring(at, 190, 0.030, 0.8, 420 - 30 * i);
             t.breath(at, 0.12, 1.3, 800, 520, 1.2, 0.015, 0.025);
         }
     } },
    // ---- messages: one small scale, D F G A C ----
    { "fight_start", 1, false, 2.0, [](Take& t) {
         for (int i = 0; i < 2; ++i) {
             t.ring(i * 0.26, 135, 0.14, 0.5 + 0.15 * i, 65);
             t.breath(i * 0.26, 0.12, 1.5, 700, 300, 0.7, 0.001, 0.02);
         }
         const double plate[] = { 146.8, 233.0, 349.2, 507.0, 811.0, 1190.0 };
         for (int i = 0; i < 6; ++i) t.ring(0.26, plate[i], 0.30 - i * 0.035, 0.20 / (1 + i * 0.5));
     } },
    { "fight_won", 1, false, 2.0, [](Take& t) {
         const double notes[] = { 293.7, 349.2, 440.0, 587.3 };
         for (int i = 0; i < 4; ++i) t.pluck(i * 0.13, notes[i], 0.6, 0.38);
         t.ring(0.39, 146.8, 0.30, 0.4);
     } },
    { "fight_lost", 1, false, 2.6, [](Take& t) {
         const double notes[] = { 293.7, 261.6, 220.0, 146.8 };
         for (int i = 0; i < 4; ++i) t.pluck(i * 0.30, notes[i], 0.6, 0.42);
         t.ring(0.90, 73.4, 0.32, 0.6);
     } },
    { "turn", 1, false, 0.7, [](Take& t) {
         t.pluck(0, 440.0, 0.5, 0.12);
         t.pluck(0.07, 587.3, 0.5, 0.14);
     } },
    { "news", 1, false, 1.1, [](Take& t) {
         t.pluck(0, 349.2, 0.5, 0.2);
         t.pluck(0.11, 523.3, 0.5, 0.24);
     } },
    { "click", 3, false, 0.07, [](Take& t) {
         t.ring(0, t.dice.in(1050, 1250), 0.005, 0.7);
         t.ring(0, 420, 0.008, 0.5);
     } },
    { "cloth", 3, false, 0.32, [](Take& t) {
         t.breath(0, 0.16, 0.7, 1500, 2600, 0.7, 0.04, 0.03);
         t.breath(0.11, 0.18, 0.9, 2300, 1200, 0.7, 0.03, 0.04);
         t.grains(0, 0.26, 20, 1800, 5000, 0.0015, 0.2);
     } },
    { "take", 3, false, 0.42, [](Take& t) {
         t.breath(0, 0.14, 0.6, 1300, 2300, 0.7, 0.03, 0.03);
         t.ring(0.10, t.dice.in(1700, 1950), 0.030, 0.35);
         t.ring(0.10, t.dice.in(2700, 3100), 0.020, 0.22);
         t.ring(0.10, 230, 0.018, 0.5, 150);
     } },
    { "salt", 3, false, 0.75, [](Take& t) {
         for (int i = 0; i < 9; ++i) t.ring(0.02 + 0.045 * i + t.dice.in(0, 0.03), t.dice.in(2300, 5200), 0.035, t.dice.in(0.15, 0.5));
         t.grains(0, 0.40, 60, 3000, 8000, 0.002, 0.35);
     } },
    // ---- the place ----
    { "wind", 1, true, 13.0, [](Take& t) { gale(t, 190, 520, 0.7, 0.10, 0.02); } },
    { "storm", 1, true, 11.0, [](Take& t) { gale(t, 260, 820, 1.0, 0.55, 0.9); } },
    { "rain", 1, true, 8.0, [](Take& t) { rainfall(t, 0.32, 420, 1400, 6500, 0.0018); } },
    { "rain_roof", 1, true, 7.0, [](Take& t) { rainfall(t, 0.05, 170, 260, 1500, 0.009); } },
    { "night", 1, true, 12.0, [](Take& t) {
         // Three insects, each with its own pitch, pulse and patience.
         const double pitch[] = { 3950, 4480, 3420 }, pulse[] = { 31, 27, 19 }, every[] = { 1.7, 2.9, 4.1 }, loud[] = { 0.5, 0.26, 0.2 };
         for (int k = 0; k < 3; ++k)
             for (double at = t.dice.in(0.0, 1.5); at < t.seconds(); at += every[k] * t.dice.in(0.75, 1.35)) {
                 const double length = t.dice.in(0.45, 0.9), a = pitch[k] * t.dice.in(0.99, 1.01);
                 t.add(at, length, [&](double now, double part) {
                     const double beat = std::pow(std::max(std::sin(2.0 * kPi * pulse[k] * now), 0.0), 1.5);
                     return loud[k] * std::sin(2.0 * kPi * a * now) * beat * rise(0, 0.25, part) * rise(1, 0.7, part);
                 });
             }
     } },
    { "pump", 1, true, 6.0, [](Take& t) {
         Filter soft;
         soft.set(420, 0.7);
         t.add(0, t.seconds(), [&](double now, double) {
             const double w = 2.0 * kPi * 48.0 * now;
             soft.run(t.dice.noise());
             return 0.28 * std::sin(w) + 0.20 * std::sin(2 * w + 0.6) + 0.09 * std::sin(3 * w + 1.9) + 0.10 * std::sin(5 * w) + 0.07 * std::sin(8 * w + 0.8) + 0.04 * std::sin(13 * w) + 0.30 * soft.low;
         });
         for (double at = 0.3; at < t.seconds(); at += 1.2) {
             t.ring(at, 105, 0.05, 0.75, 60);
             t.breath(at + 0.45, 0.4, 0.28, 2400, 1300, 0.8, 0.05, 0.10);
             t.ring(at + 0.44, 860, 0.02, 0.10);
         }
     } },
    { "fire", 1, true, 9.0, [](Take& t) {
         const Sway draught(t.dice, 0.4);
         Filter body;
         body.set(230, 0.7);
         t.add(0, t.seconds(), [&](double now, double) {
             body.run(t.dice.noise());
             return 0.9 * body.band * (0.4 + 0.6 * draught.at(now));
         });
         t.grains(0, t.seconds(), 130, 900, 4200, 0.0022, 0.9);
         for (int i = 0; i < 9; ++i) t.grains(t.dice.in(0, t.seconds() - 0.2), 0.12, 9, 700, 3000, 0.004, 1.0);
     } },
    { "water", 1, true, 10.0, [](Take& t) {
         const Sway wave(t.dice, 0.28);
         Filter body;
         body.set(620, 0.8);
         t.add(0, t.seconds(), [&](double now, double) {
             body.run(t.dice.noise());
             return 0.55 * body.band * std::pow(wave.at(now), 2.0);
         });
         for (int i = 0; i < 46; ++i) {
             const double hz = t.dice.in(380, 1000);
             t.ring(t.dice.in(0, t.seconds()), hz, t.dice.in(0.012, 0.03), t.dice.in(0.05, 0.28), hz * t.dice.in(1.3, 1.9));
         }
     } },
    { "mill", 1, true, 6.98, [](Take& t) { // one turn of the wheel in world.gd
         for (int i = 0; i < 6; ++i) t.breath(i * 6.98 / 6 + 0.1, 0.9, 0.35, 300, 420, 1.0, 0.35, 0.2);
         const double creaks[][3] = { { 0.8, 0.55, 430 }, { 1.9, 0.35, 520 }, { 4.4, 0.7, 390 } };
         for (const auto& c : creaks) {
             // Wood sticking and slipping: a rough string of small pulls that speeds up and slows down.
             Filter board, edge;
             board.set(c[2], 9.0);
             edge.set(c[2] * 2.7, 9.0);
             double phase = 0;
             t.add(c[0], c[1], [&](double, double part) {
                 phase += kStep * (55.0 + 75.0 * std::sin(kPi * part)) * (1.0 + 0.1 * t.dice.noise());
                 double x = 0;
                 if (phase >= 1.0) {
                     phase -= 1.0;
                     x = 9.0;
                 }
                 board.run(x);
                 edge.run(x);
                 return (board.band + 0.5 * edge.band) * std::sin(kPi * part);
             });
         }
     } },
};

}

const std::vector<SoundInfo>& soundList()
{
    static const std::vector<SoundInfo> list = [] {
        std::vector<SoundInfo> out;
        for (const Recipe& r : kRecipes) out.push_back({ r.name, r.variants, r.loop });
        return out;
    }();
    return list;
}

std::vector<float> makeSound(std::string_view name, int variant)
{
    const auto recipe = std::find_if(std::begin(kRecipes), std::end(kRecipes), [&](const Recipe& r) { return name == r.name; });
    if (recipe == std::end(kRecipes) || variant < 0 || variant >= recipe->variants) return {};
    std::uint64_t seed = 14695981039346656037ull;
    for (const char c : name) seed = (seed ^ static_cast<unsigned char>(c)) * 1099511628211ull;
    seed = (seed ^ static_cast<std::uint64_t>(variant + 1)) * 1099511628211ull;

    const auto count = static_cast<std::size_t>(recipe->seconds * kSoundRate);
    const std::size_t blend = recipe->loop ? kSoundRate / 2 : 0;
    Take take { std::vector<float>(count + blend), Dice { seed | 1 } };
    recipe->make(take);
    auto& s = take.s;

    // Rumble below hearing only eats headroom.
    Filter floor;
    floor.set(35, 0.7);
    for (float& v : s) {
        floor.run(v);
        v = static_cast<float>(floor.high);
    }
    if (recipe->loop) {
        // What would sound after the end fades out over the beginning.
        for (std::size_t i = 0; i < blend; ++i) {
            const double angle = 0.5 * kPi * static_cast<double>(i) / static_cast<double>(blend);
            s[i] = static_cast<float>(s[i] * std::sin(angle) + s[count + i] * std::cos(angle));
        }
        s.resize(count);
        double power = 0;
        for (const float v : s) power += static_cast<double>(v) * v;
        const double gain = 0.1 / std::sqrt(power / static_cast<double>(count) + 1e-12);
        // Rare loud grains are rounded off instead of being cut.
        for (float& v : s) v = static_cast<float>(0.95 * std::tanh(v * gain / 0.95));
    } else {
        const std::size_t tail = std::min<std::size_t>(count, kSoundRate / 100);
        for (std::size_t i = 0; i < tail; ++i) s[count - 1 - i] *= static_cast<float>(i) / static_cast<float>(tail);
        float peak = 1e-6f;
        for (const float v : s) peak = std::max(peak, std::abs(v));
        for (float& v : s) v *= 0.9f / peak;
    }
    return s;
}

}
