#!/usr/bin/env python3
"""Turns the picked audio drafts into the game's sound files (standard library only).

Usage: python3 -I tools/process_audio.py [--src DIR] [--out DIR]

Reads the picked takes (see PICKS) from the drafts folder (one sub-folder per sound, files
named <sound>_v<N>.wav) and writes godot/assets/audio/<group>/<name>_NN.wav:
  * stereo mixed down to mono (world sounds and UI sounds alike), 16-bit, 44.1 kHz
  * one-shots: lead silence trimmed (about 5 ms kept), near-silent tail trimmed, 5 ms
    fade-in, 30 ms fade-out (80 ms when the sound still has body at its end), peak -1 dBFS
  * loops: equal-power crossfade of the end into the start (250 ms) so the seam is
    continuous, peak -3 dBFS, and a 'smpl' chunk with one forward loop over the whole file
    (Godot's WAV importer turns that into loop_mode = forward)
  * rifle shots (SHORTEN_SHOTS) are then cut to RIFLE_SHOT_LEN_S (a fifth of the old 1.5 s, the
    crack stays at the front) with a 50 ms fade-out and re-peaked to -1 dBFS. The step only
    ever cuts down to that length, so it also runs on the processed files alone
    (--shorten-only, no drafts needed) and running it again changes nothing.
The output is deterministic: running it twice gives identical files.
"""

import argparse
import array
import math
import os
import struct
import sys
import wave

RATE = 44100
ONE_SHOT_PEAK = 10 ** (-1.0 / 20.0)  # -1 dBFS
LOOP_PEAK = 10 ** (-3.0 / 20.0)  # -3 dBFS
LEAD_KEEP_S = 0.005
FADE_IN_S = 0.005
FADE_OUT_SHORT_S = 0.030
FADE_OUT_LONG_S = 0.080
LOOP_CROSSFADE_S = 0.25
TRIM_THRESHOLD = 10 ** (-50.0 / 20.0)  # relative to the peak: lead silence
TAIL_THRESHOLD = 10 ** (-60.0 / 20.0)  # relative to the peak: tail
MID_SIGNAL = 10 ** (-40.0 / 20.0)  # end level (relative to peak) above which the fade is long

# (source sound, [takes in output order], output path without _NN and extension, kind)
# kind: "shot" = numbered one-shot variants; "loop" = single seamless loop file.
PICKS = [
    ("rifle_m16a2", [1, 2], "weapons/m16a2_fire", "shot"),
    ("rifle_akm", [3, 1], "weapons/akm_fire", "shot"),
    ("launcher_rpg7", [3, 2], "weapons/rpg7_launch", "shot"),
    ("launcher_smaw", [2, 3], "weapons/smaw_launch", "shot"),
    ("weapon_dry_fire", [1], "weapons/dry_fire", "shot"),
    ("weapon_reload", [1], "weapons/reload", "shot"),
    ("weapon_switch", [1], "weapons/switch", "shot"),
    ("explosion_heavy", [3, 2], "explosions/heavy", "shot"),
    ("explosion_rocket", [2, 3], "explosions/rocket", "shot"),
    ("tank_cannon", [3, 2], "vehicles/tank_cannon", "shot"),
    ("heli_rocket_pod", [2], "vehicles/heli_rocket_pod", "shot"),
    ("jet_cannon_20mm", [1], "vehicles/jet_cannon", "shot"),
    ("jet_bomb_drop", [2], "vehicles/jet_bomb_drop", "shot"),
    ("bullet_impact_sand", [1, 3], "impacts/sand", "shot"),
    ("bullet_impact_metal", [1, 2], "impacts/metal", "shot"),
    ("footstep_sand", [1, 2, 3], "foley/footstep_sand", "shot"),
    ("soldier_hit", [1, 2], "foley/soldier_hit", "shot"),
    ("ui_click", [1], "ui/click", "shot"),
    ("flag_captured", [1], "ui/flag_captured", "shot"),
    ("resupply_complete", [1], "ui/resupply_complete", "shot"),
    ("tank_engine_loop", [1], "vehicles/tank_engine_loop", "loop"),
    ("hmmwv_engine_loop", [1], "vehicles/hmmwv_engine_loop", "loop"),
    ("heli_rotor_loop", [1], "vehicles/heli_rotor_loop", "loop"),
    ("jet_engine_loop", [1], "vehicles/jet_engine_loop", "loop"),
    ("desert_wind_loop", [2], "ambience/desert_wind_loop", "loop"),
]


