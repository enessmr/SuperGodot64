#!/usr/bin/env python3
"""Embed Purple Coins and Metal Cap Purple Comet M64 sequences in LibSM64."""

import argparse
from concurrent.futures import ThreadPoolExecutor
import importlib.util
import os
from pathlib import Path
import shutil
import subprocess
import sys
import re

from wing_cap_loop import prepare_wing_loop


ROOT = Path(__file__).resolve().parents[2]
DEFAULT_SEQUENCE = Path(__file__).with_name("sequences") / "purple_coins.m64"
DEFAULT_METAL_SEQUENCE = Path(__file__).with_name("sequences") / "metal_cap_purple_comet.m64"
DEFAULT_WING_SEQUENCE = Path(__file__).with_name("sequences") / "wing_cap_purple_comet.m64"
METAL_LOOP_START_TICKS = 384  # MIDI tick 1536 at 192 PPQ; first melody downbeat
METAL_TRACK_END_TICKS = 3456
DEFAULT_NATIVE = ROOT / ".godot/native_build/libsm64-godot/extension/libsm64"
DESTINATION = ROOT / "addons/libsm64_godot/extension/bin/libsm64.so"


def render_source(data: bytes) -> str:
    # The M64 programs are GM presets from the LMMS SM64SF soundfont. These
    # channel-specific substitutions select comparable runtime ROM instruments.
    channels = [
        (0, 0, 38, 0, 1),    # Synth Bass 1 -> sine bass, ROM bank 0x11
        (5, 0, 0, 1, 4),     # Grand Piano -> grand piano, bank 0x25
        (6, 0, 48, 1, 10),  # Strings 1 -> strings, bank 0x25
        (7, 0, 39, 0, 1),   # Synth Bass 2 -> sine bass, bank 0x11
        (8, 0, 90, 2, 1),   # Pad 3 -> brass, bank 0x19
        (9, 1, 0, 1, 127),  # General Percussion -> drums, bank 0x25
        (10, 0, 87, 4, 1),  # Fretless Bass -> acoustic bass, bank 0x17
        (11, 0, 49, 1, 10), # Strings 2 -> strings, bank 0x25
        (12, 0, 40, 1, 10), # Violin -> strings, bank 0x25
        (13, 0, 57, 3, 1),  # Trombone -> trombone, bank 0x1A
        (14, 0, 53, 2, 0),  # Voice Oohs -> boys choir, bank 0x19
        (15, 0, 17, 2, 0),  # Track 16: Voice Oohs -> boys choir, bank 0x19
    ]
    patches = []
    for channel, old_bank, old_program, new_bank, new_program in channels:
        marker = bytes((0xC6, old_bank, 0xC1, old_program))
        positions = [i for i in range(min(len(data), 0x140) - 3)
                     if data[i:i + 4] == marker]
        if len(positions) != 1:
            raise ValueError(f"M64 channel {channel}: expected one bank/program command, found {len(positions)}")
        patches.append((positions[0] + 1, new_bank, new_program))
    rows = [", ".join(f"0x{byte:02x}" for byte in data[index:index + 16])
            for index in range(0, len(data), 16)]
    body = ",\n    ".join(rows)
    patch_rows = ",\n    ".join(f"{{{offset}, {bank}, {program}}}" for offset, bank, program in patches)
    return (
        '/* Generated from the selected M64. Contains sequence commands and instrument IDs only. */\n'
        '#include "libsm64.h"\n#include <string.h>\n\n'
        'static const uint8_t embedded_sequence[] = {\n    ' + body + '\n};\n\n'
        'SM64_LIB_FN const uint8_t *sm64_get_embedded_sequence(size_t *size) {\n'
        '    if (size != NULL) *size = sizeof(embedded_sequence);\n'
        '    return embedded_sequence;\n'
        '}\n\n'
        'static uint8_t playback_sequence[sizeof(embedded_sequence)];\n'
        'static const struct { size_t offset; uint8_t bank, program; } instrument_patches[] = {\n'
        '    ' + patch_rows + '\n};\n\n'
        'SM64_LIB_FN const uint8_t *sm64_get_purple_comet_playback_sequence(size_t *size) {\n'
        '    memcpy(playback_sequence, embedded_sequence, sizeof(embedded_sequence));\n'
        '    for (size_t i = 0; i < sizeof(instrument_patches) / sizeof(instrument_patches[0]); i++) {\n'
        '        playback_sequence[instrument_patches[i].offset] = instrument_patches[i].bank;\n'
        '        playback_sequence[instrument_patches[i].offset + 2] = instrument_patches[i].program;\n'
        '    }\n'
        '    if (size != NULL) *size = sizeof(playback_sequence);\n'
        '    return playback_sequence;\n'
        '}\n'
    )


