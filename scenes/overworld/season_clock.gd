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


func _ready() -> void:
	set_season(season)


func _process(delta: float) -> void:
	if year_seconds > 0.0:
		set_season(season + delta / year_seconds * SeasonState.YEAR)


func set_season(value: float) -> void:
	season = fposmod(value, SeasonState.YEAR)
	RenderingServer.global_shader_parameter_set(&"season", season)
	RenderingServer.global_shader_parameter_set(&"snow_cover", SeasonState.snow_cover(season))
	var leafless := SeasonState.is_leafless(season)
	if leafless == _leafless:
		return
	_leafless = leafless
	if generator != null:
		generator.set_leafless(leafless)
