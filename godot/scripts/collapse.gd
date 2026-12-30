class_name Collapse
extends Node3D
## What a minute of overflowing does to the floor: cracks, then a hole, and everything loose goes down it.

## Seconds of overflow until the floor softens, cracks and gives way.
const SOFT := 20.0
const CRACKING := 40.0
const GIVING_WAY := 60.0

const CENTER := Vector3(-0.4, 0, 0.35)
## Half the hole's width and depth.
const REACH := Vector2(8.3, 3.35)
const SIDES := 48
const BOTTOM := -14.0
const GRAVITY := 20.0

var _cracks: MeshInstance3D
var _time := 0.0
var _pieces: Array[Piece] = []


class Piece:
	var node: Node3D
	var velocity: Vector3
	var spin: Vector3
	## Seconds until it lets go.
	var delay: float


func crack(growth: float) -> void:
	if not _cracks:
		_cracks = _add(_crack_mesh(), Shapes.plain(Color(0.03, 0.025, 0.02), 1), 0.016)
		_cracks.position += Kitchen.PUDDLE
	_cracks.scale = Vector3(growth, 1, growth)


## `loose` is whatever isn't nailed down. Nothing here collides, so nothing gets stuck on the way.
func give_way(kitchen: Kitchen, loose: Array[Node3D]) -> void:
	if _cracks:
		_cracks.hide()
	_dig(kitchen)
	_break_tiles()
	for node in loose:
		_toss(node)
	_drop(kitchen.door, Vector3.ZERO, Vector3(2, 0, 0.3), 0.35)
	_drop(kitchen.rack, Vector3.ZERO, Vector3(-0.5, 0.1, 0.4), 0.5)


func update(dt: float, camera: Camera3D) -> void:
	_time += dt
	# One jolt dying away, not a flicker.
	var shake := 0.35 * exp(-2.5 * _time)
	camera.position = Kitchen.CAMERA_POSITION + Vector3(sin(_time * 31), sin(_time * 37), 0) * shake
	for piece in _pieces:
		piece.delay -= dt
		if piece.delay > 0 or not piece.node.visible:
			continue
		piece.velocity.y -= GRAVITY * dt
		piece.node.position += piece.velocity * dt
		piece.node.quaternion = (Quaternion.from_euler(piece.spin * dt) * piece.node.quaternion).normalized()
		if piece.node.position.y < BOTTOM - 4:
			piece.node.hide()


func _drop(node: Node3D, velocity: Vector3, spin: Vector3, delay: float) -> void:
	var piece := Piece.new()
	piece.node = node
	piece.velocity = velocity
	piece.spin = spin
	piece.delay = delay
	_pieces.append(piece)
	# The floor's mirror looks up from below, where these are about to be.
	for part: MeshInstance3D in node.find_children("*", "MeshInstance3D", true, false):
		part.layers = Shapes.UNREFLECTED


## Throws something in an arc that ends in the hole, over the counter's edge if it's up there.
func _toss(node: Node3D) -> void:
	if node is RigidBody3D:
		node.freeze = true
	var is_up_high := node.position.y > Kitchen.SINK_FLOOR.y - 0.3
	var up := randf_range(10, 12) if is_up_high else randf_range(3, 5)
	var fall_time := (up + sqrt(up * up + 2 * GRAVITY * maxf(node.position.y, 0))) / GRAVITY
	var goal := CENTER + Vector3(clampf(node.position.x - CENTER.x, -6, 6), 0, randf_range(-1, 2))
	var across := (goal - node.position) / fall_time
	var spin := Vector3(randf_range(-4, 4), randf_range(-4, 4), randf_range(-4, 4))
	_drop(node, Vector3(across.x, up, across.z), spin, randf_range(0, 0.3))


# --- The hole ---

## The hole's jagged edge, a squarish oval.
static func rim(i: int) -> Vector3:
	var angle := TAU * i / SIDES
	var bulge := pow(pow(cos(angle), 4) + pow(sin(angle), 4), -0.25)
	var jag := absf(sin(i * 1.7 + 0.4))
	return CENTER + Vector3(cos(angle) * REACH.x * (1 - 0.07 * jag), 0, sin(angle) * REACH.y * (1 - 0.2 * jag)) * bulge


