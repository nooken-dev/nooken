extends RefCounted
## Reads Standard MIDI Files into silent, seekable band activity cues.

const ROLE_NAMES := ["vocals", "guitar", "bass", "drums"]
enum { VOCALS, GUITAR, BASS, DRUMS }

const HEADER_CHUNK := 0x4D546864 # MThd
const TRACK_CHUNK := 0x4D54726B # MTrk
const DEFAULT_TEMPO := 500_000
const DRUM_CHANNEL := 9
const MAX_FILE_BYTES := 4 * 1024 * 1024
const MAX_TRACKS := 256
const MAX_EVENTS := 250_000
const MAX_TICK := 0x7FFFFFFF
const MAX_NAME_BYTES := 128


class Reader:
    var bytes: PackedByteArray
    var cursor := 0
    var limit := 0
    var events := 0

    func uint(width: int) -> int:
        if width > limit - cursor:
            return -1
        var value := 0
        for index in width:
            value = (value << 8) | bytes[cursor + index]
        cursor += width
        return value

    func quantity() -> int:
        var value := 0
        for _index in 4:
            var byte := uint(1)
            if byte < 0:
                return -1
            value = (value << 7) | (byte & 0x7F)
            if byte < 0x80:
                return value
        return -1

    func skip(size: int) -> bool:
        if size < 0 or size > limit - cursor:
            return false
        cursor += size
        return true


class Timing:
    var ticks := PackedInt32Array([0])
    var elapsed := PackedInt64Array([0])
    var tempos := PackedInt32Array([DEFAULT_TEMPO])
    var divisor := 0.0
    var ticks_per_second := 0.0

    func setup(division: int, events: Array[Vector3i]) -> bool:
        if division & 0x8000:
            var frames := 256 - (division >> 8)
            var ticks_per_frame := division & 0xFF
            if frames not in [24, 25, 29, 30] or ticks_per_frame == 0:
                return false
            var fps := 30_000.0 / 1_001.0 if frames == 29 else float(frames)
            ticks_per_second = fps * ticks_per_frame
        elif division > 0:
            divisor = float(division) * 1_000_000.0
            events.sort_custom(func(a: Vector3i, b: Vector3i) -> bool:
                return a.x < b.x or (a.x == b.x and a.y < b.y))
            for event in events:
                if event.x == ticks[-1]:
                    tempos[-1] = event.z
                    continue
                elapsed.append(elapsed[-1] + (event.x - ticks[-1]) * tempos[-1])
                ticks.append(event.x)
                tempos.append(event.z)
        return ticks_per_second > 0.0 or divisor > 0.0

    func seconds(tick: int) -> float:
        if ticks_per_second > 0.0:
            return tick / ticks_per_second
        var index := ticks.bsearch(tick, false) - 1
        return (elapsed[index] + (tick - ticks[index]) * tempos[index]) / divisor


var _cues: Array[PackedFloat64Array] = [
    PackedFloat64Array(), PackedFloat64Array(), PackedFloat64Array(), PackedFloat64Array(),
]


