"""Arrange a repeatable Pipe Room / Fourth Floor cycle in LMMS.

The first Pipe Room pass introduces the medley. The loop region begins with
Pipe Room (2) under Fourth Floor's ending, reuses Pipe Room (1)'s last four
beats, and returns to Fourth Floor. The original MIDI stays editable.
"""

from __future__ import annotations

import copy
import csv
import math
import os
from pathlib import Path
import struct
import subprocess
import warnings
import xml.etree.ElementTree as ET

import numpy as np
from scipy.io import wavfile

from build_pipe_room_transition import (
    FADE_BEATS,
    FADE_SECONDS,
    LMMS_TICKS_PER_BEAT,
    OUTPUT,
    PIPE_MIDI,
    TRANSITION_BEAT,
    make_midi_track,
    parse_midi,
    pipe_fade_velocity,
)
from clean_fourth_floor_midi import chunk, variable_length


BEAT = LMMS_TICKS_PER_BEAT
BASE_PROJECT = OUTPUT / "Pipe_Room_to_Fourth_Floor_transition.mmp"
TARGET = OUTPUT / "Pipe_Room_Fourth_Floor_seamless_cycle.mmp"
RENDER_PROJECT = Path("/tmp/pipe_room_fourth_floor_cycle_render.mmp")
LOOP_AUDIO = OUTPUT / "Pipe_Room_Fourth_Floor_loop.wav"
PREVIEW_AUDIO = OUTPUT / "Pipe_Room_Fourth_Floor_two_pass_preview.wav"
SEAM_AUDIO = OUTPUT / "Pipe_Room_Fourth_Floor_loop_seam_preview.wav"
MIDI_GUIDE = OUTPUT / "Pipe_Room_Fourth_Floor_cycle_note_guide.mid"


def fade_in_velocity(start_tick: int, ppq: int, velocity: int) -> int:
    progress = max(0.0, min(1.0, start_tick / ppq / FADE_BEATS))
    return max(1, round(velocity * math.sin(progress * math.pi / 2)))


def add_automation(fade_track: ET.Element, source: ET.Element,
                   name: str, position: int, start: int, end: int) -> None:
    clip = copy.deepcopy(source)
    clip.set("name", name)
    clip.set("pos", str(position))
    points = clip.findall("time")
    assert len(points) == 2
    for point, value in zip(points, (start, end)):
        point.set("value", str(value))
        point.set("outValue", str(value))
    fade_track.append(clip)


def write_project(path: Path, root: ET.Element) -> None:
    ET.indent(root, space="  ")
    path.write_bytes(b'<?xml version="1.0"?>\n<!DOCTYPE lmms-project>\n'
                     + ET.tostring(root, encoding="utf-8"))


def encode_midi_track(events: list[tuple[int, int, bytes]]) -> bytes:
    events.sort(key=lambda event: (event[0], event[1]))
    payload = bytearray()
    previous = 0
    for tick, _, message in events:
        payload += variable_length(tick - previous) + message
        previous = tick
    payload += b"\x00\xff\x2f\x00"
    return chunk(b"MTrk", payload)


