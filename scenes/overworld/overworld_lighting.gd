extends Node3D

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

@onready var _environment: Environment = $WorldEnvironment.environment
@onready var _sun: DirectionalLight3D = $Sun
@onready var _moon: DirectionalLight3D = $Moon


func _ready() -> void:
	_apply_lighting()


func _process(delta: float) -> void:
	time_of_day += delta * 24.0 / maxf(cycle_duration_seconds, 1.0)


func _apply_lighting() -> void:
	var solar_angle := (time_of_day - 6.0) * TAU / 24.0
	var orbit := Basis(Vector3.UP, deg_to_rad(-40.0)) * Basis(Vector3.FORWARD, deg_to_rad(35.0))
	_sun.basis = orbit * Basis(Vector3.RIGHT, -solar_angle)
	_moon.basis = orbit * Basis(Vector3.RIGHT, -solar_angle + PI)
	var altitude := _sun.basis.z.y
	var daylight := smoothstep(-0.17, 0.43, altitude)
	var twilight := smoothstep(-0.32, 0.0, altitude) * (1.0 - smoothstep(0.0, 0.35, altitude))
	_sun.light_color = HORIZON_SUNLIGHT.lerp(SUNLIGHT, smoothstep(0.0, 0.55, altitude))
	_sun.light_energy = 2.0 * smoothstep(0.0, 0.52, altitude)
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
	_environment.ambient_light_energy = lerpf(0.32, 0.85, daylight) + 0.22 * twilight
