extends SceneTree
## Reports what a Forward+ compositor callback can access, without replacing terrain.

const CATEGORY := "TerrainIntegration"
const CALLBACKS: Array[CompositorEffect.EffectCallbackType] = [
	CompositorEffect.EFFECT_CALLBACK_TYPE_PRE_OPAQUE,
	CompositorEffect.EFFECT_CALLBACK_TYPE_POST_OPAQUE,
	CompositorEffect.EFFECT_CALLBACK_TYPE_POST_SKY,
	CompositorEffect.EFFECT_CALLBACK_TYPE_PRE_TRANSPARENT,
	CompositorEffect.EFFECT_CALLBACK_TYPE_POST_TRANSPARENT,
]
const LABELS := ["pre opaque", "post opaque", "post sky", "pre transparent", "post transparent"]


class InspectPass:
	extends CompositorEffect
	var report: Callable
	var _reported := false

	func _render_callback(stage: int, data: RenderData) -> void:
		if _reported:
			return
		var device := RenderingServer.get_rendering_device()
		var buffers := data.get_render_scene_buffers() as RenderSceneBuffersRD
		if device == null or buffers == null:
			return
		_reported = true
		var color := buffers.get_color_texture(true)
		var depth := buffers.get_depth_texture(true)
		var target := device.framebuffer_create([color, depth])
		var resolved_depth := device.texture_get_format(buffers.get_depth_texture())
		var depth_attachment := bool(
			resolved_depth.usage_bits & RenderingDevice.TEXTURE_USAGE_DEPTH_STENCIL_ATTACHMENT_BIT
		)
		report.call_deferred(stage, OS.get_thread_caller_id(), target.is_valid(), depth_attachment)
		if target.is_valid():
			device.free_rid(target)


var _reported_stages := 0


func _initialize() -> void:
	_start.call_deferred()


func _start() -> void:
	Log.min_level = Log.Level.INFO
	if RenderingServer.get_current_rendering_method() != "forward_plus":
		Log.error("the compositor probe needs Forward+", CATEGORY)
		quit(1)
		return
	var world := WorldEnvironment.new()
	world.environment = Environment.new()
	world.compositor = _build_compositor()
	root.add_child(world)
	var camera := Camera3D.new()
	camera.position.z = 3.0
	root.add_child(camera)
	var reference := MeshInstance3D.new()
	reference.mesh = BoxMesh.new()
	root.add_child(reference)
	create_timer(10.0).timeout.connect(_finish)


func _build_compositor() -> Compositor:
	var compositor := Compositor.new()
	var effects: Array[CompositorEffect] = []
	for stage in CALLBACKS:
		var effect := InspectPass.new()
		effect.effect_callback_type = stage
		effect.access_resolved_depth = true
		effect.report = _report
		effects.append(effect)
	compositor.compositor_effects = effects
	return compositor


func _report(
	stage: int, thread: int, framebuffer_valid: bool, resolved_depth_attachment: bool
) -> void:
	(
		Log
		. info(
			(
				"%s: main device on thread %d, viewport color/depth framebuffer=%s, resolved depth attachment=%s"
				% [LABELS[stage], thread, framebuffer_valid, resolved_depth_attachment]
			),
			CATEGORY
		)
	)
	_reported_stages += 1
	if _reported_stages == CALLBACKS.size():
		RenderingServer.frame_post_draw.connect(_finish, CONNECT_ONE_SHOT | CONNECT_DEFERRED)


func _finish() -> void:
	Log.info("observed %d/%d camera callbacks" % [_reported_stages, CALLBACKS.size()], CATEGORY)
	quit(0 if _reported_stages == CALLBACKS.size() else 1)