def write_midi_guide(ppq: int, pipe_tracks: list[dict],
                     first_fourth: int, pipe2_start: int,
                     second_fourth: int, loop_end: int,
                     fourth_duration: float) -> None:
    midi_ppq = 480
    markers = [(0, 0, b"\xff\x51\x03" + (612244).to_bytes(3, "big"))]
    for tick, label in ((pipe2_start * 10, b"LOOP_START"),
                        (loop_end * 10, b"LOOP_END")):
        markers.append((tick, 1, b"\xff\x06" + variable_length(len(label)) + label))
    tracks = [encode_midi_track(markers)]
    for index, source in enumerate(pipe_tracks):
        channel = 9 if source["channel"] == 9 else index
        name = ("Pipe Room (1 and 2) - " + source["name"]).encode()
        events = [(0, 0, b"\xff\x03" + variable_length(len(name)) + name),
                  (0, 1, bytes((0xB0 | channel, 0, 128 if channel == 9 else 0))),
                  (0, 2, bytes((0xC0 | channel, source["program"]))) ]
        for start, end, key, velocity in source["notes"]:
            if channel == 9:
                key, velocity = (velocity if key == 56 else key), 70
            pipe1_velocity = pipe_fade_velocity(start, ppq, velocity)
            pipe2_velocity = fade_in_velocity(start, ppq, pipe1_velocity)
            for offset, note_velocity in ((0, pipe1_velocity),
                                          (pipe2_start * 10, pipe2_velocity)):
                note_start = offset + round(start * midi_ppq / ppq)
                note_end = offset + round(end * midi_ppq / ppq)
                events.append((note_start, 4,
                               bytes((0x90 | channel, key, note_velocity))))
                events.append((max(note_start + 1, note_end), 3,
                               bytes((0x80 | channel, key, 0))))
        tracks.append(encode_midi_track(events))

    rows = list(csv.DictReader((OUTPUT / "fourth_floor_current_transcribed_notes.csv").open()))
    for index, name in enumerate(("Bass", "Lower harmony", "Upper harmony", "High melody")):
        channel = index + 4
        title = ("Fourth Floor rough guide - " + name).encode()
        events = [(0, 0, b"\xff\x03" + variable_length(len(title)) + title),
                  (0, 1, bytes((0xC0 | channel, 0)))]
        for row in rows:
            if row["track"] != name:
                continue
            start_seconds = float(row["start_seconds"])
            end_seconds = float(row["end_seconds"])
            velocity = int(row["velocity"])
            fade_in = math.sin(min(1, start_seconds / FADE_SECONDS) * math.pi / 2)
            fade_out_progress = max(0.0, min(1.0,
                (start_seconds - (fourth_duration - FADE_SECONDS)) / FADE_SECONDS))
            fade_out = math.cos(fade_out_progress * math.pi / 2)
            velocity = max(1, round(velocity * fade_in * fade_out))
            for position in (first_fourth, second_fourth):
                note_start = position * 10 + round(start_seconds * 784)
                note_end = position * 10 + round(end_seconds * 784)
                key = int(row["pitch_midi"])
                events.append((note_start, 4,
                               bytes((0x90 | channel, key, velocity))))
                events.append((max(note_start + 1, note_end), 3,
                               bytes((0x80 | channel, key, 0))))
        tracks.append(encode_midi_track(events))
    MIDI_GUIDE.write_bytes(b"MThd" + struct.pack(">IHHH", 6, 1, len(tracks), midi_ppq)
                           + b"".join(tracks))


