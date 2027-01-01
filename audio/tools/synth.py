"""Shared synthesis and measurement for SWEStory audio (OIN-110).

Python 3 standard library only. Every random choice is seeded, so a rerun on the same
machine writes the same bytes. No samples or third-party audio are used anywhere.
"""
import array
import math
import random
import wave

SR = 32000
TAU = 2 * math.pi


def hz(midi):
    return 440.0 * 2 ** ((midi - 69) / 12)


def db(x):
    return 20 * math.log10(max(x, 1e-12))


def undb(d):
    return 10 ** (d / 20)


# --------------------------------------------------------------------------------------
# Instruments. Each returns a mono list of floats at roughly +-1.
# --------------------------------------------------------------------------------------
def fade_end(s, ms=15):
    n = min(len(s), int(SR * ms / 1000))
    for i in range(n):
        s[-1 - i] *= i / n
    return s


def epiano(midi, dur, bright=1.0, glide=0.0):
    """Soft electric piano: a sine carrier, one gentle modulator and a short tine.

    glide: semitones above the note at the start, falling to the note in about 0.1 s.
    """
    f = hz(midi)
    n = int(SR * dur)
    out = [0.0] * n
    index0 = 1.1 * bright * (1.0 if midi < 60 else 60.0 / midi)
    decay = 2.6 if midi < 60 else 2.0
    ph = 0.0
    for i in range(n):
        t = i / SR
        fi = f * 2 ** (glide * math.exp(-t / 0.05) / 12) if glide else f
        ph += TAU * fi / SR
        att = 1 - math.exp(-t / 0.006)
        body = math.sin(ph + index0 * math.exp(-t / 0.5) * math.sin(ph))
        body += 0.28 * math.exp(-t / 0.9) * math.sin(2 * ph)
        tine = 0.07 * bright * math.exp(-t / 0.05) * math.sin(7 * ph)
        out[i] = att * math.exp(-t / (decay / 2)) * (0.75 * body + tine)
    return fade_end(out, 60)


def bass(midi, dur):
    """Round plucked bass. Harmonics 2 to 4 carry the note on small phone speakers."""
    f = hz(midi)
    n = int(SR * dur)
    parts = [(1, 0.32, 0.9), (2, 0.42, 0.8), (3, 0.36, 0.6), (4, 0.24, 0.4), (5, 0.12, 0.2), (6, 0.05, 0.1)]
    out = [0.0] * n
    for k, a, tau in parts:
        w = TAU * f * k / SR
        for i in range(n):
            out[i] += a * math.exp(-i / (SR * tau)) * math.sin(w * i)
    for i in range(min(n, int(SR * 0.05))):
        out[i] *= 1 - math.exp(-i / (SR * 0.004))
    return fade_end(out, 60)


def mallet(midi, dur, hardness=1.0):
    """Wooden bar over a resonator, between a kalimba and a vibraphone."""
    f = hz(midi)
    n = int(SR * dur)
    parts = [(1.0, 0.85, 0.55), (2.0, 0.10, 0.30), (3.98, 0.20 * hardness, 0.09), (9.1, 0.05 * hardness, 0.025)]
    out = [0.0] * n
    for r, a, tau in parts:
        if f * r > SR * 0.42:
            continue
        w = TAU * f * r / SR
        m = min(n, int(SR * tau * 9))
        for i in range(m):
            out[i] += a * math.exp(-i / (SR * tau)) * math.sin(w * i)
    for i in range(min(n, int(SR * 0.012))):
        out[i] *= 1 - math.exp(-i / (SR * 0.0015))
    return fade_end(out, 40)


def modes(parts, dur, attack=0.0008):
    """Small struck object: a sum of (Hz, amplitude, decay seconds)."""
    n = int(SR * dur)
    out = [0.0] * n
    for f, a, tau in parts:
        w = TAU * f / SR
        for i in range(n):
            out[i] += a * math.exp(-i / (SR * tau)) * math.sin(w * i)
    for i in range(min(n, int(SR * attack * 6))):
        out[i] *= 1 - math.exp(-i / (SR * attack))
    return fade_end(out, 4)