def read_mono(path):
    """The file as a list of floats in -1..1, channels averaged."""
    with wave.open(path, "rb") as w:
        if w.getsampwidth() != 2 or w.getframerate() != RATE:
            raise SystemExit("%s: expected 16-bit 44.1 kHz" % path)
        channels = w.getnchannels()
        raw = w.readframes(w.getnframes())
    pcm = array.array("h")
    pcm.frombytes(raw)
    if sys.byteorder == "big":
        pcm.byteswap()
    n = len(pcm) // channels
    out = [0.0] * n
    for i in range(n):
        s = 0
        for c in range(channels):
            s += pcm[i * channels + c]
        out[i] = s / (channels * 32768.0)
    return out


def peak_of(x):
    return max((abs(v) for v in x), default=0.0)


def trim_one_shot(x):
    peak = peak_of(x)
    if peak <= 0.0:
        return x
    first = 0
    while first < len(x) and abs(x[first]) < peak * TRIM_THRESHOLD:
        first += 1
    start = max(0, first - int(LEAD_KEEP_S * RATE))
    last = len(x) - 1
    while last > start and abs(x[last]) < peak * TAIL_THRESHOLD:
        last -= 1
    return x[start:last + 1]


def fade_one_shot(x):
    """Fade-in 5 ms; fade-out 80 ms if the sound still has body at its end, else 30 ms."""
    peak = peak_of(x)
    tail = x[-int(0.02 * RATE):] or [0.0]
    ends_loud = peak_of(tail) > peak * MID_SIGNAL
    n_in = min(int(FADE_IN_S * RATE), len(x))
    for i in range(n_in):
        x[i] *= i / n_in
    n_out = min(int((FADE_OUT_LONG_S if ends_loud else FADE_OUT_SHORT_S) * RATE), len(x))
    for i in range(n_out):
        x[len(x) - 1 - i] *= i / n_out
    return x


# Draft folder names that differ from the repo sound names
SRC_NAMES = {"hmmwv_engine_loop": "humvee_engine_loop"}


def make_loop(x):
    """Equal-power crossfade of the last C samples into the first C; length drops by C.
    The result's last sample is followed by its first one without a jump."""
    c = int(LOOP_CROSSFADE_S * RATE)
    n = len(x)
    if n < 4 * c:
        raise SystemExit("loop too short for a %.0f ms crossfade" % (LOOP_CROSSFADE_S * 1000))
    y = x[:n - c]
    for i in range(c):
        t = i / c
        y[i] = x[i] * math.sin(t * math.pi / 2.0) + x[n - c + i] * math.cos(t * math.pi / 2.0)
    return y


def normalise(x, target):
    peak = peak_of(x)
    if peak <= 0.0:
        return x
    g = target / peak
    return [v * g for v in x]


def write_wav(path, x, loop):
    pcm = array.array("h", [max(-32767, min(32767, int(round(v * 32767.0)))) for v in x])
    if sys.byteorder == "big":
        pcm.byteswap()
    data = pcm.tobytes()
    fmt = struct.pack("<HHIIHH", 1, 1, RATE, RATE * 2, 2, 16)
    chunks = b"fmt " + struct.pack("<I", len(fmt)) + fmt
    chunks += b"data" + struct.pack("<I", len(data)) + data
    if len(data) % 2:
        chunks += b"\x00"
    if loop:
        # One forward loop over the whole file: cue id 0, type 0, start 0, end last sample
        smpl = struct.pack("<IIIIIIIII", 0, 0, int(1e9 / RATE), 60, 0, 0, 0, 1, 0)
        smpl += struct.pack("<IIIIII", 0, 0, 0, len(x) - 1, 0, 0)
        chunks += b"smpl" + struct.pack("<I", len(smpl)) + smpl
    blob = b"WAVE" + chunks
    os.makedirs(os.path.dirname(path), exist_ok=True)
    with open(path, "wb") as f:
        f.write(b"RIFF" + struct.pack("<I", len(blob)) + blob)


# Rifle shots were 1.5 s; the owner found them terrible, so they are cut to half.
SHORTEN_SHOTS = ["weapons/m16a2_fire_01.wav", "weapons/m16a2_fire_02.wav",
                 "weapons/akm_fire_01.wav", "weapons/akm_fire_02.wav"]
RIFLE_SHOT_LEN_S = 0.3
SHOT_FADE_OUT_S = 0.050


def shorten_shot(x):
    """Keeps the first RIFLE_SHOT_LEN_S, fades its last 50 ms out and re-peaks to -1 dBFS.
    Shorter input is left at its length (so a second run changes nothing)."""
    n = int(RIFLE_SHOT_LEN_S * RATE)
    if len(x) > n:
        x = x[:n]
    n_out = min(int(SHOT_FADE_OUT_S * RATE), len(x))
    for i in range(n_out):
        x[len(x) - 1 - i] *= i / n_out
    return normalise(x, ONE_SHOT_PEAK)


