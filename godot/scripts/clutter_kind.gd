class_name ClutterKind
## Loose things that aren't dishes, to steer around, plow through, or throw.

static var ALL: Array[ClutterKind] = [
	ClutterKind.new("toaster", Vector3(1.9, 1.3, 1.1), "Clean. Also dead.", "That was a wedding present."),
	ClutterKind.new("cereal", Vector3(1.4, 2, 0.5), "Soup", "Breakfast is on the floor.", Color(0.85, 0.6, 0.25)),
	ClutterKind.new("cookie jar", Vector3(1, 1.4, 1), "Dough again", "Those were the good cookies.", Color(0.85, 0.83, 0.76)),
	ClutterKind.new("paper towels", Vector3(0.9, 1.9, 0.9), "Gone. Just gone.", "At least it's absorbent."),
	ClutterKind.new("dish soap", Vector3(0.6, 1.5, 0.6), "Empty", "Clean floor, anyway."),
	ClutterKind.new("fruit", Vector3(0.7, 0.7, 0.7), "Washed. Correct, actually.", "Bruised."),
	ClutterKind.new("plant", Vector3(1, 1.8, 1), "Hydrated. Traumatized.", "It had a name.", Color(0.66, 0.34, 0.2)),
]
## Where the music comes from, so there's exactly one.
static var RADIO := ClutterKind.new("radio", Vector3(2.1, 1.3, 0.7), "Easy listening. Very easy.", "That was our song.")
## Turns up in the sink. The only thing here that's ruined by a wash, and it costs you.
static var PAN := ClutterKind.new("cast iron pan", Vector3(3.4, 0.45, 2.2), "Rust", "The pan is fine. The floor isn't.")
## Right of the dishwasher, too close to the edge for anything to hide it.
const RADIO_SPOT := Vector2(9.3, -4.2)

var name: String
var size: Vector3
## How it comes out of a full wash.
var washed: String
var epitaph: String
## What spills out if it breaks on the floor. Clear means it just thuds.
var debris: Color


func _init(kind_name: String, box: Vector3, after_wash: String, last_words: String, spill := Color.TRANSPARENT) -> void:
	name = kind_name
	size = box
	washed = after_wash
	epitaph = last_words
	debris = spill


static func named(kind_name: String) -> ClutterKind:
	return ALL[ALL.find_custom(func(kind: ClutterKind) -> bool: return kind.name == kind_name)]


## Too tough for the disposal.
func is_metal() -> bool:
	return name in ["toaster", "radio", "cast iron pan"]


## Fills the counter on both sides of the sink, leaving out anything there's no room for.
## The radio comes last.
static func scatter(count: int) -> Array[Prop]:
	var sink_edge := Kitchen.SINK_SIZE.x / 2 + 0.2
	# There's always a toaster, because there's always a sink.
	var others := ALL.slice(1)
	others.shuffle()
	var kinds: Array[ClutterKind] = [ALL[0]]
	kinds.append_array(others)
	while kinds.size() < count:
		others = ALL.duplicate()
		others.shuffle()
		kinds.append_array(others)
	var props: Array[Prop] = []
	var taken: Array[Vector3] = [Vector3(RADIO_SPOT.x, RADIO_SPOT.y, Vector2(RADIO.size.x, RADIO.size.z).length() / 2)]
	for kind in kinds.slice(0, count):
		var radius := Vector2(kind.size.x, kind.size.z).length() / 2
		for attempt in 200:
			var spot := Vector2(randf_range(-12, 11), randf_range(-9.8 + radius, Kitchen.COUNTER_EDGE - radius))
			var is_clear := absf(spot.x - Kitchen.SINK_FLOOR.x) > sink_edge + radius and taken.all(
				func(other: Vector3) -> bool: return Vector2(other.x, other.y).distance_to(spot) > other.z + radius)
			if is_clear:
				taken.append(Vector3(spot.x, spot.y, radius))
				var prop := Prop.make_clutter(kind)
				prop.position = Vector3(spot.x, Kitchen.COUNTER_TOP + kind.size.y / 2 + 0.01, spot.y)
				prop.rotation.y = randf_range(-0.6, 0.6)
				props.append(prop)
				break
	var radio := Prop.make_clutter(RADIO)
	radio.position = Vector3(RADIO_SPOT.x, Kitchen.COUNTER_TOP + RADIO.size.y / 2 + 0.01, RADIO_SPOT.y)
	radio.rotation.y = -0.25
	props.append(radio)
	return props