def noise(rng, dur, lo, hi, env):
    """Noise between lo and hi Hz, shaped by env(t). Two one-pole stages each side."""
    n = int(SR * dur)
    a = 1 - math.exp(-TAU * hi / SR)
    b = 1 - math.exp(-TAU * lo / SR)
    l1 = l2 = h1 = h2 = 0.0
    out = [0.0] * n
    for i in range(n):
        x = rng.uniform(-1, 1)
        l1 += a * (x - l1)
        l2 += a * (l1 - l2)
        h1 += b * (l2 - h1)
        y = l2 - h1
        h2 += b * (y - h2)
        out[i] = (y - h2) * env(i / SR)
    return fade_end(out, 4)


def add(dst, src, at, gain=1.0, wrap=False):
    """Mix src into dst from sample index `at`. With wrap, tails re-enter at the start."""
    n = len(dst)
    if wrap:
        for i, v in enumerate(src):
            dst[(at + i) % n] += gain * v
    else:
        for i in range(min(len(src), n - at)):
            dst[at + i] += gain * src[i]


# --------------------------------------------------------------------------------------
# Loop-safe effects: the loop is processed twice and the second pass is kept, so the
# filter and reverb state at the end of the loop is the state at its start.
# --------------------------------------------------------------------------------------
def biquad(x, c, loop=False):
    b0, b1, b2, a1, a2 = c
    x1 = x2 = y1 = y2 = 0.0
    out = []
    for p in range(2 if loop else 1):
        out = [0.0] * len(x)
        for i, v in enumerate(x):
            y = b0 * v + b1 * x1 + b2 * x2 - a1 * y1 - a2 * y2
            x2, x1, y2, y1 = x1, v, y1, y
            out[i] = y
    return out


def lp_coef(f, q=0.7071):
    w = TAU * f / SR
    al = math.sin(w) / (2 * q)
    c = math.cos(w)
    a0 = 1 + al
    return ((1 - c) / 2 / a0, (1 - c) / a0, (1 - c) / 2 / a0, -2 * c / a0, (1 - al) / a0)


def hp_coef(f, q=0.7071):
    w = TAU * f / SR
    al = math.sin(w) / (2 * q)
    c = math.cos(w)
    a0 = 1 + al
    return ((1 + c) / 2 / a0, -(1 + c) / a0, (1 + c) / 2 / a0, -2 * c / a0, (1 - al) / a0)


def room(x, delays, rt=0.9, damp=0.45, loop=True):
    """Small warm room: damped combs in parallel, then two all-passes. Wet signal only."""
    n = len(x)
    wet = [0.0] * n
    for d in delays:
        g = 10 ** (-3 * d / SR / rt)
        buf = [0.0] * d
        lp = 0.0
        p = 0
        for ps in range(2 if loop else 1):
            keep = ps == (1 if loop else 0)
            for i in range(n):
                y = buf[p]
                lp = y * (1 - damp) + lp * damp
                buf[p] = x[i] + g * lp
                p = p + 1 if p + 1 < d else 0
                if keep:
                    wet[i] += y
    for d in (347, 113):
        buf = [0.0] * d
        p = 0
        out = wet
        for ps in range(2 if loop else 1):
            out = [0.0] * n
            for i in range(n):
                y = buf[p]
                v = wet[i] + 0.5 * y
                buf[p] = v
                out[i] = y - 0.5 * v
                p = p + 1 if p + 1 < d else 0
        wet = out
    k = 1.0 / len(delays)
    return [v * k for v in wet]


def limit(chans, ceiling, reach_ms=12):
    """Loop-safe look-ahead limiter. Returns (channels, deepest gain reduction in dB).

    The gain is worked out in 1 ms steps, eased over reach_ms on both sides of a peak and
    interpolated, so it never jumps. Everything wraps round the loop.
    """
    n = len(chans[0])
    step = SR // 1000
    m = n // step
    need = []
    for b in range(m):
        pk = max(max(abs(v) for v in c[b * step:(b + 1) * step]) for c in chans)
        need.append(min(1.0, ceiling / pk) if pk else 1.0)
    r = reach_ms
    low = [min(need[(b + k) % m] for k in range(-r - 1, r + 2)) for b in range(m)]
    env = [sum(low[(b + k) % m] for k in range(-r, r + 1)) / (2 * r + 1) for b in range(m)]
    out = [[0.0] * n for _ in chans]
    for i in range(n):
        pos = i / step - 0.5
        b = math.floor(pos)
        f = pos - b
        g = env[b % m] * (1 - f) + env[(b + 1) % m] * f
        for c, o in zip(chans, out):
            o[i] = c[i] * g
    return out, db(min(env))


