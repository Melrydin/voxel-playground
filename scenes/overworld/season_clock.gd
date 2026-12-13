class_name SeasonClock
extends Node
## Moves the year: pushes the season and its snow cover into the global shader parameters and
## swaps the oaks for their bare twins when the leafless window starts or ends. Nothing is
## rebuilt; a frozen clock (year_seconds = 0) costs nothing per frame.

@export var season: float = 1.0
## Seconds for a whole year; 0 keeps the season still.
@export var year_seconds: float = 0.0
@export var generator: DioramaGenerator

var _leafless := false
var _weather_snow := 0.0


func _ready() -> void:
	set_season(season)


func _process(delta: float) -> void:
	if year_seconds > 0.0:
		set_season(season + delta / year_seconds * SeasonState.YEAR)


func set_season(value: float) -> void:
	season = fposmod(value, SeasonState.YEAR)
	RenderingServer.global_shader_parameter_set(&"season", season)
	_apply_snow_cover()
	var leafless := SeasonState.is_leafless(season)
	if leafless == _leafless:
		return
	_leafless = leafless
	if generator != null:
		generator.set_leafless(leafless)


func set_weather_snow(amount: float) -> void:
	_weather_snow = clampf(amount, 0.0, 1.0)
	_apply_snow_cover()


func snow_cover() -> float:
	return maxf(_weather_snow, SeasonState.snow_cover(season))


func _apply_snow_cover() -> void:
	RenderingServer.global_shader_parameter_set(&"snow_cover", snow_cover())
