class_name Effects
## GPU particle emitters. Each returns a node to place, then free once it has faded.


## Billows out when the dishwasher opens.
static func steam(width: float) -> GPUParticles3D:
	return _emitter({amount = 208, life = 2.4, emit_for = 1.6, box = Vector3(width, 2.5, 0.5), direction = Vector3(0, 0.5, 1), spread = 10,
		speed = 1.2, size = 0.9, growth = 2.6, pull = Vector3(0, 1.4, 0), color = Color(1, 1, 1, 0.13)})


## Leaks past the door while it washes.
static func suds(width: float) -> GPUParticles3D:
	return _emitter({amount = 90, life = 1.8, emit_for = 3.2, box = Vector3(width, 0.2, 0.2), direction = Vector3(0, 0.6, 1), spread = 40,
		speed = 0.9, size = 0.1, pull = Vector3(0, 0.7, 0), color = Color(0.85, 0.95, 1, 0.75)})


## Fans out of the burst faucet until someone shuts it off.
static func spray() -> GPUParticles3D:
	return _emitter({amount = 2080, life = 1.3, box = Vector3(0.3, 0.3, 0.3), direction = Vector3(0.15, 1, 0.7), spread = 34,
		speed = 8, size = 0.2, pull = Vector3(0, -14, 0), color = Color(0.8, 0.92, 1, 0.8)})


static func waterfall(width: float) -> GPUParticles3D:
	return _emitter({amount = 1040, life = 0.8, box = Vector3(width, 0.05, 0.1), direction = Vector3(0, -0.2, 1), spread = 5,
		speed = 0.8, size = 0.16, pull = Vector3(0, -14, 0), color = Color(0.8, 0.92, 1, 0.7)})


## One toaster's last act.
static func sparks() -> GPUParticles3D:
	return _emitter({amount = 700, life = 1.4, is_burst = true, box = Vector3(1, 0.6, 0.6), spread = 180,
		speed = 9, size = 0.24, pull = Vector3(0, -12, 0), color = Color(1, 0.62, 0.1)})


## Ceramic dust from a shattered dish.
static func dust() -> GPUParticles3D:
	return _emitter({amount = 140, life = 0.9, is_burst = true, box = Vector3(0.5, 0.5, 0.5), spread = 180,
		speed = 2.5, size = 0.13, growth = 2.5, pull = Vector3(0, -3, 0), damping = 3.0, color = Color(0.95, 0.95, 0.95, 0.4)})


## Twinkles over a dish that came out clean.
static func sparkle() -> GPUParticles3D:
	return _emitter({amount = 26, life = 1.3, is_burst = true, box = Vector3(1.4, 1.4, 1.4), spread = 180,
		speed = 0.5, size = 0.16, color = Color(1, 0.95, 0.7), is_additive = true})


static func _emitter(p: Dictionary) -> GPUParticles3D:
	var process := ParticleProcessMaterial.new()
	process.emission_shape = ParticleProcessMaterial.EMISSION_SHAPE_BOX
	process.emission_box_extents = p.box / 2
	process.direction = p.get("direction", Vector3.UP)
	process.spread = p.spread
	process.initial_velocity_min = p.speed * 0.6
	process.initial_velocity_max = p.speed * 1.4
	process.gravity = p.get("pull", Vector3.ZERO)
	process.damping_min = p.get("damping", 0.0)
	process.damping_max = process.damping_min
	process.scale_min = 0.5
	process.scale_max = 1.5
	process.lifetime_randomness = 0.3
	if p.has("growth"):
		var growth := Curve.new()
		growth.max_value = p.growth
		growth.add_point(Vector2(0, 1))
		growth.add_point(Vector2(1, p.growth))
		process.scale_curve = CurveTexture.new()
		process.scale_curve.curve = growth
	var fade := Gradient.new()
	fade.offsets = [0, 0.08, 0.7, 1]
	fade.colors = [Color(1, 1, 1, 0), Color.WHITE, Color.WHITE, Color(1, 1, 1, 0)]
	process.color_ramp = GradientTexture1D.new()
	process.color_ramp.gradient = fade

	var dot := GradientTexture2D.new()
	dot.fill = GradientTexture2D.FILL_RADIAL
	dot.fill_from = Vector2(0.5, 0.5)
	dot.fill_to = Vector2(0.5, 0)
	dot.gradient = Gradient.new()
	dot.gradient.offsets = [0, 0.4, 1]
	dot.gradient.colors = [Color.WHITE, Color(1, 1, 1, 0.8), Color(1, 1, 1, 0)]
	var look := StandardMaterial3D.new()
	look.shading_mode = BaseMaterial3D.SHADING_MODE_UNSHADED
	look.transparency = BaseMaterial3D.TRANSPARENCY_ALPHA
	look.blend_mode = BaseMaterial3D.BLEND_MODE_ADD if p.has("is_additive") else BaseMaterial3D.BLEND_MODE_MIX
	look.billboard_mode = BaseMaterial3D.BILLBOARD_PARTICLES
	look.vertex_color_use_as_albedo = true
	look.albedo_color = p.color
	look.albedo_texture = dot
	var quad := QuadMesh.new()
	quad.size = Vector2.ONE * p.size
	quad.material = look

	var emitter := GPUParticles3D.new()
	emitter.process_material = process
	emitter.draw_pass_1 = quad
	emitter.amount = p.amount
	emitter.lifetime = p.life
	emitter.explosiveness = 1.0 if p.has("is_burst") else 0.0
	emitter.one_shot = p.has("is_burst")
	emitter.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	emitter.layers = Shapes.UNREFLECTED
	emitter.visibility_aabb = AABB(Vector3(-15, -15, -15), Vector3(30, 30, 30))
	if p.has("emit_for"):
		emitter.ready.connect(func() -> void: emitter.create_tween().tween_callback(func() -> void: emitter.emitting = false).set_delay(p.emit_for))
	return emitter