## Replaces the current cues only on success. ERR_DOES_NOT_EXIST means the
## file is valid but contains no activity for the four band roles.
func load_file(path: String) -> Error:
    var file := FileAccess.open(path, FileAccess.READ)
    if file == null:
        return FileAccess.get_open_error()
    var size := file.get_length()
    if size > MAX_FILE_BYTES:
        return ERR_PARAMETER_RANGE_ERROR
    var reader := Reader.new()
    reader.bytes = file.get_buffer(size)
    reader.limit = reader.bytes.size()
    if reader.limit != size:
        return ERR_FILE_CANT_READ
    if reader.uint(4) != HEADER_CHUNK:
        return ERR_FILE_UNRECOGNIZED
    var header_size := reader.uint(4)
    if header_size < 6 or header_size > size - reader.cursor:
        return ERR_FILE_CORRUPT
    var format := reader.uint(2)
    var track_count := reader.uint(2)
    var division := reader.uint(2)
    if format > 1:
        return ERR_UNAVAILABLE
    if track_count == 0 or (format == 0 and track_count != 1):
        return ERR_FILE_CORRUPT
    if track_count > MAX_TRACKS:
        return ERR_PARAMETER_RANGE_ERROR
    reader.skip(header_size - 6)

    var tempos: Array[Vector3i] = []
    var spans: Array[Array] = [[], [], [], []]
    var tracks_read := 0
    while reader.cursor < size:
        reader.limit = size
        var chunk := reader.uint(4)
        var chunk_size := reader.uint(4)
        if chunk_size < 0 or chunk_size > size - reader.cursor:
            return ERR_FILE_CORRUPT
        if chunk != TRACK_CHUNK:
            reader.skip(chunk_size)
            continue
        if tracks_read == track_count:
            return ERR_FILE_CORRUPT
        reader.limit = reader.cursor + chunk_size
        var result := _read_track(reader, tempos, spans)
        if result != OK:
            return result
        tracks_read += 1
    var timing := Timing.new()
    if tracks_read != track_count or not timing.setup(division, tempos):
        return ERR_FILE_CORRUPT
    var cues: Array[PackedFloat64Array] = []
    var has_activity := false
    for role_spans in spans:
        var merged := _merge(role_spans, timing)
        has_activity = has_activity or not merged.is_empty()
        cues.append(merged)
    if not has_activity:
        return ERR_DOES_NOT_EXIST
    _cues = cues
    return OK


func activity_at(position_seconds: float) -> Dictionary:
    var result := {}
    var valid_time := is_finite(position_seconds) and position_seconds >= 0.0
    for role in ROLE_NAMES.size():
        var after := _cues[role].bsearch(position_seconds, false) if valid_time else 0
        result[ROLE_NAMES[role]] = after % 2 == 1
    return result


static func _read_track(reader: Reader, tempos: Array[Vector3i], spans: Array[Array]) -> Error:
    var programs := PackedInt32Array()
    programs.resize(16)
    programs.fill(-1)
    var names: Dictionary[int, int] = {}
    var held: Array[Dictionary] = []
    for _channel in 16:
        held.append({})
    var notes: Array[Vector4i] = []
    var melodic_channels := 0
    var running := -1
    var name_channel := -1
    var tick := 0
    var ended := false
    while reader.cursor < reader.limit:
        reader.events += 1
        if reader.events > MAX_EVENTS:
            return ERR_PARAMETER_RANGE_ERROR
        var delta := reader.quantity()
        if delta < 0 or tick + delta > MAX_TICK or reader.cursor == reader.limit:
            return ERR_FILE_CORRUPT
        tick += delta

        var status := reader.bytes[reader.cursor]
        if status >= 0x80:
            reader.cursor += 1
        else:
            if running < 0:
                return ERR_FILE_CORRUPT
            status = running

        if status == 0xFF:
            running = -1
            var kind := reader.uint(1)
            var length := reader.quantity()
            var payload := reader.cursor
            if kind < 0 or kind >= 0x80 or not reader.skip(length):
                return ERR_FILE_CORRUPT
            match kind:
                0x03, 0x04: # Track or instrument name
                    var label := reader.bytes.slice(payload, payload + mini(length, MAX_NAME_BYTES))
                    var role := _named_role(label.get_string_from_ascii().to_lower())
                    if role >= 0 and (kind == 0x04 or not names.has(name_channel)):
                        names[name_channel] = role
                0x20: # Channel prefix for following metadata
                    if length != 1 or reader.bytes[payload] >= 16:
                        return ERR_FILE_CORRUPT
                    name_channel = reader.bytes[payload]
                0x2F: # End of track
                    if length != 0 or reader.cursor != reader.limit:
                        return ERR_FILE_CORRUPT
                    ended = true
                0x51: # Microseconds per quarter note
                    if length != 3:
                        return ERR_FILE_CORRUPT
                    var tempo := (reader.bytes[payload] << 16) | (reader.bytes[payload + 1] << 8) \
                        | reader.bytes[payload + 2]
                    if tempo == 0:
                        return ERR_FILE_CORRUPT
                    tempos.append(Vector3i(tick, reader.events, tempo))
            continue
        if status == 0xF0 or status == 0xF7:
            running = -1
            if not reader.skip(reader.quantity()):
                return ERR_FILE_CORRUPT
            continue
        if status >= 0xF0:
            return ERR_FILE_CORRUPT

        running = status
        name_channel = -1
        var channel := status & 0x0F
        var command := status & 0xF0
        var first := reader.uint(1)
        var second := 0 if command in [0xC0, 0xD0] else reader.uint(1)
        if first < 0 or first >= 0x80 or second < 0 or second >= 0x80:
            return ERR_FILE_CORRUPT
        match command:
            0xC0: # Program change
                programs[channel] = first
            0xB0: # Channel controls that release all current notes
                if first == 120 or first >= 123:
                    _release_channel(held[channel], notes, tick, channel)
            0x80, 0x90: # Note off and note on
                var pitches := held[channel]
                if command == 0x90 and second > 0:
                    var starts: Array = pitches.get(first, [])
                    starts.append(Vector2i(tick, programs[channel]))
                    pitches[first] = starts
                    if channel != DRUM_CHANNEL:
                        melodic_channels |= 1 << channel
                elif pitches.has(first):
                    var starts: Array = pitches[first]
                    var note: Vector2i = starts.pop_back()
                    notes.append(Vector4i(note.x, tick, channel, note.y))
                    if starts.is_empty():
                        pitches.erase(first)

    if not ended:
        return ERR_FILE_CORRUPT
    for channel in held.size():
        _release_channel(held[channel], notes, tick, channel)
    # The unqualified track label can describe a part when there is only one
    # melodic channel. Multi-channel tracks can name individual channels.
    var track_role: int = names.get(-1, -1) if (melodic_channels & (melodic_channels - 1)) == 0 else -1
    for note in notes:
        if note.x == note.y:
            continue
        var role := DRUMS if note.z == DRUM_CHANNEL else int(names.get(note.z, track_role))
        if role < 0:
            role = _program_role(note.w)
        if role >= 0:
            spans[role].append(Vector2i(note.x, note.y))
    return OK


