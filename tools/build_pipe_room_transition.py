"""Build an editable LMMS transition from SMG2 Pipe Room to Fourth Floor.

Pipe Room remains MIDI. The Fourth Floor WAV supplies the accurate sound; the
audio-transcribed note tracks are included muted as editing guides.
"""

from __future__ import annotations

import copy
import csv
import math
from pathlib import Path
import struct
import warnings
import xml.etree.ElementTree as ET
import zlib

import numpy as np
from scipy.io import wavfile

from clean_fourth_floor_midi import chunk, variable_length


ROOT = Path(__file__).resolve().parents[1]
OUTPUT = ROOT / "assets/audio/render96_fourth_floor"
PIPE_MIDI = Path.home() / "Downloads/SMG2 Pipe Room.mid"
TEMPLATE = Path.home() / "Documents/lmms/projects/LIBSM64_SEQ_CHARACTER_SELECT.mmpz"
SF2_TEMPLATE = Path.home() / "Documents/lmms/projects/LIBSM64_UNUSED_SEQ_FIRE_FLOWER.mmpz"
SF2 = Path.home() / "Documents/lmms/samples/soundfonts/SM64SF V2.sf2"
LMMS_TICKS_PER_BEAT = 48
TRANSITION_BEAT = 38
FADE_BEATS = 4
PIPE_END_BEAT = TRANSITION_BEAT + FADE_BEATS
FADE_SECONDS = FADE_BEATS * 60 / 98


def pipe_fade_velocity(start_tick: int, ppq: int, velocity: int) -> int:
    progress = max(0.0, min(1.0, (start_tick / ppq - TRANSITION_BEAT) / FADE_BEATS))
    return max(1, round(velocity * math.cos(progress * math.pi / 2)))


def fourth_fade_velocity(start_seconds: float, velocity: int) -> int:
    progress = max(0.0, min(1.0, start_seconds / FADE_SECONDS))
    return max(1, round(velocity * math.sin(progress * math.pi / 2)))


def vlq(data: bytes, position: int) -> tuple[int, int]:
    value = 0
    while True:
        byte = data[position]
        position += 1
        value = (value << 7) | (byte & 0x7F)
        if byte < 0x80:
            return value, position


def parse_midi(path: Path) -> tuple[int, list[dict]]:
    data = path.read_bytes()
    if data[:4] != b"MThd":
        raise ValueError(f"Not a MIDI file: {path}")
    head_size, _, track_count, ppq = struct.unpack_from(">IHHH", data, 4)
    position = 8 + head_size
    tracks = []
    for _ in range(track_count):
        if data[position:position + 4] != b"MTrk":
            raise ValueError("Invalid MIDI track")
        size = struct.unpack_from(">I", data, position + 4)[0]
        track_data = data[position + 8:position + 8 + size]
        position += 8 + size
        i = tick = 0
        running = 0
        name = "MIDI track"
        program = 0
        channel = 0
        active: dict[tuple[int, int], list[tuple[int, int]]] = {}
        notes = []
        while i < len(track_data):
            delta, i = vlq(track_data, i)
            tick += delta
            status = track_data[i]
            if status < 0x80:
                status = running
            else:
                i += 1
                running = status
            if status == 0xFF:
                kind = track_data[i]
                i += 1
                length, i = vlq(track_data, i)
                value = track_data[i:i + length]
                i += length
                if kind == 0x03:
                    name = value.decode("latin1")
            elif status in (0xF0, 0xF7):
                length, i = vlq(track_data, i)
                i += length
                running = 0
            else:
                kind = status & 0xF0
                channel = status & 0x0F
                key = track_data[i]
                i += 1
                velocity = None
                if kind not in (0xC0, 0xD0):
                    velocity = track_data[i]
                    i += 1
                if kind == 0xC0:
                    program = key
                elif kind == 0x90 and velocity:
                    active.setdefault((channel, key), []).append((tick, velocity))
                elif kind == 0x80 or (kind == 0x90 and velocity == 0):
                    starts = active.get((channel, key), [])
                    if starts:
                        start, note_velocity = starts.pop(0)
                        notes.append((start, tick, key, note_velocity))
        tracks.append({"name": name, "program": program,
                       "channel": channel, "notes": notes})
    return ppq, tracks


