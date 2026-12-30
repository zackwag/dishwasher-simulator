extends SceneTree
## Plays the real game loop headlessly, with a bot moving the hand.
## Run with: godot --headless --path godot --fixed-fps 60 --script tests/run.gd [-- filter]

var game: Game
var sounds: Array[String] = []
var failures := 0
var current := ""


func _initialize() -> void:
	_run_all.call_deferred()


func _run_all() -> void:
	var filter := OS.get_cmdline_user_args()
	var count := 0
	for method in get_method_list():
		if method.name.begins_with("test_") and (filter.is_empty() or filter[0] in method.name):
			current = method.name
			var before := failures
			await call(current)
			count += 1
			print("%s %s" % ["ok  " if failures == before else "FAIL", current])
	print("%d tests, %d failures" % [count, failures])
	if game:
		game.free()
	quit(1 if failures or count == 0 else 0)


func check(passed: bool, about: Variant = "") -> void:
	if not passed:
		failures += 1
		var line: int = get_stack()[1].line if get_stack().size() > 1 else 0
		print("  %s line %d: %s" % [current, line, about])


func start(level: int, names: Array, clutter_count := 0) -> void:
	if game:
		game.free()
	var kinds: Array[DishKind] = []
	kinds.assign(names.map(DishKind.named))
	game = Game.new(Level.ALL[level], kinds, clutter_count)
	# Tests that want the cat or a leak ask for one.
	game.until_cat = INF
	game.until_leak = INF
	sounds.clear()
	game.sounded.connect(sounds.append)
	root.add_child(game)
	await run(3)


func run(seconds: float) -> void:
	for i in int(seconds * 60):
		await physics_frame


## Puts the cursor over a spot in the scene, as seen from the camera.
func point(spot: Vector3) -> void:
	game.ray_origin = Kitchen.CAMERA_POSITION
	game.ray_direction = (spot - Kitchen.CAMERA_POSITION).normalized()


func grip(on: bool) -> void:
	game.is_gripping = on
	await run(0.3)


func click(spot: Vector3) -> void:
	point(spot)
	await grip(true)
	await grip(false)


## Grabs the front edge of the rack and pushes it toward the machine.
func shove() -> void:
	var rail := game.kitchen.rack.transform * Vector3(-1.5, 0.65, game.level.rack_size.z / 2)
	point(rail)
	await run(0.5)
	game.is_gripping = true
	await run(0.8)
	point(rail + Vector3(0, 0, -1.5))
	for i in 60:
		await run(0.02)
		if not game._is_pushing:
			break
	await grip(false)


func clutter(kind: String) -> Prop:
	return game.clutter[game.clutter.find_custom(func(prop: Prop) -> bool: return prop.clutter.name == kind)]


## Points at a dish, clicks, carries it over, turns the wrist and lets go. Nothing else.
func load_dish(dish: Prop, x: float, z: float) -> void:
	var from := dish.position
	point(from)
	await run(0.5)
	await grip(true)
	await run(0.7)
	check(dish.position.y > from.y + 0.3, "%s should come up with the hand" % dish.title())
	game.twist.y = 1
	await run((PI / 2 if dish.dish.is_flat else PI) / 2.4)
	game.twist.y = 0
	point(Vector3(x, Kitchen.RACK_HOME.y + 0.6, z))
	await run(2.2)
	await grip(false)
	await run(1.5)


func test_random_dishes_always_fit() -> void:
	for level in Level.ALL:
		for i in 200:
			var kinds := level.random_dishes()
			var area := 0.0
			for kind in kinds:
				area += kind.footprint
			check(kinds.size() == level.dish_count and area <= level.rack_size.x * level.rack_size.z * 0.5 + 0.001, level.name)


func test_judging() -> void:
	var down := Basis(Vector3.BACK, PI)
	var on_edge := Basis(Vector3.BACK, PI / 2)
	var bowl := DishKind.named("bowl")
	var plate := DishKind.named("plate")
	check(Scoring.judge([bowl], [Transform3D(down, Vector3.ZERO)]) == [Scoring.CLEAN])
	check(Scoring.judge([bowl], [Transform3D.IDENTITY]) == [Scoring.GROSS_WATER])
	check(Scoring.judge([plate], [Transform3D(on_edge, Vector3.ZERO)]) == [Scoring.CLEAN])
	check(Scoring.judge([plate], [Transform3D.IDENTITY]) == [Scoring.FLAT])
	check(Scoring.judge([plate, plate], [Transform3D(on_edge, Vector3.ZERO), Transform3D(on_edge, Vector3(0.1, 0, 0))]) == [Scoring.BLOCKED, Scoring.BLOCKED])


