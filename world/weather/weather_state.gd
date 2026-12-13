class_name WeatherState
extends Resource

@export_range(0.0, 1.0) var rain := 0.0
@export_range(0.0, 1.0) var snow := 0.0
@export_range(0.0, 1.0) var wind := 0.5
@export_range(0.0, 1.0) var cloud_cover := 0.0
@export_range(0.0, 1.0) var fog_density := 0.0
@export_range(0.0, 1.0) var lightning := 0.0


func get_values() -> Dictionary:
	return {
		"rain": rain,
		"snow": snow,
		"wind": wind,
		"cloud_cover": cloud_cover,
		"fog_density": fog_density,
		"lightning": lightning
	}