static func _release_channel(pitches: Dictionary, notes: Array[Vector4i], tick: int, channel: int) -> void:
    for starts: Array in pitches.values():
        for note: Vector2i in starts:
            notes.append(Vector4i(note.x, tick, channel, note.y))
    pitches.clear()


static func _named_role(label: String) -> int:
    var words := ""
    for i in label.length():
        var letter := label.unicode_at(i)
        words += char(letter) if letter >= 97 and letter <= 122 else " "
    var found := 0
    var tokens := words.split(" ", false)
    for word in tokens:
        match word:
            "vocal", "vocals", "voice", "voices", "singer", "vox", "choir":
                found |= 1 << VOCALS
            "guitar", "guitars", "guitarist":
                found |= 1 << GUITAR
            "bass", "bassist":
                found |= 1 << BASS
            "drum", "drums", "drummer", "drumkit", "percussion":
                found |= 1 << DRUMS
    var name := " ".join(tokens)
    if found == ((1 << BASS) | (1 << GUITAR)) and name.contains("bass guitar"):
        return BASS
    for role in ROLE_NAMES.size():
        if found == (1 << role):
            return role
    return VOCALS if name in ["lead", "part lead", "lead melody"] else -1


static func _program_role(program: int) -> int:
    if program >= 24 and program <= 31:
        return GUITAR
    if program >= 32 and program <= 39:
        return BASS
    if program >= 52 and program <= 54:
        return VOCALS
    return -1


static func _merge(spans: Array, timing: Timing) -> PackedFloat64Array:
    var boundaries := PackedFloat64Array()
    spans.sort_custom(func(a: Vector2i, b: Vector2i) -> bool: return a.x < b.x)
    var start := -1
    var finish := -1
    for span: Vector2i in spans:
        if span.x > finish:
            if start >= 0:
                boundaries.append(timing.seconds(start))
                boundaries.append(timing.seconds(finish))
            start = span.x
        finish = maxi(finish, span.y)
    if start >= 0:
        boundaries.append(timing.seconds(start))
        boundaries.append(timing.seconds(finish))
    return boundaries