func test_roommate_notes() -> void:
	check(Deed.note({}, true).begins_with("Whoa"))
	check(Deed.note({}, false).begins_with("These"))
	check(Deed.note({Deed.FLOODED: true, Deed.ZAPPED: true, Deed.BLAMED_CAT: true}, true) == Deed.COMPLAINTS[Deed.ZAPPED] + "\n\n" + Deed.COMPLAINTS[Deed.FLOODED])


func test_every_sound_and_song_loads() -> void:
	for sound in ["pop", "wash", "plate-break", "glass-break", "gasp", "applause", "scratch", "spray", "drip", "zap", "thud", "disposal", "meow"]:
		check(load("res://audio/%s.ogg" % sound) is AudioStream, sound)
	for song: String in Jukebox.SONGS:
		var stream: AudioStream = load("res://audio/%s.ogg" % song)
		check(stream and stream.get_length() > 50, song)


func test_dishes_settle_in_the_sink() -> void:
	for level in 3:
		await start(level, ["pot", "sheet pan", "plate", "bowl", "mug", "glass", "plate", "bowl"])
		await run(3)
		check(game.dishes.size() == 8 and game.penalty == 0, "level %d: %d dishes, %d penalty, %s" % [level, game.dishes.size(), game.penalty, game.message])


func test_cannot_close_with_a_dish_in_the_sink() -> void:
	await start(0, ["bowl"])
	await shove()
	check(game.phase == Game.Phase.PLAYING)


func test_grabbing_the_rack_without_pushing_does_nothing() -> void:
	await start(0, ["bowl"])
	await click(game.kitchen.rack.transform * Vector3(1, 0.65, 2.7))
	check(game.message == "" and is_equal_approx(game.kitchen.rack.position.z, Kitchen.RACK_HOME.z), game.message)
	await shove()
	check("still to load" in game.message, game.message)


func test_every_dish_loads_clean_without_touching_height() -> void:
	for level in 2:
		for kind in DishKind.ALL:
			await start(level, [kind.name])
			# A gap between tines, allowing for the Rental's lean.
			var gap := 3.7 if level == 1 else 3.9
			await load_dish(game.dishes[0], 4.2 if kind.name == "pot" else gap, -0.7 if kind.is_flat else 1.2)
			await shove()
			check(game.phase == Game.Phase.CLOSING, "level %d %s: %s" % [level, kind.name, game.message])
			await run(7)
			check(game.results.size() == 1 and game.results[0].ends_with(": Clean"), "level %d %s" % [level, game.results])


func test_loading_several_dishes_in_one_round() -> void:
	await start(0, ["plate", "plate", "bowl", "mug", "glass"])
	# The plates overlap in the sink, and a click takes the upper one.
	var order := game.dishes.duplicate()
	if order[0].position.y < order[1].position.y:
		order.push_front(order.pop_at(1))
	var spots := [Vector2(1.7, -1.3), Vector2(3.5, -1.3), Vector2(1.7, 1.4), Vector2(3.6, 1.4), Vector2(5.4, 1.4)]
	for i in 5:
		await load_dish(order[i], spots[i].x, spots[i].y)
	check(game.penalty == 0, game.message)
	await shove()
	await run(8)
	check(game.results.filter(func(line: String) -> bool: return line.ends_with("Clean")).size() == 5, "%s %s" % [game.results, game.message])


## Whether a bowl survives being yanked from the sink straight to the rack.
func swing() -> bool:
	var bowl := game.dishes[0]
	point(bowl.position)
	await run(0.8)
	await grip(true)
	await run(1)
	point(Vector3(5, Kitchen.RACK_HOME.y + 0.6, 1.2))
	await run(2)
	var is_held := bowl.position.x > 3
	await grip(false)
	return is_held


