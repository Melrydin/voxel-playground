class_name WeatherController
extends Node3D
## Applies a deterministic weather cycle over terrain the camera can see.

const STATES: Dictionary[StringName, WeatherState] = {
	&"clear": preload("res://world/weather/states/clear.tres"),
	&"overcast": preload("res://world/weather/states/overcast.tres"),
	&"rain": preload("res://world/weather/states/rain.tres"),
	&"storm": preload("res://world/weather/states/storm.tres"),
	&"snow": preload("res://world/weather/states/snow.tres")
}
const TRANSITION_SECONDS := 6.0
const FLASH_INTERVAL := 14.0
const HEIGHT_FIELD_SNAP := 2.0
const HEIGHT_FIELD_Y := 13.0
const DEFAULT_CAPACITY := Vector2i(6000, 4000)
const LOW_CAPACITY := Vector2i(3000, 2000)

@export var auto_change_seconds: float = 0.0
@export var world_seed: int = 1
@export var lighting: OverworldLighting
@export var season_clock: SeasonClock
@export var cloud_texture: NoiseTexture2D

var weather_name: StringName = &"clear"
var _mix := WeatherMix.new()
var _random := RandomNumberGenerator.new()
var _until_change := 0.0
var _storm_time := 0.0
var _wind_offset := 0.0
var _applied: Dictionary = {}
var _refresh_pending := false

@onready var _rain: GPUParticles3D = $Rain
@onready var _snow: GPUParticles3D = $Snow
@onready var _height_field: GPUParticlesCollisionHeightField3D = $HeightField


func _ready() -> void:
	set_weather_seed(world_seed)
	_apply_weather()


## Fixed drop and flake capacity (x rain, y snow). Transitions never touch it, they use amount_ratio.
static func particle_capacity(low: bool) -> Vector2i:
	return LOW_CAPACITY if low else DEFAULT_CAPACITY


## Sets the capacity once, before the first emission; changing `amount` while emitting restarts the
## emitter, so a call during precipitation is refused.
func apply_particle_capacity(low: bool) -> void:
	if _rain.emitting or _snow.emitting:
		Log.warn("particle capacity stays fixed while precipitation emits", "Weather")
		return
	var capacity := particle_capacity(low)
	_rain.amount = capacity.x
	_snow.amount = capacity.y


func set_weather_seed(value: int) -> void:
	world_seed = value
	_random.seed = value
	_until_change = auto_change_seconds
	_rain.seed = posmod(value, 2147483647)
	_snow.seed = posmod(value + 17, 2147483647)
	cloud_texture.noise.seed = value
	RenderingServer.global_shader_parameter_set(&"cloud_noise", cloud_texture)


func set_weather(state_name: StringName, seconds: float) -> void:
	if not STATES.has(state_name):
		Log.warn("unknown weather: %s" % state_name, "Weather")
		return
	if weather_name != state_name:
		_storm_time = 0.0
	weather_name = state_name
	_mix.set_target(STATES[state_name], seconds)
	if is_node_ready():
		_apply_weather()


func follow(focus: Vector3) -> void:
	if global_position != focus:
		global_position = focus
		if _height_field.visible:
			_follow_height_field()


## The heightfield is independent of the emitter transform so clear-weather pans do no
## collision rendering. The padded field only needs to move when the snapped centre changes.
func _follow_height_field() -> void:
	var focus := global_position
	var center := Vector3(
		snappedf(focus.x, HEIGHT_FIELD_SNAP),
		focus.y + HEIGHT_FIELD_Y,
		snappedf(focus.z, HEIGHT_FIELD_SNAP)
	)
	if _height_field.global_position != center:
		_height_field.global_position = center


func update_height_field(_region: Vector2i) -> void:
	if _height_field.visible and not _refresh_pending:
		_refresh_pending = true
		_refresh_height_field.call_deferred()


func _refresh_height_field() -> void:
	_refresh_pending = false
	if _height_field.visible:
		RenderingServer.particles_collision_height_field_update(_height_field.get_base())


func _process(delta: float) -> void:
	advance_weather(delta)


func advance_weather(delta: float) -> void:
	if auto_change_seconds > 0.0:
		if _until_change <= 0.0:
			_until_change = auto_change_seconds
		while delta >= _until_change:
			_advance_interval(_until_change)
			delta -= _until_change
			_choose_weather()
			_until_change = auto_change_seconds
		_until_change -= delta
	_advance_interval(delta)


func _advance_interval(delta: float) -> void:
	var previous_wind: float = _applied.wind
	_mix.advance(delta)
	_apply_weather()
	# Integrate the frequency change so changing wind never retimes the whole animation.
	var wind: float = _applied.wind
	var offset := _wind_offset + (previous_wind + wind - 1.0) * delta / 3.0
	if _wind_offset != offset:
		_wind_offset = offset
		RenderingServer.global_shader_parameter_set(&"weather_wind_offset", _wind_offset)
	_advance_lightning(delta)


func _choose_weather() -> void:
	var choices: Array[StringName] = STATES.keys()
	choices.erase(weather_name)
	var choice := choices[_random.randi_range(0, choices.size() - 1)]
	set_weather(choice, minf(TRANSITION_SECONDS, auto_change_seconds))


func _advance_lightning(delta: float) -> void:
	if lighting == null or _applied.lightning <= 0.0:
		return
	_storm_time += delta
	if _storm_time >= FLASH_INTERVAL:
		_storm_time = fposmod(_storm_time, FLASH_INTERVAL)
		lighting.flash(_applied.lightning)


func _apply_weather() -> void:
	var values := _mix.current()
	if values == _applied:
		return
	_applied = values
	RenderingServer.global_shader_parameter_set(&"wind_strength", 2.0 * values.wind)
	RenderingServer.global_shader_parameter_set(&"wetness", values.wetness)
	RenderingServer.global_shader_parameter_set(&"cloud_cover", values.cloud_cover)
	_apply_particles(values.rain, values.snow)
	if lighting != null:
		lighting.set_weather_fog(values.fog_density, values.cloud_cover)
	if season_clock != null:
		season_clock.set_weather_snow(values.snow)


func _apply_particles(rain: float, snow: float) -> void:
	_rain.amount_ratio = rain
	_snow.amount_ratio = snow
	_rain.emitting = rain > 0.0
	_snow.emitting = snow > 0.0
	_rain.visible = _rain.emitting
	_snow.visible = _snow.emitting
	var collides := _rain.emitting or _snow.emitting
	if collides != _height_field.visible:
		_height_field.visible = collides
		if collides:
			_follow_height_field()
			update_height_field(Vector2i.ZERO)


func _exit_tree() -> void:
	RenderingServer.global_shader_parameter_set(&"wind_strength", 1.0)
	RenderingServer.global_shader_parameter_set(&"weather_wind_offset", 0.0)
	RenderingServer.global_shader_parameter_set(&"wetness", 0.0)
	RenderingServer.global_shader_parameter_set(&"cloud_cover", 0.0)
	if is_instance_valid(season_clock):
		season_clock.set_weather_snow(0.0)
	if is_instance_valid(lighting) and lighting.is_inside_tree():
		lighting.set_weather_fog(0.0, 0.0)
