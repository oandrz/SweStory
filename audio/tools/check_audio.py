"""Checks every file in audio/ against the sound direction limits (OIN-110).

  python3 audio/tools/check_audio.py
Covers format, length, loop join, peaks, clipping when sounds overlap, loudness and silence
at the edges. It cannot tell whether anything sounds good: that takes a person listening.
Exit code 1 if a check fails.
"""
import glob
import os
import sys

from synth import SR, biquad, db, hp_coef, loudness, read_wav, true_peak

ROOT = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
MUSIC_PEAK, SFX_PEAK = -8.0, -10.5
MAX_SEC = {"sfx_ui_tap": 0.1, "sfx_payday": 1.5, "sfx_promotion": 3.0}
fails = []


def check(ok, name, what):
    if not ok:
        fails.append("%s: %s" % (name, what))
    return "ok" if ok else "FAIL"


def phone(chans):
    """Roughly what a small speaker keeps: nothing much below 350 Hz."""
    c = hp_coef(350)
    return [biquad(biquad(x, c), c) for x in chans]


def main():
    print("%-16s %7s %8s %8s %8s  %s" % ("file", "length", "LUFS", "phone", "peak", "checks"))
    peaks = {"music": [], "sfx": []}
    for kind in ("music", "sfx"):
        for path in sorted(glob.glob(os.path.join(ROOT, kind, "*.wav"))):
            name = os.path.basename(path)[:-4]
            chans, sr, width = read_wav(path)
            n = len(chans[0])
            music = kind == "music"
            pk = db(true_peak(chans))
            peaks[kind].append((10 ** (pk / 20), name))
            i = 0 if music else 1
            lufs, ph = loudness(chans)[i], loudness(phone(chans))[i]
            res = [check(sr == SR and width == 2 and len(chans) == (2 if music else 1), name, "wrong format")]
            res.append(check(pk <= (MUSIC_PEAK if music else SFX_PEAK), name, "peak %.1f dB is over the limit" % pk))
            if music:
                res.append(check(abs(lufs + 20) <= 1, name, "loudness %.1f is not -20 +-1 LUFS" % lufs))
                for c in chans:
                    # A click is a sudden change of slope. Compare the join with the rest of the track.
                    bend = sorted(abs(c[k + 1] - 2 * c[k] + c[k - 1]) for k in range(1, n - 1))
                    join = max(abs(c[(k + 1) % n] - 2 * c[k % n] + c[k - 1]) for k in (n - 1, n))
                    res.append(check(join <= bend[int(n * 0.99)], name, "possible click at the loop join"))
                    q = SR // 10
                    a = sum(v * v for v in c[-q:]) ** .5
                    b = sum(v * v for v in c[:q]) ** .5
                    print("  loop join: bend %.5f, track's 99th percentile %.5f; last 0.1 s %.1f dB, first 0.1 s %.1f dB"
                          % (join, bend[int(n * 0.99)], db(a / q ** .5), db(b / q ** .5)))
            else:
                res.append(check(n / SR <= MAX_SEC.get(name, 0.8), name, "too long"))
                res.append(check(abs(chans[0][0]) < .003 and abs(chans[0][-1]) < .003, name, "starts or ends with a jump"))
            print("%-16s %6.2fs %8.1f %8.1f %8.1f  %s" % (name, n / SR, lufs, ph, pk, " ".join(res)))
    if peaks["music"] and len(peaks["sfx"]) > 1:
        two = sorted(peaks["sfx"], reverse=True)[:2]
        worst = max(peaks["music"])[0] + two[0][0] + two[1][0]
        print("worst case, every peak lined up at full volume: music + %s + %s = %.3f of 1.0 (%s)"
              % (two[0][1], two[1][1], worst, check(worst <= 1.0, "overlap", "music plus two effects can clip")))
    print("\n".join(["FAILED"] + fails) if fails else "all checks passed")
    sys.exit(1 if fails else 0)


if __name__ == "__main__":
    main()
