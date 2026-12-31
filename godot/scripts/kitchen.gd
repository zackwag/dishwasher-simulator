class_name Kitchen
extends Node3D
## Static scenery plus the moving rack and door.

const RACK_HOME := Vector3(3.6, 0.9, 0)
## Middle of the basin's floor.
const SINK_FLOOR := Vector3(-4.6, 4, -6.2)
## Inside width and depth.
const SINK_SIZE := Vector2(7, 5.2)
const COUNTER_TOP := 5.0
## Front edge of the countertop, which overhangs the cabinets a little.
const COUNTER_EDGE := -2.8
const COUNTER_BACK := -10.2
const FAUCET := Vector3(SINK_FLOOR.x, COUNTER_TOP, SINK_FLOOR.z - SINK_SIZE.y / 2 - 0.4)
## The garbage disposal's button.
const DISPOSAL := FAUCET + Vector3(2.3, 0, 0)
## Where the Rental's leak pools, in front of the sink.
const PUDDLE := Vector3(-2.6, 0, -0.6)
const PAINT := Color(0.36, 0.56, 0.52)
## How far the rack travels to be fully inside.
const RACK_TRAVEL := 6.2
const SHALLOW := 0.22
const BRIMMING := 0.96
const CAMERA_POSITION := Vector3(0, 19, 11.5)
const CAMERA_TARGET := Vector3(0, 3.4, -2.9)
const SUN_POSITION := Vector3(-7, 20, 9)

var level: Level
var camera := Camera3D.new()
var rack := AnimatableBody3D.new()
var door := Node3D.new()
var machine := Node3D.new()
var environment := Environment.new()
var tiles: MeshInstance3D
## The reflection lying on the tiles, if there is one.
var glare: MeshInstance3D
var _sun := DirectionalLight3D.new()
var _sky := PanoramaSkyMaterial.new()
var _water := MeshInstance3D.new()
## From the tap.
var _stream := MeshInstance3D.new()
## The two views through the window.
var _day: MeshInstance3D
var _night: MeshInstance3D


func _init(which: Level) -> void:
	level = which
	add_child(machine)
	_add_lights_and_camera()
	_add_room()
	_add_rack()
	set_night(false)


## Front of the tines, relative to the rack's center. Everything nearer the player is open.
func tine_edge() -> float:
	return -level.rack_size.z / 2 + 2.15


func set_night(is_night: bool) -> void:
	_day.visible = not is_night
	_night.visible = is_night
	_sun.light_color = Color(0.6, 0.74, 1) if is_night else Color(1, 0.94, 0.85)
	_sun.light_energy = 0.45 if is_night else 1.5
	_sky.energy_multiplier = 0.25 if is_night else 0.85
	environment.ambient_light_color = Color(0.25, 0.4, 0.9)
	environment.ambient_light_energy = 0.35 if is_night else 1.0
	environment.ambient_light_sky_contribution = 0.35 if is_night else 1.0
	# The browser's renderer clips anything brighter than white before it tone maps, so it gets gentler light.
	if RenderingServer.get_current_rendering_method() == "gl_compatibility":
		_sun.light_color = Color(0.6, 0.74, 1) if is_night else Color(1, 0.98, 0.95)
		_sun.light_energy = 0.3 if is_night else 0.6
		_sun.shadow_opacity = 0.8
		_sky.energy_multiplier = 0.35 if is_night else 1.1
		environment.ambient_light_sky_contribution = 0.6 if is_night else 1.0
		environment.tonemap_mode = Environment.TONE_MAPPER_LINEAR


## Swaps the floor for one with a hole in it.
func open_floor(mesh: Mesh) -> void:
	tiles.mesh = mesh
	tiles.position = Vector3.ZERO
	if glare:
		glare.mesh = mesh
		glare.position *= Vector3.UP


func set_water(depth: float, is_running: bool) -> void:
	var surface := SINK_FLOOR.y + depth
	var spout := FAUCET + Vector3(0, 1.2, 1.2)
	_water.position = Vector3(SINK_FLOOR.x, surface, SINK_FLOOR.z)
	_stream.visible = is_running
	_stream.position = Vector3(spout.x, (spout.y + surface) / 2, spout.z)
	_stream.scale.y = spout.y - surface


