"""Measures the sound recorded by tools/dev/sound_capture.gd (OIN-115).

  python3 tools/dev/sound_capture_check.py build/sound.wav build/sound.log
Checks that music and every effect can be heard, that volume 0 and the background are silent,
that the music dips for a bad-news card, and that the music has no gap or click where it loops. Python 3 standard library only.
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

parts, loop = [], 0.0
for line in open(sys.argv[2]):
    if line.startswith("PART "):
        _, at, name = line.rstrip("\n").split(" ", 2)
        parts.append((float(at), name))
    elif line.startswith("LOOP "):
        loop = float(line.split()[1])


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
    if name.startswith("dip"):
        # The same bars one round earlier, before the dip.
        change = rms(cut(at + 0.1, end - 0.1)) - rms(cut(at + 0.1 - loop, end - 0.1 - loop))
        want = 0 if name == "dip over" else -10
        check(abs(change - want) < 0.5, "           %.1f dB from the same bars one round earlier, want %d" % (change, want))

# The loop. Find where the second round starts by matching it to the first, then look for a
# gap or a click there.
start = next(at for at, name in parts if name == "music")
size = int(0.5 * rate)
first = left[int((start + 5) * rate):][:size]
guess = int((start + 5 + loop) * rate)
best = max(range(-200, 201), key=lambda d: sum(a * b for a, b in zip(first[::7], left[guess + d:guess + d + size:7])))
second = left[guess + best:guess + best + size]
diff = rms([a - b for a, b in zip(first, second)])
check(diff < rms(first) - 20, "the second round repeats the first %.3f s later: difference %.1f dB, music %.1f dB" % (loop + best / rate, diff, rms(first)))
# The loop is within 0.1 s of this time; search the whole second around it for trouble.
seam = start + loop
near = cut(seam - 0.5, seam + 0.5)
run = longest = 0
for v in near:
    run = run + 1 if abs(v) < 1e-4 else 0
    longest = max(longest, run)
check(longest / rate < 0.005, "longest silence within 0.5 s of the loop: %.1f ms" % (1000 * longest / rate))


def bend(x):
    return max(abs(x[i + 1] - 2 * x[i] + x[i - 1]) for i in range(1, len(x) - 1))


usual = max(bend(cut(start + 5 + s, start + 6 + s)) for s in range(0, int(loop) - 6, 3))
check(bend(near) <= usual * 1.1, "sharpest bend within 0.5 s of the loop: %.4f, elsewhere up to %.4f (a click is sharper)" % (bend(near), usual))
quiet = min(rms(cut(seam - 0.5 + i * 0.05, seam - 0.45 + i * 0.05)) for i in range(20))
lowest = min(rms(cut(start + 5 + i * 0.05, start + 5.05 + i * 0.05)) for i in range(int((loop - 6) * 20)))
check(quiet >= lowest - 3, "quietest 50 ms near the loop: %.1f dB, in the rest of the track: %.1f dB" % (quiet, lowest))
print("%d failed" % fails)
sys.exit(1 if fails else 0)
