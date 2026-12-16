class_name QuadArena
extends RefCounted
## First-fit allocator over a shared packed-face buffer. Sizes count rectangles; the upload multiplies by 8.
## A released block stays reserved until the GPU has finished the frame that may still read it.

var _free: Array[Vector2i] = []  # (offset, count), sorted by offset, never adjacent
var _live: Dictionary[int, int] = {}  # offset -> count
var _pending: Array[Vector2i] = []  # (offset, count)
var _pending_frames := PackedInt64Array()  # parallel to _pending; Vector2i/3i would narrow to 32 bits


func _init(capacity: int) -> void:
	if capacity > 0:
		_free.append(Vector2i(0, capacity))


## Returns the block offset, or -1 when nothing fits; the caller then falls back to the reference path.
func reserve(count: int) -> int:
	if count <= 0:
		return -1
	for index in _free.size():
		var gap := _free[index]
		if gap.y < count:
			continue
		if gap.y == count:
			_free.remove_at(index)
		else:
			_free[index] = Vector2i(gap.x + count, gap.y - count)
		_live[gap.x] = count
		return gap.x
	return -1


func release_after(offset: int, frame: int) -> void:
	if not _live.has(offset):
		Log.warn("release of unknown block at %d" % offset, "QuadArena")
		return
	_pending.append(Vector2i(offset, _live[offset]))
	_pending_frames.append(frame)
	_live.erase(offset)


## Only frames the GPU has confirmed as finished may be passed here.
func collect(completed: int) -> void:
	var remaining: Array[Vector2i] = []
	var remaining_frames := PackedInt64Array()
	for index in _pending.size():
		if _pending_frames[index] <= completed:
			_insert_free(_pending[index])
		else:
			remaining.append(_pending[index])
			remaining_frames.append(_pending_frames[index])
	_pending = remaining
	_pending_frames = remaining_frames


func _insert_free(block: Vector2i) -> void:
	var index := 0
	while index < _free.size() and _free[index].x < block.x:
		index += 1
	_free.insert(index, block)
	_merge_around(index)


func _merge_around(index: int) -> void:
	if index + 1 < _free.size() and _free[index].x + _free[index].y == _free[index + 1].x:
		_free[index].y += _free[index + 1].y
		_free.remove_at(index + 1)
	if index > 0 and _free[index - 1].x + _free[index - 1].y == _free[index].x:
		_free[index - 1].y += _free[index].y
		_free.remove_at(index)