def prepare_metal_loop(source: bytes) -> tuple[bytes, dict[int, int]]:
    """Keep the 384-tick intro once, then repeat only the melody section."""
    data = bytearray(source)
    volume = data.find(bytes((0xDB, 0x58)), 0, 0x40)
    jump = data.find(bytes((0xFB, 0, 7)), 0, 0x40)
    if volume < 0 or jump < 0 or data[jump - 3:jump] != bytes((0xFD, 0x8D, 0x80)):
        raise ValueError("Unexpected Metal Cap sequence header")
    data[volume + 1] = 127
    loop_offset = len(data)
    data[jump + 1:jump + 3] = loop_offset.to_bytes(2, "big")
    headers = {}
    for index in range(7, jump, 3):
        if source[index] >> 4 != 9:
            break
        headers[source[index] & 15] = int.from_bytes(source[index + 1:index + 3], "big")
    if set(headers) != set(range(2, 14)):
        raise ValueError(f"Unexpected Metal Cap channels: {sorted(headers)}")
    melodic_channels = (2, 3, 4, 5, 9, 11, 13)
    intro_only = set(headers) - set(melodic_channels)
    disable_mask = sum(1 << channel for channel in intro_only)
    data.extend((0xD6, disable_mask >> 8, disable_mask & 255))
    channel_pointers = {}
    for channel in melodic_channels:
        data.extend((0x90 | channel, 0, 0))
        channel_pointers[channel] = len(data) - 2
    data.extend((0xDB, 127, 0xFD, 0x8C, 0, 0xFB))
    data.extend(loop_offset.to_bytes(2, "big"))
    extra_program_positions = {}
    layer_references = []
    for channel in melodic_channels:
        header = headers[channel]
        header_end = source.index(0xFF, header) + 1
        clone = bytearray(source[header:header_end])
        if clone[-4:] != bytes((0xFD, 0x8D, 0x80, 0xFF)):
            raise ValueError(f"Unexpected channel {channel} header length")
        loop_ticks = METAL_TRACK_END_TICKS - METAL_LOOP_START_TICKS
        clone[-3:-1] = bytes((0x80 | (loop_ticks >> 8), loop_ticks & 255))
        clone_offset = len(data)
        data.extend(clone)
        data[channel_pointers[channel]:channel_pointers[channel] + 2] = clone_offset.to_bytes(2, "big")
        marker = data.find(bytes((0xC6,)), clone_offset, clone_offset + len(clone))
        if marker < 0 or data[marker + 2] != 0xC1:
            raise ValueError(f"Missing channel {channel} program in loop header")
        extra_program_positions[channel] = marker + 1
        i = clone_offset + 1  # skip shortoff
        while data[i] in (0x90, 0x91):
            layer_references.append((channel, i + 1, int.from_bytes(data[i + 1:i + 3], "big")))
            i += 3
    for channel, pointer, layer in layer_references:
        if channel == 5:
            if source[layer:layer + 3] != bytes((0xC2, 0, 0xC0)):
                raise ValueError(f"Unexpected initial delay in channel {channel}")
            remaining_delay = 516 - METAL_LOOP_START_TICKS
            encoded_delay = bytes((0x80 | (remaining_delay >> 8), remaining_delay & 255))
            wrapper = bytes((0xC2, 0, 0xC0)) + encoded_delay + bytes((0xFB,)) + (layer + 5).to_bytes(2, "big")
            new_layer = len(data)
            data.extend(wrapper)
        else:
            if source[layer] != 0xFC:
                raise ValueError(f"Expected initial 384-tick call in channel {channel}")
            new_layer = layer + 3
        data[pointer:pointer + 2] = new_layer.to_bytes(2, "big")
    return bytes(data), extra_program_positions


def render_metal_source(source: bytes) -> str:
    data, extra_program_positions = prepare_metal_loop(source)
    # Bank indices follow the extra bank set installed below. Channel 5 uses
    # the terrain bank's actual metal-step sample, including sequence pitch.
    channels = [
        (2, 0, 4, 1, 3),    # Electric piano -> crystal Rhodes
        (3, 0, 33, 4, 1),   # Fingered bass -> acoustic bass
        (4, 0, 84, 2, 1),   # Charang -> brass
        (5, 0, 7, 6, 7),    # Metal step -> terrain bank 0x01, program 7
        (6, 0, 5, 1, 3),    # Electric piano -> crystal Rhodes
        (7, 0, 2, 1, 4),    # Electric grand -> grand piano
        (8, 0, 3, 1, 4),    # Honky-tonk -> grand piano
        (9, 1, 0, 1, 127),  # General percussion
        (10, 0, 29, 1, 2),  # Overdriven guitar -> Les Paul guitar
        (11, 0, 60, 3, 2),  # French horn
        (12, 0, 39, 0, 1),  # Synth bass -> sine bass
        (13, 0, 105, 5, 0), # Banjo
    ]
    patches = []
    for channel, old_bank, old_program, new_bank, new_program in channels:
        marker = bytes((0xC6, old_bank, 0xC1, old_program))
        positions = [i for i in range(min(len(data), 0x140) - 3)
                     if data[i:i + 4] == marker]
        if len(positions) != 1:
            raise ValueError(f"Metal sequence channel {channel}: expected one bank/program command, found {len(positions)}")
        patches.append((positions[0] + 1, new_bank, new_program))
        if channel in extra_program_positions:
            patches.append((extra_program_positions[channel], new_bank, new_program))
    rows = [", ".join(f"0x{byte:02x}" for byte in data[index:index + 16])
            for index in range(0, len(data), 16)]
    patch_rows = ",\n    ".join(f"{{{offset}, {bank}, {program}}}" for offset, bank, program in patches)
    return (
        '\n/* Metal Cap Purple Comet, generated from the supplied M64. */\n'
        'static const uint8_t metal_sequence[] = {\n    '
        + ",\n    ".join(rows) + '\n};\n'
        'static uint8_t metal_playback_sequence[sizeof(metal_sequence)];\n'
        'static const struct { size_t offset; uint8_t bank, program; } metal_instrument_patches[] = {\n    '
        + patch_rows + '\n};\n'
        'SM64_LIB_FN const uint8_t *sm64_get_metal_cap_purple_comet_sequence(size_t *size) {\n'
        '    memcpy(metal_playback_sequence, metal_sequence, sizeof(metal_sequence));\n'
        '    for (size_t i = 0; i < sizeof(metal_instrument_patches) / sizeof(metal_instrument_patches[0]); i++) {\n'
        '        metal_playback_sequence[metal_instrument_patches[i].offset] = metal_instrument_patches[i].bank;\n'
        '        metal_playback_sequence[metal_instrument_patches[i].offset + 2] = metal_instrument_patches[i].program;\n'
        '    }\n'
        '    if (size != NULL) *size = sizeof(metal_playback_sequence);\n'
        '    return metal_playback_sequence;\n'
        '}\n'
    )



