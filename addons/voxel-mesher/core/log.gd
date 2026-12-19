@tool
class_name VoxelLog
extends RefCounted

## Small leveled logger (review finding M1). Replaces scattered print/printerr
## calls with four levels and an optional category tag, so the console can be
## filtered and the per-frame spam (stat changes, movement, hits) can be muted
## by raising the threshold. warn()/error() also route through
## push_warning()/push_error(), keeping them in the editor's error panel.
##
##     VoxelLog.info("Game saved to slot %d" % slot, "Save")
##     VoxelLog.debug("Stat %s changed" % key, "Stats")   # off unless min_level = DEBUG

enum Level { DEBUG, INFO, WARN, ERROR }

const _LEVEL_TAGS: Array[String] = ["[DEBUG]", "[INFO]", "[WARN]", "[ERROR]"]

## Messages below this level are dropped. Debug builds show INFO and up;
## release builds stay quiet until a real problem (WARN/ERROR). Raise it to
## Level.DEBUG at runtime to see the verbose per-frame logs.
static var min_level: Level = Level.INFO if OS.is_debug_build() else Level.WARN


static func debug(message: String, category: String = "") -> void:
	_emit(Level.DEBUG, message, category)


static func info(message: String, category: String = "") -> void:
	_emit(Level.INFO, message, category)


static func warn(message: String, category: String = "") -> void:
	_emit(Level.WARN, message, category)


static func error(message: String, category: String = "") -> void:
	_emit(Level.ERROR, message, category)


# ── Internal ─────────────────────────────────────────────────────────────────


static func _should_log(level: Level) -> bool:
	return level >= min_level


static func _format(level: Level, message: String, category: String) -> String:
	if category.is_empty():
		return "%s %s" % [_LEVEL_TAGS[level], message]
	return "%s [%s] %s" % [_LEVEL_TAGS[level], category, message]


static func _emit(level: Level, message: String, category: String) -> void:
	if not _should_log(level):
		return
	var line := _format(level, message, category)
	match level:
		Level.WARN:
			push_warning(line)
		Level.ERROR:
			push_error(line)
		_:
			print(line)
