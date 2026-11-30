#!/usr/bin/env python3
"""Build an SF2 from the extracted US SM64 AIFF samples and sound-bank JSON."""

import argparse
import json
import math
import re
import struct
from pathlib import Path


def chunk(tag, data):
    return tag.encode("ascii") + struct.pack("<I", len(data)) + data + (b"\0" if len(data) & 1 else b"")


def list_chunk(tag, *children):
    return chunk("LIST", tag.encode("ascii") + b"".join(children))


def name20(value):
    return value.encode("ascii", "replace")[:20].ljust(20, b"\0")


def conditional(value):
    while isinstance(value, dict) and "ifdef" in value and "else" in value:
        value = value["else"]  # US release
    return value


def root_note(sample_name):
    match = re.search(r"_([A-G])([#b]?)(-?\d+)$", sample_name)
    if not match:
        return 60
    semitone = {"C": 0, "D": 2, "E": 4, "F": 5, "G": 7, "A": 9, "B": 11}[match[1]]
    semitone += {"#": 1, "b": -1, "": 0}[match[2]]
    return max(0, min(127, 12 * (int(match[3]) + 1) + semitone))


def aiff_data(path):
    raw = path.read_bytes()
    if raw[:4] != b"FORM" or raw[8:12] != b"AIFF":
        raise ValueError(f"Not AIFF: {path}")
    chunks = {}
    pos = 12
    while pos + 8 <= len(raw):
        tag = raw[pos:pos + 4]
        size = struct.unpack_from(">I", raw, pos + 4)[0]
        chunks[tag] = raw[pos + 8:pos + 8 + size]
        pos += 8 + size + (size & 1)
    comm = chunks[b"COMM"]
    channels, frames, bits = struct.unpack_from(">HIH", comm)
    if (channels, bits) != (1, 16):
        raise ValueError(f"Expected mono 16-bit PCM: {path}")
    exponent = struct.unpack_from(">H", comm, 8)[0] & 0x7FFF
    mantissa = struct.unpack_from(">Q", comm, 10)[0]
    rate = round(math.ldexp(mantissa / 2**63, exponent - 16383))
    ssnd = chunks[b"SSND"]
    offset, _ = struct.unpack_from(">II", ssnd)
    pcm_be = ssnd[8 + offset:8 + offset + frames * 2]
    if len(pcm_be) != frames * 2:
        raise ValueError(f"Truncated sample: {path}")
    pcm = bytearray(pcm_be)
    pcm[0::2], pcm[1::2] = pcm_be[1::2], pcm_be[0::2]
    loop = None
    if b"MARK" in chunks and b"INST" in chunks:
        marker = chunks[b"MARK"]
        markers = {}
        count = struct.unpack_from(">H", marker)[0]
        cursor = 2
        for _ in range(count):
            marker_id, point = struct.unpack_from(">HI", marker, cursor)
            cursor += 6
            label_length = marker[cursor]
            cursor += 1 + label_length
            if (1 + label_length) & 1:
                cursor += 1
            markers[marker_id] = point
        sustain_mode, begin_id, end_id = struct.unpack_from(">HHH", chunks[b"INST"], 8)
        if sustain_mode and begin_id in markers and end_id in markers:
            start, end = markers[begin_id], markers[end_id]
            if 0 <= start < end <= frames:
                loop = (start, end)
    return bytes(pcm), frames, rate, loop


def generator(oper, amount):
    return struct.pack("<HH", oper, amount & 0xFFFF)


def cents(value):
    return max(-32768, min(32767, round(value)))


