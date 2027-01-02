"""Renders the sound effects into audio/sfx/ (OIN-110, OIN-158). Original, from code only.

  python3 audio/tools/gen_sfx.py
Pitched effects use notes of F major, the key of mus_office_day, so they fit over it.
Each file is levelled to its target: the more often a sound plays, the quieter it is.
"""
import math
import os
import random

from synth import (SR, add, bass, biquad, db, epiano, fade_end, hp_coef, limit, loudness, lp_coef, mallet, modes,
                   noise, room, true_peak, undb, write_wav)

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "sfx")
PEAK_LIMIT_DB = -10.5


def blank(sec):
    return [0.0] * int(SR * sec)


def ui_tap():
    x = blank(.07)
    add(x, modes([(880, .7, .010), (1760, .25, .006), (2900, .10, .003)], .06, .0004), 0)
    return x


def card_open():
    """Paper sliding on a desk: two soft strokes of noise, then a light landing."""
    x = blank(.30)
    r = random.Random(21)
    add(x, noise(r, .20, 900, 4200, lambda t: math.sin(math.pi * min(1, t / .20)) ** 1.5), 0, .8)
    add(x, noise(r, .12, 1500, 6000, lambda t: math.sin(math.pi * min(1, t / .12)) ** 2), int(.08 * SR), .5)
    add(x, modes([(420, .5, .018), (780, .2, .010)], .10), int(.19 * SR), .10)
    return x


def work(seed, keys):
    """A short run of quiet key presses. `keys` are start times in seconds."""
    x = blank(keys[-1] + .11)
    r = random.Random(seed)
    for k, t in enumerate(keys):
        big = k == len(keys) - 1          # the last press is a lower, larger key
        f = (300 if big else 430) * r.uniform(.92, 1.10)
        press = modes([(f, .55, .013), (f * 2.3, .30, .007), (f * 5.1, .10, .003)], .09)
        add(x, press, int(t * SR), r.uniform(.75, 1.0))
        add(x, noise(r, .02, 1800, 5500, lambda u: math.exp(-u / .003)), int(t * SR), r.uniform(.5, .8))
        add(x, noise(r, .015, 2200, 6000, lambda u: math.exp(-u / .003)), int((t + .045) * SR), .25)
    return x


def people():
    x = blank(.70)
    add(x, mallet(69, .45, .7), 0, .8)                  # A4 asks ...
    add(x, mallet(72, .52, .7), int(.17 * SR), .9)      # ... C5 answers
    return x


def take_break():
    x = blank(.80)
    mug = [(1480, .30, .030), (2350, .22, .022), (3720, .10, .012), (260, .55, .022)]
    add(x, modes(mug, .20), 0, .45)
    add(x, epiano(65, .68, .7, glide=2.0), int(.11 * SR), .75)   # G4 eases down to F4
    return x


def go_home():
    x = blank(.80)
    r = random.Random(41)
    for t, g in ((0, .5), (.035, .8)):                  # light switch: press, then click
        add(x, modes([(1250, .5, .004), (2600, .3, .003), (380, .5, .010)], .05), int(t * SR), g * .6)
        add(x, noise(r, .012, 2000, 7000, lambda u: math.exp(-u / .002)), int(t * SR), g * .4)
    for i, m in enumerate((53, 60, 64, 69)):            # F major 7, low and soft
        add(x, epiano(m, .68, .6), int((.09 + i * .012) * SR), .34)
    return x


def task_done():
    x = blank(.78)
    for i, (m, g) in enumerate(((72, .7), (77, .8), (81, 1.0))):    # C5 F5 A5
        add(x, mallet(m, .78 - i * .085, .9), int(i * .085 * SR), g * .8)
    return x


def payday():
    x = blank(1.40)
    for i, m in enumerate((65, 69, 72, 79)):            # F major with an added G
        add(x, epiano(m, 1.30, .8), int(i * .055 * SR), .32 - .03 * i)
    r = random.Random(51)
    for i, m in enumerate((89, 93, 96, 101, 96, 105)):  # coins: small, high, all in key
        f = 440 * 2 ** ((m - 69) / 12)
        add(x, modes([(f, .5, .07), (f * 2.01, .12, .03)], .35), int((.24 + i * .062 + r.uniform(0, .012)) * SR), .15)
    return x