def render_wing_source(data: bytes) -> str:
    data, extra_program_positions = prepare_wing_loop(data)
    # SEQ64 exports GM program numbers. Match the actual SM64SF V2 samples
    # to instruments already present in the user's SM64 ROM banks.
    # Bank-set indices: 0=0x11, 1=0x1A, 2=0x19, 3=0x0F, 4=0x0D, 5=0x18, 6=0x0C.
    channels = [
        (2, 0, 53, 0, 7),    # SynthVoice -> percussive synth
        (3, 0, 60, 1, 2),    # French Horn
        (4, 0, 40, 2, 2),    # Violin -> strings
        (5, 0, 57, 1, 2),    # SF2 trombone preset uses French Horn sample
        (6, 0, 107, 3, 3),   # Pungi -> sitar 2
        (7, 0, 46, 4, 5),    # Alternate piano -> bright piano
        (8, 0, 11, 7, 0),    # 8-Bit Sine -> music box
        (9, 1, 0, 0, 127),   # Drums
        (10, 0, 39, 5, 1),   # Synth bass -> sawtooth synth
        (11, 0, 32, 4, 6),   # Acoustic bass
        (12, 0, 48, 2, 2),   # Strings
    ]
    patches = []
    for channel, old_bank, old_program, bank, program in channels:
        marker = bytes((0xC6, old_bank, 0xC1, old_program))
        positions = [i for i in range(min(len(data), 0x140) - 3)
                     if data[i:i + 4] == marker]
        if len(positions) != 1:
            raise ValueError(f"Wing sequence channel {channel}: expected one bank/program command, found {len(positions)}")
        patches.append((positions[0] + 1, bank, program))
        patches.append((extra_program_positions[channel], bank, program))
    body = ",\n    ".join(", ".join(f"0x{byte:02x}" for byte in data[i:i + 16])
                             for i in range(0, len(data), 16))
    patch_rows = ",\n    ".join(f"{{{offset}, {bank}, {program}}}" for offset, bank, program in patches)
    return (
        '\n/* Wing Cap Purple Comet, converted from the supplied MIDI with SEQ64. */\n'
        'static const uint8_t wing_sequence[] = {\n    ' + body + '\n};\n'
        'static uint8_t wing_playback_sequence[sizeof(wing_sequence)];\n'
        'static const struct { size_t offset; uint8_t bank, program; } wing_instrument_patches[] = {\n'
        '    ' + patch_rows + '\n};\n'
        'SM64_LIB_FN const uint8_t *sm64_get_wing_cap_purple_comet_sequence(size_t *size) {\n'
        '    memcpy(wing_playback_sequence, wing_sequence, sizeof(wing_sequence));\n'
        '    for (size_t i = 0; i < sizeof(wing_instrument_patches) / sizeof(wing_instrument_patches[0]); i++) {\n'
        '        wing_playback_sequence[wing_instrument_patches[i].offset] = wing_instrument_patches[i].bank;\n'
        '        wing_playback_sequence[wing_instrument_patches[i].offset + 2] = wing_instrument_patches[i].program;\n'
        '    }\n'
        '    if (size != NULL) *size = sizeof(wing_playback_sequence);\n'
        '    return wing_playback_sequence;\n}\n'
    )


def install_wing_sequence(native: Path, binding: Path) -> None:
    header = native / "src/libsm64.h"
    declaration = "extern SM64_LIB_FN const uint8_t *sm64_get_wing_cap_purple_comet_sequence(size_t *size);"
    replace_once(header, "#ifdef __cplusplus\n}\n#endif", declaration + "\n\n#ifdef __cplusplus\n}\n#endif")
    replace_once(native / "src/decomp/include/seq_ids.h",
                 "    SEQ_METAL_CAP_PURPLE_COMET,       // 0x24\n    SEQ_COUNT",
                 "    SEQ_METAL_CAP_PURPLE_COMET,       // 0x24\n    SEQ_WING_CAP_PURPLE_COMET,        // 0x25\n    SEQ_COUNT")
    replace_once(native / "src/decomp/audio/external.c",
                 "    80,  // SEQ_METAL_CAP_PURPLE_COMET\n};",
                 "    80,  // SEQ_METAL_CAP_PURPLE_COMET\n    80,  // SEQ_WING_CAP_PURPLE_COMET\n};")
    load = native / "src/load_audio_data.c"
    replace_once(load,
                 "    gMusicData->seqArray[SEQ_METAL_CAP_PURPLE_COMET].len = metal_size;",
                 "    gMusicData->seqArray[SEQ_METAL_CAP_PURPLE_COMET].len = metal_size;\n"
                 "    size_t wing_size = 0;\n"
                 "    const uint8_t *wing = sm64_get_wing_cap_purple_comet_sequence(&wing_size);\n"
                 "    gMusicData->seqArray[SEQ_WING_CAP_PURPLE_COMET].offset = (uintptr_t)wing;\n"
                 "    gMusicData->seqArray[SEQ_WING_CAP_PURPLE_COMET].len = wing_size;")
    # One more uint16 bank-set pointer precedes the original payload.
    replace_once(load,
                 "    memmove(gBankSetsData + 0x4A, gBankSetsData + 0x46, 0x5A);\n"
                 "    for (size_t i = 0; i < SEQ_PURPLE_COMET; i++)\n"
                 "        ((uint16_t *)gBankSetsData)[i] += 4;",
                 "    memmove(gBankSetsData + 0x4C, gBankSetsData + 0x46, 0x5A);\n"
                 "    for (size_t i = 0; i < SEQ_PURPLE_COMET; i++)\n"
                 "        ((uint16_t *)gBankSetsData)[i] += 6;")
    replace_once(load, "    gBankSetsData[0xBC] = 0x11;",
                 "    gBankSetsData[0xBC] = 0x11;\n"
                 "    // Wing Cap uses ROM banks with matching SM64SF V2 samples.\n"
                 "    ((uint16_t *)gBankSetsData)[SEQ_WING_CAP_PURPLE_COMET] = 0xBD;\n"
                 "    gBankSetsData[0xBD] = 8;\n"
                 "    gBankSetsData[0xBE] = 0x1C;\n"
                 "    gBankSetsData[0xBF] = 0x0C;\n"
                 "    gBankSetsData[0xC0] = 0x18;\n"
                 "    gBankSetsData[0xC1] = 0x0D;\n"
                 "    gBankSetsData[0xC2] = 0x0F;\n"
                 "    gBankSetsData[0xC3] = 0x19;\n"
                 "    gBankSetsData[0xC4] = 0x1A;\n"
                 "    gBankSetsData[0xC5] = 0x11;")
    replace_once(binding / "extension/src/libsm64.hpp",
                 "\t\tSEQ_METAL_CAP_PURPLE_COMET,       // 0x24\n\t\tSEQ_COUNT",
                 "\t\tSEQ_METAL_CAP_PURPLE_COMET,       // 0x24\n"
                 "\t\tSEQ_WING_CAP_PURPLE_COMET,        // 0x25\n\t\tSEQ_COUNT")
    replace_once(binding / "extension/src/libsm64.cpp",
                 "\tBIND_ENUM_CONSTANT(SEQ_METAL_CAP_PURPLE_COMET);\n\tBIND_ENUM_CONSTANT(SEQ_COUNT);",
                 "\tBIND_ENUM_CONSTANT(SEQ_METAL_CAP_PURPLE_COMET);\n"
                 "\tBIND_ENUM_CONSTANT(SEQ_WING_CAP_PURPLE_COMET);\n\tBIND_ENUM_CONSTANT(SEQ_COUNT);")


