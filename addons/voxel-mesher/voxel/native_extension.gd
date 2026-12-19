@tool
class_name NativeExtension
extends RefCounted
## Checks the C++ extension once and answers what it offers. Everything native is
## required — there is no script fallback; nothing here knows what the native classes compute.

const MESHER_CLASS := &"VoxelMesherNative"
# Literal addon paths: the binaries ship inside the addon, so a host project only copies it.
const DESCRIPTOR := "res://addons/voxel-mesher/voxel/native/bin/voxel_native.gdextension.cfg"
const LIBRARY := "res://addons/voxel-mesher/voxel/native/bin/libvoxel_native.linux.template_%s.x86_64.so"
# TODO add the windows .dll / macOS .dylib names and let has_binary() pick per platform,
# once the distribution target is fixed and those binaries are built and committed.

static var _id := _load_id()
static var _report_mutex := Mutex.new()
static var _reported: Dictionary[StringName, bool] = {}


## "native-<version>" when the library is loaded, otherwise "missing".
static func backend_id() -> String:
	return _id if is_loaded() else "missing"


static func is_loaded() -> bool:
	return not _id.is_empty()


static func has_binary() -> bool:
	if is_loaded():
		return true
	if not OS.has_feature("linux") or not OS.has_feature("x86_64"):
		return false
	var mode := "debug" if OS.is_debug_build() else "release"
	var library := LIBRARY % mode
	var exported := OS.get_executable_path().get_base_dir().path_join(library.get_file())
	return (
		FileAccess.file_exists(DESCRIPTOR)
		and (FileAccess.file_exists(library) or FileAccess.file_exists(exported))
	)


## True when the extension is loaded and `native_class` offers `method`. An older library lacks newer methods.
static func has_native_method(native_class: StringName, method: StringName) -> bool:
	return (
		is_loaded()
		and ClassDB.class_exists(native_class)
		and ClassDB.class_has_method(native_class, method)
	)


## Several region workers can encounter the same missing method at once.
static func report_missing(method: StringName) -> void:
	_report_mutex.lock()
	var first := not _reported.has(method)
	_reported[method] = true
	_report_mutex.unlock()
	if first:
		VoxelLog.error(
			"voxel_native is not loaded or too old for %s (see native/README.md)" % method,
			"NativeExtension"
		)


static func _load_id() -> String:
	# Godot 4.8 crashes on shutdown when its first editor scan discovers the extension.
	if not ClassDB.class_exists(MESHER_CLASS) and has_binary():
		GDExtensionManager.load_extension(DESCRIPTOR)
	if (
		not ClassDB.class_exists(MESHER_CLASS)
		or not ClassDB.class_has_method(MESHER_CLASS, &"build_arrays")
		or not ClassDB.class_has_method(MESHER_CLASS, &"version")
	):
		return ""
	return "native-%s" % ClassDB.class_call_static(MESHER_CLASS, &"version")
