class_name Prop
extends RigidBody3D
## Anything the hand can pick up: a dish or a piece of clutter.

enum Layer { SCENERY = 1, FLOOR = 2, DISH = 4, SHARD = 8, CLUTTER = 16, FENCE = 32, SOLID = SCENERY | FLOOR }

## Exactly one of these is set.
var dish: DishKind
var clutter: ClutterKind
## Everything visible, which outlives the physics once the rack goes in.
var visual := Node3D.new()
## The visible box, in the prop's own space.
var box: AABB
## Velocity after the last tick, so the next one can see what a collision did to it.
var last_velocity := Vector3.ZERO
var was_hit := false
## Seconds spent on the floor, or negative if it hasn't touched it.
var floor_time := -1.0
var is_fried := false
## Pushed by the cat, and not picked up since.
var is_cats_fault := false
## The radio's, lit while it plays.
var power_light: MeshInstance3D
var _gunk := Node3D.new()


static func make_dish(kind: DishKind) -> Prop:
	var prop := Prop.new()
	prop.dish = kind
	prop.mass = kind.mass
	prop.angular_damp = 0.3
	prop.continuous_cd = true
	prop.collision_layer = Layer.DISH
	prop.collision_mask = Layer.SOLID | Layer.DISH | Layer.CLUTTER | Layer.FENCE
	prop._build_dish()
	prop._finish(0.025)
	return prop


static func make_clutter(kind: ClutterKind) -> Prop:
	var prop := Prop.new()
	prop.clutter = kind
	prop.mass = 3.0 if kind == ClutterKind.PAN else 1.5 if kind.name == "toaster" else 0.5
	prop.angular_damp = 0.5
	prop.collision_layer = Layer.CLUTTER
	prop.collision_mask = Layer.SOLID | Layer.DISH | Layer.CLUTTER
	prop._build_clutter()
	prop._finish(0)
	return prop


func _finish(bounce: float) -> void:
	add_child(visual)
	visual.add_child(_gunk)
	physics_material_override = PhysicsMaterial.new()
	physics_material_override.friction = 0.5
	physics_material_override.bounce = bounce
	can_sleep = false
	contact_monitor = true
	max_contacts_reported = 8
	body_entered.connect(_touch)
	for part: MeshInstance3D in visual.find_children("*", "MeshInstance3D", true, false):
		var place := part.transform
		var parent := part.get_parent()
		while parent != visual:
			place = parent.transform * place
			parent = parent.get_parent()
		var part_box := place * part.mesh.get_aabb()
		box = box.merge(part_box) if box.size else part_box


func title() -> String:
	return dish.name if dish else clutter.name


## Its box around its own center, when turned this way.
func bounds(turn: Basis) -> AABB:
	if dish:
		return dish.bounds(turn)
	var half := clutter.size / 2
	var reach := turn.x.abs() * half.x + turn.y.abs() * half.y + turn.z.abs() * half.z
	return AABB(-reach, reach * 2)


func world_bounds() -> AABB:
	var around := bounds(basis)
	around.position += position
	return around


## Resting contacts don't re-enter, so they're polled as well.
func update_contacts() -> void:
	for body in get_colliding_bodies():
		_touch(body)


func _touch(body: Node) -> void:
	was_hit = true
	if floor_time < 0 and body is CollisionObject3D and body.collision_layer == Layer.FLOOR:
		floor_time = 0


func teleport(to: Vector3, turn := Quaternion.IDENTITY) -> void:
	transform = Transform3D(Basis(turn), to)
	linear_velocity = Vector3.ZERO
	angular_velocity = Vector3.ZERO
	last_velocity = Vector3.ZERO
	reset_physics_interpolation()


## Stops being physical and rides along with the rack.
func ride(rack: Node3D) -> void:
	freeze = true
	collision_layer = 0
	collision_mask = 0
	visual.reparent(rack)


## Burnt black.
func char_black() -> void:
	coat(Color(0.03, 0.03, 0.03))


