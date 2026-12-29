class_name Shapes
## Materials and generated meshes.

const GRIME := Color(0.42, 0.26, 0.1)
## Texture repeats per unit of length.
const DENSITY := {floor = 0.1, marble = 0.12, backsplash = 0.13, steel = 0.3, oak = 0.22, knit = 0.8}
## Render layer of things the floor shouldn't reflect.
const UNREFLECTED := 2


static func plain(color: Color, roughness := 0.7, metallic := 0.0, opacity := 1.0) -> StandardMaterial3D:
	var m := StandardMaterial3D.new()
	m.albedo_color = Color(color, opacity)
	m.roughness = roughness
	m.metallic = metallic
	m.cull_mode = BaseMaterial3D.CULL_DISABLED
	if opacity < 1:
		m.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	return m


static func glossy(color: Color, roughness: float, opacity := 1.0) -> StandardMaterial3D:
	var m := plain(color, roughness, 0, opacity)
	m.clearcoat_enabled = true
	m.clearcoat = 1
	m.clearcoat_roughness = 0.08
	return m


## A scanned material, projected from all sides so nothing needs texture coordinates.
## Fixed things are mapped in world space, so neighbors don't look like copies.
static func surface(name: String, tint := Color.WHITE, metallic := 0.0, roughness := 1.0, is_fixed := true) -> StandardMaterial3D:
	var m := plain(tint, roughness, metallic)
	m.albedo_texture = load("res://textures/%s-color.jpg" % name)
	m.normal_enabled = true
	m.normal_texture = load("res://textures/%s-normal.jpg" % name)
	m.roughness_texture = load("res://textures/%s-rough.jpg" % name)
	m.uv1_triplanar = true
	m.uv1_world_triplanar = is_fixed
	m.uv1_scale = Vector3.ONE * DENSITY[name]
	m.texture_filter = BaseMaterial3D.TEXTURE_FILTER_LINEAR_WITH_MIPMAPS_ANISOTROPIC
	return m


static func add(parent: Node, mesh: Mesh, look: Material, position := Vector3.ZERO) -> MeshInstance3D:
	var node := MeshInstance3D.new()
	node.mesh = mesh
	node.material_override = look
	node.position = position
	parent.add_child(node)
	return node


static func add_box(parent: Node, size: Vector3, position: Vector3, look: Material, corner := 0.0) -> MeshInstance3D:
	return add(parent, box(size, corner), look, position)


static func box(size: Vector3, corner := 0.0) -> Mesh:
	corner = minf(corner, size[size.min_axis_index()] / 2)
	if corner <= 0:
		var plain_box := BoxMesh.new()
		plain_box.size = size
		return plain_box
	const STEPS := 4
	var half := size / 2
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	for axis in 3:
		var u := (axis + 1) % 3
		var v := (axis + 2) % 3
		for side: float in [-1, 1]:
			var start := points.size()
			for i in STEPS * 2:
				for j in STEPS * 2:
					var p := Vector3.ZERO
					p[axis] = side * half[axis]
					p[u] = _bevel(i, STEPS, half[u], corner)
					p[v] = _bevel(j, STEPS, half[v], corner)
					var inner := p.clamp(-half + Vector3.ONE * corner, half - Vector3.ONE * corner)
					var normal := (p - inner).normalized()
					points.append(inner + normal * corner)
					normals.append(normal)
					if i < STEPS * 2 - 1 and j < STEPS * 2 - 1:
						var n := start + i * STEPS * 2 + j
						var next := n + STEPS * 2
						indices.append_array([n, next, n + 1, n + 1, next, next + 1])
	return _build(points, normals, indices)


## Grid lines bunched up in the two rounded ends of an edge.
static func _bevel(i: int, steps: int, half: float, corner: float) -> float:
	if i < steps:
		return -half + corner * i / (steps - 1)
	return half - corner * (steps * 2 - 1 - i) / (steps - 1)


