class_name Foam
extends MultiMeshInstance3D
## What dish soap does in a dishwasher, or in a sink.

var _spots: Array[Vector3] = []
var _sizes: Array[float] = []
var _delays: Array[float] = []
var _time := 0.0


## Creeps out across the floor from the middle of the door.
static func on_floor() -> Foam:
	var foam := Foam.new()
	for i in 260:
		var reach := sqrt(randf()) * 8.5
		var angle := randf_range(0, PI)
		foam._add(Vector3(cos(angle) * reach * 1.15, 0.1, sin(angle) * reach), randf_range(0.35, 0.85) * (1.25 - reach / 14), reach / 1.9)
	foam._fill()
	return foam


## Spreads across the sink from wherever the soap went in. It has to follow the water's surface.
static func in_sink(soap: Vector3) -> Foam:
	var foam := Foam.new()
	var room := Kitchen.SINK_SIZE / 2 - Vector2(0.4, 0.4)
	for i in 110:
		var spot := Vector3(randf_range(-room.x, room.x), 0, randf_range(-room.y, room.y))
		var reach := ((spot + Kitchen.SINK_FLOOR - soap) * Vector3(1, 0, 1)).length()
		foam._add(spot, randf_range(0.15, 0.4), reach / 3)
	foam._fill()
	return foam


func _init() -> void:
	material_override = Shapes.plain(Color(0.96, 0.98, 1), 0.55)
	layers = Shapes.UNREFLECTED
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = Shapes.sphere(1)
	# It grows, so the box it's culled by can't come from its first frame.
	custom_aabb = AABB(Vector3(-12, -1, -2), Vector3(24, 4, 14))


func _add(spot: Vector3, size: float, delay: float) -> void:
	_spots.append(spot)
	_sizes.append(size)
	_delays.append(delay)


func _fill() -> void:
	multimesh.instance_count = _spots.size()
	update(0)


func update(dt: float) -> void:
	_time += dt
	for i in _spots.size():
		var growth := smoothstep(0, 1.2, _time - _delays[i])
		# Never quite zero, which would make an invalid transform.
		var size := maxf(_sizes[i] * growth * (1 + 0.04 * sin(_time * 2 + _delays[i] * 9)), 0.001)
		multimesh.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(size, size * 0.8, size)), _spots[i]))