func test_burst_faucet_makes_dishes_slip_until_its_clicked() -> void:
	await start(2, ["bowl"])
	game.until_leak = 0
	await run(0.1)
	check(game.is_bursting)
	check(not await swing(), "wet")

	await start(2, ["bowl"])
	game.until_leak = 0
	await run(0.1)
	await click(Kitchen.FAUCET + Vector3(0, 1, 0.4))
	check(not game.is_bursting)
	check(await swing(), "dry")


func test_toaster_in_the_sink_trips_the_breaker() -> void:
	await start(0, ["bowl", "plate"], 1)
	var toaster := game.clutter[0]
	point(toaster.position)
	await run(0.8)
	await grip(true)
	await run(1.2)
	check(not game.is_dark)
	point(Kitchen.SINK_FLOOR + Vector3(0, 1, 0))
	await run(2)
	await grip(false)
	await run(1)
	check(game.is_dark and "zap" in sounds, "toaster at %s" % toaster.position)
	await run(3)
	check(not game.is_dark)
	check(sounds.count("zap") == 1, "a toaster only dies once")


func test_faucet_fills_floats_and_overflows() -> void:
	await start(0, ["bowl", "pot"])
	var bowl := game.dishes[0]
	var before := bowl.position.y
	await click(Kitchen.FAUCET + Vector3(0, 1, 0.4))
	check(game.is_faucet_on)
	await run(14)
	check(game.water_depth == Kitchen.BRIMMING and game.overflow != null)
	check(bowl.position.y > before + 0.3, "bowls float: %f to %f" % [before, bowl.position.y])
	await click(Kitchen.FAUCET + Vector3(0, 1, 0.4))
	await run(6)
	check(not game.is_faucet_on and game.overflow == null and game.water_depth == Kitchen.SHALLOW and game.penalty == 0)


func test_thrown_clutter_lands_on_the_floor() -> void:
	await start(0, ["bowl"], 7)
	var plant := clutter("plant")
	plant.teleport(Vector3(-2, 6, 2))
	await run(2)
	check(not is_instance_valid(plant), "smashed")
	check("plate-break" in sounds and game.penalty == 0)


func test_clutter_stays_put_until_knocked_off() -> void:
	for level in 3:
		var count := Level.ALL[level].clutter_count
		await start(level, ["bowl"], count)
		check(game.clutter.size() == count)
		check(game.clutter.all(func(prop: Prop) -> bool: return prop.position.y > Kitchen.COUNTER_TOP))
		var toaster := game.clutter[0]
		toaster.teleport(Vector3(-3, 5, 3))
		await run(6)
		check(not is_instance_valid(toaster), "swept up")
		check(game.clutter.size() == count - 1)


## Puts one of the clutter kinds in the open front of the rack, next to a clean bowl, and runs the wash.
func wash(kind: String) -> void:
	await start(0, ["bowl"], 7)
	game.dishes[0].teleport(Kitchen.RACK_HOME + Vector3(-2, 0.7, 1.3), Quaternion(Vector3.BACK, PI))
	clutter(kind).teleport(Kitchen.RACK_HOME + Vector3(1.5, 1.2, 1.3))
	await run(1.5)
	await shove()
	check(game.phase == Game.Phase.CLOSING, game.message)
	await run(7)
	check(game.phase == Game.Phase.DONE)


func test_clutter_can_be_washed() -> void:
	await wash("plant")
	check(", ".join(game.results) == "Bowl: Clean, Plant: Hydrated. Traumatized.", game.results)
	check(game.penalty == 0 and game.foam == null)
	check(game.note == Deed.COMPLAINTS[Deed.WASHED_PLANT], game.note)


func test_dish_soap_foams() -> void:
	await wash("dish soap")
	check(game.foam != null and game.note == Deed.COMPLAINTS[Deed.FOAMED], game.note)


func test_disposal_eats_a_glass_but_not_a_pot() -> void:
	await start(0, ["glass", "pot"])
	var glass := game.dishes[0]
	var pot := game.dishes[1]
	pot.teleport(Kitchen.SINK_FLOOR + Vector3(2, 1.2, 1))
	glass.teleport(Kitchen.SINK_FLOOR + Vector3(-1, 1, 0))
	await run(1)
	await click(Kitchen.DISPOSAL + Vector3(0, 0.25, 0))
	await run(6)
	check(not is_instance_valid(glass) and is_instance_valid(pot))
	check(game.penalty == Scoring.BROKEN_PENALTY)


