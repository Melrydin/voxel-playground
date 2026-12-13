class_name OverworldLighting
extends Node3D

const FLASH_SECONDS := 0.15
const WEATHER_FOG := 0.011
const WEATHER_MIST := 0.075
const WEATHER_SUN_DIM := 0.65

const DAY_BACKGROUND := Color(0.60, 0.68, 0.66)
const TWILIGHT_BACKGROUND := Color(0.68, 0.43, 0.36)
const NIGHT_BACKGROUND := Color(0.065, 0.095, 0.17)
const DAY_AMBIENT := Color(0.86, 0.88, 0.80)
const TWILIGHT_AMBIENT := Color(0.95, 0.70, 0.57)
const NIGHT_AMBIENT := Color(0.48, 0.60, 0.86)
const SUNLIGHT := Color(1.0, 0.94, 0.85)
const HORIZON_SUNLIGHT := Color(1.0, 0.54, 0.28)

@export_range(1.0, 1800.0, 1.0, "or_greater", "suffix:s") var cycle_duration_seconds := 600.0
@export_range(0.0, 24.0, 0.01, "suffix:h") var time_of_day := 10.0:
	set(value):
		time_of_day = fposmod(value, 24.0)
		if is_node_ready():
			_apply_lighting()

var _weather_darkening := 0.0
var _flash_remaining := 0.0
var _flash_strength := 0.0

@onready var _environment: Environment = $WorldEnvironment.environment
@onready var _sun: DirectionalLight3D = $Sun
@onready var _moon: DirectionalLight3D = $Moon
@onready var _mist: FogMaterial = $GroundMist.material
@onready var _base_fog := _environment.fog_density
@onready var _base_mist := _mist.density


func _ready() -> void:
	_apply_lighting()


func _process(delta: float) -> void:
	_flash_remaining = maxf(0.0, _flash_remaining - delta)
	time_of_day += delta * 24.0 / maxf(cycle_duration_seconds, 1.0)


func set_weather_fog(density: float, darkening: float) -> void:
	_weather_darkening = clampf(darkening, 0.0, 1.0)
	_environment.fog_density = _base_fog + WEATHER_FOG * density
	_mist.density = _base_mist + WEATHER_MIST * density
	_apply_lighting()


func flash(strength: float) -> void:
	_flash_strength = clampf(strength, 0.0, 1.0)
	_flash_remaining = FLASH_SECONDS
	_apply_lighting()


func fit_to_map(size_m: float, river_x: float = 0.22) -> void:
	var center := size_m * 0.5
	var meadow: FogVolume = $GroundMist
	meadow.position = Vector3(center, 2.4, center)
	meadow.size = Vector3(size_m + 10.0, 1.6, size_m + 10.0)
	var river: FogVolume = $RiverMist
	river.position = Vector3(size_m * river_x, 2.4, center)
	river.size = Vector3(16.0, 1.8, size_m + 4.0)
	_fit_edges(size_m, center)


func _fit_edges(size_m: float, center: float) -> void:
	var back: FogVolume = $EdgeMistBack
	var front: FogVolume = $EdgeMistFront
	var left: FogVolume = $EdgeMistLeft
	var right: FogVolume = $EdgeMistRight
	back.position = Vector3(center, 5.0, -12.0)
	front.position = Vector3(center, 5.0, size_m + 12.0)
	left.position = Vector3(-12.0, 5.0, center)
	right.position = Vector3(size_m + 12.0, 5.0, center)
	back.size = Vector3(size_m + 60.0, 14.0, 32.0)
	front.size = back.size
	left.size = Vector3(32.0, 14.0, maxf(1.0, size_m - 4.0))
	right.size = left.size
	var ground: MeshInstance3D = $EdgeGround
	ground.position = Vector3(center, 1.8, center)
	var plane := ground.mesh as PlaneMesh
	plane.size = Vector2.ONE * (size_m + 300.0)


func _apply_lighting() -> void:
	var solar_angle := (time_of_day - 6.0) * TAU / 24.0
	var orbit := Basis(Vector3.UP, deg_to_rad(-40.0)) * Basis(Vector3.FORWARD, deg_to_rad(35.0))
	_sun.basis = orbit * Basis(Vector3.RIGHT, -solar_angle)
	_moon.basis = orbit * Basis(Vector3.RIGHT, -solar_angle + PI)
	var altitude := _sun.basis.z.y
	var daylight := smoothstep(-0.17, 0.43, altitude)
	var twilight := smoothstep(-0.32, 0.0, altitude) * (1.0 - smoothstep(0.0, 0.35, altitude))
	_sun.light_color = HORIZON_SUNLIGHT.lerp(SUNLIGHT, smoothstep(0.0, 0.55, altitude))
	_sun.light_energy = (
		2.0 * smoothstep(0.0, 0.52, altitude) * (1.0 - WEATHER_SUN_DIM * _weather_darkening)
	)
	_moon.light_energy = 0.42 * smoothstep(0.12, 0.65, -altitude)
	_sun.visible = _sun.light_energy > 0.0
	_moon.visible = _moon.light_energy > 0.0
	_apply_atmosphere(daylight, twilight)


func _apply_atmosphere(daylight: float, twilight: float) -> void:
	var background := NIGHT_BACKGROUND.lerp(DAY_BACKGROUND, daylight)
	var ambient := NIGHT_AMBIENT.lerp(DAY_AMBIENT, daylight)
	_environment.background_color = background.lerp(TWILIGHT_BACKGROUND, twilight)
	_environment.fog_light_color = _environment.background_color.lerp(Color.WHITE, 0.05 * daylight)
	_environment.ambient_light_color = ambient.lerp(TWILIGHT_AMBIENT, twilight)
	var brightness := lerpf(0.32, 0.85, daylight) + 0.22 * twilight
	var flash_energy := _flash_strength * _flash_remaining / FLASH_SECONDS
	_environment.ambient_light_energy = (
		brightness * (1.0 - 0.32 * _weather_darkening) + flash_energy
	)