def shorten_shots(out_dir):
    for rel in SHORTEN_SHOTS:
        path = os.path.normpath(os.path.join(out_dir, rel))
        if not os.path.isfile(path):
            raise SystemExit("missing source: " + path)
        x = read_mono(path)
        if len(x) <= int(RIFLE_SHOT_LEN_S * RATE):
            print("%-40s %6.2f s  already short" % (rel, len(x) / RATE))
            continue
        x = shorten_shot(x)
        write_wav(path, x, False)
        print("%-40s %6.2f s  peak %5.1f dBFS  %7d B" % (
            rel, len(x) / RATE, 20 * math.log10(max(peak_of(x), 1e-9)), os.path.getsize(path)))


# Near-miss whiz-by: derived from the already processed impact takes (no drafts needed).
# (source file under the output folder, playback speed, high-pass cutoff in Hz, slice start s,
# slice length s, output)
WHIZ_PICKS = [
    ("impacts/metal_01.wav", 2.2, 2500.0, 0.0, 0.30, "impacts/whiz_01.wav"),
    ("impacts/metal_02.wav", 1.8, 3000.0, 0.0, 0.34, "impacts/whiz_02.wav"),
]
WHIZ_PEAK = 10 ** (-6.0 / 20.0)  # quiet next to a real impact; Sfx volume trims it further


def resample(x, speed):
    """Linear-interpolation speed change (pitch up by `speed`)."""
    n = int((len(x) - 1) / speed)
    out = []
    for i in range(n):
        pos = i * speed
        k = int(pos)
        f = pos - k
        out.append(x[k] * (1.0 - f) + x[k + 1] * f)
    return out


def high_pass(x, cutoff):
    """One-pole high-pass, run twice for a steeper slope."""
    a = 1.0 / (1.0 + 2.0 * math.pi * cutoff / RATE)
    for _ in range(2):
        y = []
        prev_x = 0.0
        prev_y = 0.0
        for v in x:
            prev_y = a * (prev_y + v - prev_x)
            prev_x = v
            y.append(prev_y)
        x = y
    return x


def whiz_envelope(x):
    """Rises over the first third and falls over the rest, like a pass-by."""
    n = len(x)
    peak_at = max(1, n // 3)
    for i in range(n):
        g = i / peak_at if i < peak_at else (n - 1 - i) / (n - 1 - peak_at)
        x[i] *= math.sin(g * math.pi / 2.0) ** 2
    return x


def derive_whiz(out_dir):
    for src_rel, speed, cutoff, start, length, dest in WHIZ_PICKS:
        src = os.path.join(out_dir, src_rel)
        if not os.path.isfile(src):
            raise SystemExit("missing source: " + src)
        x = read_mono(src)
        x = x[int(start * RATE):int((start + length * speed) * RATE)]
        x = whiz_envelope(high_pass(resample(x, speed), cutoff))
        x = normalise(x, WHIZ_PEAK)
        out = os.path.normpath(os.path.join(out_dir, dest))
        write_wav(out, x, False)
        print("%-40s %6.2f s  %7d B" % (dest, len(x) / RATE, os.path.getsize(out)))


def main():
    here = os.path.dirname(os.path.abspath(__file__))
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--src", default="/Volumes/home/odc_drafts")
    ap.add_argument("--out", default=os.path.join(here, "..", "godot", "assets", "audio"))
    ap.add_argument("--derive-only", action="store_true",
                    help="only regenerate the derived sounds (whiz-by) from the processed files")
    ap.add_argument("--shorten-only", action="store_true",
                    help="only cut the rifle shots (and derive the whiz-by) in the processed files")
    args = ap.parse_args()
    if args.derive_only:
        derive_whiz(args.out)
        return
    if args.shorten_only:
        shorten_shots(args.out)
        derive_whiz(args.out)
        return
    total = 0
    for sound, takes, target, kind in PICKS:
        for idx, take in enumerate(takes):
            sname = SRC_NAMES.get(sound, sound)
            src = os.path.join(args.src, sname, "%s_v%d.wav" % (sname, take))
            if not os.path.isfile(src):
                raise SystemExit("missing source: " + src)
            x = read_mono(src)
            if kind == "loop":
                x = normalise(make_loop(x), LOOP_PEAK)
                dest = target + ".wav"
            else:
                x = normalise(fade_one_shot(trim_one_shot(x)), ONE_SHOT_PEAK)
                dest = "%s_%02d.wav" % (target, idx + 1)
            out = os.path.normpath(os.path.join(args.out, dest))
            write_wav(out, x, kind == "loop")
            size = os.path.getsize(out)
            total += size
            print("%-40s %6.2f s  peak %5.1f dBFS  %7d B" % (
                dest, len(x) / RATE, 20 * math.log10(max(peak_of(x), 1e-9)), size))
    print("total %.2f MB" % (total / 1e6))
    shorten_shots(args.out)
    derive_whiz(args.out)


if __name__ == "__main__":
    main()
