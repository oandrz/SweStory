"""Composes and renders audio/music/mus_office_day.wav (OIN-110).

"Office Day": 80 BPM, F major, 16 bars, exactly 48 s. Original composition.
  python3 audio/tools/gen_music.py
Notes that ring past the end wrap round to the start, and the filters and room are run
over the loop twice, so the last sample leads into the first.
"""
import os
import random

from synth import (SR, add, bass, biquad, epiano, hp_coef, limit, loudness, lp_coef, mallet, modes, noise, room,
                   true_peak, undb, write_wav, db)
import math

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "music", "mus_office_day.wav")
BPM = 80
BARS = 16
BEAT = SR * 60 // BPM            # 24000 samples
FRAMES = BARS * 4 * BEAT         # 1536000 samples = 48 s
SWING = 0.58                     # where the off-beat eighth falls inside the beat
TARGET_LUFS = -20.0
PEAK_LIMIT_DB = -8.0

# (root note for the bass, electric piano voicing)
F9, DM9, GM9, C9 = (41, [57, 60, 64, 67]), (38, [53, 60, 64, 69]), (43, [58, 62, 65, 69]), (48, [58, 62, 64, 67])
CSUS, BB9, AM7, BBM6 = (48, [58, 62, 65, 67]), (46, [57, 60, 62, 65]), (45, [55, 60, 64, 69]), (46, [55, 58, 61, 65])
CHORDS = [F9, DM9, GM9, C9,   F9, DM9, BB9, CSUS,   BB9, AM7, GM9, DM9,   BB9, BBM6, AM7, CSUS]

# Melody: (bar, beat, note, loudness). Bars and beats count from 1; .5 is a swung off-beat.
# It leaves most of each fourth bar empty, and bar 16 only hints at bar 1.
MELODY = [
    (1, 2, 69, .8), (1, 2.5, 72, .7), (1, 3.5, 76, .9),   (2, 1.5, 74, .7), (2, 3, 72, .8),
    (3, 2, 70, .8), (3, 2.5, 74, .7), (3, 3.5, 77, .9),   (4, 1.5, 76, .7), (4, 2.5, 74, .6),
    (5, 2, 69, .8), (5, 2.5, 72, .7), (5, 3, 76, .8), (5, 4, 79, .9),   (6, 1.5, 76, .7), (6, 3, 72, .7),
    (7, 2, 74, .8), (7, 2.5, 77, .7), (7, 3.5, 81, .8),   (8, 1.5, 79, .7), (8, 3, 74, .6),
    (9, 1, 74, .7), (9, 2.5, 72, .6),   (10, 1, 72, .7), (10, 2.5, 76, .7),
    (11, 1, 70, .7), (11, 2.5, 69, .6),   (12, 2, 69, .6),
    (13, 2, 77, .8), (13, 2.5, 74, .7),   (14, 2, 77, .8), (14, 2.5, 73, .7), (14, 3.5, 70, .7),
    (15, 1.5, 72, .7), (15, 3, 76, .8),   (16, 4, 67, .5),
]


def at(bar, beat):
    whole = int(beat)
    frac = SWING if beat - whole else 0.0
    return int(((bar - 1) * 4 + (whole - 1) + frac) * BEAT)


def main():
    rng = random.Random(110)
    left, right = [0.0] * FRAMES, [0.0] * FRAMES
    send = [0.0] * FRAMES
    cache = {}

    def play(kind, key, make, pos, gain, pan, wet):
        """Places a note with a small human wobble in time and loudness."""
        if (kind, key) not in cache:
            cache[(kind, key)] = make()
        s = cache[(kind, key)]
        pos = (pos + int(rng.uniform(-0.006, 0.006) * SR)) % FRAMES
        gain *= rng.uniform(0.92, 1.08)
        ang = (pan + 1) * math.pi / 4
        add(left, s, pos, gain * math.cos(ang), True)
        add(right, s, pos, gain * math.sin(ang), True)
        if wet:
            add(send, s, pos, gain * wet, True)

    for b, (root, voicing) in enumerate(CHORDS, 1):
        middle = 9 <= b <= 12  # the middle four bars breathe: no ticks, fewer chords
        for i, m in enumerate(voicing):
            strum = int(i * 0.024 * SR)
            play("ep", (m, 3.4, 1.0), lambda: epiano(m, 3.4), at(b, 1) + strum, 0.18, -0.30 + 0.2 * i, 0.35)
            if i and not middle:
                play("ep", (m, 1.6, .7), lambda: epiano(m, 1.6, .7), at(b, 3.5) + strum // 2, 0.105, -0.30 + 0.2 * i, 0.35)
        fifth = root + 7 if root < 44 else root - 5
        play("bass", (root, 1.5), lambda: bass(root, 1.5), at(b, 1), 0.30, 0.0, 0.05)
        play("bass", (fifth, .7), lambda: bass(fifth, .7), at(b, 3.5), 0.20, 0.0, 0.05)
        if b % 4 == 0:
            nxt = CHORDS[b % BARS][0]
            play("bass", (nxt - 1, .35), lambda: bass(nxt - 1, .35), at(b, 4.5), 0.16, 0.0, 0.05)

        knock = [(310, 0.7, .030), (620, 0.25, .016), (1240, 0.10, .008)]
        play("knock", 0, lambda: modes(knock, .16), at(b, 1), 0.30, 0.05, 0.25)
        play("knock", 0, lambda: modes(knock, .16), at(b, 3 if b % 2 else 2.5), 0.19, 0.05, 0.25)
        for beat in (2, 4):
            take = rng.randrange(3)
            play("brush", take, lambda: noise(random.Random(take), .24, 1200, 5200,
                 lambda t: (1 - math.exp(-t / .012)) * math.exp(-t / .06)), at(b, beat), 0.32, 0.22, 0.2)
        if not middle:
            for beat in (1.5, 2.5, 3.5, 4.5):
                take = 10 + rng.randrange(3)
                play("tick", take, lambda: noise(random.Random(take), .06, 3000, 8000,
                     lambda t: math.exp(-t / .012)), at(b, beat), 0.34, -0.25, 0.1)

    for bar, beat, m, vel in MELODY:
        play("mal", m, lambda: mallet(m, 1.8, .8), at(bar, beat), 0.27 * vel, 0.18, 0.5)

    print("room and filters ...")
    wl = room(send, (1187, 1361, 1523, 1709))
    wr = room(send, (1213, 1327, 1571, 1663))
    out = []
    for dry, wet in ((left, wl), (right, wr)):
        x = [d + 0.55 * w for d, w in zip(dry, wet)]
        out.append(biquad(biquad(x, hp_coef(70), True), lp_coef(9500), True))

    lufs, _ = loudness(out)
    g = undb(TARGET_LUFS - lufs)
    out, cut = limit([[v * g for v in c] for c in out], undb(PEAK_LIMIT_DB - 0.4))
    pk = db(true_peak(out))
    print("gain %.1f dB, limiter at most %.1f dB, %.1f LUFS, true peak %.1f dB, %d frames"
          % (db(g), cut, loudness(out)[0], pk, FRAMES))
    if pk > PEAK_LIMIT_DB:
        raise SystemExit("peak above %.1f dB: rebalance the mix" % PEAK_LIMIT_DB)
    write_wav(OUT, out)


if __name__ == "__main__":
    main()
