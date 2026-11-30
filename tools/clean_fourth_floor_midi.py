"""Remove duplicate detections from the Fourth Floor audio transcription.

Uses the WAV to distinguish a repeated attack from Basic Pitch splitting one
sustained note into several adjacent MIDI notes. Requires numpy and scipy.
The CSV is the input so this can run without the original Basic Pitch model.
"""

from __future__ import annotations

import csv
from dataclasses import dataclass
from pathlib import Path
import struct
import warnings

import numpy as np
from scipy.io import wavfile
from scipy.signal import resample_poly, stft


ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "assets/audio/render96_fourth_floor"
NAMES = ("Bass", "Lower harmony", "Upper harmony", "High melody")


@dataclass
class Note:
    track: str
    start: float
    end: float
    pitch: int
    velocity: int
    confidence: float


class AttackDetector:
    def __init__(self, wav_path: Path):
        with warnings.catch_warnings():
            warnings.simplefilter("ignore", wavfile.WavFileWarning)
            sample_rate, samples = wavfile.read(wav_path)
        samples = samples.astype(np.float32)
        if samples.ndim == 2:
            samples = samples.mean(axis=1)
        samples /= max(1.0, float(np.iinfo(np.int16).max))
        samples = resample_poly(samples, 1, 4)
        sample_rate /= 4
        self.freq, self.time, spectrum = stft(
            samples, fs=sample_rate, nperseg=2048, noverlap=1920,
            boundary=None,
        )
        self.magnitude = np.abs(spectrum)
        flux = np.maximum(0, np.diff(self.magnitude, axis=1)).sum(axis=0)
        self.flux = np.r_[0, flux]
        self.energy_cache: dict[int, np.ndarray] = {}

    def is_reattack(self, pitch: int, second_start: float) -> bool:
        """Require a new pitch attack and a concurrent broadband transient."""
        index = int(np.argmin(np.abs(self.time - second_start)))
        if index < 6 or index + 5 >= len(self.time):
            return False
        if pitch not in self.energy_cache:
            fundamental = 440.0 * 2 ** ((pitch - 69) / 12)
            bins = []
            for harmonic in range(1, 5):
                center = int(np.argmin(np.abs(self.freq - fundamental * harmonic)))
                bins.extend(range(max(0, center - 1), min(len(self.freq), center + 2)))
            self.energy_cache[pitch] = self.magnitude[bins].sum(axis=0)
        energy = self.energy_cache[pitch]
        before = float(np.median(energy[index - 5:index - 1]))
        after = float(np.max(energy[index:index + 5]))
        peak_flux = float(np.max(self.flux[index - 2:index + 3]))
        background_flux = float(np.median(self.flux[index - 13:index + 14]))
        return after > before * 1.3 and peak_flux > background_flux * 1.5


def clean(notes: list[Note], detector: AttackDetector) -> tuple[list[Note], int, int]:
    by_pitch: dict[int, list[Note]] = {}
    for note in notes:
        by_pitch.setdefault(note.pitch, []).append(note)
    cleaned = []
    overlaps = fragments = 0
    for pitch, same_pitch in by_pitch.items():
        same_pitch.sort(key=lambda note: (note.start, -note.end))
        current = same_pitch[0]
        for note in same_pitch[1:]:
            gap = note.start - current.end
            # Simultaneous same-pitch detections are duplicates. Tiny gaps are
            # decoder fragments unless the recording has a fresh attack.
            duplicate = gap < -0.001
            fragment = -0.001 <= gap <= 0.018 and not detector.is_reattack(pitch, note.start)
            if duplicate or fragment:
                overlaps += int(duplicate)
                fragments += int(fragment)
                current.end = max(current.end, note.end)
                if note.confidence > current.confidence:
                    current.confidence = note.confidence
                    current.velocity = note.velocity
            else:
                cleaned.append(current)
                current = note
        cleaned.append(current)
    cleaned.sort(key=lambda note: (note.start, note.pitch))
    return cleaned, overlaps, fragments


def variable_length(value: int) -> bytes:
    encoded = [value & 0x7F]
    value >>= 7
    while value:
        encoded.insert(0, 0x80 | (value & 0x7F))
        value >>= 7
    return bytes(encoded)


def chunk(kind: bytes, data: bytes) -> bytes:
    return kind + struct.pack(">I", len(data)) + data


def make_track(name: str, notes: list[Note], channel: int) -> bytes:
    # 480 ticks per quarter note at 120 BPM = 960 ticks per second.
    events = [(0, 0, b"\xFF\x03" + variable_length(len(name)) + name.encode())]
    events.append((0, 1, bytes((0xC0 | channel, 4))))
    for note in notes:
        start = max(0, round(note.start * 960))
        end = max(start + 1, round(note.end * 960))
        events.append((start, 3, bytes((0x90 | channel, note.pitch, note.velocity))))
        events.append((end, 2, bytes((0x80 | channel, note.pitch, 0))))
    events.sort(key=lambda item: (item[0], item[1]))
    data = bytearray()
    previous = 0
    for tick, _, message in events:
        data += variable_length(tick - previous) + message
        previous = tick
    data += b"\x00\xFF\x2F\x00"
    return chunk(b"MTrk", data)


def write_midi(path: Path, tracks: list[tuple[str, list[Note]]]) -> None:
    tempo_track = chunk(b"MTrk", b"\x00\xFF\x51\x03\x07\xA1\x20\x00\xFF\x2F\x00")
    payload = tempo_track + b"".join(make_track(name, notes, i) for i, (name, notes) in enumerate(tracks))
    path.write_bytes(b"MThd" + struct.pack(">IHHH", 6, 1, len(tracks) + 1, 480) + payload)


def main() -> None:
    csv_path = OUTPUT / "fourth_floor_current_transcribed_notes.csv"
    with csv_path.open(newline="") as file:
        source = [Note(row["track"], float(row["start_seconds"]),
                       float(row["end_seconds"]), int(row["pitch_midi"]),
                       int(row["velocity"]), float(row["confidence"]))
                  for row in csv.DictReader(file)]
    cleaned, overlaps, fragments = clean(
        source, AttackDetector(OUTPUT / "fourth_floor_current.wav"),
    )
    with csv_path.open("w", newline="") as file:
        writer = csv.writer(file)
        writer.writerow(("track", "start_seconds", "end_seconds", "pitch_midi", "velocity", "confidence"))
        for note in cleaned:
            writer.writerow((note.track, f"{note.start:.4f}", f"{note.end:.4f}",
                             note.pitch, note.velocity, f"{note.confidence:.3f}"))
    tracks = [(name, [note for note in cleaned if note.track == name]) for name in NAMES]
    write_midi(OUTPUT / "fourth_floor_current_transcribed_multichannel.mid", tracks)
    for i, track in enumerate(tracks, 1):
        write_midi(OUTPUT / f"fourth_floor_current_transcribed_track_{i:02d}.mid", [track])
    print(f"{len(source)} -> {len(cleaned)} notes; {overlaps} overlaps and {fragments} fragments merged")


if __name__ == "__main__":
    main()