def replace_once(path: Path, old: str, new: str) -> None:
    content = path.read_text()
    if new in content:
        return
    if content.count(old) != 1:
        # A later insertion may have extended this block on a prior build.
        if old not in content and new.splitlines()[0] in content:
            return
        raise RuntimeError(f"Cannot locate unique insertion point in {path}")
    path.write_text(content.replace(old, new, 1))


def install_metal_clang_notes(native: Path) -> None:
    path = native / "src/decomp/audio/seqplayer.c"
    source = path.read_text()
    includes = (
        '#include "../../play_sound.h"\n'
        '#include "../include/audio_defines.h"\n'
        '#include "../include/seq_ids.h"\n'
    )
    if includes not in source:
        source = source.replace('#include "../../debug_print.h"\n',
                                '#include "../../debug_print.h"\n' + includes, 1)
    anchor = (
        "    if (layer->stopSomething == TRUE) {\n"
        "        if (layer->note != NULL || layer->continuousNotes) {\n"
        "            seq_channel_layer_note_decay(layer);\n"
        "        }\n"
        "        return;\n"
        "    }\n\n"
        "    cmd = FALSE;"
    )
    existing_hook = (
        "    // Channel 4 contains the source Ocarina notes. Play Mario's ROM\n"
        "    // metal footstep clang at each note onset and suppress the Ocarina.\n"
        "    if (!layer->stopSomething && seqPlayer->seqId == SEQ_METAL_CAP_PURPLE_COMET\n"
        "        && seqChannel == seqPlayer->channels[4]) {\n"
        "        play_sound_with_pitch(SOUND_ACTION_METAL_STEP | SOUND_NO_VOLUME_LOSS\n"
        "                              | SOUND_NO_FREQUENCY_LOSS, gGlobalSoundSource, 1.0f);\n"
        "        layer->stopSomething = TRUE;\n"
        "    }\n\n"
    )
    replacement = existing_hook.replace(
        "    }\n\n",
        "    } else if (!layer->stopSomething && seqPlayer->seqId == SEQ_METAL_CAP_PURPLE_COMET) {\n"
        "        layer->velocitySquare = 64.0f * 64.0f;\n"
        "    }\n\n",
    ) + anchor
    if replacement not in source:
        source = source.replace(existing_hook, "", 1)
        if source.count(anchor) != 1:
            raise RuntimeError("Cannot locate the US sequence layer note hook")
        source = source.replace(anchor, replacement, 1)
    path.write_text(source)
    # US/JP compile a separate copt implementation of the same layer parser.
    path = native / "src/decomp/audio/copt/seq_channel_layer_process_script_copt.inc.c"
    source = path.read_text()
    anchor = (
        "    if (layer->stopSomething == TRUE) {\n"
        "        if (layer->note != NULL || layer->continuousNotes) {\n"
        "            seq_channel_layer_note_decay(layer);\n"
        "        }\n"
        "        return;\n"
        "    }\n\n"
        "    cmdSemitone = FALSE;"
    )
    existing_hook = (
        "    if (!layer->stopSomething && seqPlayer->seqId == SEQ_METAL_CAP_PURPLE_COMET\n"
        "        && seqChannel == seqPlayer->channels[4]) {\n"
        "        play_sound_with_pitch(SOUND_ACTION_METAL_STEP | SOUND_NO_VOLUME_LOSS\n"
        "                              | SOUND_NO_FREQUENCY_LOSS, gGlobalSoundSource, 1.0f);\n"
        "        layer->stopSomething = TRUE;\n"
        "    }\n\n"
    )
    replacement = existing_hook.replace(
        "    }\n\n",
        "    } else if (!layer->stopSomething && seqPlayer->seqId == SEQ_METAL_CAP_PURPLE_COMET) {\n"
        "        layer->velocitySquare = 64.0f * 64.0f;\n"
        "    }\n\n",
    ) + anchor
    if replacement not in source:
        source = source.replace(existing_hook, "", 1)
        if source.count(anchor) != 1:
            raise RuntimeError("Cannot locate the US copt sequence layer note hook")
        source = source.replace(anchor, replacement, 1)
        path.write_text(source)


def install_metal_clang_gain(native: Path) -> None:
    path = native / "src/decomp/audio/external.c"
    old = "    return (volumeRange * intensity * intensity + 1.0f - volumeRange) * gAudioVolume;"
    new = (
        "    // The Ocarina replacement uses this exact flag combination. Boost only\n"
        "    // those music clangs; Mario's ordinary metal footsteps stay at 1x.\n"
        "    const u32 metalFlowerClang = SOUND_ACTION_METAL_STEP | SOUND_NO_VOLUME_LOSS\n"
        "                               | SOUND_NO_FREQUENCY_LOSS;\n"
        "    const u32 soundBits = sSoundBanks[bank][soundIndex].soundBits;\n"
        "    const f32 gain = (soundBits & ~SOUNDARGS_MASK_STATUS)\n"
        "                    == (metalFlowerClang & ~SOUNDARGS_MASK_STATUS) ? 2.0f : 1.0f;\n"
        "    return (volumeRange * intensity * intensity + 1.0f - volumeRange)\n"
        "           * gAudioVolume * gain;"
    )
    replace_once(path, old, new)