# --------------------------------------------------------------------------------------
# Loudness (ITU-R BS.1770 K-weighting, coefficients derived for our sample rate)
# --------------------------------------------------------------------------------------
def k_weight(x):
    f0, g, q = 1681.974450955533, 3.999843853973347, 0.7071752369554196
    k = math.tan(math.pi * f0 / SR)
    vh = 10 ** (g / 20)
    vb = vh ** 0.4996667741545416
    a0 = 1 + k / q + k * k
    s1 = ((vh + vb * k / q + k * k) / a0, 2 * (k * k - vh) / a0, (vh - vb * k / q + k * k) / a0,
          2 * (k * k - 1) / a0, (1 - k / q + k * k) / a0)
    f0, q = 38.13547087602444, 0.5003270373238773
    k = math.tan(math.pi * f0 / SR)
    a0 = 1 + k / q + k * k
    s2 = (1.0, -2.0, 1.0, 2 * (k * k - 1) / a0, (1 - k / q + k * k) / a0)
    return biquad(biquad(x, s1), s2)


def loudness(chans):
    """(integrated, loudest 400 ms) in LUFS. Short sounds are padded with silence.

    Mono files count as one channel, as in ffmpeg's ebur128 filter.
    """
    pad = [0.0] * int(SR * 0.4)
    ks = [k_weight(pad + list(c) + pad) if len(c) < SR * 3 else k_weight(c) for c in chans]
    win, hop = int(SR * 0.4), int(SR * 0.1)
    blocks = []
    for s in range(0, len(ks[0]) - win + 1, hop):
        blocks.append(sum(sum(v * v for v in k[s:s + win]) / win for k in ks))
    def lufs(p):
        return -0.691 + 10 * math.log10(max(p, 1e-12))
    loud = [b for b in blocks if lufs(b) > -70]
    rel = lufs(sum(loud) / len(loud)) - 10
    gated = [b for b in loud if lufs(b) > rel]
    return lufs(sum(gated) / len(gated)), lufs(max(blocks))


def true_peak(chans):
    """Peak after 4x windowed-sinc oversampling around the loudest samples."""
    best = 0.0
    taps = 16
    for c in chans:
        pk = max(abs(v) for v in c)
        best = max(best, pk)
        n = len(c)
        for i, v in enumerate(c):
            if abs(v) < pk * 0.7:
                continue
            for fr in (0.25, 0.5, 0.75):
                acc = 0.0
                for k in range(-taps, taps):
                    j = i - k
                    if 0 <= j < n:
                        t = k + fr
                        acc += c[j] * math.sin(math.pi * t) / (math.pi * t) * (0.5 + 0.5 * math.cos(math.pi * t / (taps + 1)))
                best = max(best, abs(acc))
    return best


def write_wav(path, chans, seed=1):
    """16-bit PCM with triangular dither, so quiet tails don't turn gritty."""
    rng = random.Random(seed)
    a = array.array("h")
    for i in range(len(chans[0])):
        for c in chans:
            v = c[i]
            d = (rng.random() - rng.random()) if v != 0.0 else 0.0
            a.append(max(-32768, min(32767, int(round(v * 32767 + d)))))
    with wave.open(path, "wb") as w:
        w.setnchannels(len(chans))
        w.setsampwidth(2)
        w.setframerate(SR)
        w.writeframes(a.tobytes())


def read_wav(path):
    with wave.open(path, "rb") as w:
        ch, n, sr, sw = w.getnchannels(), w.getnframes(), w.getframerate(), w.getsampwidth()
        a = array.array("h", w.readframes(n))
    return [[v / 32768 for v in a[c::ch]] for c in range(ch)], sr, sw
