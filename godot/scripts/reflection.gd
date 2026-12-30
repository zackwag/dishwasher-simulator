class_name Reflection
extends SubViewport
## A real-time planar reflection on the floor, drawn by a second camera mirrored below it.

var _camera := Camera3D.new()


func _init(kitchen: Kitchen) -> void:
	use_hdr_2d = true
	msaa_3d = Viewport.MSAA_2X
	_camera.fov = kitchen.camera.fov
	_camera.cull_mask = ~Shapes.UNREFLECTED
	const FLIP := Vector3(1, -1, 1)
	_camera.look_at_from_position(Kitchen.CAMERA_POSITION * FLIP, Kitchen.CAMERA_TARGET * FLIP)
	add_child(_camera)
	match_light(kitchen)

	var look := ShaderMaterial.new()
	look.shader = load("res://scripts/floor.gdshader")
	look.set_shader_parameter("mirror", get_texture())
	var plane := PlaneMesh.new()
	plane.size = Vector2(60, 13)
	var sheet := Shapes.add(kitchen, plane, look, Vector3(0, 0.004, 3.3))
	kitchen.glare = sheet
	sheet.layers = Shapes.UNREFLECTED
	sheet.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func match_light(kitchen: Kitchen) -> void:
	_camera.environment = kitchen.environment.duplicate()
	# The sheet is tone mapped along with the rest of the scene.
	_camera.environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR
	_camera.environment.ssao_enabled = false


func _process(_dt: float) -> void:
	# The same shape as the window, at half its size.
	size = get_tree().root.size / 2