## Walls that only dishes notice, up around the sink while the opening pile tumbles in.
func make_sink_fence() -> StaticBody3D:
	const HEIGHT := 12.0
	var fence := StaticBody3D.new()
	fence.collision_layer = Prop.Layer.FENCE
	fence.collision_mask = 0
	fence.position = SINK_FLOOR
	fence.physics_material_override = PhysicsMaterial.new()
	fence.physics_material_override.friction = 0
	for side: float in [-1, 1]:
		Shapes.add_shape(fence, Shapes.box_shape(Vector3(SINK_SIZE.x + 1, HEIGHT, 0.5)),
			Transform3D(Basis.IDENTITY, Vector3(0, HEIGHT / 2, side * (SINK_SIZE.y / 2 + 0.05))))
		Shapes.add_shape(fence, Shapes.box_shape(Vector3(0.5, HEIGHT, SINK_SIZE.y + 1)),
			Transform3D(Basis.IDENTITY, Vector3(side * (SINK_SIZE.x / 2 + 0.05), HEIGHT / 2, 0)))
	return fence


## Pours over the counter's front edge.
static func make_overflow() -> Node3D:
	var overflow := Effects.waterfall(SINK_SIZE.x)
	overflow.position = Vector3(SINK_FLOOR.x, COUNTER_TOP, COUNTER_EDGE + 0.1)
	var size := Vector3(SINK_SIZE.x, 0.02, COUNTER_EDGE - SINK_FLOOR.z - SINK_SIZE.y / 2 + 0.1)
	_unlit_shadow(Shapes.add_box(overflow, size, Vector3(0, 0.02, -size.z / 2), _wet()))
	return overflow


static func _wet() -> StandardMaterial3D:
	return Shapes.glossy(Color(0.55, 0.68, 0.7), 0.06, 0.3)


static func _unlit_shadow(node: GeometryInstance3D) -> void:
	node.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF


func _add_lights_and_camera() -> void:
	camera.fov = 46
	camera.look_at_from_position(CAMERA_POSITION, CAMERA_TARGET)
	add_child(camera)

	_sun.look_at_from_position(SUN_POSITION, Vector3.ZERO)
	_sun.shadow_enabled = true
	# Wider than the real sun, for soft edges that sharpen where things touch.
	_sun.light_angular_distance = 4
	_sun.directional_shadow_mode = DirectionalLight3D.SHADOW_ORTHOGONAL
	_sun.directional_shadow_max_distance = 45
	add_child(_sun)

	_sky.panorama = load("res://textures/kitchen-light.hdr")
	environment.sky = Sky.new()
	environment.sky.sky_material = _sky
	environment.background_mode = Environment.BG_SKY
	environment.ambient_light_source = Environment.AMBIENT_SOURCE_SKY
	environment.reflected_light_source = Environment.REFLECTION_SOURCE_SKY
	environment.tonemap_mode = Environment.TONE_MAPPER_FILMIC
	environment.tonemap_white = 4
	environment.ssao_enabled = true
	environment.ssao_radius = 0.8
	var world := WorldEnvironment.new()
	world.environment = environment
	add_child(world)


func _add_solid(size: Vector3, at: Vector3, layer := Prop.Layer.SCENERY) -> void:
	var body := StaticBody3D.new()
	body.collision_layer = layer
	body.collision_mask = 0
	body.position = at
	body.physics_material_override = PhysicsMaterial.new()
	body.physics_material_override.friction = 0.5
	Shapes.add_shape(body, Shapes.box_shape(size))
	add_child(body)