## Spins a (radius, y) profile around the y axis, rounding off its corners.
static func lathe(profile: Array[Vector2], segments := 56) -> Mesh:
	for smoothing in 3:
		# Chaikin's corner cutting: each pass swaps every corner for two shallower ones.
		var cut: Array[Vector2] = [profile[0]]
		for i in profile.size() - 1:
			cut.append(profile[i].lerp(profile[i + 1], 0.12))
			cut.append(profile[i].lerp(profile[i + 1], 0.88))
		cut.append(profile[-1])
		profile = cut
	var points := PackedVector3Array()
	var normals := PackedVector3Array()
	var indices := PackedInt32Array()
	var ring := segments + 1
	for n in profile.size():
		var before := (profile[n] - profile[maxi(n - 1, 0)]).normalized()
		var after := (profile[mini(n + 1, profile.size() - 1)] - profile[n]).normalized()
		var slope := (before + after).normalized()
		for i in ring:
			var angle := TAU * i / segments
			var out := Vector3(cos(angle), 0, sin(angle))
			points.append(out * profile[n].x + Vector3.UP * profile[n].y)
			normals.append(out * slope.y + Vector3.DOWN * slope.x)
			if n + 1 < profile.size() and i < segments:
				var v := n * ring + i
				indices.append_array([v, v + ring, v + 1, v + ring, v + ring + 1, v + 1])
	return _build(points, normals, indices)


static func torus(radius: float, pipe: float) -> Mesh:
	var mesh := TorusMesh.new()
	mesh.inner_radius = radius - pipe
	mesh.outer_radius = radius + pipe
	return mesh


static func sphere(radius: float) -> Mesh:
	var mesh := SphereMesh.new()
	mesh.radius = radius
	mesh.height = radius * 2
	mesh.radial_segments = 32
	mesh.rings = 16
	return mesh


static func cylinder(radius: float, height: float) -> Mesh:
	var mesh := CylinderMesh.new()
	mesh.top_radius = radius
	mesh.bottom_radius = radius
	mesh.height = height
	return mesh


## A flat splat about one unit in radius.
static func puddle() -> Mesh:
	const SIDES := 72
	var points := PackedVector3Array([Vector3.ZERO])
	var normals := PackedVector3Array([Vector3.UP])
	var indices := PackedInt32Array()
	for i in SIDES:
		var angle := TAU * i / SIDES
		var radius := 1 + 0.13 * sin(angle * 3 + 1) + 0.08 * sin(angle * 5) + 0.04 * sin(angle * 9 + 2)
		points.append(Vector3(cos(angle), 0, sin(angle)) * radius)
		normals.append(Vector3.UP)
		indices.append_array([0, i + 1, (i + 1) % SIDES + 1])
	return _build(points, normals, indices)


static func _build(points: PackedVector3Array, normals: PackedVector3Array, indices: PackedInt32Array) -> Mesh:
	# Godot's front faces wind clockwise.
	for i in range(0, indices.size(), 3):
		var a := points[indices[i]]
		var face := (points[indices[i + 1]] - a).cross(points[indices[i + 2]] - a)
		if face.dot(normals[indices[i]] + normals[indices[i + 1]] + normals[indices[i + 2]]) > 0:
			var swap := indices[i]
			indices[i] = indices[i + 1]
			indices[i + 1] = swap
	var arrays := []
	arrays.resize(Mesh.ARRAY_MAX)
	arrays[Mesh.ARRAY_VERTEX] = points
	arrays[Mesh.ARRAY_NORMAL] = normals
	arrays[Mesh.ARRAY_INDEX] = indices
	var mesh := ArrayMesh.new()
	mesh.add_surface_from_arrays(Mesh.PRIMITIVE_TRIANGLES, arrays)
	return mesh


static func box_shape(size: Vector3) -> BoxShape3D:
	var shape := BoxShape3D.new()
	shape.size = size
	return shape


static func disc_shape(radius: float, height: float) -> ConvexPolygonShape3D:
	var points := PackedVector3Array()
	for i in 24:
		var angle := TAU * i / 24
		for side: float in [-0.5, 0.5]:
			points.append(Vector3(radius * cos(angle), height * side, radius * sin(angle)))
	var shape := ConvexPolygonShape3D.new()
	shape.points = points
	return shape


static func add_shape(body: CollisionObject3D, shape: Shape3D, place := Transform3D.IDENTITY) -> void:
	var node := CollisionShape3D.new()
	node.shape = shape
	node.transform = place
	body.add_child(node)