def install_wing_music_box_velocity(native: Path) -> None:
    old = (
        "    } else if (!layer->stopSomething && seqPlayer->seqId == SEQ_METAL_CAP_PURPLE_COMET) {\n"
        "        layer->velocitySquare = 64.0f * 64.0f;\n"
        "    }\n\n"
    )
    new = old.replace(
        "    }\n\n",
        "    } else if (!layer->stopSomething && seqPlayer->seqId == SEQ_WING_CAP_PURPLE_COMET\n"
        "               && seqChannel == seqPlayer->channels[8]) {\n"
        "        layer->velocitySquare = 57.0f * 57.0f;\n"
        "    }\n\n",
    )
    for relative_path in (
        "src/decomp/audio/seqplayer.c",
        "src/decomp/audio/copt/seq_channel_layer_process_script_copt.inc.c",
    ):
        path = native / relative_path
        source = path.read_text()
        if "seqId == SEQ_WING_CAP_PURPLE_COMET" in source:
            continue
        for previous_velocity in (127, 105):
            old_velocity = f"layer->velocitySquare = {previous_velocity}.0f * {previous_velocity}.0f;"
            if old_velocity in source:
                source = source.replace(old_velocity, "layer->velocitySquare = 57.0f * 57.0f;", 1)
                path.write_text(source)
                break
        replace_once(path, old, new)


def install_direct_metal_step(native: Path) -> None:
    """Use the sequenced terrain sample instead of the old fixed-pitch SFX hook."""
    for relative_path in (
        "src/decomp/audio/seqplayer.c",
        "src/decomp/audio/copt/seq_channel_layer_process_script_copt.inc.c",
    ):
        path = native / relative_path
        source = path.read_text()
        source = source.replace(
            "    // Channel 4 contains the source Ocarina notes. Play Mario's ROM\n"
            "    // metal footstep clang at each note onset and suppress the Ocarina.\n", "")
        pattern = re.compile(
            r"    if \(!layer->stopSomething && seqPlayer->seqId == SEQ_METAL_CAP_PURPLE_COMET\n"
            r"        && seqChannel == seqPlayer->channels\[4\]\) \{\n"
            r"        play_sound_with_pitch\(SOUND_ACTION_METAL_STEP \| SOUND_NO_VOLUME_LOSS\n"
            r"                              \| SOUND_NO_FREQUENCY_LOSS, gGlobalSoundSource, 1\.0f\);\n"
            r"        layer->stopSomething = TRUE;\n"
            r"    \} else if \(!layer->stopSomething && seqPlayer->seqId == SEQ_METAL_CAP_PURPLE_COMET\) \{\n"
            r"        layer->velocitySquare = 64\.0f \* 64\.0f;\n"
            r"    \}(?: else if \(!layer->stopSomething && seqPlayer->seqId == SEQ_WING_CAP_PURPLE_COMET\n"
            r"               && seqChannel == seqPlayer->channels\[8\]\) \{\n"
            r"        layer->velocitySquare = 57\.0f \* 57\.0f;\n"
            r"    \})?\n")
        blocks = list(pattern.finditer(source))
        replacement = (
            "    if (!layer->stopSomething && seqPlayer->seqId == SEQ_METAL_CAP_PURPLE_COMET) {\n"
            "        layer->velocitySquare = 64.0f * 64.0f;\n"
            "        if (seqChannel == seqPlayer->channels[5])\n"
            "            layer->velocitySquare *= 2.2387211f; // +7 dB metal-step sample\n"
            "    } else if (!layer->stopSomething && seqPlayer->seqId == SEQ_WING_CAP_PURPLE_COMET\n"
            "               && seqChannel == seqPlayer->channels[8]) {\n"
            "        layer->velocitySquare = 57.0f * 57.0f;\n"
            "    }\n")
        if blocks:
            for block in reversed(blocks):
                source = source[:block.start()] + source[block.end():]
            anchor = "    if (layer->stopSomething == TRUE) {"
            if source.count(anchor) != 1:
                raise RuntimeError(f"Cannot locate sequence note hook in {path}")
            source = source.replace(anchor, replacement + "\n" + anchor, 1)
            path.write_text(source)
        elif replacement not in source:
            previous_gain = "            layer->velocitySquare *= 1.7782794f; // +5 dB metal-step sample\n"
            current_gain = "            layer->velocitySquare *= 2.2387211f; // +7 dB metal-step sample\n"
            if previous_gain in source:
                path.write_text(source.replace(previous_gain, current_gain, 1))
                continue
            old = replacement.replace(
                "        if (seqChannel == seqPlayer->channels[5])\n" + current_gain, "")
            if source.count(old) != 1:
                raise RuntimeError(f"Missing Metal Cap velocity adjustment in {path}")
            path.write_text(source.replace(old, replacement, 1))

    path = native / "src/load_audio_data.c"
    source = path.read_text()
    if "// Seven ROM banks; index 6 is the terrain bank's metal-step sample." in source:
        return
    start = source.index("    // The second sequence adds bank 0x0D for its banjo channel.")
    end = source.index("    ptrs_to_offsets( gSoundDataADSR );", start)
    new = (
        "    // Seven ROM banks; index 6 is the terrain bank's metal-step sample.\n"
        "    ((uint16_t *)gBankSetsData)[SEQ_METAL_CAP_PURPLE_COMET] = 0xB6;\n"
        "    gBankSetsData[0xB6] = 7;\n"
        "    gBankSetsData[0xB7] = 0x01;\n"
        "    gBankSetsData[0xB8] = 0x0D;\n"
        "    gBankSetsData[0xB9] = 0x17;\n"
        "    gBankSetsData[0xBA] = 0x1A;\n"
        "    gBankSetsData[0xBB] = 0x19;\n"
        "    gBankSetsData[0xBC] = 0x25;\n"
        "    gBankSetsData[0xBD] = 0x11;\n"
        "    // Wing Cap uses ROM banks with matching SM64SF V2 samples.\n"
        "    ((uint16_t *)gBankSetsData)[SEQ_WING_CAP_PURPLE_COMET] = 0xBE;\n"
        "    gBankSetsData[0xBE] = 8;\n"
        "    gBankSetsData[0xBF] = 0x1C;\n"
        "    gBankSetsData[0xC0] = 0x0C;\n"
        "    gBankSetsData[0xC1] = 0x18;\n"
        "    gBankSetsData[0xC2] = 0x0D;\n"
        "    gBankSetsData[0xC3] = 0x0F;\n"
        "    gBankSetsData[0xC4] = 0x19;\n"
        "    gBankSetsData[0xC5] = 0x1A;\n"
        "    gBankSetsData[0xC6] = 0x11;\n")
    path.write_text(source[:start] + new + source[end:])


