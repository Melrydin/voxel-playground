@tool
class_name AssetPlacer
## The asset families placers pick from, and how far an asset reaches from its pivot.

const OAKS: Array[StringName] = [&"oak_1", &"oak_2", &"oak_3"]
const BUSHES: Array[StringName] = [&"bush_1", &"bush_2", &"bush_3"]


## Widest horizontal reach of any voxel from the pivot; turning by 90° keeps it.
static func footprint_of(asset: VoxelAsset) -> int:
	var footprint := footprint_rect_of(asset)
	return maxi(
		maxi(-footprint.position.x, footprint.end.x), maxi(-footprint.position.y, footprint.end.y)
	)


static func footprint_rect_of(asset: VoxelAsset) -> Rect2i:
	var bounds := asset.bounds()
	var low := Vector3i(bounds.position) - asset.pivot
	var high := Vector3i(bounds.end) - asset.pivot
	return Rect2i(low.x, low.z, high.x - low.x, high.z - low.z)