func _add_room() -> void:
	tiles = Shapes.add_box(self, Vector3(60, 1, 40), Vector3(0, -0.5, 0), Shapes.surface("floor"))
	tiles.layers = Shapes.UNREFLECTED
	_add_solid(Vector3(60, 1, 40), Vector3(0, -0.5, 0), Prop.Layer.FLOOR)

	# Matte, or the floor picks up the window's glare from it.
	var wall := Shapes.surface("backsplash")
	wall.roughness_texture = null
	wall.roughness = 0.75
	# Big enough that the floor never reflects past its edges.
	Shapes.add_box(self, Vector3(160, 120, 0.2), Vector3(0, 58, -10.4), wall)
	_add_window()
	# Stops whatever gets thrown at it.
	_add_solid(Vector3(60, 30, 0.4), Vector3(0, 20, -10.5))

	var oak := Shapes.surface("oak", PAINT)
	var opening := level.rack_size.x + 0.4
	var left := RACK_HOME.x - opening / 2
	var right := RACK_HOME.x + opening / 2
	const FRONT := -3.2
	const DEPTH := 7.0
	const TOP := 4.6
	const MIDDLE := FRONT - DEPTH / 2
	const HALF := SINK_SIZE.x / 2
	# The left cabinets stop short of the sink's basin, which hangs down into them.
	for cabinet: Array in [
		[-20.0, SINK_FLOOR.x - HALF, TOP], [SINK_FLOOR.x - HALF, SINK_FLOOR.x + HALF, SINK_FLOOR.y - 0.2],
		[SINK_FLOOR.x + HALF, left, TOP], [right, 20.0, TOP],
	]:
		var size := Vector3(cabinet[1] - cabinet[0], cabinet[2], DEPTH)
		var at := Vector3((cabinet[0] + cabinet[1]) / 2, cabinet[2] / 2, MIDDLE)
		Shapes.add_box(self, size, at, oak)
		_add_solid(size, at)
	Shapes.add_box(self, Vector3(HALF * 2, TOP, 0.1), Vector3(SINK_FLOOR.x, TOP / 2, FRONT - 0.05), oak)
	_add_cabinet_doors(-20, left, FRONT, TOP, oak)
	_add_cabinet_doors(right, 20, FRONT, TOP, oak)
	_add_counter()
	_add_sink()

	var steel := Shapes.surface("steel", Color.WHITE, 1)
	Shapes.add_box(machine, Vector3(opening, TOP, 0.2), Vector3(RACK_HOME.x, TOP / 2, FRONT - DEPTH + 0.1), steel)
	Shapes.add_box(machine, Vector3(opening, 0.3, DEPTH), Vector3(RACK_HOME.x, 0.15, MIDDLE), steel)
	# Keeps dishes out of the open tub; the rack only enters it after dishes stop simulating.
	_add_solid(Vector3(opening, TOP, DEPTH), Vector3(RACK_HOME.x, TOP / 2, MIDDLE))

	var door_look := Shapes.surface("steel", Color.WHITE, 1, 0.9, false)
	match level.name:
		"The Rental":
			door_look = Shapes.plain(Color(0.85, 0.82, 0.73), 0.35)
		"The 1974":
			door_look = Shapes.plain(Color(0.62, 0.4, 0.07), 0.35)
	door.position = Vector3(RACK_HOME.x, 0.3, FRONT + 0.1)
	Shapes.add_box(door, Vector3(opening, 0.2, 4.3), Vector3(0, 0, 2.15), door_look, 0.06)
	Shapes.add_box(door, Vector3(opening * 0.6, 0.15, 0.15), Vector3(0, -0.2, 3.8), Shapes.surface("steel", Color.WHITE, 1, 1, false), 0.07)
	machine.add_child(door)
	_add_solid(Vector3(opening, 0.2, 4.3), Vector3(RACK_HOME.x, 0.3, FRONT + 2.25), Prop.Layer.FLOOR)


## Flat pictures of the garden, above the sink.
func _add_window() -> void:
	const SIZE := Vector2(7.4, 2.9)
	const CENTER := Vector3(SINK_FLOOR.x, 7.05, -10.28)
	var views: Array[MeshInstance3D] = []
	for view: String in ["day", "night"]:
		var picture := StandardMaterial3D.new()
		picture.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
		picture.albedo_texture = load("res://textures/window-%s.jpg" % view)
		picture.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
		var pane := QuadMesh.new()
		pane.size = SIZE
		views.append(Shapes.add(self, pane, picture, CENTER))
	_day = views[0]
	_night = views[1]

	var paint := Shapes.plain(Color(0.9, 0.9, 0.9), 0.5)
	for side: float in [-1, 1]:
		Shapes.add_box(self, Vector3(0.3, SIZE.y + 0.3, 0.3), CENTER + Vector3(side * SIZE.x / 2, 0, 0.1), paint, 0.03)
		Shapes.add_box(self, Vector3(SIZE.x, 0.3, 0.3), CENTER + Vector3(0, side * SIZE.y / 2, 0.1), paint, 0.03)
	Shapes.add_box(self, Vector3(0.16, SIZE.y, 0.16), CENTER + Vector3(0, 0, 0.08), paint, 0.03)
	Shapes.add_box(self, Vector3(SIZE.x + 0.9, 0.16, 0.6), CENTER + Vector3(0, -SIZE.y / 2 - 0.2, 0.25), paint, 0.04)


