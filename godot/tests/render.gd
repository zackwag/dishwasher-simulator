extends "res://tests/suite.gd"
## Draws real frames and checks what's in them. Needs a graphics device, so it can't run headless:
## godot --audio-driver Dummy --position 3000,3000 --path godot --fixed-fps 60 --script tests/render.gd [-- filter]

const Main := preload("res://scripts/main.gd")
## Spots on the kitchen's surfaces, as opposite corners.
const WINDOW := [Vector3(-8, 8.3, -10.2), Vector3(-1.2, 5.9, -10.2)]
const FLOOR := [Vector3(-9, 0, -1), Vector3(-3, 0, 3)]
const MACHINE := [Vector3(1.6, 0.4, -2.5), Vector3(5.6, 0.4, 0.8)]
const COUNTER := [Vector3(4, 5, -8), Vector3(8, 5, -4)]

var main: Main


func _initialize() -> void:
	# First, because _finalize deletes this file.
	Settings._path = OS.get_temp_dir().path_join("dishwasher-render-test-%d.cfg" % OS.get_process_id())
	if DisplayServer.get_name() == "headless":
		print("Rendering tests can't run with --headless.")
		quit(1)
		return
	root.set_flag(Window.FLAG_NO_FOCUS, true)
	# Only the frames under test get drawn.
	RenderingServer.render_loop_enabled = false
	super()


func _finalize() -> void:
	if main:
		main.free()
	DirAccess.remove_absolute(Settings._path)


## Opens the game on its menu, or on a level that then holds still.
func launch(level: Level = null) -> void:
	paused = false
	if main:
		main.free()
	Settings._file = ConfigFile.new()
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	if level:
		main._start(level)
		main._game.until_cat = INF
		main._game.until_leak = INF
		# The hand would cover whatever is under the cursor.
		main._game._hand.hide()
		await run(0.5)
		paused = true


func run(seconds: float) -> void:
	for i in int(seconds * 60):
		await physics_frame


func shoot(frames := 3, step := 0.016) -> Image:
	# Nodes hand their changes to the renderer once a frame.
	for i in 2:
		await process_frame
	# The floor shows the reflection from the frame before.
	for i in frames:
		RenderingServer.force_draw(false, step)
	var image := root.get_texture().get_image()
	image.convert(Image.FORMAT_RGB8)
	return image


## The part of a frame between two spots in the kitchen.
func crop(image: Image, spots: Array) -> Image:
	var camera := main._game.kitchen.camera
	var scale := Vector2(image.get_size()) / root.get_visible_rect().size
	var corner := camera.unproject_position(spots[0]) * scale
	var area := Rect2(corner, Vector2.ZERO).expand(camera.unproject_position(spots[1]) * scale)
	return image.get_region(area)


func average(image: Image) -> Color:
	var data := image.get_data()
	var sum := Vector3.ZERO
	var count := 0
	for i in range(0, data.size() - 2, 3 * 7):
		sum += Vector3(data[i], data[i + 1], data[i + 2])
		count += 1
	sum /= count * 255.0
	return Color(sum.x, sum.y, sum.z)


func brightness(image: Image) -> float:
	return average(image).get_luminance()


## How far apart two frames' channels are on average, from 0 to 1.
func difference(a: Image, b: Image) -> float:
	var before := a.get_data()
	var after := b.get_data()
	var sum := 0
	var count := 0
	for i in range(0, before.size(), 7):
		sum += absi(before[i] - after[i])
		count += 1
	return sum / (count * 255.0)


func color_count(image: Image) -> int:
	var colors := {}
	for x in range(0, image.get_width(), 5):
		for y in range(0, image.get_height(), 5):
			colors[image.get_pixel(x, y)] = true
	return colors.size()


func test_menu_shows_the_logo() -> void:
	await launch()
	var frame := await shoot()
	var logo: TextureRect = main.find_children("*", "TextureRect", true, false).filter(func(node: TextureRect) -> bool: return node.texture != null)[0]
	var scale := Vector2(frame.get_size()) / root.get_visible_rect().size
	var area := logo.get_global_rect()
	var picture := frame.get_region(Rect2(area.position * scale, area.size * scale))
	check(color_count(picture) > 50, color_count(picture))
	logo.hide()
	logo.self_modulate.a = 0
	logo.show()
	var bare := (await shoot()).get_region(Rect2(area.position * scale, area.size * scale))
	check(difference(picture, bare) > 0.05, difference(picture, bare))


