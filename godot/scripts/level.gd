class_name Level
## One of the three dishwashers.

enum Leak { NONE, DRIP, BURST }

static var ALL: Array[Level] = [
	Level.new({
		name = "The New One", blurb = "Easy. Roomy, level, and all its tines.",
		rack_size = Vector3(7, 3.1, 5.4), dish_count = 6, clutter_count = 2, pan_chance = 0.25,
	}),
	Level.new({
		name = "The Rental", blurb = "Medium. Cramped, and the rack sags.",
		rack_size = Vector3(5.4, 2.9, 5), dish_count = 7, clutter_count = 5, pan_chance = 0.5, multiplier = 1.5, leak = Leak.DRIP, sag = 0.12,
	}),
	Level.new({
		name = "The 1974", blurb = "Hard. Missing tines, a sticky rack, and a door that attacks.",
		rack_size = Vector3(6, 2.9, 5), dish_count = 8, clutter_count = 9, pan_chance = 0.75, multiplier = 2.0, leak = Leak.BURST,
		missing_tines = 0.35, shoves_needed = 3, slam_interval = 20.0,
	}),
]

var name: String
var blurb: String
## Usable rack space: width, clearance above the rack floor, depth.
var rack_size: Vector3
var dish_count: int
## Things left out on the counter, in the way.
var clutter_count: int
## How often a cast iron pan turns up among the dishes.
var pan_chance: float
## What a round's points are worth here.
var multiplier := 1.0
## What the sink's plumbing does partway through a round.
var leak := Leak.NONE
## Sideways tilt of the rack, in radians.
var sag := 0.0
var missing_tines := 0.0
var shoves_needed := 1
## Seconds between unprovoked door slams.
var slam_interval := INF


func _init(values: Dictionary) -> void:
	for key in values:
		set(key, values[key])


## Random dishes that take at most half the rack floor, so a solution always exists.
func random_dishes() -> Array[DishKind]:
	var smallest := DishKind.named("glass")
	var budget := rack_size.x * rack_size.z * 0.5
	var picks: Array[DishKind] = []
	for n in range(dish_count - 1, -1, -1):
		var room := budget - n * smallest.footprint
		var options := DishKind.ALL.filter(func(kind: DishKind) -> bool: return kind.footprint <= room)
		var pick: DishKind = options.pick_random() if options else smallest
		budget -= pick.footprint
		picks.append(pick)
	return picks


## Positions are relative to the center of the rack floor.
func contains(p: Vector3) -> bool:
	# Any higher would take in the counter, which the rack slides under.
	return absf(p.x) < rack_size.x / 2 + 0.3 and absf(p.z) < rack_size.z / 2 + 0.3 and p.y > -0.3 and p.y < rack_size.y + 1


## True when nothing sticks out far enough to stop the door.
func door_clears(box: AABB) -> bool:
	var slack := 0.25
	return (box.position.x > -rack_size.x / 2 - slack and box.end.x < rack_size.x / 2 + slack
		and box.position.z > -rack_size.z / 2 - slack and box.end.z < rack_size.z / 2 + slack
		and box.end.y < rack_size.y + slack)
