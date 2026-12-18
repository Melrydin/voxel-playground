@tool
class_name VoxelDownsampler
## Halves an asset's resolution for its shadow copy. Coarse cell c covers the fine cells
## pivot + 2c + {0,1}³, so the copy lands on the full asset at any pivot. The copy's pivot
## is zero and it is drawn at twice the voxel size.

## A coarse cell is solid from this many of its 8 fine cells on: a copy that pokes out of the
## full surface would shade that surface itself.
const SOLID_THRESHOLD := 5

const NATIVE_CLASS := &"VoxelDownsamplerNative"

static var _has_downsample := NativeExtension.has_native_method(NATIVE_CLASS, &"downsample_chunks")


## Native-only: without the library this warns once and returns an empty copy, so the missing
## build shows up as no far copy instead of a crash.
static func downsample(asset: VoxelAsset) -> VoxelAsset:
	var coarse := VoxelAsset.new()
	coarse.name = asset.name
	coarse.palette = asset.palette
	if not _has_downsample:
		NativeExtension.report_missing(&"downsample_chunks")
		return coarse
	var chunks: Dictionary = {}
	for key in asset.grid.chunk_keys():
		chunks[key] = asset.grid.get_chunk(key)
	var result: Dictionary = ClassDB.class_call_static(
		NATIVE_CLASS,
		&"downsample_chunks",
		chunks,
		asset.pivot,
		_hidden_flags(asset.palette),
		SOLID_THRESHOLD
	)
	for key: Vector3i in result:
		coarse.grid.set_chunk(key, result[key])
	return coarse


static func _hidden_flags(palette: VoxelPalette) -> PackedByteArray:
	var flags := PackedByteArray()
	flags.resize(VoxelPalette.MAX_MATERIALS + 1)
	for index in palette.materials.size():
		flags[index + 1] = int(palette.materials[index].hidden)
	return flags
