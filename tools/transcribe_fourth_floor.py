"""Make an editable MIDI transcription from the current Render96ex Fourth Floor WAV.

Run with the Python environment that provides basic_pitch and pretty_midi:

    NUMBA_CACHE_DIR=/tmp/numba_lmms python tools/transcribe_fourth_floor.py MODEL_OUTPUT.npz

The model output is generated from the WAV with:

    basic-pitch --save-model-outputs OUTPUT_DIR fourth_floor_current.wav

The original Basic Pitch MIDI used a 128 ms minimum note length, which removes
many of this recording's short notes. This decoder uses a 70 ms minimum and
combines the two nearly identical 10.84-second passages before finding notes.
"""

from __future__ import annotations

import csv
from dataclasses import dataclass
from pathlib import Path
import sys

import numpy as np
import pretty_midi
from basic_pitch.note_creation import model_frames_to_time, output_to_notes_polyphonic


ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "assets/audio/render96_fourth_floor"
LOOP_FRAMES = 934  # Measured from the WAV's repeated note-activation pattern.
ONSET_THRESHOLD = 0.4
FRAME_THRESHOLD = 0.25
MIN_NOTE_FRAMES = 6  # About 70 ms at the model's frame rate.


@dataclass(frozen=True)
class Note:
    start_frame: int
    end_frame: int
    pitch: int
    amplitude: float


def decode(note_activation: np.ndarray, onset_activation: np.ndarray,
           onset_threshold: float, frame_threshold: float, min_frames: int) -> list[Note]:
    events = output_to_notes_polyphonic(
        note_activation.copy(), onset_activation.copy(),
        onset_threshold, frame_threshold, min_frames, True, 1800, 50,
    )
    return [Note(int(start), int(end), int(pitch), float(amplitude))
            for start, end, pitch, amplitude in events]


def add_distinct(target: list[Note], candidates: list[Note]) -> int:
    count = 0
    for note in candidates:
        if any(other.pitch == note.pitch and
               abs(other.start_frame - note.start_frame) <= 5 for other in target):
            continue
        target.append(note)
        count += 1
    return count


def main() -> None:
    if len(sys.argv) != 2:
        raise SystemExit("Usage: python tools/transcribe_fourth_floor.py MODEL_OUTPUT.npz")
    model = np.load(sys.argv[1], allow_pickle=True)["basic_pitch_model_output"].item()
    note_activation = model["note"]
    onset_activation = model["onset"]
    if note_activation.shape[0] < LOOP_FRAMES * 2:
        raise ValueError("Model output is shorter than the current Fourth Floor WAV")

    # The first ~10.84 seconds recur almost exactly once. Averaging those two
    # passages strengthens quiet notes and makes both copies consistent.
    paired_notes = (note_activation[:LOOP_FRAMES] +
                    note_activation[LOOP_FRAMES:2 * LOOP_FRAMES]) / 2
    paired_onsets = (onset_activation[:LOOP_FRAMES] +
                     onset_activation[LOOP_FRAMES:2 * LOOP_FRAMES]) / 2
    loop = decode(paired_notes, paired_onsets,
                  ONSET_THRESHOLD, FRAME_THRESHOLD, MIN_NOTE_FRAMES)
    notes = loop + [Note(n.start_frame + LOOP_FRAMES,
                         n.end_frame + LOOP_FRAMES, n.pitch, n.amplitude) for n in loop]

    ending = decode(note_activation[2 * LOOP_FRAMES:],
                    onset_activation[2 * LOOP_FRAMES:],
                    ONSET_THRESHOLD, FRAME_THRESHOLD, MIN_NOTE_FRAMES)
    notes += [Note(n.start_frame + 2 * LOOP_FRAMES,
                   n.end_frame + 2 * LOOP_FRAMES, n.pitch, n.amplitude) for n in ending]

    # Whole-recording decoding catches notes that cross a loop boundary. A
    # conservative pass also retains the most confident notes from the WAV.
    whole = decode(note_activation, onset_activation,
                   ONSET_THRESHOLD, FRAME_THRESHOLD, MIN_NOTE_FRAMES)
    added_whole = add_distinct(notes, whole)
    confident = decode(note_activation, onset_activation, 0.5, 0.3, 11)
    added_confident = add_distinct(notes, confident)

    times = model_frames_to_time(note_activation.shape[0])
    midi = pretty_midi.PrettyMIDI(initial_tempo=120)
    bands = [
        ("Bass", lambda p: p < 48),
        ("Lower harmony", lambda p: 48 <= p < 60),
        ("Upper harmony", lambda p: 60 <= p < 72),
        ("High melody", lambda p: p >= 72),
    ]
    instruments = [pretty_midi.Instrument(program=4, name=name) for name, _ in bands]
    rows = []
    for note in sorted(notes, key=lambda n: (n.start_frame, n.pitch)):
        start = max(0.0, float(times[note.start_frame]))
        end = max(start + 0.04, float(times[min(note.end_frame, len(times) - 1)]))
        velocity = max(40, min(110, int(65 + 80 * (note.amplitude - 0.25))))
        band = next(i for i, (_, contains) in enumerate(bands) if contains(note.pitch))
        instruments[band].notes.append(pretty_midi.Note(velocity, note.pitch, start, end))
        rows.append((bands[band][0], f"{start:.4f}", f"{end:.4f}",
                     note.pitch, velocity, f"{note.amplitude:.3f}"))
    for instrument in instruments:
        midi.instruments.append(instrument)

    path = OUTPUT / "fourth_floor_current_transcribed_multichannel.mid"
    csv_path = OUTPUT / "fourth_floor_current_transcribed_notes.csv"
    midi.write(str(path))
    with csv_path.open("w", newline="") as file:
        writer = csv.writer(file)
        writer.writerow(("track", "start_seconds", "end_seconds", "pitch_midi", "velocity", "confidence"))
        writer.writerows(rows)
    for index, instrument in enumerate(instruments, 1):
        single = pretty_midi.PrettyMIDI(initial_tempo=120)
        single.instruments.append(instrument)
        single.write(str(OUTPUT / f"fourth_floor_current_transcribed_track_{index:02d}.mid"))
    # Basic Pitch sometimes emits several overlapping or touching detections
    # for one sustained note. Keep the exported CSV and MIDI in sync.
    from clean_fourth_floor_midi import main as clean_midi
    clean_midi()
    print(f"Loop notes: {len(loop)} per repeat")
    print(f"Unique whole-recording notes: {added_whole}; confident additions: {added_confident}")
    print(f"Total: {len(notes)} notes")
    for instrument in instruments:
        print(f"  {instrument.name}: {len(instrument.notes)}")
    print(path)


if __name__ == "__main__":
    main()