func coat(color: Color) -> void:
	for part: MeshInstance3D in visual.find_children("*", "MeshInstance3D", true, false):
		part.material_override = Shapes.plain(color, 0.95)


func look() -> StandardMaterial3D:
	match dish.name:
		"plate":
			return Shapes.glossy(Color(0.95, 0.94, 0.9), 0.35)
		"bowl":
			return Shapes.glossy(Color(0.16, 0.34, 0.46), 0.35)
		"mug":
			return Shapes.glossy(Color(0.62, 0.2, 0.13), 0.35)
		"glass":
			return Shapes.glossy(Color(0.75, 0.92, 0.95), 0.05, 0.35)
	return Shapes.surface("steel", Color.WHITE, 1, 0.8, false)


func wash_off() -> void:
	_gunk.queue_free()


func fill_with_gross_water() -> void:
	Shapes.add(visual, Shapes.cylinder(dish.base_radius * 0.95, 0.03), Shapes.plain(Shapes.GRIME, 0.1, 0, 0.9))


func _build_dish() -> void:
	var r := dish.radius
	var base := dish.base_radius
	var h := dish.height / 2
	var glaze := look()
	match dish.name:
		"sheet pan":
			var e := DishKind.SHEET_PAN_HALF
			Shapes.add_box(visual, Vector3(e.x * 2, 0.05, e.z * 2), Vector3(0, -0.05, 0), glaze)
			for side: float in [-1, 1]:
				Shapes.add_box(visual, Vector3(e.x * 2, 0.16, 0.06), Vector3(0, 0, side * e.z), glaze, 0.03)
				Shapes.add_box(visual, Vector3(0.06, 0.16, e.z * 2), Vector3(side * e.x, 0, 0), glaze, 0.03)
			Shapes.add_shape(self, Shapes.box_shape(e * 2))
		"plate":
			Shapes.add(visual, Shapes.lathe([
				Vector2(0, -h), Vector2(base, -h), Vector2(r, h - 0.03), Vector2(r, h), Vector2(base, -h + 0.06), Vector2(0, -h + 0.06),
			]), glaze)
			Shapes.add_shape(self, Shapes.disc_shape(r, dish.height))
		_:
			const WALL := 0.08
			Shapes.add(visual, Shapes.lathe([
				Vector2(0, -h), Vector2(base, -h), Vector2(r, h), Vector2(r - WALL, h), Vector2(base - WALL, -h + WALL), Vector2(0, -h + WALL),
			]), glaze)
			_add_hollow_shape()
	if dish.name == "mug":
		var handle := Shapes.add(visual, Shapes.torus(0.27, 0.06), glaze, Vector3(r + 0.12, 0, 0))
		handle.rotation.x = PI / 2
	if dish.handle_tip:
		var tip := dish.handle_tip
		var size := Vector3(tip.x - r, 0.12, 0.25)
		var middle := Vector3((tip.x + r) / 2, tip.y, 0)
		Shapes.add_box(visual, size, middle, Shapes.plain(Color(0.2, 0.2, 0.2), 0.45), 0.05)
		Shapes.add_shape(self, Shapes.box_shape(size), Transform3D(Basis.IDENTITY, middle))

	var grime := Shapes.plain(Shapes.GRIME, 0.35)
	for i in 5:
		var spread := base * randf_range(0.1, 0.6)
		var blob := Shapes.add(_gunk, Shapes.sphere(base * randf_range(0.12, 0.3)), grime,
			Vector3(cos(i * 1.3) * spread, -h + 0.09, sin(i * 1.3) * spread))
		blob.scale.y = 0.2


