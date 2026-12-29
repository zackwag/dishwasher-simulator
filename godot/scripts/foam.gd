class_name Foam
extends MultiMeshInstance3D
## What dish soap does in a dishwasher: creeps out across the floor from the middle of the door.

const COUNT := 260

var _spots: Array[Vector3] = []
var _sizes: Array[float] = []
var _delays: Array[float] = []
var _time := 0.0


func _init() -> void:
	material_override = Shapes.plain(Color(0.96, 0.98, 1), 0.55)
	layers = Shapes.UNREFLECTED
	multimesh = MultiMesh.new()
	multimesh.transform_format = MultiMesh.TRANSFORM_3D
	multimesh.mesh = Shapes.sphere(1)
	multimesh.instance_count = COUNT
	# It grows, so the box it's culled by can't come from its first frame.
	custom_aabb = AABB(Vector3(-12, -1, -2), Vector3(24, 4, 14))
	for i in COUNT:
		var reach := sqrt(randf()) * 8.5
		var angle := randf_range(0, PI)
		_spots.append(Vector3(cos(angle) * reach * 1.15, 0.1, sin(angle) * reach))
		_sizes.append(randf_range(0.35, 0.85) * (1.25 - reach / 14))
		_delays.append(reach / 1.9)
	update(0)


func update(dt: float) -> void:
	_time += dt
	for i in COUNT:
		var growth := smoothstep(0, 1.2, _time - _delays[i])
		# Never quite zero, which would make an invalid transform.
		var size := maxf(_sizes[i] * growth * (1 + 0.04 * sin(_time * 2 + _delays[i] * 9)), 0.001)
		multimesh.set_instance_transform(i, Transform3D(Basis.from_scale(Vector3(size, size * 0.8, size)), _spots[i]))
