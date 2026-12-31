class_name Hand
extends Node3D
## A shaky hand that chases its target and never quite gets there.
## Only a held dish hits things. A solid hand sweeping the sink would smash everything in it.

const START := Vector3(0, 7, -2)
## How hard it chases its target, how fast it gets up to speed, and its limits when empty and when carrying.
## Much over 15 and a dish falls so far behind that it slips out, which is the point of butterfingers.
const SPEEDS: Array[Dictionary] = [
	{name = "Sluggish", chase = 6, response = 9, limit = 15, carrying = 15},
	{name = "Snappy", chase = 10, response = 20, limit = 30, carrying = 15},
	{name = "Very snappy", chase = 12, response = 30, limit = 40, carrying = 15},
	{name = "Butterfingers", chase = 10, response = 20, limit = 30, carrying = 30},
]
const DEFAULT_SPEED := 2
## The emoji skin tones, in the order of their slider.
const TONES := {
	"Yellow": Color("ffcc4d"), "Light": Color("f7dece"), "Medium-light": Color("f3d2a2"),
	"Medium": Color("d5ab88"), "Medium-dark": Color("af7e57"), "Dark": Color("7c533e"),
}
## In the order of their slider.
const SHIRTS := {
	"Red": Color("b83333"), "Orange": Color("d9702b"), "Yellow": Color("e0b53a"), "Green": Color("3f8f4f"), "Blue": Color("2f62b0"),
	"Purple": Color("74459e"), "Pink": Color("e07fa6"), "White": Color("f5f2eb"), "Gray": Color("85888c"), "Black": Color("26262a"),
}
const GRIP_OFFSET := Vector3(0, -0.35, -0.3)

var speed := DEFAULT_SPEED
var palm := Node3D.new()
var marker: MeshInstance3D
## Around one finger, for anyone who's been in the disposal.
var bandage: MeshInstance3D
var _arm: MeshInstance3D
var _knuckles: Array[Node3D] = []
var _velocity := Vector3.ZERO
var _curl := 0.0
var _skin := Shapes.plain(Color.WHITE, 0.45)
var _sleeve := Shapes.surface("knit", Color.WHITE, 0, 1, false)
## -1 for a right hand, whose thumb is on the left, and 1 for a left one.
var _side := -1.0
var _clock := 0.0


func _init() -> void:
	palm.position = START
	add_child(palm)
	Shapes.add_box(palm, Vector3(0.95, 0.32, 0.9), Vector3.ZERO, _skin, 0.14)
	for i in 5:
		var is_thumb := i == 4
		var knuckle := Node3D.new()
		knuckle.position = Vector3(-0.36 + i * 0.24, 0, -0.42)
		Shapes.add_box(knuckle, Vector3(0.24, 0.24, 0.65 if is_thumb else 0.85), Vector3(0, 0, -0.3 if is_thumb else -0.38), _skin, 0.12)
		palm.add_child(knuckle)
		_knuckles.append(knuckle)

	apply_look()
	bandage = Shapes.add_box(_knuckles[1], Vector3(0.5, 0.5, 0.75), Vector3(0, 0, -0.6), Shapes.plain(Color.WHITE, 0.45), 0.2)
	bandage.hide()

	_arm = Shapes.add_box(self, Vector3(0.6, 34, 0.6), Vector3.ZERO, _sleeve, 0.3)
	var yellow := Shapes.plain(Color(1, 0.8, 0))
	yellow.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	marker = Shapes.add(self, Shapes.torus(0.35, 0.04), yellow)
	marker.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	marker.layers = Shapes.UNREFLECTED


static func saved_tone() -> int:
	return clampi(Settings.read("skin tone", 0), 0, TONES.size() - 1)


static func saved_shirt() -> int:
	return clampi(Settings.read("shirt color", 0), 0, SHIRTS.size() - 1)


## Picks up the player's choice of hand, skin tone and shirt.
func apply_look() -> void:
	_side = 1.0 if Settings.read("left hand", false) else -1.0
	_skin.albedo_color = TONES.values()[saved_tone()]
	_sleeve.albedo_color = SHIRTS.values()[saved_shirt()]
	_knuckles[4].position = Vector3(0.5 * _side, 0, 0.15)


## The player's choice, as an index into SPEEDS.
static func saved_speed() -> int:
	var title: String = Settings.read("hand speed", "")
	var found := SPEEDS.find_custom(func(choice: Dictionary) -> bool: return choice.name == title)
	return DEFAULT_SPEED if found < 0 else found


## Where the fingers close.
func grip_point() -> Vector3:
	return palm.position + palm.quaternion * GRIP_OFFSET


func drive(target: Vector3, turn: Quaternion, is_gripping: bool, is_carrying: bool, dt: float) -> void:
	_clock += dt
	var tremble := Vector3(sin(_clock * 2.3), sin(_clock * 3.1), cos(_clock * 1.7)) * 0.12
	var feel := SPEEDS[speed]
	var wanted: Vector3 = ((target + tremble - palm.position) * feel.chase).limit_length(feel.carrying if is_carrying else feel.limit)
	_velocity += (wanted - _velocity) * (1 - exp(-feel.response * dt))
	palm.position += _velocity * dt
	palm.quaternion = palm.quaternion.slerp(turn, minf(8 * dt, 1)).normalized()

	_curl += ((1.35 if is_gripping else 0.15) - _curl) * (1 - exp(-18 * dt))
	for i in _knuckles.size():
		_knuckles[i].quaternion = Quaternion(Vector3.UP, -0.8 * _side if i == 4 else 0.0) * Quaternion(Vector3.RIGHT, -_curl)

	var wrist := palm.position + Vector3(0, 0, 0.3)
	var along := (Vector3(-6 * _side, 13, 17) - wrist).normalized()
	_arm.position = wrist + along * 17
	_arm.quaternion = Quaternion(Vector3.UP, along)


## Axis times angle, taking the short way round.
static func rotation_vector(from: Quaternion, to: Quaternion) -> Vector3:
	var delta := (to * from.inverse()).normalized()
	if delta.w < 0:
		delta = -delta
	var angle := delta.get_angle()
	return Vector3.ZERO if angle < 0.001 else delta.get_axis() * angle
