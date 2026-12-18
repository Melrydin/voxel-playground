@tool
class_name NativeExtension
extends RefCounted
## Finds and loads the C++ extension once and answers what it offers. Everything native is
## required — there is no script fallback; nothing here knows what the native classes compute.

const MESHER_CLASS := &"VoxelMesherNative"
const DESCRIPTOR := "res://native/bin/voxel_native.gdextension.cfg"
const LIBRARY := "res://native/bin/libvoxel_native.linux.template_%s.x86_64.so"

static var _id := _load_id()
# Worker threads ask too, and a Dictionary is not safe to write from several threads.
static var _capability_mutex := Mutex.new()
static var _capabilities: Dictionary = {}


## "native-<version>" when the library is loaded, otherwise "missing".
static func backend_id() -> String:
	return _id if is_loaded() else "missing"


static func is_loaded() -> bool:
	return not _id.is_empty()


static func has_binary() -> bool:
	if not OS.has_feature("linux") or not OS.has_feature("x86_64"):
		return false
	var mode := "debug" if OS.is_debug_build() else "release"
	return FileAccess.file_exists(DESCRIPTOR) and FileAccess.file_exists(LIBRARY % mode)


## True when the extension is loaded and `native_class` offers `method`. An older library lacks newer methods.
static func has_native_method(native_class: StringName, method: StringName) -> bool:
	if not is_loaded():
		return false
	var key := "%s.%s" % [native_class, method]
	_capability_mutex.lock()
	if not _capabilities.has(key):
		_capabilities[key] = ClassDB.class_has_method(native_class, method)
	var known: bool = _capabilities[key]
	_capability_mutex.unlock()
	return known


static func _load_id() -> String:
	# Autodiscovery attempts to open missing libraries before the script can fall back.
	if not ClassDB.class_exists(MESHER_CLASS) and has_binary():
		GDExtensionManager.load_extension(DESCRIPTOR)
	if (
		not ClassDB.class_exists(MESHER_CLASS)
		or not ClassDB.class_has_method(MESHER_CLASS, &"build_arrays")
	):
		return ""
	return "native-%s" % ClassDB.class_call_static(MESHER_CLASS, &"version")