def make_midi_track(template: ET.Element, name: str, program: int,
                    notes: list[tuple[int, int, int, int]], ppq: int,
                    position: int = 0, muted: bool = False,
                    bank: int = 0, boost: bool = False) -> ET.Element:
    track = copy.deepcopy(template)
    track.set("name", name)
    track.set("muted", "1" if muted else "0")
    patch = track.find("./instrumenttrack/instrument/sf2player")
    assert patch is not None
    patch.set("src", str(SF2))
    patch.set("bank", str(bank))
    patch.set("patch", str(program))
    if boost:
        track.find("instrumenttrack").set("vol", "400")
        patch.set("gain", "5")
    for clip in list(track):
        if clip.tag in ("midiclip", "pattern"):
            track.remove(clip)
    clip = ET.SubElement(track, "midiclip", {
        "type": "1", "muted": "0", "steps": "16", "autoresize": "1",
        "name": name, "pos": str(position), "off": "0",
        "len": str(max(192, ((max((end for _, end, _, _ in notes), default=0) * LMMS_TICKS_PER_BEAT // ppq + 191) // 192) * 192)),
    })
    for start, end, key, velocity in sorted(notes):
        scaled_start = round(start * LMMS_TICKS_PER_BEAT / ppq)
        scaled_end = max(scaled_start + 1, round(end * LMMS_TICKS_PER_BEAT / ppq))
        note_volume = round(velocity * 100 / 127 * (1.5 if boost else 1))
        ET.SubElement(clip, "note", {
            "type": "0", "key": str(key), "pos": str(scaled_start),
            "len": str(scaled_end - scaled_start), "vol": str(max(1, min(100, note_volume))),
            "pan": "0",
        })
    return track


def write_note_guide(pipe_tracks: list[dict], pipe_ppq: int,
                     fourth_rows: list[dict]) -> Path:
    """Also provide a standard MIDI medley; Fourth Floor notes stay approximate."""
    ppq = 480
    transition_tick = TRANSITION_BEAT * ppq
    tempo_events = [(0, 0, b"\xff\x51\x03" + (612244).to_bytes(3, "big"))]

    def track_bytes(name: str, channel: int, program: int,
                    notes: list[tuple[int, int, int, int]],
                    bank: int = 0) -> bytes:
        events = [(0, 0, b"\xff\x03" + variable_length(len(name)) + name.encode()),
                  (0, 1, bytes((0xB0 | channel, 0, bank))),
                  (0, 2, bytes((0xC0 | channel, program)))]
        for start, end, key, velocity in notes:
            events.append((start, 4, bytes((0x90 | channel, key, velocity))))
            events.append((max(start + 1, end), 3,
                           bytes((0x80 | channel, key, 0))))
        return encode_track(events)

    def encode_track(events: list[tuple[int, int, bytes]]) -> bytes:
        events.sort(key=lambda event: (event[0], event[1]))
        payload = bytearray()
        previous = 0
        for tick, _, message in events:
            payload += variable_length(tick - previous) + message
            previous = tick
        payload += b"\x00\xff\x2f\x00"
        return chunk(b"MTrk", payload)

    tracks = [encode_track(tempo_events)]
    for i, track in enumerate(pipe_tracks):
        channel = 9 if track["channel"] == 9 else i
        notes = []
        for start, end, key, velocity in track["notes"]:
            if channel == 9:
                key, velocity = (velocity if key == 56 else key), 70
            velocity = pipe_fade_velocity(start, pipe_ppq, velocity)
            notes.append((round(start * ppq / pipe_ppq),
                          round(end * ppq / pipe_ppq), key, velocity))
        tracks.append(track_bytes("Pipe Room - " + track["name"], channel,
                                  track["program"], notes,
                                  bank=128 if channel == 9 else 0))
    for i, name in enumerate(("Bass", "Lower harmony", "Upper harmony", "High melody")):
        channel = i + 4
        notes = []
        for row in fourth_rows:
            if row["track"] != name:
                continue
            # At 98 BPM, 480 MIDI ticks per beat are 784 ticks per second.
            start = transition_tick + round(float(row["start_seconds"]) * 784)
            end = transition_tick + round(float(row["end_seconds"]) * 784)
            notes.append((start, end, int(row["pitch_midi"]),
                          fourth_fade_velocity(float(row["start_seconds"]),
                                               int(row["velocity"]))))
        tracks.append(track_bytes("Fourth Floor rough guide - " + name,
                                  channel, 0, notes))
    target = OUTPUT / "Pipe_Room_to_Fourth_Floor_note_guide.mid"
    target.write_bytes(b"MThd" + struct.pack(">IHHH", 6, 1, len(tracks), ppq)
                       + b"".join(tracks))
    return target


def main() -> None:
    for path in (PIPE_MIDI, TEMPLATE, SF2_TEMPLATE, SF2):
        if not path.is_file():
            raise FileNotFoundError(path)
    project = ET.fromstring(zlib.decompress(TEMPLATE.read_bytes()[4:]))
    sounds = ET.fromstring(zlib.decompress(SF2_TEMPLATE.read_bytes()[4:]))
    sf2_track = next(t for t in sounds.findall("./song/trackcontainer/track")
                     if t.find("./instrumenttrack/instrument/sf2player") is not None)
    container = project.find("./song/trackcontainer")
    assert container is not None
    for child in list(container):
        container.remove(child)
    project.find("head").set("bpm", "98")
    ppq, pipe_tracks = parse_midi(PIPE_MIDI)
    fade_ids = []
    for i, track in enumerate(pipe_tracks):
        # Pipe Room's melodic tracks use GM program numbers; V2 supplies them.
        # The downloaded 2023 Drum Kit MIDI has nearly every drum on key 56,
        # while its velocity bytes are GM drum keys (35 kick, 38 snare, 42/46
        # hi-hats, etc.). Decode those bytes for the V2 percussion bank.
        notes = track["notes"]
        if track["channel"] == 9:
            notes = [(start, end, velocity, 35) if key == 56 else
                     (start, end, key, 35)
                     for start, end, key, velocity in notes]
        notes = [(start, end, key, pipe_fade_velocity(start, ppq, velocity))
                 for start, end, key, velocity in notes]
        pipe_track = make_midi_track(
            sf2_track, "Pipe Room — " + track["name"], track["program"],
            notes, ppq, bank=128 if track["channel"] == 9 else 0,
            boost=True,
        )
        instrument = pipe_track.find("instrumenttrack")
        assert instrument is not None
        instrument.attrib.pop("vol", None)
        fade_id = 910000 + i
        ET.SubElement(instrument, "vol", {"value": "400", "id": str(fade_id)})
        fade_ids.append(fade_id)
        container.append(pipe_track)

    fade_track = ET.SubElement(container, "track", {
        "type": "5", "muted": "0", "name": "Pipe Room fade out",
        "solo": "0", "mutedBeforeSolo": "0",
    })
    ET.SubElement(fade_track, "automationtrack")
    fade_clip = ET.SubElement(fade_track, "automationclip", {
        "autoresize": "1", "mute": "0", "name": "Pipe Room fade out",
        "pos": str(TRANSITION_BEAT * LMMS_TICKS_PER_BEAT),
        "len": str(FADE_BEATS * LMMS_TICKS_PER_BEAT),
        "tens": "1", "off": "0", "prog": "1",
    })
    for pos, value in ((0, 400), (FADE_BEATS * LMMS_TICKS_PER_BEAT, 0)):
        ET.SubElement(fade_clip, "time", {
            "pos": str(pos), "value": str(value), "inTan": "0",
            "outTan": "0", "lockedTan": "0", "outValue": str(value),
        })
    for fade_id in fade_ids:
        ET.SubElement(fade_clip, "object", {"id": str(fade_id)})

    sample = ET.Element("track", {"type": "2", "muted": "0",
                                   "name": "Fourth Floor — original audio",
                                   "solo": "0", "mutedBeforeSolo": "0"})
    ET.SubElement(sample, "sampletrack", {"vol": "100", "pan": "0", "mixch": "0"})
    with warnings.catch_warnings():
        warnings.simplefilter("ignore", wavfile.WavFileWarning)
        frames_per_second, frames = wavfile.read(OUTPUT / "fourth_floor_current.wav")
    duration = len(frames) / frames_per_second
    fade_frames = round(FADE_SECONDS * frames_per_second)
    envelope = np.ones(len(frames), dtype=np.float32)
    envelope[:fade_frames] = np.sin(np.linspace(0, math.pi / 2, fade_frames))
    faded = np.rint(frames.astype(np.float32) * envelope[:, None]).astype(frames.dtype)
    faded_path = OUTPUT / "fourth_floor_current_fade_in.wav"
    wavfile.write(faded_path, frames_per_second, faded)
    clip_ticks = round(duration * 98 * LMMS_TICKS_PER_BEAT / 60)
    ET.SubElement(sample, "sampletco", {
        "len": str(clip_ticks), "pos": str(TRANSITION_BEAT * LMMS_TICKS_PER_BEAT),
        "src": str(faded_path),
        "muted": "0", "sample_rate": str(frames_per_second),
    })
    container.append(sample)

    rows = list(csv.DictReader((OUTPUT / "fourth_floor_current_transcribed_notes.csv").open()))
    for name, low, high in (("Bass", 0, 48), ("Lower harmony", 48, 60),
                             ("Upper harmony", 60, 72), ("High melody", 72, 128)):
        guide = []
        for row in rows:
            if row["track"] != name:
                continue
            # At 98 BPM, 480 MIDI ticks per beat are 784 ticks per second.
            # This keeps guide notes lined up with the un-stretched WAV.
            start = round(float(row["start_seconds"]) * 784)
            end = max(start + 1, round(float(row["end_seconds"]) * 784))
            guide.append((start, end, int(row["pitch_midi"]),
                          fourth_fade_velocity(float(row["start_seconds"]),
                                               int(row["velocity"]))))
        container.append(make_midi_track(
            sf2_track, "Fourth Floor guide — " + name, 0, guide, 480,
            position=TRANSITION_BEAT * LMMS_TICKS_PER_BEAT, muted=True,
        ))

    note_guide = write_note_guide(pipe_tracks, ppq, rows)

    target = OUTPUT / "Pipe_Room_to_Fourth_Floor_transition.mmp"
    ET.indent(project, space="  ")
    xml = ET.tostring(project, encoding="utf-8")
    target.write_bytes(b'<?xml version="1.0"?>\n<!DOCTYPE lmms-project>\n' + xml)
    print(f"Created {target}")
    print(f"Pipe Room: {sum(len(t['notes']) for t in pipe_tracks)} MIDI notes")
    print(f"Fourth Floor begins at beat {TRANSITION_BEAT}; crossfade ends at beat {PIPE_END_BEAT}")
    print(f"Fourth Floor audio is {duration:.2f} seconds long")
    print(f"Fourth Floor MIDI guide: {len(rows)} notes on muted tracks")
    print(f"MIDI-only rough guide: {note_guide}")


if __name__ == "__main__":
    main()