func _dig(kitchen: Kitchen) -> void:
	kitchen.open_floor(_floor_mesh())
	var dark := Shapes.plain(Color.BLACK)
	dark.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	_add(_wall_mesh(0, -0.7), Shapes.plain(Color(0.5, 0.42, 0.33), 1), 0)
	_add(_wall_mesh(-0.7, BOTTOM), dark, 0)
	_add(_lid_mesh(), dark, BOTTOM)
	# Layers of gloom, so things fade out on the way down.
	var gloom := Shapes.plain(Color.BLACK, 1, 0, 0.4)
	gloom.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	for y: float in [-2, -4, -6, -8, -10]:
		_add(_lid_mesh(), gloom, y)

	# Snapped joists, poking out from under the cabinets.
	var oak := Shapes.surface("oak")
	for i in 7:
		var length := randf_range(0.8, 2.2)
		var joist := _add(Shapes.box(Vector3(0.35, 0.5, length)), oak, -1)
		joist.position += CENTER + Vector3(-6.6 + i * 2.2, 0, length / 2 - 3.4)
		joist.rotation = Vector3(randf_range(0, 0.25), randf_range(-0.1, 0.1), 0)


func _break_tiles() -> void:
	const SIZE := 1.3
	for column in range(-6, 7):
		for row in range(-2, 3):
			var at := Vector3(column, 0, row) * SIZE
			if pow(at.x / REACH.x, 4) + pow(at.z / REACH.y, 4) > 0.75:
				continue
			at += CENTER
			var tile := Shapes.surface("floor", Color.WHITE, 0, 1, false)
			# Picks up the floor's pattern where it was.
			tile.uv1_offset = at * Shapes.DENSITY.floor
			var chunk := _add(Shapes.box(Vector3(SIZE - 0.05, 0.3, SIZE - 0.05)), tile, -0.15)
			chunk.position += at
			# The wettest part goes first.
			var delay := at.distance_to(Kitchen.PUDDLE) * 0.06 + randf_range(0, 0.2)
			_drop(chunk, Vector3(randf_range(-1, 1), 0, randf_range(-1, 1)), Vector3(randf_range(-3, 3), 0, randf_range(-3, 3)), delay)
	var oak := Shapes.surface("oak", Color.WHITE, 0, 1, false)
	for i in 12:
		var plank := _add(Shapes.box(Vector3(0.45, 0.15, randf_range(1.5, 3.2))), oak, -0.5)
		plank.position += CENTER + Vector3(randf_range(-6, 6), 0, randf_range(-1.5, 1.5))
		plank.rotation.y = randf_range(-0.6, 0.6)
		_drop(plank, Vector3(randf_range(-1, 1), randf_range(2, 7), randf_range(-1, 1)), Vector3(randf_range(-5, 5), randf_range(-2, 2), randf_range(-5, 5)), randf_range(0.1, 0.6))


func _add(mesh: Mesh, look: Material, height: float) -> MeshInstance3D:
	var node := Shapes.add(self, mesh, look, Vector3(0, height, 0))
	node.layers = Shapes.UNREFLECTED
	return node


## The whole floor, minus the hole.
static func _floor_mesh() -> Mesh:
	return _band_mesh(func(i: int) -> Vector3: return (rim(i) - CENTER).normalized() * 40, rim, Vector3.UP)


static func _wall_mesh(top: float, bottom: float) -> Mesh:
	return _band_mesh(func(i: int) -> Vector3: return rim(i) + Vector3.UP * top, func(i: int) -> Vector3: return rim(i) + Vector3.UP * bottom, Vector3.ZERO)


## Joins two loops of points. A `normal` of zero means facing the middle.
static func _band_mesh(from: Callable, to: Callable, normal: Vector3) -> Mesh:
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	for i in SIDES:
		points.append_array([from.call(i), to.call(i)])
		var facing := normal if normal else (CENTER - rim(i)).normalized()
		normals.append_array([facing, facing])
		var a := i * 2
		var b := (i + 1) % SIDES * 2
		indices.append_array([a, b, a + 1, a + 1, b, b + 1])
	return Shapes._build(points, normals, indices)


static func _lid_mesh() -> Mesh:
	return _band_mesh(func(_i: int) -> Vector3: return CENTER, rim, Vector3.UP)


## Crooked lines out from the puddle.
static func _crack_mesh() -> Mesh:
	const ARMS := 9
	const STEPS := 8
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	for arm in ARMS:
		var angle := TAU * arm / ARMS + 0.2 * sin(arm * 5.0)
		for step in STEPS + 1:
			var along := float(step) / STEPS
			var bend := angle + 0.22 * sin(step * 2.3 + arm * 1.9)
			var width := lerpf(0.09, 0.01, along)
			var spot := Vector3(cos(bend) * 5, 0, sin(bend) * 2.4) * along
			var side := Vector3(-sin(angle), 0, cos(angle)) * width
			points.append_array([spot - side, spot + side])
			normals.append_array([Vector3.UP, Vector3.UP])
			if step < STEPS:
				var n := points.size() - 2
				indices.append_array([n, n + 1, n + 2, n + 1, n + 3, n + 2])
	return Shapes._build(points, normals, indices)