def main() -> None:
    root = ET.parse(BASE_PROJECT).getroot()
    tracks = root.findall("./song/trackcontainer/track")
    pipe_tracks = [t for t in tracks if t.get("name", "").startswith("Pipe Room —")]
    sample_track = next(t for t in tracks if t.get("name", "").startswith("Fourth Floor —"))
    fade_track = next(t for t in tracks if t.get("name") == "Pipe Room fade out")
    guide_tracks = [t for t in tracks if t.get("name", "").startswith("Fourth Floor guide —")]
    assert len(pipe_tracks) == 4 and len(guide_tracks) == 4

    source = OUTPUT / "fourth_floor_current.wav"
    with warnings.catch_warnings():
        warnings.simplefilter("ignore", wavfile.WavFileWarning)
        sample_rate, frames = wavfile.read(source)
    fade_frames = round(FADE_SECONDS * sample_rate)
    envelope = np.ones(len(frames), dtype=np.float32)
    envelope[:fade_frames] *= np.sin(np.linspace(0, math.pi / 2, fade_frames))
    envelope[-fade_frames:] *= np.cos(np.linspace(0, math.pi / 2, fade_frames))
    shaped = np.rint(frames.astype(np.float32) * envelope[:, None]).astype(frames.dtype)
    shaped_audio = OUTPUT / "fourth_floor_current_loop_crossfade.wav"
    wavfile.write(shaped_audio, sample_rate, shaped)

    audio_ticks = round(len(frames) / sample_rate * 98 * BEAT / 60)
    first_fourth = TRANSITION_BEAT * BEAT
    pipe2_start = first_fourth + audio_ticks - FADE_BEATS * BEAT
    reused_ending = pipe2_start + TRANSITION_BEAT * BEAT
    second_fourth = reused_ending
    loop_end = second_fourth + audio_ticks - FADE_BEATS * BEAT

    first_sample = sample_track.find("sampletco")
    assert first_sample is not None
    first_sample.set("src", str(shaped_audio))
    second_sample = copy.deepcopy(first_sample)
    second_sample.set("pos", str(second_fourth))
    sample_track.append(second_sample)

    fade_source = fade_track.find("automationclip")
    assert fade_source is not None
    add_automation(fade_track, fade_source, "Pipe Room (2) fade in",
                   pipe2_start, 0, 400)
    add_automation(fade_track, fade_source, "Pipe Room (1) ending fade out",
                   reused_ending, 400, 0)

    ppq, midi_tracks = parse_midi(PIPE_MIDI)
    ending_tick = TRANSITION_BEAT * ppq
    for target_track, midi in zip(pipe_tracks, midi_tracks):
        first_clip = target_track.find("midiclip")
        assert first_clip is not None
        first_clip.set("name", "Pipe Room (1)")
        main_notes = []
        ending_notes = []
        for start, end, key, velocity in midi["notes"]:
            if midi["channel"] == 9:
                key, velocity = (velocity if key == 56 else key), 35
            if start < ending_tick:
                main_notes.append((start, end, key,
                                   fade_in_velocity(start, ppq, velocity)))
            else:
                ending_notes.append((start - ending_tick, end - ending_tick,
                                     key, pipe_fade_velocity(start, ppq, velocity)))
        main_clip = make_midi_track(target_track, "Pipe Room (2)", midi["program"],
                                    main_notes, ppq, position=pipe2_start,
                                    bank=128 if midi["channel"] == 9 else 0,
                                    boost=True).find("midiclip")
        ending_clip = make_midi_track(target_track, "Pipe Room (1) ending",
                                      midi["program"], ending_notes, ppq,
                                      position=reused_ending,
                                      bank=128 if midi["channel"] == 9 else 0,
                                      boost=True).find("midiclip")
        assert main_clip is not None and ending_clip is not None
        target_track.append(main_clip)
        target_track.append(ending_clip)

    for guide_track in guide_tracks:
        first_clip = guide_track.find("midiclip")
        assert first_clip is not None
        for note in first_clip.findall("note"):
            note_start = int(note.get("pos", "0"))
            fade_out_start = audio_ticks - FADE_BEATS * BEAT
            progress = max(0.0, min(1.0,
                (note_start - fade_out_start) / (FADE_BEATS * BEAT)))
            velocity = int(note.get("vol", "1"))
            note.set("vol", str(max(1, round(velocity * math.cos(progress * math.pi / 2)))))
        second_clip = copy.deepcopy(first_clip)
        second_clip.set("pos", str(second_fourth))
        second_clip.set("name", first_clip.get("name", "Fourth Floor guide") + " (2)")
        guide_track.append(second_clip)

    timeline = root.find("./song/timeline")
    assert timeline is not None
    timeline.set("lp0pos", str(pipe2_start))
    timeline.set("lp1pos", str(loop_end))
    timeline.set("lpstate", "1")
    write_project(TARGET, root)
    timeline.set("lpstate", "0")
    write_project(RENDER_PROJECT, root)
    write_midi_guide(ppq, midi_tracks, first_fourth, pipe2_start,
                     second_fourth, loop_end, len(frames) / sample_rate)
    render_env = os.environ.copy()
    render_env["QT_QPA_PLATFORM"] = "offscreen"
    subprocess.run(["lmms", "render", str(RENDER_PROJECT), "-o",
                    str(PREVIEW_AUDIO), "-s", str(sample_rate)],
                   check=True, stdout=subprocess.DEVNULL,
                   stderr=subprocess.DEVNULL, env=render_env)
    RENDER_PROJECT.unlink()
    _, rendered = wavfile.read(PREVIEW_AUDIO)
    loop_start_frame = round(pipe2_start * 60 / 98 / BEAT * sample_rate)
    loop_end_frame = round(loop_end * 60 / 98 / BEAT * sample_rate)
    loop = rendered[loop_start_frame:loop_end_frame]
    wavfile.write(LOOP_AUDIO, sample_rate, loop)
    seam_frames = round(5 * sample_rate)
    wavfile.write(SEAM_AUDIO, sample_rate,
                  np.concatenate((loop[-seam_frames:], loop[:seam_frames])))
    print(f"Created {TARGET}")
    print(f"First Fourth Floor at tick {first_fourth}")
    print(f"Pipe Room (2) / loop start at tick {pipe2_start}")
    print(f"Reused Pipe Room (1) ending / second Fourth Floor at tick {second_fourth}")
    print(f"Loop end at tick {loop_end} ({(loop_end-pipe2_start)*60/98/BEAT:.3f} seconds)")
    print(f"Rendered Fourth Floor source: {shaped_audio}")
    print(f"MIDI-only rough guide: {MIDI_GUIDE}")
    print(f"Loopable WAV: {LOOP_AUDIO}")


if __name__ == "__main__":
    main()