func test_cat_clears_the_counter_then_blocks_the_rack() -> void:
	await start(0, ["bowl"], 7)
	game.dishes[0].teleport(Kitchen.RACK_HOME + Vector3(-2, 0.7, -1.5), Quaternion(Vector3.BACK, PI))
	# What it pushes can land in the rack, so count what is still up on the counter.
	var on_counter := func() -> int: return game.clutter.filter(func(prop: Prop) -> bool: return prop.position.y > Kitchen.COUNTER_TOP).size()
	var before: int = on_counter.call()
	game.until_cat = 0
	for i in 60:
		await run(0.5)
		if game.cat and game.cat.mood == Cat.Mood.NAPPING:
			break
	check(game.cat and game.cat.mood == Cat.Mood.NAPPING)
	check(on_counter.call() < before, "pushed something off")
	await shove()
	check(game.phase == Game.Phase.PLAYING)

	await click(game.cat.position + Vector3(0, 0.9, 0))
	check(game.cat and game.cat.mood == Cat.Mood.LEAVING)
	await run(5)
	check(game.cat == null)
	for prop in game.clutter:
		if prop.position.y < Kitchen.COUNTER_TOP:
			prop.teleport(Vector3(-9, 1, 3))
	await run(0.5)
	await shove()
	check(game.phase == Game.Phase.CLOSING, game.message)


func test_night_dims_the_sun() -> void:
	var kitchen := Kitchen.new(Level.ALL[0])
	var day: float = kitchen._sun.light_energy
	kitchen.set_night(true)
	check(kitchen._sun.light_energy < day and kitchen._night.visible and not kitchen._day.visible)
	kitchen.set_night(false)
	check(kitchen._sun.light_energy == day and kitchen._day.visible)
	kitchen.free()


func slide(is_leaking: bool) -> float:
	await start(1, ["sheet pan"])
	game.until_leak = 0.0 if is_leaking else INF
	await run(20)
	var pan := game.dishes[0]
	pan.teleport(Kitchen.PUDDLE + Vector3(0, 0.4, 0))
	pan.linear_velocity = Vector3(-3, 0, 0)
	await run(0.7)
	return Kitchen.PUDDLE.x - pan.position.x


func test_dishes_skate_on_the_puddle() -> void:
	var wet: float = await slide(true)
	var dry: float = await slide(false)
	check(wet > dry + 0.7, "wet %f, dry %f" % [wet, dry])


func test_dropping_a_glass_from_high_up_shatters_it() -> void:
	await start(0, ["glass"])
	game.dishes[0].teleport(Vector3(0, 7, 4.5))
	await run(2)
	check(game.dishes.is_empty() and game.penalty == Scoring.BROKEN_PENALTY, game.penalty)


func test_pot_on_the_floor_comes_back_to_the_sink() -> void:
	await start(0, ["pot"])
	var pot := game.dishes[0]
	pot.teleport(Vector3(0, 2, 5))
	await run(4)
	check(game.penalty == Scoring.DROPPED_PENALTY, game.penalty)
	check(pot.position.x < -1 and pot.position.y > Kitchen.SINK_FLOOR.y, pot.position)


func test_pot_handle_jams_the_door() -> void:
	await start(0, ["pot"])
	game.dishes[0].teleport(Kitchen.RACK_HOME + Vector3(2, 1, 1.2))
	await run(1)
	await shove()
	check(game.phase == Game.Phase.PLAYING and "sticking out" in game.message, game.message)


func test_the_1974_fights_back() -> void:
	await start(2, ["pot"])
	game.dishes[0].teleport(Kitchen.RACK_HOME + Vector3(-1.2, 1, 1.2))
	await run(1)
	for i in 2:
		await shove()
		check(game.phase == Game.Phase.PLAYING, "the rack sticks")
		await run(1)
	await shove()
	check(game.phase == Game.Phase.CLOSING, game.message)

	await start(2, ["pot"])
	await run(17.2)
	check(game.message == "SLAM!", game.message)
