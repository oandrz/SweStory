"""Composes and renders the office music into audio/music/ (OIN-110, OIN-158). Original compositions.

  python3 audio/tools/gen_music.py                    # all pieces, about 10 s each
  python3 audio/tools/gen_music.py mus_quiet_desks    # only the named ones

Three pieces for one office, with the same instruments, room and loudness:
  mus_office_day      80 BPM, 4/4 swung,     F major,      16 bars, 48.00 s. Loops without an ending.
  mus_coffee_corner   96 BPM, 3/4 swung,     B flat major, 26 bars, 48.75 s. Sociable, a little playful.
  mus_quiet_desks     75 BPM, 4/4 straight,  D minor to F, 15 bars, 48.00 s. Slow, focused, warm.
The two newer pieces finish on a chord that rings out, so each can play once and stop, or loop.
Their keys are close to F major, so the pitched effects fit over all three.

Notes that ring past the end wrap round to the start, and the filters and room are run
over the loop twice, so the last sample leads into the first.
"""
import math
import os
import random
import sys

from synth import (SR, add, bass, biquad, epiano, hp_coef, limit, loudness, lp_coef, mallet, modes, noise, room,
                   true_peak, undb, write_wav, db)

OUT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "music")
TARGET_LUFS = -20.0
PEAK_LIMIT_DB = -8.0
KNOCK = [(310, 0.7, .030), (620, 0.25, .016), (1240, 0.10, .008)]