func _add_cabinet_doors(from: float, to: float, front: float, height: float, look: Material) -> void:
	var steel := Shapes.plain(Color(0.8, 0.8, 0.8), 0.3, 1)
	var count := ceili((to - from) / 3)
	var width := (to - from) / count
	for i in count:
		var x := from + (i + 0.5) * width
		var w := width - 0.16
		var h := height - 0.7
		var y := height / 2 + 0.2
		for side: float in [-1, 1]:
			Shapes.add_box(self, Vector3(w, 0.5, 0.14), Vector3(x, y + side * (h / 2 - 0.25), front), look, 0.04)
			Shapes.add_box(self, Vector3(0.5, h, 0.14), Vector3(x + side * (w / 2 - 0.25), y, front), look, 0.04)
		var hinge := 1.0 if i % 2 == 0 else -1.0
		Shapes.add(self, Shapes.sphere(0.11), steel, Vector3(x + hinge * (w / 2 - 0.25), y + h / 2 - 0.8, front + 0.17))


## Four slabs of marble around the hole for the sink.
func _add_counter() -> void:
	var marble := Shapes.surface("marble", Color.WHITE, 0, 0.6)
	var left := SINK_FLOOR.x - SINK_SIZE.x / 2
	var right := SINK_FLOOR.x + SINK_SIZE.x / 2
	var back := SINK_FLOOR.z - SINK_SIZE.y / 2
	var front := SINK_FLOOR.z + SINK_SIZE.y / 2
	for slab: Array in [
		[-20.0, left, COUNTER_BACK, COUNTER_EDGE], [right, 20.0, COUNTER_BACK, COUNTER_EDGE],
		[left, right, COUNTER_BACK, back], [left, right, front, COUNTER_EDGE],
	]:
		var size := Vector3(slab[1] - slab[0], 0.4, slab[3] - slab[2])
		var at := Vector3((slab[0] + slab[1]) / 2, COUNTER_TOP - 0.2, (slab[2] + slab[3]) / 2)
		# Square edges, so the slabs meet without a visible seam.
		Shapes.add_box(self, size, at, marble)
		_add_solid(size, at)


func _add_sink() -> void:
	var c := SINK_FLOOR
	var s := SINK_SIZE
	const WALL := 0.2
	var depth := COUNTER_TOP - c.y - 0.06
	var y := c.y + depth / 2
	var steel := Shapes.surface("steel", Color.WHITE, 1)
	var walls := [[Vector3(s.x, 0.2, s.y), Vector3(c.x, c.y - 0.1, c.z)]]
	for side: float in [-1, 1]:
		# Set just inside the marble, like an undermount sink's lip.
		walls.append([Vector3(s.x, depth, WALL), Vector3(c.x, y, c.z + side * (s.y - WALL + 0.1) / 2)])
		walls.append([Vector3(WALL, depth, s.y), Vector3(c.x + side * (s.x - WALL + 0.1) / 2, y, c.z)])
	for wall: Array in walls:
		Shapes.add_box(self, wall[0], wall[1], steel, 0.04)
		_add_solid(wall[0], wall[1])

	_water.mesh = Shapes.box(Vector3(s.x - WALL * 2, 0.02, s.y - WALL * 2))
	_stream.mesh = Shapes.box(Vector3(0.16, 1, 0.16), 0.07)
	for part: MeshInstance3D in [_water, _stream]:
		part.material_override = _wet()
		_unlit_shadow(part)
		add_child(part)
	set_water(SHALLOW, false)
	_add_faucet()

	Shapes.add(self, Shapes.cylinder(0.55, 0.02), Shapes.plain(Color(0.02, 0.02, 0.02), 0.4), c + Vector3(0, 0.01, 0))
	Shapes.add_box(self, Vector3(0.7, 0.24, 0.5), DISPOSAL + Vector3(0, 0.12, 0), steel, 0.06)
	Shapes.add(self, Shapes.cylinder(0.17, 0.16), Shapes.plain(Color(0.8, 0.08, 0.06), 0.3), DISPOSAL + Vector3(0, 0.3, 0))


