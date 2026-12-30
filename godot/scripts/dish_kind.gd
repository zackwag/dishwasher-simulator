class_name DishKind
## A type of dish. One unit is roughly 10 cm.

const SHEET_PAN_HALF := Vector3(1.6, 0.08, 1.0)

static var ALL: Array[DishKind] = [
	DishKind.new("plate", {radius = 1.2, base_radius = 0.7, height = 0.16, mass = 0.8, breaking_speed = 9.5, footprint = 1.5, is_flat = true}),
	DishKind.new("bowl", {radius = 0.85, base_radius = 0.4, height = 0.7, mass = 0.7, breaking_speed = 9.5, footprint = 3.0}),
	DishKind.new("mug", {radius = 0.5, base_radius = 0.48, height = 1.0, mass = 0.6, breaking_speed = 10.5, footprint = 1.1}),
	DishKind.new("glass", {radius = 0.42, base_radius = 0.34, height = 1.4, mass = 0.4, breaking_speed = 9.0, footprint = 0.8}),
	DishKind.new("pot", {radius = 1.05, base_radius = 1.0, height = 1.0, mass = 2.0, footprint = 5.5, handle_tip = Vector3(2.35, 0.3, 0)}),
	DishKind.new("sheet pan", {radius = 1.6, base_radius = 1.0, height = 0.16, mass = 1.2, footprint = 2.2, is_flat = true}),
]

var name: String
## Rim radius. For the sheet pan, half of its long side.
var radius: float
var base_radius: float
var height: float
var mass: float
## Change of speed in one impact that shatters the dish; the floor is less forgiving.
var breaking_speed := INF
## Rack floor area a well-placed dish takes up.
var footprint: float
## Flat dishes wash standing on edge; everything else washes face down.
var is_flat := false
## Tip of the long handle in dish space, the part that jams the door.
var handle_tip := Vector3.ZERO


func _init(kind_name: String, values: Dictionary) -> void:
	name = kind_name
	for key in values:
		set(key, values[key])


static func named(kind_name: String) -> DishKind:
	return ALL[ALL.find_custom(func(kind: DishKind) -> bool: return kind.name == kind_name)]


func is_breakable() -> bool:
	return is_finite(breaking_speed)


## The box around a dish turned this way, centered on the dish. Exact for cylinders and boxes.
func bounds(turn: Basis) -> AABB:
	var half: Vector3
	if name == "sheet pan":
		half = turn.x.abs() * SHEET_PAN_HALF.x + turn.y.abs() * SHEET_PAN_HALF.y + turn.z.abs() * SHEET_PAN_HALF.z
	else:
		var up := turn.y
		var lean := (Vector3.ONE - up * up).max(Vector3.ZERO)
		half = up.abs() * height / 2 + radius * Vector3(sqrt(lean.x), sqrt(lean.y), sqrt(lean.z))
	var box := AABB(-half, half * 2)
	return box.expand(turn * handle_tip) if handle_tip else box
