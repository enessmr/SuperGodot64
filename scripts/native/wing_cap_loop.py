"""Add an intro-free loop to the SEQ64 Wing Cap M64 sequence."""

from __future__ import annotations


# LMMS bar 30, beat 1, tick 0: 29 complete 4/4 bars at 48 M64 ticks/beat.
LOOP_START_TICKS = 29 * 4 * 48


def _read_var(data: bytes, offset: int) -> tuple[int, int]:
    value = data[offset]
    offset += 1
    if value & 0x80:
        value = ((value & 0x7F) << 8) | data[offset]
        offset += 1
    return value, offset


def _var(value: int) -> bytes:
    if not 0 <= value <= 0x7FFF:
        raise ValueError(f"M64 delay outside range: {value}")
    return bytes((value,)) if value < 0x80 else bytes((0x80 | (value >> 8), value & 0xFF))


def _layer_suffix(data: bytes, start: int, loop_start: int, total: int) -> bytes:
    """Unroll calls and loops, keeping each executed large-note command."""
    offset = start
    ticks = 0
    last_percentage = 0
    loop_transposition = 0
    stack: list[tuple[str, int, int]] = []
    events: list[tuple[int, bytes, int]] = []
    for _ in range(100_000):
        command = data[offset]
        offset += 1
        if command == 0xFF:
            if not stack:
                break
            kind, return_to, _ = stack.pop()
            if kind != "call":
                raise ValueError("Unexpected M64 layer return inside a loop")
            offset = return_to
            continue
        if command == 0xFC:
            target = int.from_bytes(data[offset:offset + 2], "big")
            offset += 2
            stack.append(("call", offset, 0))
            offset = target
            continue
        if command == 0xFB:
            offset = int.from_bytes(data[offset:offset + 2], "big")
            continue
        if command == 0xF8:
            stack.append(("loop", offset + 1, data[offset] or 256))
            offset += 1
            continue
        if command == 0xF7:
            kind, repeat_from, remaining = stack[-1]
            if kind != "loop":
                raise ValueError("Unexpected M64 layer loop end")
            if remaining > 1:
                stack[-1] = (kind, repeat_from, remaining - 1)
                offset = repeat_from
            else:
                stack.pop()
            continue
        if command == 0xC2:
            transposition = data[offset]
            if ticks >= loop_start:
                events.append((ticks, bytes((0xC2, transposition)), 0))
            else:
                loop_transposition = transposition
            offset += 1
            continue
        if command == 0xC0:
            duration, offset = _read_var(data, offset)
            ticks += duration
            continue
        if command >= 0xC0:
            raise ValueError(f"Unexpected Wing Cap layer command: {command:#x}")

        pitch = command & 0x3F
        if command < 0x40:
            duration, offset = _read_var(data, offset)
            velocity, gate = data[offset:offset + 2]
            offset += 2
            last_percentage = duration
        elif command < 0x80:
            duration, offset = _read_var(data, offset)
            velocity = data[offset]
            gate = 0
            offset += 1
            last_percentage = duration
        else:
            duration = last_percentage
            velocity, gate = data[offset:offset + 2]
            offset += 2
        # Explicit note0 avoids inheriting a play percentage from the intro.
        if ticks >= loop_start:
            events.append((ticks, bytes((pitch,)) + _var(duration) + bytes((velocity, gate)), duration))
        ticks += duration
    else:
        raise ValueError("Wing Cap layer script did not terminate")
    if ticks != total:
        raise ValueError(f"Wing Cap layer ends at {ticks}, expected {total}")

    if not any(duration > 0 for _, _, duration in events):
        return b""
    result = bytearray((0xC2, loop_transposition))
    position = loop_start
    for onset, note, duration in events:
        if onset > position:
            result.append(0xC0)
            result.extend(_var(onset - position))
        elif onset < position:
            raise ValueError("Overlapping events in one Wing Cap layer")
        result.extend(note)
        position = onset + duration
    result.append(0xFF)
    return bytes(result)


def prepare_wing_loop(source: bytes) -> tuple[bytes, dict[int, int]]:
    """Keep bars 1-29 for the first play, then loop bar 30 through the end."""
    if source[:7] != bytes((0xD3, 0x20, 0xD5, 0x32, 0xD7, 0x1F, 0xFC)):
        raise ValueError("Unexpected Wing Cap sequence header")
    if source[0x2C] != 0xFD or source[0x2F:0x32] != bytes((0xFB, 0, 7)):
        raise ValueError("Unexpected Wing Cap sequence end and loop command")
    total, _ = _read_var(source, 0x2D)
    if not 0 < LOOP_START_TICKS < total:
        raise ValueError("Wing Cap loop start is outside the sequence")
    channels = [source[7 + index * 3] & 0x0F for index in range(11)]
    if channels != list(range(2, 13)):
        raise ValueError("Unexpected Wing Cap channel layout")

    data = bytearray(source)
    loop_header = len(data)
    data[0x30:0x32] = loop_header.to_bytes(2, "big")
    # Start the same channels at bar 30, then jump back after the original end.
    data.extend(source[:7])
    channel_pointers: dict[int, int] = {}
    for channel in channels:
        data.extend((0x90 | channel, 0, 0))
        channel_pointers[channel] = len(data) - 2
    data.extend((0xDB, 0x58, 0xDD, 0x94, 0xFD))
    data.extend(_var(total - LOOP_START_TICKS))
    data.append(0xFB)
    data.extend(loop_header.to_bytes(2, "big"))
    data.extend((0xD6, source[5], source[6], 0xFF))

    extra_program_positions: dict[int, int] = {}
    for index, channel in enumerate(channels):
        original_header = int.from_bytes(source[8 + index * 3:10 + index * 3], "big")
        position = original_header + 1
        layer_starts = []
        while source[position] == 0x90 | len(layer_starts):
            layer_starts.append(int.from_bytes(source[position + 1:position + 3], "big"))
            position += 3
        if source[position] != 0xC6 or source[position + 2] != 0xC1:
            raise ValueError(f"Unexpected Wing Cap channel {channel} instrument")
        bank = source[position + 1]
        program = source[position + 3]
        channel_header = len(data)
        data[channel_pointers[channel]:channel_pointers[channel] + 2] = channel_header.to_bytes(2, "big")
        data.append(0xC4)
        layer_pointers = []
        for start in layer_starts:
            suffix = _layer_suffix(source, start, LOOP_START_TICKS, total)
            if suffix:
                data.extend((0x90 | len(layer_pointers), 0, 0))
                layer_pointers.append((len(data) - 2, suffix))
        data.extend((0xC6, bank, 0xC1, program, 0xFD))
        extra_program_positions[channel] = len(data) - 4
        data.extend(_var(total - LOOP_START_TICKS))
        data.append(0xFF)
        for pointer, suffix in layer_pointers:
            start = len(data)
            data[pointer:pointer + 2] = start.to_bytes(2, "big")
            data.extend(suffix)
    if len(data) >= 0x10000:
        raise ValueError("Wing Cap sequence exceeds 16-bit address space")
    return bytes(data), extra_program_positions