## Cups stay hollow so they can nest, swallow tines, and get stuck on things.
func _add_hollow_shape() -> void:
	const WALL := 0.1
	const SIDES := 10
	var r := dish.radius
	var base := dish.base_radius
	var lean := atan2(r - base, dish.height)
	var slant := Vector2(r - base, dish.height).length()
	Shapes.add_shape(self, Shapes.disc_shape(base, WALL), Transform3D(Basis.IDENTITY, Vector3(0, (WALL - dish.height) / 2, 0)))
	var side := Shapes.box_shape(Vector3(WALL, slant, 2 * r * tan(PI / SIDES)))
	for i in SIDES:
		var turn := Basis(Vector3.UP, TAU * i / SIDES)
		Shapes.add_shape(self, side, Transform3D(turn * Basis(Vector3.BACK, -lean), turn * Vector3((r + base) / 2 - WALL / 2, 0, 0)))


func _build_clutter() -> void:
	var size := clutter.size
	var h := size.y / 2
	var shape: Shape3D
	match clutter.name:
		"toaster":
			var black := Shapes.plain(Color.BLACK, 0.45)
			Shapes.add_box(visual, size, Vector3.ZERO, Shapes.surface("steel", Color.WHITE, 1, 0.7, false), 0.22)
			for z: float in [-0.2, 0.2]:
				Shapes.add_box(visual, Vector3(1.4, 0.02, 0.16), Vector3(0, h, z), black)
			Shapes.add_box(visual, Vector3(0.12, 0.14, 0.34), Vector3(size.x / 2 + 0.03, 0.2, 0), black, 0.05)
			shape = Shapes.box_shape(size)
		"cereal":
			Shapes.add_box(visual, size, Vector3.ZERO, Shapes.plain(Color(0.8, 0.42, 0.1), 0.45), 0.02)
			Shapes.add_box(visual, Vector3(1.1, 0.6, 0.52), Vector3(0, 0.45, 0), Shapes.plain(Color(0.95, 0.9, 0.75), 0.45), 0.01)
			Shapes.add_box(visual, Vector3(0.8, 0.5, 0.52), Vector3(0, -0.4, 0), Shapes.plain(Color(0.6, 0.12, 0.1), 0.45), 0.01)
			shape = Shapes.box_shape(size)
		"cookie jar":
			Shapes.add(visual, Shapes.lathe([Vector2(0, -h), Vector2(0.48, -h), Vector2(0.5, h - 0.25), Vector2(0, h - 0.25)]), Shapes.glossy(clutter.debris, 0.3))
			Shapes.add(visual, Shapes.lathe([Vector2(0, h - 0.25), Vector2(0.5, h - 0.25), Vector2(0.5, h - 0.05), Vector2(0, h)]),
				Shapes.surface("oak", Color.WHITE, 0, 1, false))
			shape = Shapes.disc_shape(0.5, size.y)
		"paper towels":
			Shapes.add(visual, Shapes.lathe([
				Vector2(0, -h), Vector2(0.45, -h), Vector2(0.45, h), Vector2(0.12, h), Vector2(0.12, h - 0.3), Vector2(0, h - 0.3),
			]), Shapes.plain(Color(0.93, 0.93, 0.93), 0.95))
			shape = Shapes.disc_shape(0.45, size.y)
		"dish soap":
			Shapes.add(visual, Shapes.lathe([Vector2(0, -h), Vector2(0.3, -h), Vector2(0.3, 0.25), Vector2(0.12, 0.45), Vector2(0, 0.45)]),
				Shapes.plain(Color(0.2, 0.6, 0.3), 0.1, 0, 0.8))
			Shapes.add(visual, Shapes.lathe([Vector2(0, 0.45), Vector2(0.13, 0.45), Vector2(0.09, h), Vector2(0, h)]), Shapes.plain(Color.WHITE, 0.4))
			shape = Shapes.disc_shape(0.3, size.y)
		"fruit":
			var skin: Color = [Color(0.65, 0.12, 0.1), Color(0.9, 0.48, 0.08)].pick_random()
			Shapes.add(visual, Shapes.sphere(h), Shapes.plain(skin, 0.35))
			Shapes.add_box(visual, Vector3(0.05, 0.2, 0.05), Vector3(0, h + 0.05, 0), Shapes.plain(Color(0.4, 0.25, 0.1), 0.45), 0.02)
			shape = SphereShape3D.new()
			shape.radius = h
		"plant":
			Shapes.add(visual, Shapes.lathe([
				Vector2(0, -h), Vector2(0.32, -h), Vector2(0.46, -0.1), Vector2(0.38, -0.1), Vector2(0.36, -0.2), Vector2(0, -0.2),
			]), Shapes.plain(clutter.debris, 0.9))
			var leaf := Shapes.plain(Color(0.2, 0.42, 0.16), 0.6)
			for i in 11:
				var turn := Basis(Vector3.UP, i * 2.4) * Basis(Vector3.BACK, 0.15 + i * 0.06)
				var blade := Shapes.add(visual, Shapes.sphere(0.5), leaf)
				blade.transform = Transform3D(turn * Basis.from_scale(Vector3(0.1, 1, 0.28)), Vector3(0, -0.2, 0) + turn * Vector3(0, 0.5, 0))
			shape = Shapes.disc_shape(0.42, size.y)
		"radio":
			var front := size.z / 2
			var cream := Shapes.plain(Color(0.95, 0.9, 0.75), 0.45)
			var dark := Shapes.plain(Color(0.1, 0.09, 0.08), 0.6)
			var chrome := Shapes.plain(Color(0.8, 0.8, 0.8), 0.25, 1)
			Shapes.add_box(visual, size, Vector3.ZERO, Shapes.glossy(Color(0.7, 0.13, 0.1), 0.35), 0.14)
			Shapes.add_box(visual, Vector3(1.06, 0.9, 0.04), Vector3(-0.38, 0, front), cream, 0.02)
			for i in 5:
				Shapes.add_box(visual, Vector3(0.92, 0.08, 0.04), Vector3(-0.38, 0.32 - i * 0.16, front + 0.015), dark)
			var dial := Shapes.add(visual, Shapes.cylinder(0.3, 0.08), cream, Vector3(0.58, 0.12, front + 0.02))
			dial.rotation.x = PI / 2
			var needle := Shapes.add_box(visual, Vector3(0.05, 0.26, 0.03), Vector3(0.64, 0.2, front + 0.06), dark)
			needle.rotation.z = -0.6
			var antenna := Shapes.add(visual, Shapes.cylinder(0.035, 1.5), chrome, Vector3(0.44, h + 0.62, -0.2))
			antenna.rotation.z = 0.55
			Shapes.add(visual, Shapes.sphere(0.07), chrome, Vector3(0.05, h + 1.26, -0.2))
			Shapes.add(visual, Shapes.sphere(0.09), dark, Vector3(0.75, h, 0.12))
			var glow := Shapes.plain(Color(0.3, 1, 0.35))
			glow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
			power_light = Shapes.add(visual, Shapes.sphere(0.1), glow, Vector3(0.75, h, 0.12))
			shape = Shapes.box_shape(size)
		"cast iron pan":
			var iron := Shapes.plain(Color(0.07, 0.07, 0.07), 0.5, 0.3)
			var r := size.z / 2
			var middle := Vector3(r - size.x / 2, 0, 0)
			Shapes.add(visual, Shapes.lathe([
				Vector2(0, -h), Vector2(r - 0.15, -h), Vector2(r, h), Vector2(r - 0.1, h), Vector2(r - 0.24, -h + 0.1), Vector2(0, -h + 0.1),
			]), iron, middle)
			var handle := Vector3(size.x - r * 2 + 0.1, 0.14, 0.34)
			var grip := Vector3((size.x - handle.x) / 2, h - 0.12, 0)
			Shapes.add_box(visual, handle, grip, iron, 0.06)
			Shapes.add_shape(self, Shapes.box_shape(handle), Transform3D(Basis.IDENTITY, grip))
			Shapes.add_shape(self, Shapes.disc_shape(r, size.y), Transform3D(Basis.IDENTITY, middle))
			return
	Shapes.add_shape(self, shape)
