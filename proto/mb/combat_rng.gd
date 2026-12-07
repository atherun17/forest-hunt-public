extends RefCounted

const KEY_VERSION := "1"
const UINT32_RANGE := 0x100000000
const DECIMAL_PLACES := 7


# Integers are signed decimal UTF-8 text. Each field has a u32 LE byte-length
# prefix. Retry zero uses the original key; retries append their own field.
static func _key(seed_value: int, tick: int, sequence: int, effect_id: String,
		source_id: int, target_id: int, purpose: String, draw: int) -> PackedByteArray:
	var key := PackedByteArray()
	for field: String in [KEY_VERSION, str(seed_value), str(tick), str(sequence),
			effect_id, str(source_id), str(target_id), purpose, str(draw)]:
		_append_field(key, field)
	return key


static func _append_field(key: PackedByteArray, field: String) -> void:
	var bytes := field.to_utf8_buffer()
	var offset := key.size()
	key.resize(offset + 4)
	key.encode_u32(offset, bytes.size())
	key.append_array(bytes)


static func _hash_u32(key: PackedByteArray) -> int:
	var context := HashingContext.new()
	context.start(HashingContext.HASH_SHA256)
	context.update(key)
	return context.finish().decode_u32(0)


static func u32(seed_value: int, tick: int, sequence: int, effect_id: String,
		source_id: int, target_id: int, purpose: String, draw: int, retry: int = 0) -> int:
	var key := _key(seed_value, tick, sequence, effect_id, source_id, target_id, purpose, draw)
	if retry > 0:
		_append_field(key, str(retry))
	return _hash_u32(key)


static func below(limit: int, seed_value: int, tick: int, sequence: int, effect_id: String,
		source_id: int, target_id: int, purpose: String, draw: int) -> int:
	assert(limit > 0 and limit <= UINT32_RANGE, "Combat RNG range must fit in 32 bits.")
	var cutoff := UINT32_RANGE - (UINT32_RANGE % limit)
	var key := _key(seed_value, tick, sequence, effect_id, source_id, target_id, purpose, draw)
	var key_size := key.size()
	var value := _hash_u32(key)
	var retry := 0
	while value >= cutoff:
		retry += 1
		key.resize(key_size)
		_append_field(key, str(retry))
		value = _hash_u32(key)
	return value % limit


static func chance(pct: float, seed_value: int, tick: int, sequence: int, effect_id: String,
		source_id: int, target_id: int, purpose: String) -> bool:
	if pct <= 0.0:
		return false
	if pct >= 100.0:
		return true
	if pct == floorf(pct):
		return below(100, seed_value, tick, sequence, effect_id, source_id,
				target_id, purpose, 0) < int(pct)
	# Keep the decimal denominator, rather than quantizing the chance to a
	# whole percent. Seven decimal places fit a percent in one u32 draw.
	var decimal := String.num(pct, DECIMAL_PLACES)
	var scale := 1
	var point := decimal.find(".")
	if point >= 0:
		for digit in range(decimal.length() - point - 1):
			scale *= 10
	var threshold := int(decimal.replace(".", ""))
	return below(100 * scale, seed_value, tick, sequence, effect_id,
			source_id, target_id, purpose, 0) < threshold