func test_every_level_draws_its_own_dishwasher() -> void:
	var doors: Array[Color] = []
	for level in Level.ALL:
		await launch(level)
		var frame := await shoot()
		check(color_count(frame) > 1000, "%s: %d colors" % [level.name, color_count(frame)])
		check(brightness(frame) > 0.2 and brightness(frame) < 0.9, "%s: %f" % [level.name, brightness(frame)])
		var door := average(crop(frame, MACHINE))
		for other in doors:
			var gap := Vector3(door.r - other.r, door.g - other.g, door.b - other.b).length()
			check(gap > 0.05, "%s: %f" % [level.name, gap])
		doors.append(door)


func test_night_is_darker_and_changes_the_view() -> void:
	await launch(Level.ALL[0])
	var day := await shoot()
	main._set_night(true)
	# The sky's light takes a few frames to catch up.
	var night := await shoot(12)
	check(brightness(night) < brightness(day) * 0.7, [brightness(day), brightness(night)])
	check(difference(crop(day, WINDOW), crop(night, WINDOW)) > 0.1, difference(crop(day, WINDOW), crop(night, WINDOW)))
	var view := brightness(crop(night, WINDOW)) / brightness(night)
	print("VIEW ", view)
	check(view < 0.7, "outside should be darker than inside: %f" % view)
	main._set_night(false)
	var again := difference(day, await shoot(12))
	check(again < 0.01, "and back again: %f" % again)


func test_the_floor_reflects_the_kitchen() -> void:
	await launch(Level.ALL[0])
	var empty := crop(await shoot(), FLOOR)
	# Above the part of the floor under test, so only its reflection shows there.
	var sign := Shapes.add_box(main._game, Vector3(6, 4, 0.1), Vector3(-8, 6, -2.7), Shapes.plain(Color.RED))
	sign.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var mirrored := average(crop(await shoot(), FLOOR))
	print("RED ", average(empty), mirrored)
	check(mirrored.b < average(empty).b - 0.01, [average(empty), mirrored])
	var sheet: MeshInstance3D = main._game.kitchen.find_children("*", "MeshInstance3D", true, false).filter(
		func(node: MeshInstance3D) -> bool: return node.material_override is ShaderMaterial)[0]
	sheet.hide()
	var dull := crop(await shoot(), FLOOR)
	print("DULL ", difference(empty, dull))
	check(difference(empty, dull) > 0.01, difference(empty, dull))


func test_grime_shows_until_its_washed_off() -> void:
	await launch(Level.ALL[0])
	var plate := Prop.make_dish(DishKind.named("plate"))
	plate.freeze = true
	plate.position = Vector3(6, 8, -4)
	main._game.add_child(plate)
	plate.look_at(Kitchen.CAMERA_POSITION, Vector3.RIGHT)
	plate.rotate_object_local(Vector3.RIGHT, -PI / 2)
	var spots := [plate.position + Vector3(-0.6, 0.4, 0), plate.position + Vector3(0.6, -0.4, 0)]
	var dirty := await shoot()
	plate.wash_off()
	var clean := await shoot()
	check(brightness(crop(clean, spots)) > brightness(crop(dirty, spots)) + 0.05, [brightness(crop(dirty, spots)), brightness(crop(clean, spots))])


func test_effects_are_visible() -> void:
	await launch(Level.ALL[0])
	var before := crop(await shoot(), COUNTER)
	for effect: GPUParticles3D in [Effects.steam(3), Effects.suds(3), Effects.spray(), Effects.waterfall(3), Effects.sparks(), Effects.dust(), Effects.sparkle()]:
		effect.position = Vector3(6, 6, -5)
		effect.process_mode = Node.PROCESS_MODE_ALWAYS
		main.add_child(effect)
		var during := crop(await shoot(4, 0.1), COUNTER)
		check(difference(before, during) > 0.0001, "%d particles: %f" % [effect.amount, difference(before, during)])
		effect.free()
	check(difference(before, crop(await shoot(), COUNTER)) < 0.00005, "and gone afterwards")


func test_blown_breaker_darkens_the_kitchen() -> void:
	await launch(Level.ALL[0])
	var lit := brightness(await shoot())
	paused = false
	main._game._dark_time = 2.5
	await run(1)
	var dark := brightness(await shoot())
	await run(3)
	var relit := brightness(await shoot())
	check(dark < lit * 0.4, [lit, dark])
	check(relit > lit * 0.9, [lit, relit])
