class_name Cat
extends Node3D
## Wanders in, pushes things off the counter, and naps in the rack. Has no physics, only opinions.

enum Mood { PROWLING, SWATTING, SHOWING_OFF, JUMPING_IN, NAPPING, HELD, LANDING, LEAVING }

## Where to pick it up, in its own space.
const SCRUFF := Vector3(0, 1.9, 0.6)

var mood := Mood.PROWLING
## Things it still means to push off.
var grudges := 2
## Sometimes there's something it wants the player to see first.
var is_shameless := randf() < 0.5
var mood_time := 0.0
## Where it comes down once it's let go of.
var landing := Vector3.ZERO
var _legs: Array[Node3D] = []
var _tail := Node3D.new()
var _clock := 0.0
var _jump_from := Vector3.ZERO
## Zero when it isn't mid-jump.
var _jump := 0.0


func _init() -> void:
	var fur := Shapes.plain(Color(0.82, 0.45, 0.16), 0.95)
	var cream := Shapes.plain(Color(0.95, 0.86, 0.72), 0.95)
	var dark := Shapes.plain(Color(0.05, 0.05, 0.05), 0.2)
	# It faces +z.
	_ball(self, Vector3(0.85, 0.85, 1.9), Vector3(0, 0.95, 0), fur)
	_ball(self, Vector3(0.6, 0.55, 0.7), Vector3(0, 0.85, 0.65), cream)
	_ball(self, Vector3(0.78, 0.7, 0.7), Vector3(0, 1.55, 1), fur)
	_ball(self, Vector3(0.36, 0.26, 0.26), Vector3(0, 1.43, 1.3), cream)
	_ball(self, Vector3(0.09, 0.07, 0.07), Vector3(0, 1.5, 1.43), dark)
	for side: float in [-1, 1]:
		_ball(self, Vector3(0.12, 0.15, 0.08), Vector3(side * 0.18, 1.66, 1.3), dark)
		var ear := CylinderMesh.new()
		ear.top_radius = 0
		ear.bottom_radius = 0.15
		ear.height = 0.34
		Shapes.add(self, ear, fur, Vector3(side * 0.23, 1.95, 0.97))
		for z: float in [-0.6, 0.6]:
			var leg := Node3D.new()
			leg.position = Vector3(side * 0.25, 0.75, z)
			_ball(leg, Vector3(0.22, 0.8, 0.24), Vector3(0, -0.37, 0), fur)
			_ball(leg, Vector3(0.24, 0.16, 0.32), Vector3(0, -0.68, 0.05), cream)
			add_child(leg)
			_legs.append(leg)
	var pink := Shapes.plain(Color(0.75, 0.2, 0.3), 0.8)
	for angle: float in [-PI / 4, PI / 4]:
		Shapes.add_box(self, Vector3(0.4, 0.1, 0.1), Vector3(0, 0.86, -0.94), pink, 0.05).rotation.z = angle
	_tail.position = Vector3(0, 1.15, -0.85)
	for i in 7:
		var bend := i / 6.0
		_ball(_tail, Vector3(0.2, 0.3, 0.2), Vector3(0, bend * 1.1, -0.35 * sin(bend * PI / 2)), cream if i == 6 else fur)
	add_child(_tail)


func _ball(parent: Node3D, size: Vector3, at: Vector3, look: Material) -> void:
	Shapes.add(parent, Shapes.sphere(0.5), look, at).scale = size


func become(next: Mood) -> void:
	mood = next
	mood_time = 0
	_jump = 0


func is_catchable() -> bool:
	return mood != Mood.LANDING and mood != Mood.LEAVING


func scruff() -> Vector3:
	return transform * SCRUFF


## Hangs sideways with its back end down, on the side the arm doesn't hide: 1 for a left hand, -1 for a right one.
func dangle(grip: Vector3, side: float) -> void:
	rotation = Vector3(-0.7, -side * PI / 2, 0)
	position = grip - basis * SCRUFF


func idle(dt: float) -> void:
	_clock += dt
	mood_time += dt
	_tail.rotation = Vector3(minf(mood_time * 2, 1) if mood == Mood.SHOWING_OFF else 0.0, 0, sin(_clock * 2.2) * 0.4)
	for leg in _legs:
		leg.visible = mood != Mood.NAPPING


## Turns its back on the player.
func show_off(dt: float) -> void:
	rotation.y = rotate_toward(rotation.y, PI, dt * 8)


## True once it gets there. Big changes in height are jumped.
func move_to(goal: Vector3, dt: float, speed := 3.5) -> bool:
	var offset := goal - position
	rotation.x = 0
	if Vector2(offset.x, offset.z).length() > 0.05:
		rotation.y = rotate_toward(rotation.y, atan2(offset.x, offset.z), dt * 8)
	if _jump > 0 or absf(offset.y) > 0.5:
		if _jump == 0:
			_jump_from = position
		_jump = minf(_jump + dt / 0.7, 1)
		position = _jump_from.lerp(goal, _jump) + Vector3.UP * sin(_jump * PI) * 1.8
		if _jump < 1:
			return false
		_jump = 0
		return true
	for i in _legs.size():
		_legs[i].rotation.x = sin(_clock * 11 + (0.0 if i == 0 or i == 3 else PI)) * 0.45
	position = position.move_toward(goal, speed * dt)
	return position == goal
