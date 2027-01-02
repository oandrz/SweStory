"""Measures the sound recorded by tools/dev/sound_capture.gd (OIN-115).

  python3 tools/dev/sound_capture_check.py build/sound.wav build/sound.log
Checks that music and every effect can be heard, that volume 0 and the background are silent,
that the music dips for a bad-news card, and that a piece fades out at its end, then the
silence, then the next piece at full level (OIN-179). Python 3 standard library only.
Exit code 1 if a check fails.
"""
import array
import math
import sys
import wave

SILENT = -80.0  # dB
fails = 0


def db(v):
    return 20 * math.log10(v) if v > 0 else -120.0


def check(ok, what):
    global fails
    fails += not ok
    print("%-4s %s" % ("ok" if ok else "FAIL", what))


with wave.open(sys.argv[1]) as w:
    rate, channels, width = w.getframerate(), w.getnchannels(), w.getsampwidth()
    assert width == 2, "want 16-bit sound"
    raw = array.array("h", w.readframes(w.getnframes()))
left = [v / 32768 for v in raw[::channels]]

parts, pos, pieces, conf = [], {}, [], {}
for line in open(sys.argv[2]):
    if line.startswith("PART "):
        _, at, name = line.rstrip("\n").split(" ", 2)
        parts.append((float(at), name))
    elif line.startswith("PIECE "):
        _, at, name = line.split()
        pieces.append((float(at), name))
    elif line.startswith("MUSIC ") and "@" in line:
        name, p = line.rstrip("\n")[6:].rsplit("@", 1)
        pos[name] = float(p)
    elif line.startswith("MUSIC "):
        w = line.split()
        conf = {w[1]: float(w[2]), w[3]: float(w[4])}
start_of = dict((name, at) for at, name in parts)


def cut(a, b):
    return left[int(a * rate):int(b * rate)]


def rms(x):
    return db(math.sqrt(sum(v * v for v in x) / max(len(x), 1)))


def peak(x):
    return db(max((abs(v) for v in x), default=0.0))


for (at, name), (end, _) in zip(parts, parts[1:]):
    # Leave out 0.1 s at both ends: the recorded sound is up to 0.1 s off the picture.
    x = cut(at + 0.1, end - 0.1) if name.startswith("silent") else cut(at, end)
    line = "%7.2f s  %-22s peak %6.1f dB, average %6.1f dB" % (at, name, peak(x), rms(x))
    check(peak(x) <= SILENT if name.startswith("silent") else peak(x) > -40, line)
    if name in ("music", "music office", "play"):
        check(peak(x) < -0.1, "           does not clip")
    if name in ("dip Let Go", "dip over"):
        # The same bars, recorded before the card as "dip reference".
        ref = start_of["dip reference"] + pos[name] - pos["dip reference"]
        change = rms(cut(at + 0.1, end - 0.1)) - rms(cut(ref + 0.1, ref + end - at - 0.1))
        want = 0 if name == "dip over" else -10
        check(abs(change - want) < 0.5, "           %.1f dB from the same bars without the card, want %d" % (change, want))

# The piece change (OIN-179): the fade-out, the silence and the next piece.
fade, fade_end = start_of["fade out"], start_of["silent between pieces"]
first, last = rms(cut(fade, fade + 0.25)), rms(cut(fade_end - 0.25, fade_end))
check(last < first - 12, "the fade-out goes from %.1f dB to %.1f dB in its last 0.25 s" % (first, last))
steps = [rms(cut(fade + i * 0.25, fade + (i + 1) * 0.25)) for i in range(int(conf["fade_out"] / 0.25))]
check(all(b <= a + 3 for a, b in zip(steps, steps[1:])), "the fade-out only goes down: %s dB" % " ".join("%.0f" % v for v in steps))
# The silence, from the last sound of one piece to the first of the next, at -60 dB.
loud = [i for i, v in enumerate(cut(fade, start_of["next piece"] + 1.0)) if abs(v) > 0.001]
gaps = [(b - a) / rate for a, b in zip(loud, loud[1:])]
gap = max(gaps, default=0.0)
check(abs(gap - conf["silence"]) < 0.25, "silence between the pieces: %.2f s, want %.1f" % (gap, conf["silence"]))
changes = [(at, f) for at, f in pieces if fade_end - 0.5 < at < start_of["next piece"] + 0.5]
check(len(pieces) >= 2 and len(changes) == 1 and changes[0][1] != pieces[0][1],
      "a different piece starts after the silence: %s after %s" % (changes[0][1] if changes else "none", pieces[0][1]))
nxt = start_of["next piece"]
head, body = rms(cut(nxt + 0.05, nxt + 0.3)), rms(cut(nxt + 0.3, nxt + 3.0))
check(head > body - 8, "the next piece starts at full level, not faded in: first 0.25 s %.1f dB, then %.1f dB" % (head, body))
print("%d failed" % fails)
sys.exit(1 if fails else 0)
