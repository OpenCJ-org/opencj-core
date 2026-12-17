"""Synthesize the tutorial's interface sounds as 44.1 kHz mono PCM16 WAV files.

Every sound is a few sine tones with a short attack and an exponential decay, so
the sounds are OpenCJ's own work under the core license: no recording or third-party
sample is used. Running the script again writes identical files.

Usage: python3 -B client-mod/source/build_tutorial_sounds.py
"""

import math
from pathlib import Path
import struct
import wave

ROOT = Path(__file__).resolve().parents[2]
OUTPUT_DIR = ROOT / "client-mod/cod4/sound/opencj"
SAMPLE_RATE = 44100
PCM_POSITIVE_PEAK = 32767
# Same ceiling as the route finish sounds (build-finish-sounds.py): -6 dBFS.
PEAK_LIMIT = 10 ** (-6 / 20)
ATTACK_SECONDS = 0.005


def note_frequency(name):
    """Frequency of a note such as "C5" or "F#5" (A4 = 440 Hz)."""
    semitones_from_c = {"C": 0, "C#": 1, "D": 2, "D#": 3, "E": 4, "F": 5, "F#": 6,
                        "G": 7, "G#": 8, "A": 9, "A#": 10, "B": 11}
    pitch = name[:-1]
    octave = int(name[-1])
    semitones_from_a4 = semitones_from_c[pitch] - 9 + (octave - 4) * 12
    return 440.0 * 2 ** (semitones_from_a4 / 12)


def render(notes, length_seconds, loudness):
    """Mix notes (start seconds, note name, decay seconds, level) into samples.

    Each note is a sine with a soft attack and an exponential decay; a second
    harmonic at a quarter of the level makes it bell-like. The mix is scaled so its
    peak is loudness times the -6 dBFS ceiling.
    """
    sample_count = int(length_seconds * SAMPLE_RATE)
    mix = [0.0] * sample_count
    for start_seconds, note, decay_seconds, level in notes:
        frequency = note_frequency(note)
        first_sample = int(start_seconds * SAMPLE_RATE)
        for index in range(first_sample, sample_count):
            elapsed = (index - first_sample) / SAMPLE_RATE
            attack = min(1.0, elapsed / ATTACK_SECONDS)
            envelope = attack * math.exp(-elapsed / decay_seconds)
            tone = math.sin(2 * math.pi * frequency * elapsed)
            overtone = 0.25 * math.sin(4 * math.pi * frequency * elapsed)
            mix[index] += level * envelope * (tone + overtone)
    peak = max(abs(value) for value in mix) or 1.0
    scale = loudness * PEAK_LIMIT / peak
    # Fade the last 20 ms so no sound ends with a click.
    fade_samples = int(0.02 * SAMPLE_RATE)
    for offset in range(fade_samples):
        mix[sample_count - 1 - offset] *= offset / fade_samples
    return [int(round(value * scale * PCM_POSITIVE_PEAK)) for value in mix]


def write_wav(path, samples):
    with wave.open(str(path), "wb") as output:
        output.setnchannels(1)
        output.setsampwidth(2)
        output.setframerate(SAMPLE_RATE)
        output.writeframes(b"".join(struct.pack("<h", sample) for sample in samples))


# Each sound: file name, notes (start seconds, note, decay seconds, level),
# length in seconds and loudness (share of the -6 dBFS ceiling; up to 2, the full scale,
# for the task sounds, which must stand out over the game).
SOUNDS = [
    # A tip: two soft notes, a fourth apart.
    ("tutorial_hint.wav", [(0.0, "E5", 0.18, 1.0), (0.11, "A5", 0.22, 0.9)], 0.45, 0.55),
    # A new task: a quick rising triad.
    ("tutorial_task_new.wav",
     [(0.0, "C5", 0.15, 1.0), (0.08, "E5", 0.15, 0.9), (0.16, "G5", 0.25, 0.9)], 0.55, 1.6),
    # A task done: a bright chord from the first sample, then a higher note that rings
    # out (an arpeggio that only peaked after 140 ms sounded late).
    ("tutorial_task_done.wav",
     [(0.0, "G5", 0.3, 0.8), (0.0, "D6", 0.3, 1.0), (0.06, "G6", 0.4, 0.8)], 0.8, 1.8),
    # A new best attempt: one quiet tick.
    ("tutorial_best.wav", [(0.0, "A6", 0.03, 1.0)], 0.12, 0.35),
    # Every task done: a short fanfare ending on a chord.
    ("tutorial_complete.wav",
     [(0.0, "C5", 0.18, 1.0), (0.12, "E5", 0.18, 1.0), (0.24, "G5", 0.18, 1.0),
      (0.36, "C6", 0.6, 1.0), (0.36, "E6", 0.6, 0.6), (0.36, "G5", 0.6, 0.6)], 1.4, 0.9),
]


def main():
    OUTPUT_DIR.mkdir(parents=True, exist_ok=True)
    for file_name, notes, length_seconds, loudness in SOUNDS:
        write_wav(OUTPUT_DIR / file_name, render(notes, length_seconds, loudness))
        print("wrote", (OUTPUT_DIR / file_name).relative_to(ROOT))


if __name__ == "__main__":
    main()