## Scenery only, so it can't snag a dish.
func _add_faucet() -> void:
	var chrome := Shapes.plain(Color(0.85, 0.85, 0.85), 0.12, 1)
	Shapes.add_box(self, Vector3(1.7, 0.12, 0.42), FAUCET + Vector3(0, 0.1, 0), chrome, 0.06)
	Shapes.add_box(self, Vector3(0.24, 1.5, 0.24), FAUCET + Vector3(0, 0.8, 0), chrome, 0.12)
	for side: float in [-1, 1]:
		Shapes.add_box(self, Vector3(0.2, 0.4, 0.2), FAUCET + Vector3(side * 0.65, 0.3, 0), chrome, 0.1)
		Shapes.add_box(self, Vector3(0.5, 0.12, 0.12), FAUCET + Vector3(side * 0.78, 0.5, 0), chrome, 0.06)
	const RADIUS := 0.6
	for i in 15:
		var angle := PI * i / 14
		var bend := Shapes.add_box(self, Vector3(0.22, 0.32, 0.22),
			FAUCET + Vector3(0, 1.5 + sin(angle) * RADIUS, RADIUS - cos(angle) * RADIUS), chrome, 0.11)
		bend.rotation.x = angle
	Shapes.add_box(self, Vector3(0.24, 0.4, 0.24), FAUCET + Vector3(0, 1.35, RADIUS * 2), chrome, 0.08)


func _add_rack() -> void:
	var size := level.rack_size
	var wire := Shapes.glossy(Color(0.3, 0.36, 0.45), 0.3)
	_add_rack_shape(Shapes.box_shape(Vector3(size.x, 0.1, size.z)), Vector3(0, -0.05, 0))
	for side: float in [-1, 1]:
		_add_rack_shape(Shapes.box_shape(Vector3(size.x, 0.7, 0.1)), Vector3(0, 0.35, side * size.z / 2))
		_add_rack_shape(Shapes.box_shape(Vector3(0.1, 0.7, size.z)), Vector3(side * size.x / 2, 0.35, 0))
		for y: float in [0.05, 0.35, 0.65]:
			Shapes.add_box(rack, Vector3(size.x, 0.08, 0.08), Vector3(0, y, side * size.z / 2), wire, 0.04)
			Shapes.add_box(rack, Vector3(0.08, 0.08, size.z), Vector3(side * size.x / 2, y, 0), wire, 0.04)
	for i in floori(size.x / 0.4) + 1:
		Shapes.add_box(rack, Vector3(0.05, 0.05, size.z), Vector3(-size.x / 2 + i * 0.4, -0.03, 0), wire, 0.025)
	for i in floori(size.z / 0.8) + 1:
		Shapes.add_box(rack, Vector3(size.x, 0.05, 0.05), Vector3(0, -0.05, -size.z / 2 + i * 0.8), wire, 0.025)

	# Tines fill the back half, spaced for plates. The open front half is for everything else.
	var capsule := CapsuleShape3D.new()
	capsule.radius = 0.05
	capsule.height = 1
	for i in floori((size.x - 0.9) / 0.6 + 0.001) + 1:
		for z: float in [-size.z / 2 + 0.7, tine_edge() - 0.05]:
			if randf() >= level.missing_tines:
				var at := Vector3(-size.x / 2 + 0.5 + i * 0.6, 0.5, z)
				Shapes.add_box(rack, Vector3(0.1, 1, 0.1), at, wire, 0.05)
				_add_rack_shape(capsule, at)
	rack.sync_to_physics = false
	rack.collision_layer = Prop.Layer.SCENERY
	rack.collision_mask = 0
	rack.physics_material_override = PhysicsMaterial.new()
	rack.physics_material_override.friction = 0.6
	rack.position = RACK_HOME
	rack.rotation.z = -level.sag
	add_child(rack)


func _add_rack_shape(shape: Shape3D, at: Vector3) -> void:
	Shapes.add_shape(rack, shape, Transform3D(Basis.IDENTITY, at))