def build_binding_without_scons(binding: Path, native: Path, target: str) -> Path:
    """Build against the existing godot-cpp archives when SCons is unavailable."""
    extension = binding / "extension"
    build_dir = extension / f"build-purple-comet-{target}"
    build_dir.mkdir(exist_ok=True)
    sources = sorted((extension / "src").glob("*.cpp"))
    if target == "template_debug":
        sources.append(extension / "src/gen/doc_data.gen.cpp")
    includes = [
        extension / "src", extension, native / "dist/include",
        extension / "godot-cpp/include", extension / "godot-cpp/gen/include",
        extension / "godot-cpp/gdextension",
    ]
    flags = (["-std=c++17", "-fPIC", "-O0", "-g", "-DDEBUG_ENABLED",
              "-DHOT_RELOAD_ENABLED"] if target == "template_debug" else
             ["-std=c++17", "-fPIC", "-O2"])
    objects = []
    commands = []
    for source in sources:
        obj = build_dir / (source.stem + ".o")
        objects.append(obj)
        commands.append(["clang++", *flags, *(f"-I{path}" for path in includes), "-c", str(source), "-o", str(obj)])
    with ThreadPoolExecutor(max_workers=4) as pool:
        list(pool.map(lambda command: subprocess.run(command, check=True), commands))
    output = binding / "addons/libsm64_godot/extension/bin" / f"libsm64gd.linux.{target}.x86_64.so"
    archive = extension / "godot-cpp/bin" / f"libgodot-cpp.linux.{target}.x86_64.a"
    subprocess.run(
        ["clang++", "-shared", "-Wl,-rpath,$ORIGIN", "-o", str(output),
         *(str(obj) for obj in objects), str(archive), "-L" + str(native / "dist"), "-lsm64"],
        check=True,
    )
    return output