def promotion():
    """Bigger than payday by being longer, wider and fuller, not by being much louder.

    Three parts: a climb that carries on from task_done's three notes, a full warm chord
    it lands on, and two soft notes that answer while the chord rings out in a small room.
    """
    x = blank(2.90)
    for i, m in enumerate((58, 62, 65)):                # B flat major, soft: a step before home
        add(x, epiano(m, .70, .6), int(i * .012 * SR), .17)
    for i, (m, g) in enumerate(((65, .55), (69, .60), (72, .70), (77, .80))):      # F4 A4 C5 F5
        add(x, mallet(m, .70, .8), int(i * .115 * SR), g * .46)
    land = .50
    add(x, bass(41, 1.9), int(land * SR), .26)
    for i, m in enumerate((53, 57, 60, 65, 67, 72)):    # F major with an added G, wide and rolled
        add(x, epiano(m, 2.30, .75), int((land + i * .022) * SR), .25 - .012 * i)
    for m, g in ((81, .36), (84, .22)):                 # A5 with C6 on top: the peak of the climb
        add(x, mallet(m, 1.40, .8), int((land + .05) * SR), g)
    r = random.Random(61)
    for i, m in enumerate((89, 93, 96, 101, 105)):      # payday's shimmer, softer and slower
        f = 440 * 2 ** ((m - 69) / 12)
        at = land + .26 + i * .085 + r.uniform(0, .012)
        add(x, modes([(f, .5, .09), (f * 2.01, .08, .03)], .45), int(at * SR), .11)
    for t, m, g in ((1.22, 79, .24), (1.50, 84, .20)):  # G5, C6: a quiet answer
        add(x, mallet(m, 1.10, .6), int(t * SR), g)
    wet = room(x, (1187, 1361, 1523, 1709), loop=False)
    x = [d + .40 * w for d, w in zip(x, wet)]
    n = int(.55 * SR)                                   # ease the last half second down to silence
    for i in range(n):
        x[-1 - i] *= .5 - .5 * math.cos(math.pi * i / n)
    return x


# name -> (sound, loudest 400 ms in LUFS). The music sits at -20 LUFS.
SOUNDS = {
    "sfx_ui_tap": (ui_tap, -33.0),
    "sfx_card_open": (card_open, -28.0),
    "sfx_work_1": (lambda: work(31, [0, .085, .150, .245, .345]), -29.0),
    "sfx_work_2": (lambda: work(32, [0, .070, .165, .225, .300, .390]), -29.0),
    "sfx_work_3": (lambda: work(33, [0, .110, .170, .290]), -29.0),
    "sfx_people": (people, -22.0),
    "sfx_break": (take_break, -22.0),
    "sfx_go_home": (go_home, -22.0),
    "sfx_task_done": (task_done, -20.5),
    "sfx_payday": (payday, -21.2),
    "sfx_promotion": (promotion, -19.5),     # comes out at -20.1 once its peaks are eased
}
EASED = {"sfx_promotion"}       # has enough notes at once to need its peaks eased by the limiter


def main():
    for name, (make, target) in SOUNDS.items():
        x = biquad(biquad(make(), hp_coef(120)), lp_coef(9500))
        fade_end(x, 12)
        for i in range(16):          # 0.5 ms fade-in, so no file starts with a jump
            x[i] *= i / 16
        g = undb(target - loudness([x])[1])
        x = [v * g for v in x]
        if name in EASED:
            (x,), cut = limit([x], undb(PEAK_LIMIT_DB - .2))
            print("%s: limiter takes off at most %.1f dB" % (name, -cut))
        pk = db(true_peak([x]))
        if pk > PEAK_LIMIT_DB:
            raise SystemExit("%s: peak %.1f dB is over %.1f dB, lower its target" % (name, pk, PEAK_LIMIT_DB))
        write_wav(os.path.join(OUT, name + ".wav"), [x])
        print("%-15s %.2f s  %6.1f LUFS  peak %6.1f dB" % (name, len(x) / SR, loudness([x])[1], pk))


if __name__ == "__main__":
    main()
