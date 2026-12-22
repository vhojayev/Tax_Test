"""Turn raw recordings into game sounds: trim, seamless loops, even loudness, Ogg.
python3 tools/prepare_sounds.py <folder of wav files> sounds [names...]"""
import subprocess, sys
import numpy as np
from scipy.io import wavfile

SRC, OUT, ONLY = sys.argv[1], sys.argv[2], sys.argv[3:]
# name: (loop, stereo, loudness in dB)
SOUNDS = dict(engine=(1, 0, -20), idle=(1, 0, -24), wheels=(1, 0, -22), mill=(1, 0, -21), mine=(1, 0, -22),
    prairie=(1, 1, -26), mountain=(1, 1, -26), town=(1, 1, -24),
    whistle=(0, 0, -17), whistle_low=(0, 0, -17), brake=(0, 0, -21), bell=(0, 0, -21),
    track=(0, 1, -20), station=(0, 1, -20), cash=(0, 1, -20), remove=(0, 1, -20), click=(0, 1, -26))
# Use only this stretch, in seconds, and make the loop a whole number of beats long.
CUT = dict(wheels=(1.0, 5.6))


def on_the_beat(a, rate, fade):
    """Shorten to the loop length at which the rhythm best matches itself."""
    k = rate // 200
    e = np.sqrt((a[:len(a) // k * k].reshape(-1, k * a.shape[1]) ** 2).mean(1))
    e -= e.mean()
    last = len(e) - int(fade / k) - 1
    lags = range(int(last * 0.75), last)
    best = max(lags, key=lambda g: (e[:-g] * e[g:]).mean() / (e[:-g].std() * e[g:].std()))
    return a[:best * k + fade]


for name, (loop, stereo, level) in SOUNDS.items():
    if ONLY and name not in ONLY:
        continue
    rate, a = wavfile.read(f"{SRC}/{name}.wav")
    a = a.astype(np.float64) / 32768
    if a.ndim == 1:
        a = a[:, None]
    if not stereo:
        a = a.mean(1, keepdims=True)
    a -= a.mean(0)
    if loop:
        # Fold the end over the start, so the last sample runs straight into the first.
        n = int(rate * 0.25)
        if name in CUT:
            a = on_the_beat(a[int(CUT[name][0] * rate):int(CUT[name][1] * rate)], rate, n)
        fade = np.sqrt(np.linspace(0, 1, n))[:, None]
        a[:n] = a[:n] * fade + a[-n:] * fade[::-1]
        a = a[:-n]
    else:
        loud = np.where(np.abs(a).max(1) > 0.04 * np.abs(a).max())[0]
        a = a[max(0, loud[0] - int(rate * 0.005)):loud[-1] + 1]
        n = min(len(a) // 4, int(rate * 0.15))
        a[-n:] *= np.linspace(1, 0, n)[:, None]
    # Loudness of the busiest parts, so a silent tail does not count.
    k = int(rate * 0.05)
    blocks = np.sqrt((a[:len(a) // k * k].reshape(-1, k * a.shape[1]) ** 2).mean(1))
    a *= 10 ** (level / 20) / np.sqrt((np.sort(blocks)[len(blocks) // 2:] ** 2).mean())
    peak = np.abs(a).max()
    if peak > 0.89:   # squash only the few peaks that would clip
        a = np.where(np.abs(a) > 0.6, np.sign(a) * (0.6 + 0.29 * np.tanh((np.abs(a) - 0.6) / 0.29)), a)
    subprocess.run(["ffmpeg", "-y", "-loglevel", "error", "-f", "f32le", "-ar", str(rate), "-ac", str(a.shape[1]), "-i", "-",
        "-c:a", "libvorbis", "-q:a", "4", f"{OUT}/{name}.ogg"], input=a.astype(np.float32).tobytes(), check=True)
    seam = np.abs(a[0] - a[-1]).max() / np.percentile(np.abs(np.diff(a, axis=0)), 99) if loop else 0
    print(f"{name:12} {len(a) / rate:5.1f} s  raw peak {peak:.2f}  seam {seam:.2f}  quietest/loudest 50ms {blocks.min() / blocks.max():.3f}")