def main() -> None:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--sequence", type=Path, default=DEFAULT_SEQUENCE)
    parser.add_argument("--metal-sequence", type=Path, default=DEFAULT_METAL_SEQUENCE)
    parser.add_argument("--wing-sequence", type=Path, default=DEFAULT_WING_SEQUENCE)
    parser.add_argument("--native", type=Path, default=DEFAULT_NATIVE)
    args = parser.parse_args()
    data = args.sequence.read_bytes()
    metal_data = args.metal_sequence.read_bytes()
    wing_data = args.wing_sequence.read_bytes()
    if not data or data[:4] == b"MThd":
        parser.error("Expected nonempty raw M64 sequence data, not MIDI")
    if not metal_data or metal_data[:4] == b"MThd":
        parser.error("Expected nonempty raw Metal Cap M64 sequence data, not MIDI")
    if not wing_data or wing_data[:4] == b"MThd":
        parser.error("Expected nonempty raw Wing Cap M64 sequence data, not MIDI")
    native = args.native.resolve()
    binding = native.parent.parent
    header = native / "src/libsm64.h"
    declaration = "extern SM64_LIB_FN const uint8_t *sm64_get_embedded_sequence(size_t *size);"
    header_text = header.read_text()
    if declaration not in header_text:
        anchor = "#ifdef __cplusplus\n}\n#endif"
        if anchor not in header_text:
            parser.error(f"Cannot find API declaration insertion point in {header}")
        header.write_text(header_text.replace(anchor, declaration + "\n\n" + anchor, 1))
    playback_declaration = "extern SM64_LIB_FN const uint8_t *sm64_get_purple_comet_playback_sequence(size_t *size);"
    header_text = header.read_text()
    if playback_declaration not in header_text:
        anchor = "#ifdef __cplusplus\n}\n#endif"
        header.write_text(header_text.replace(anchor, playback_declaration + "\n\n" + anchor, 1))
    metal_declaration = "extern SM64_LIB_FN const uint8_t *sm64_get_metal_cap_purple_comet_sequence(size_t *size);"
    header_text = header.read_text()
    if metal_declaration not in header_text:
        anchor = "#ifdef __cplusplus\n}\n#endif"
        header.write_text(header_text.replace(anchor, metal_declaration + "\n\n" + anchor, 1))
    generated = native / "src/embedded_sequence.c"
    source = render_source(data) + render_metal_source(metal_data) + render_wing_source(wing_data)
    if not generated.exists() or generated.read_text() != source:
        generated.write_text(source)
    replace_once(
        native / "src/decomp/include/seq_ids.h",
        "    SEQ_EVENT_CUTSCENE_LAKITU,        // 0x22 (not in JP)\n    SEQ_COUNT",
        "    SEQ_EVENT_CUTSCENE_LAKITU,        // 0x22 (not in JP)\n"
        "    SEQ_PURPLE_COMET,                 // 0x23: embedded Purple Coins M64\n    SEQ_COUNT",
    )
    replace_once(
        native / "src/decomp/include/seq_ids.h",
        "    SEQ_PURPLE_COMET,                 // 0x23: embedded Purple Coins M64\n    SEQ_COUNT",
        "    SEQ_PURPLE_COMET,                 // 0x23: embedded Purple Coins M64\n"
        "    SEQ_METAL_CAP_PURPLE_COMET,       // 0x24\n    SEQ_COUNT",
    )
    replace_once(
        native / "src/decomp/audio/external.c",
        "    0,   // SEQ_EVENT_CUTSCENE_LAKITU (not in JP)\n};",
        "    0,   // SEQ_EVENT_CUTSCENE_LAKITU (not in JP)\n"
        "    80,  // SEQ_PURPLE_COMET\n};",
    )
    replace_once(
        native / "src/decomp/audio/external.c",
        "    80,  // SEQ_PURPLE_COMET\n};",
        "    80,  // SEQ_PURPLE_COMET\n    80,  // SEQ_METAL_CAP_PURPLE_COMET\n};",
    )
    replace_once(
        native / "src/load_audio_data.c",
        '#include "load_audio_data.h"',
        '#include "load_audio_data.h"\n#include "libsm64.h"\n#include "decomp/include/seq_ids.h"',
    )
    if "if (gMusicData->seqCount != SEQ_PURPLE_COMET) abort();" not in (native / "src/load_audio_data.c").read_text():
        replace_once(
            native / "src/load_audio_data.c",
            "    gMusicData = parse_seqfile( rom_copy+0x7B0860 );\n    gBankSetsData = rom_copy+0x7CC621;",
            "    gMusicData = parse_seqfile( rom_copy+0x7B0860 );\n"
            "    // Append the embedded M64 without copying any ROM sequence or sample into the binary.\n"
            "    if (gMusicData->seqCount != SEQ_PURPLE_COMET) abort();\n"
            "    size_t embedded_size = 0;\n"
            "    const uint8_t *embedded = sm64_get_purple_comet_playback_sequence(&embedded_size);\n"
            "    gMusicData = realloc(gMusicData, offsetof(struct seqFile, seqArray)\n"
            "                         + SEQ_COUNT * sizeof(struct seqObject) + 16);\n"
            "    if (gMusicData == NULL) abort();\n"
            "    gMusicData->seqArray[SEQ_PURPLE_COMET].offset = (uintptr_t)embedded;\n"
            "    gMusicData->seqArray[SEQ_PURPLE_COMET].len = embedded_size;\n"
            "    gMusicData->seqCount = SEQ_COUNT;\n"
            "    gBankSetsData = calloc(0x100, 1);\n"
            "    if (gBankSetsData == NULL) abort();\n"
            "    memcpy(gBankSetsData, rom_copy+0x7CC621, 0x100);",
        )
    replace_once(
        native / "src/load_audio_data.c",
        "    const uint8_t *embedded = sm64_get_embedded_sequence(&embedded_size);",
        "    const uint8_t *embedded = sm64_get_purple_comet_playback_sequence(&embedded_size);",
    )
    load_text = (native / "src/load_audio_data.c").read_text()
    if "sm64_get_metal_cap_purple_comet_sequence" not in load_text:
        replace_once(
            native / "src/load_audio_data.c",
            "    gMusicData->seqCount = SEQ_COUNT;",
            "    size_t metal_size = 0;\n"
            "    const uint8_t *metal = sm64_get_metal_cap_purple_comet_sequence(&metal_size);\n"
            "    gMusicData->seqArray[SEQ_METAL_CAP_PURPLE_COMET].offset = (uintptr_t)metal;\n"
            "    gMusicData->seqArray[SEQ_METAL_CAP_PURPLE_COMET].len = metal_size;\n"
            "    gMusicData->seqCount = SEQ_COUNT;",
        )
    bank_path = native / "src/load_audio_data.c"
    old_mapping = (
        "    // Bank 0 uses ROM bank 8; bank 1 uses ROM bank 12 (drums).\n"
        "    // The M64 supplies program numbers; sample data stays in runtime ROM banks.\n"
        "    ((uint16_t *)gBankSetsData)[SEQ_PURPLE_COMET] = 0xB0;\n"
        "    gBankSetsData[0xB0] = 2;\n"
        "    gBankSetsData[0xB1] = 12;\n"
        "    gBankSetsData[0xB2] = 8;"
    )
    new_mapping = (
        "    // Indices 0..4 select banks 0x11, 0x25, 0x19, 0x1A, 0x17.\n"
        "    // No sample data is compiled into the library.\n"
        "    ((uint16_t *)gBankSetsData)[SEQ_PURPLE_COMET] = 0xB0;\n"
        "    gBankSetsData[0xB0] = 5;\n"
        "    gBankSetsData[0xB1] = 0x17;\n"
        "    gBankSetsData[0xB2] = 0x1A;\n"
        "    gBankSetsData[0xB3] = 0x19;\n"
        "    gBankSetsData[0xB4] = 0x25;\n"
        "    gBankSetsData[0xB5] = 0x11;"
    )
    bank_text = bank_path.read_text()
    if new_mapping not in bank_text:
        if old_mapping in bank_text:
            bank_path.write_text(bank_text.replace(old_mapping, new_mapping, 1))
        else:
            insertion = (
                "    gBankSetsData[0x45]=0x00;\n"
                "    // Make room for entry 35 before the original bank-set payload.\n"
                "    memmove(gBankSetsData + 0x48, gBankSetsData + 0x46, 0x5A);\n"
                "    for (size_t i = 0; i < SEQ_PURPLE_COMET; i++)\n"
                "        ((uint16_t *)gBankSetsData)[i] += 2;\n"
                + new_mapping
            )
            replace_once(bank_path, "    gBankSetsData[0x45]=0x00;", insertion)
    replace_once(
        bank_path,
        "    gBankSetsData[0xB5] = 0x11;",
        "    gBankSetsData[0xB5] = 0x11;\n"
        "    // The second sequence adds bank 0x0D for its banjo channel.\n"
        "    ((uint16_t *)gBankSetsData)[SEQ_METAL_CAP_PURPLE_COMET] = 0xB6;\n"
        "    gBankSetsData[0xB6] = 6;\n"
        "    gBankSetsData[0xB7] = 0x0D;\n"
        "    gBankSetsData[0xB8] = 0x17;\n"
        "    gBankSetsData[0xB9] = 0x1A;\n"
        "    gBankSetsData[0xBA] = 0x19;\n"
        "    gBankSetsData[0xBB] = 0x25;\n"
        "    gBankSetsData[0xBC] = 0x11;",
    )
    if "memmove(gBankSetsData + 0x4C, gBankSetsData + 0x46, 0x5A);" not in bank_path.read_text():
        replace_once(
        bank_path,
        "    memmove(gBankSetsData + 0x48, gBankSetsData + 0x46, 0x5A);\n"
        "    for (size_t i = 0; i < SEQ_PURPLE_COMET; i++)\n"
        "        ((uint16_t *)gBankSetsData)[i] += 2;",
        "    memmove(gBankSetsData + 0x4A, gBankSetsData + 0x46, 0x5A);\n"
        "    for (size_t i = 0; i < SEQ_PURPLE_COMET; i++)\n"
        "        ((uint16_t *)gBankSetsData)[i] += 4;",
    )
    replace_once(
        binding / "extension/src/libsm64.hpp",
        "\t\tSEQ_EVENT_CUTSCENE_LAKITU,        // 0x22 (not in JP)\n\t\tSEQ_COUNT",
        "\t\tSEQ_EVENT_CUTSCENE_LAKITU,        // 0x22 (not in JP)\n"
        "\t\tSEQ_PURPLE_COMET,                 // 0x23\n\t\tSEQ_COUNT",
    )
    replace_once(
        binding / "extension/src/libsm64.hpp",
        "\t\tSEQ_PURPLE_COMET,                 // 0x23\n\t\tSEQ_COUNT",
        "\t\tSEQ_PURPLE_COMET,                 // 0x23\n"
        "\t\tSEQ_METAL_CAP_PURPLE_COMET,       // 0x24\n\t\tSEQ_COUNT",
    )
    replace_once(
        binding / "extension/src/libsm64.cpp",
        "\tBIND_ENUM_CONSTANT(SEQ_EVENT_CUTSCENE_LAKITU);\n\tBIND_ENUM_CONSTANT(SEQ_COUNT);",
        "\tBIND_ENUM_CONSTANT(SEQ_EVENT_CUTSCENE_LAKITU);\n"
        "\tBIND_ENUM_CONSTANT(SEQ_PURPLE_COMET);\n\tBIND_ENUM_CONSTANT(SEQ_COUNT);",
    )
    replace_once(
        binding / "extension/src/libsm64.cpp",
        "\tBIND_ENUM_CONSTANT(SEQ_PURPLE_COMET);\n\tBIND_ENUM_CONSTANT(SEQ_COUNT);",
        "\tBIND_ENUM_CONSTANT(SEQ_PURPLE_COMET);\n"
        "\tBIND_ENUM_CONSTANT(SEQ_METAL_CAP_PURPLE_COMET);\n\tBIND_ENUM_CONSTANT(SEQ_COUNT);",
    )
    replace_once(
        native / "src/libsm64.c",
        "capMusic = SEQUENCE_ARGS(4, SEQ_METAL_CAP_PURPLE_COMET);",
        "capMusic = SEQUENCE_ARGS(4, SEQ_EVENT_METAL_CAP);",
    )
    replace_once(
        native / "src/decomp/audio/load.c",
        '#include "load_dat.h"',
        '#include "load_dat.h"\n#include "../include/seq_ids.h"',
    )
    replace_once(
        native / "src/decomp/audio/load.c",
        "    init_sequence_player(player);\n    seqPlayer->scriptState.depth = 0;",
        "    init_sequence_player(player);\n"
        "    // This M64 has no tempo command; its Fire Flower base is 140 BPM.\n"
        "    if (seqId == SEQ_METAL_CAP_PURPLE_COMET)\n"
        "        seqPlayer->tempo = 140 * TEMPO_SCALE;\n"
        "    seqPlayer->scriptState.depth = 0;",
    )
    from build_libsm64_petari_spin import install_sources
    install_sources(native)
    install_metal_clang_gain(native)
    install_wing_music_box_velocity(native)
    install_wing_sequence(native, binding)
    install_direct_metal_step(native)
    queue_patch = Path(__file__).with_name("libsm64-music-queue.patch")
    if subprocess.run(["git", "apply", "--reverse", "--check", str(queue_patch)], cwd=native, capture_output=True).returncode != 0:
        subprocess.run(["git", "apply", str(queue_patch)], cwd=native, check=True)
    subprocess.run(["make", "-j4", "lib"], cwd=native, check=True)
    built = native / "dist/libsm64.so"
    staged = DESTINATION.with_name(DESTINATION.name + ".embedded-new")
    shutil.copy2(built, staged)
    os.replace(staged, DESTINATION)
    extension = binding / "extension"
    profile = ROOT / "scripts/native/hand-build-profile.json"
    shutil.copy2(profile, extension / profile.name)
    for target in ("template_debug", "template_release"):
        if importlib.util.find_spec("SCons"):
            subprocess.run(
                [sys.executable, "-m", "SCons", "-j4", "platform=linux", f"target={target}",
                 "use_llvm=yes", "build_profile=hand-build-profile.json"],
                cwd=extension, check=True,
            )
            built_binding = binding / "addons/libsm64_godot/extension/bin" / f"libsm64gd.linux.{target}.x86_64.so"
        else:
            built_binding = build_binding_without_scons(binding, native, target)
        filename = f"libsm64gd.linux.{target}.x86_64.so"
        output = ROOT / "addons/libsm64_godot/extension/bin" / filename
        staged = output.with_name(output.name + ".embedded-new")
        shutil.copy2(built_binding, staged)
        os.replace(staged, output)
    print(f"Embedded {len(data)} Purple Coins, {len(metal_data)} Metal Cap, and {len(wing_data)} Wing Cap bytes in {DESTINATION}")


if __name__ == "__main__":
    main()