class Mix:
    """A stereo loop being put together, plus what it sends to the room."""

    def __init__(self, bars, beats, bpm, swing, seed, ends=False):
        """ends: the piece has an ending, so it can also play once. Its first note then starts
        10 ms in or later, because the wobble would wrap an early one round to the end."""
        self.beats, self.swing, self.ends = beats, swing, ends
        self.beat = SR * 60 // bpm
        self.frames = bars * beats * self.beat
        self.rng = random.Random(seed)
        self.left, self.right, self.send = ([0.0] * self.frames for _ in range(3))
        self.cache = {}

    def at(self, bar, beat):
        """Bars and beats count from 1. .5 is the off-beat eighth, moved by the swing."""
        whole = int(beat)
        frac = self.swing if beat - whole else 0.0
        return int(((bar - 1) * self.beats + (whole - 1) + frac) * self.beat)

    def play(self, kind, key, make, pos, gain, pan, wet):
        """Places a note with a small human wobble in time and loudness."""
        if (kind, key) not in self.cache:
            self.cache[(kind, key)] = make()
        s = self.cache[(kind, key)]
        pos += int(self.rng.uniform(-0.006, 0.006) * SR)
        pos = max(pos, SR // 100) if self.ends else pos % self.frames
        gain *= self.rng.uniform(0.92, 1.08)
        ang = (pan + 1) * math.pi / 4
        add(self.left, s, pos, gain * math.cos(ang), True)
        add(self.right, s, pos, gain * math.sin(ang), True)
        if wet:
            add(self.send, s, pos, gain * wet, True)

    def piano(self, m, dur, bright, pos, gain, pan, wet=.35):
        self.play("ep", (m, dur, bright), lambda: epiano(m, dur, bright), pos, gain, pan, wet)

    def bass(self, m, dur, pos, gain):
        self.play("bass", (m, dur), lambda: bass(m, dur), pos, gain, 0.0, 0.05)

    def mallet(self, m, pos, gain, dur=1.8, pan=0.18, wet=0.5):
        self.play("mal", (m, dur), lambda: mallet(m, dur, .8), pos, gain, pan, wet)

    def knock(self, pos, gain):
        self.play("knock", 0, lambda: modes(KNOCK, .16), pos, gain, 0.05, 0.25)

    def brush(self, pos, gain, soft=1.0):
        """A brushed drum. soft makes the stroke longer and slower to start."""
        take = self.rng.randrange(3)
        self.play("brush", (take, soft), lambda: noise(random.Random(take), .24 * soft, 1200, 5200,
                  lambda t: (1 - math.exp(-t / (.012 * soft))) * math.exp(-t / (.06 * soft))), pos, gain, 0.22, 0.2)

    def tick(self, pos, gain):
        take = 10 + self.rng.randrange(3)
        self.play("tick", take, lambda: noise(random.Random(take), .06, 3000, 8000,
                  lambda t: math.exp(-t / .012)), pos, gain, -0.25, 0.1)

    def finish(self, name):
        """Adds the room, levels the mix, checks its peak and writes the file."""
        wl = room(self.send, (1187, 1361, 1523, 1709))
        wr = room(self.send, (1213, 1327, 1571, 1663))
        out = []
        for dry, wet in ((self.left, wl), (self.right, wr)):
            x = [d + 0.55 * w for d, w in zip(dry, wet)]
            out.append(biquad(biquad(x, hp_coef(70), True), lp_coef(9500), True))
        lufs, _ = loudness(out)
        g = undb(TARGET_LUFS - lufs)
        out, cut = limit([[v * g for v in c] for c in out], undb(PEAK_LIMIT_DB - 0.4))
        pk = db(true_peak(out))
        print("%s: gain %.1f dB, limiter at most %.1f dB, %.1f LUFS, true peak %.1f dB, %d frames"
              % (name, db(g), cut, loudness(out)[0], pk, self.frames))
        if pk > PEAK_LIMIT_DB:
            raise SystemExit("peak above %.1f dB: rebalance the mix" % PEAK_LIMIT_DB)
        write_wav(os.path.join(OUT, name + ".wav"), out)


# --------------------------------------------------------------------------------------
# Office Day
# --------------------------------------------------------------------------------------
def office_day():
    # (root note for the bass, electric piano voicing)
    f9, dm9, gm9, c9 = (41, [57, 60, 64, 67]), (38, [53, 60, 64, 69]), (43, [58, 62, 65, 69]), (48, [58, 62, 64, 67])
    csus, bb9, am7, bbm6 = (48, [58, 62, 65, 67]), (46, [57, 60, 62, 65]), (45, [55, 60, 64, 69]), (46, [55, 58, 61, 65])
    chords = [f9, dm9, gm9, c9,   f9, dm9, bb9, csus,   bb9, am7, gm9, dm9,   bb9, bbm6, am7, csus]

    # Melody: (bar, beat, note, loudness).
    # It leaves most of each fourth bar empty, and bar 16 only hints at bar 1.
    melody = [
        (1, 2, 69, .8), (1, 2.5, 72, .7), (1, 3.5, 76, .9),   (2, 1.5, 74, .7), (2, 3, 72, .8),
        (3, 2, 70, .8), (3, 2.5, 74, .7), (3, 3.5, 77, .9),   (4, 1.5, 76, .7), (4, 2.5, 74, .6),
        (5, 2, 69, .8), (5, 2.5, 72, .7), (5, 3, 76, .8), (5, 4, 79, .9),   (6, 1.5, 76, .7), (6, 3, 72, .7),
        (7, 2, 74, .8), (7, 2.5, 77, .7), (7, 3.5, 81, .8),   (8, 1.5, 79, .7), (8, 3, 74, .6),
        (9, 1, 74, .7), (9, 2.5, 72, .6),   (10, 1, 72, .7), (10, 2.5, 76, .7),
        (11, 1, 70, .7), (11, 2.5, 69, .6),   (12, 2, 69, .6),
        (13, 2, 77, .8), (13, 2.5, 74, .7),   (14, 2, 77, .8), (14, 2.5, 73, .7), (14, 3.5, 70, .7),
        (15, 1.5, 72, .7), (15, 3, 76, .8),   (16, 4, 67, .5),
    ]
    x = Mix(bars=16, beats=4, bpm=80, swing=0.58, seed=110)
    for b, (root, voicing) in enumerate(chords, 1):
        middle = 9 <= b <= 12  # the middle four bars breathe: no ticks, fewer chords
        for i, m in enumerate(voicing):
            strum = int(i * 0.024 * SR)
            x.piano(m, 3.4, 1.0, x.at(b, 1) + strum, 0.18, -0.30 + 0.2 * i)
            if i and not middle:
                x.piano(m, 1.6, .7, x.at(b, 3.5) + strum // 2, 0.105, -0.30 + 0.2 * i)
        x.bass(root, 1.5, x.at(b, 1), 0.30)
        x.bass(root + 7 if root < 44 else root - 5, .7, x.at(b, 3.5), 0.20)
        if b % 4 == 0:
            x.bass(chords[b % 16][0] - 1, .35, x.at(b, 4.5), 0.16)
        x.knock(x.at(b, 1), 0.30)
        x.knock(x.at(b, 3 if b % 2 else 2.5), 0.19)
        for beat in (2, 4):
            x.brush(x.at(b, beat), 0.32)
        if not middle:
            for beat in (1.5, 2.5, 3.5, 4.5):
                x.tick(x.at(b, beat), 0.34)
    for bar, beat, m, vel in melody:
        x.mallet(m, x.at(bar, beat), 0.27 * vel)
    return x


# --------------------------------------------------------------------------------------
# Coffee Corner: a slow lilt in three. The mallets say something, the piano answers.
# --------------------------------------------------------------------------------------
def coffee_corner():
    bb9, gm9, eb9, fsus = (46, [57, 60, 62, 65]), (43, [58, 62, 65, 69]), (39, [58, 62, 65, 67]), (41, [58, 60, 63, 67])
    bb_d, cm7, f_eb, dm7 = (38, [58, 62, 65, 67]), (48, [55, 58, 63, 67]), (39, [57, 60, 65, 67]), (38, [57, 60, 65, 69])
    c9, cm_f, f13 = (48, [58, 62, 64, 67]), (41, [55, 58, 63, 67]), (41, [57, 62, 63, 67])
    chords = [bb9, gm9, eb9, fsus,   bb_d, eb9, cm7, fsus,
              eb9, f_eb, dm7, gm9,   eb9, c9, cm_f, fsus,      # C9 borrows an E natural: a small smile
              bb9, gm9, eb9, fsus,   dm7, gm9, cm7, f13]
    ring = (46, [58, 62, 65, 67, 72])                          # bars 25 and 26: B flat, left to ring

    mallets = [
        (1, 1, 74, .8), (1, 2, 77, .7), (1, 3, 81, .9),   (2, 1, 79, .8), (2, 2.5, 77, .6), (2, 3, 74, .7),
        (5, 1, 74, .8), (5, 2, 77, .7), (5, 3, 82, .9),   (6, 1, 79, .8), (6, 2.5, 77, .6),
        (9, 1, 79, .8), (9, 3, 77, .6),   (10, 1, 77, .7), (10, 2.5, 72, .6),
        (11, 1, 74, .7), (11, 3, 77, .7),   (12, 1, 74, .7),
        (15, 1, 77, .7), (15, 2.5, 75, .6),   (16, 3, 65, .5), (16, 3.5, 69, .6),
        (17, 1, 74, .8), (17, 2, 77, .7), (17, 3, 81, .9),   (18, 1, 79, .8), (18, 2.5, 77, .6), (18, 3, 74, .7),
        (21, 1, 81, .8), (21, 2, 77, .7), (21, 3, 72, .7),   (22, 1, 74, .8), (22, 2.5, 72, .6),
        (24, 1, 74, .7), (24, 2.5, 72, .6), (24, 3, 69, .7),   (25, 1, 70, .8), (25, 2, 74, .5), (25, 3, 77, .45),
    ]
    answers = [
        (3, 2, 70, .8), (3, 3, 74, .8),   (4, 1, 72, .9), (4, 2.5, 67, .7),
        (7, 1, 75, .8), (7, 2, 74, .7), (7, 3, 70, .7),   (8, 1, 72, .9),
        (13, 2, 70, .8), (13, 2.5, 72, .6), (13, 3, 74, .8),   (14, 1, 76, .9), (14, 3, 79, .7),
        (19, 2, 70, .8), (19, 3, 74, .8),   (20, 1, 77, .9), (20, 2.5, 72, .7),
        (23, 1, 75, .8), (23, 2, 74, .7), (23, 3, 70, .7),
    ]
    x = Mix(bars=26, beats=3, bpm=96, swing=0.61, seed=158, ends=True)
    for b, (root, voicing) in enumerate(chords, 1):
        middle = 9 <= b <= 14  # the middle holds its chords and drops the brushes' second stroke
        for i, m in enumerate(voicing):
            strum, pan = int(i * 0.020 * SR), -0.30 + 0.2 * i
            if middle:
                x.piano(m, 2.4, .9, x.at(b, 1) + strum, 0.16, pan)
            elif b % 2:                            # odd bars: a held chord, then a nudge on three
                x.piano(m, 2.0, .9, x.at(b, 1) + strum, 0.155, pan)
                if i:
                    x.piano(m, .8, .7, x.at(b, 3) + strum // 2, 0.090, pan)
            else:                                  # even bars: the bass takes one, the chord two
                x.piano(m, 1.5, .8, x.at(b, 2) + strum, 0.130, pan)
        x.bass(root, 1.4, x.at(b, 1), 0.30)
        if b % 4 == 0:
            x.bass(root + 7 if root < 44 else root - 5, .5, x.at(b, 3), 0.19)
        x.knock(x.at(b, 1), 0.27)
        if b % 2 == 0:
            x.knock(x.at(b, 2.5), 0.15)
        x.brush(x.at(b, 2), 0.27)
        if not middle:
            x.brush(x.at(b, 3), 0.17)
            x.tick(x.at(b, 1.5 if b % 2 else 3.5), 0.30)
    for i, m in enumerate(ring[1]):
        x.piano(m, 3.6, .8, x.at(25, 1) + int(i * .03 * SR), 0.16, -0.30 + 0.15 * i)
    x.bass(ring[0], 2.2, x.at(25, 1), 0.28)
    x.knock(x.at(25, 1), 0.20)
    for bar, beat, m, vel in mallets:
        x.mallet(m, x.at(bar, beat), 0.25 * vel)
    for bar, beat, m, vel in answers:
        x.piano(m, 1.6, 1.15, x.at(bar, beat), 0.27 * vel, -0.20, 0.45)
    return x


# --------------------------------------------------------------------------------------
# Quiet Desks: everyone is concentrating. Slow broken chords, and a melody that falls.
# --------------------------------------------------------------------------------------
def quiet_desks():
    dm9, bb9, f_a, csus = (38, [57, 60, 64, 65]), (46, [57, 60, 62, 65]), (45, [57, 60, 65, 67]), (48, [55, 60, 62, 65])
    gm7, am7, c9sus, f9 = (43, [58, 62, 65, 67]), (45, [55, 60, 64, 67]), (48, [58, 62, 65, 67]), (41, [57, 60, 64, 67])
    c_e, c9 = (40, [55, 60, 62, 67]), (48, [58, 62, 64, 67])
    chords = [dm9, bb9, f_a, csus,   gm7, am7, bb9, c9sus,   f9, c_e, dm9, bb9,   gm7, c9]
    ring = (41, [53, 57, 60, 67, 69])                          # bar 15: F, left to ring

    melody = [
        (1, 3, 74, .7), (1, 4, 72, .6),   (2, 1, 69, .9), (2, 3, 65, .6),
        (3, 3, 72, .7), (3, 4, 69, .6),   (4, 1, 67, .9),
        (5, 3, 70, .7), (5, 4, 69, .6),   (6, 1, 67, .8), (6, 2.5, 64, .6),
        (7, 2, 65, .7), (7, 3, 69, .7), (7, 4, 74, .8),   (8, 1, 72, .9), (8, 3, 67, .6),
        (9, 1, 69, .7), (9, 2.5, 72, .7), (9, 3.5, 79, .8),   (10, 1, 76, .8), (10, 3, 72, .6),
        (11, 3, 74, .7), (11, 4, 72, .6),   (12, 1, 69, .9), (12, 3, 65, .6),
        (13, 2, 70, .7), (13, 3, 74, .7), (13, 4, 77, .8),   (14, 1, 74, .8), (14, 3, 72, .7), (14, 4, 67, .6),
        (15, 1, 69, .8),
    ]
    up_down = (0, 2, 1, 3, 2, 1, 3, 2)     # which chord note each eighth plays
    x = Mix(bars=15, beats=4, bpm=75, swing=0.5, seed=258, ends=True)
    for b, (root, voicing) in enumerate(chords, 1):
        held = 9 <= b <= 10                # two bars where the broken chords rest
        if held:
            for i, m in enumerate(voicing):
                x.piano(m, 3.4, .8, x.at(b, 1) + int(i * .035 * SR), 0.17, -0.30 + 0.2 * i)
        else:
            x.piano(voicing[0], 3.2, .8, x.at(b, 1), 0.13, -0.30)
            for k, i in enumerate(up_down):
                x.piano(voicing[i], 1.8, 1.0, x.at(b, 1 + k / 2), (0.165, .105, .13, .11)[k % 4], -0.35 + 0.22 * i, .45)
        x.bass(root, 2.6, x.at(b, 1), 0.29)
        if b % 2 == 0 and not held:
            x.bass(root + 7 if root < 44 else root - 5, .9, x.at(b, 4), 0.15)
        x.knock(x.at(b, 1), 0.20)
        if not held:
            x.knock(x.at(b, 3.5), 0.10)
            x.brush(x.at(b, 3), 0.17, 2.0)
        if 5 <= b <= 8 or b >= 11:
            x.tick(x.at(b, 2), 0.28)
            x.tick(x.at(b, 4), 0.28)
    for i, m in enumerate(ring[1]):
        x.piano(m, 3.0, .8, x.at(15, 1) + int(i * .035 * SR), 0.17, -0.30 + 0.15 * i, .45)
    x.bass(ring[0], 2.2, x.at(15, 1), 0.28)
    for bar, beat, m, vel in melody:
        x.mallet(m, x.at(bar, beat), 0.28 * vel, 2.0)
    return x


PIECES = {"mus_office_day": office_day, "mus_coffee_corner": coffee_corner, "mus_quiet_desks": quiet_desks}


def main():
    for name in sys.argv[1:] or PIECES:
        PIECES[name]().finish(name)


if __name__ == "__main__":
    main()