def build(source, output):
    banks = sorted((source / "sound_banks").glob("*.json"))
    sample_pcm = bytearray()
    sample_headers = bytearray()
    sample_ids = {}
    sample_loops = {}
    presets = []
    instruments = []
    preset_bags = []
    preset_gens = []
    instrument_bags = []
    instrument_gens = []
    def sample_id(bank_dir, filename):
        key = (bank_dir, filename)
        if key in sample_ids:
            return sample_ids[key]
        path = source / "samples" / bank_dir / (filename + ".aiff")
        pcm, frames, rate, loop = aiff_data(path)
        start = len(sample_pcm) // 2
        sample_pcm.extend(pcm)
        sample_pcm.extend(b"\0" * (46 * 2))
        end = start + frames
        loop_start, loop_end = (start + loop[0], start + loop[1]) if loop else (start, end)
        index = len(sample_ids)
        sample_ids[key] = index
        sample_loops[index] = loop is not None
        sample_headers.extend(struct.pack("<20sIIIIIBbHH", name20(filename), start, end,
            loop_start, loop_end, rate, root_note(filename), 0, 0, 1))
        return index

    def add_instrument(label, zones, bank_dir):
        instrument_index = len(instruments)
        instruments.append((label, len(instrument_bags)))
        for low, high, spec, release, fixed_key in zones:
            spec = conditional(spec)
            if isinstance(spec, dict):
                filename = conditional(spec["sample"])
                tuning = float(spec.get("tuning", 1.0))
            else:
                filename, tuning = spec, 1.0
            if tuning <= 0:
                raise ValueError(f"Invalid tuning for {filename}")
            sid = sample_id(bank_dir, filename)
            instrument_bags.append(len(instrument_gens))
            instrument_gens.append(generator(43, low | (high << 8)))  # keyRange
            if fixed_key is not None:
                # SM64's percussion array is indexed by note; its tuning is
                # the playback ratio for that one note.
                root = fixed_key - 12 * math.log2(tuning)
            elif isinstance(spec, dict) and "tuning" in spec:
                root = 60 - 12 * math.log2(tuning)
            else:
                root = root_note(filename)
            rounded = max(0, min(127, round(root)))
            instrument_gens.append(generator(58, rounded))  # overridingRootKey
            instrument_gens.append(generator(52, cents((rounded - root) * 100)))  # fineTune
            if release:
                release_seconds = max(0.08, min(2.0, 30.0 / release))
                instrument_gens.append(generator(38, cents(1200 * math.log2(release_seconds))))
            if sample_loops[sid]:
                instrument_gens.append(generator(54, 1))  # continuous loop
            instrument_gens.append(generator(53, sid))  # sampleID must be last
        return instrument_index

    def add_preset(label, program, bank, instrument_index):
        presets.append((label, program, bank, len(preset_bags)))
        preset_bags.append(len(preset_gens))
        preset_gens.append(generator(41, instrument_index))

    for path in banks:
        bank_number = int(path.stem[:2], 16)
        data = json.loads(path.read_text())
        bank_dir = conditional(data["sample_bank"])
        for program, item in enumerate(data["instrument_list"]):
            if item is None:
                continue
            entry = conditional(data["instruments"][item])
            zones = []
            if "sound_lo" in entry:
                zones.append((0, int(entry["normal_range_lo"]) - 1,
                    entry["sound_lo"], int(entry["release_rate"]), None))
            low = int(entry.get("normal_range_lo", 0))
            high = int(entry.get("normal_range_hi", 127))
            zones.append((low, high, entry["sound"], int(entry["release_rate"]), None))
            if "sound_hi" in entry:
                zones.append((high + 1, 127, entry["sound_hi"], int(entry["release_rate"]), None))
            zones = [(lo, hi, spec, rel, key) for lo, hi, spec, rel, key in zones if lo <= hi]
            sample_name = conditional(entry["sound"])
            if isinstance(sample_name, dict):
                sample_name = conditional(sample_name["sample"])
            display = re.sub(r"^[0-9A-Fa-f]+_", "", sample_name).replace("_", " ")
            label = f"{bank_number:02X} {program:02d} {display}"[:20]
            inst_index = add_instrument(label, zones, bank_dir)
            add_preset(label, program, bank_number, inst_index)
        percussion = data["instruments"].get("percussion")
        if isinstance(percussion, list):
            zones = [(key, key, hit["sound"], int(hit["release_rate"]), key)
                for key, hit in enumerate(percussion) if hit is not None]
            inst_index = add_instrument(f"{bank_number:02X} Percussion", zones, bank_dir)
            add_preset(f"{bank_number:02X} Percussion", bank_number, 128, inst_index)

    phdr = bytearray()
    for name, program, bank, bag_index in presets:
        phdr.extend(struct.pack("<20sHHHIII", name20(name), program, bank, bag_index, 0, 0, 0))
    phdr.extend(struct.pack("<20sHHHIII", name20("EOP"), 0, 0, len(preset_bags), 0, 0, 0))
    inst = bytearray()
    for name, bag_index in instruments:
        inst.extend(struct.pack("<20sH", name20(name), bag_index))
    inst.extend(struct.pack("<20sH", name20("EOI"), len(instrument_bags)))
    pbag = b"".join(struct.pack("<HH", index, 0) for index in preset_bags)
    pbag += struct.pack("<HH", len(preset_gens), 0)
    ibag = b"".join(struct.pack("<HH", index, 0) for index in instrument_bags)
    ibag += struct.pack("<HH", len(instrument_gens), 0)
    sample_headers.extend(struct.pack("<20sIIIIIBbHH", name20("EOS"), len(sample_pcm) // 2,
        len(sample_pcm) // 2, len(sample_pcm) // 2, len(sample_pcm) // 2, 44100, 0, 0, 0, 1))
    info = list_chunk("INFO", chunk("ifil", struct.pack("<HH", 2, 1)),
        chunk("INAM", b"Super Mario 64 US\0"),
        chunk("ISFT", b"SuperGodot64 SF2 builder\0\0"))
    sdta = list_chunk("sdta", chunk("smpl", bytes(sample_pcm)))
    pdta = list_chunk("pdta", chunk("phdr", bytes(phdr)), chunk("pbag", pbag),
        chunk("pmod", b"\0" * 10), chunk("pgen", b"".join(preset_gens) + b"\0" * 4),
        chunk("inst", bytes(inst)), chunk("ibag", ibag), chunk("imod", b"\0" * 10),
        chunk("igen", b"".join(instrument_gens) + b"\0" * 4),
        chunk("shdr", bytes(sample_headers)))
    content = b"sfbk" + info + sdta + pdta
    output.parent.mkdir(parents=True, exist_ok=True)
    output.write_bytes(chunk("RIFF", content))
    print(f"{output}: {len(presets)} presets, {len(sample_ids)} samples, {len(sample_pcm) // 2} sample frames")


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("--source", type=Path, required=True, help="Path to the SM64 sound source directory")
    parser.add_argument("--output", type=Path, default=Path("SM64.sf2"))
    arguments = parser.parse_args()
    build(arguments.source, arguments.output)
