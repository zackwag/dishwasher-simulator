extends "res://tests/suite.gd"
## Plays the real game loop headlessly, with a bot moving the hand.
## Run with: godot --headless --path godot --fixed-fps 60 --script tests/run.gd [-- filter]

var game: Game
var sounds: Array[String] = []


func _finalize() -> void:
	if game:
		game.free()


func start(level: int, names: Array, clutter_count := 0, has_pan := false) -> void:
	if game:
		game.free()
	var kinds: Array[DishKind] = []
	kinds.assign(names.map(DishKind.named))
	game = Game.new(Level.ALL[level], kinds, clutter_count, has_pan)
	# Tests that want the cat or a leak ask for one.
	game.until_cat = INF
	game.until_leak = INF
	sounds.clear()
	game.sounded.connect(sounds.append)
	root.add_child(game)
	await run(3)


## Whether this round has earned exactly these.
func has_earned(achievements: Array) -> bool:
	return game.achievements.size() == achievements.size() and game.achievements.has_all(achievements)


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


func test_dishes_settle_in_the_sink() -> void:
	for level in 3:
		await start(level, ["pot", "sheet pan", "plate", "bowl", "mug", "glass", "plate", "bowl"])
		await run(3)
		check(game.dishes.size() == 8 and game.penalty == 0, "level %d: %d dishes, %d penalty, %s" % [level, game.dishes.size(), game.penalty, game.message])


func test_the_pan_settles_under_the_dishes() -> void:
	for level in 3:
		await start(level, ["pot", "sheet pan", "plate", "bowl", "mug", "glass", "plate", "bowl"], 0, true)
		check(game._is_in_sink(clutter("cast iron pan")), clutter("cast iron pan").position)
		check(game.dishes.size() == 8 and game.penalty == 0, game.message)


func test_leaving_the_pan_out_is_free() -> void:
	await start(0, ["bowl"], 0, true)
	set_in_rack(game.dishes[0], -2)
	await run(1)
	await shove()
	check(game.phase == Game.Phase.CLOSING, game.message)
	await run(7)
	check(", ".join(game.results) == "Bowl: Clean", game.results)
	check(game.penalty == 0 and game.score.is_spotless())


func test_washing_the_pan_ruins_it() -> void:
	await start(0, ["bowl"], 0, true)
	set_in_rack(game.dishes[0], -2)
	clutter("cast iron pan").teleport(Kitchen.RACK_HOME + Vector3(1.4, 0.8, 1.2))
	await run(1.5)
	await shove()
	check(game.phase == Game.Phase.CLOSING, game.message)
	await run(7)
	check(", ".join(game.results) == "Bowl: Clean, Cast iron pan: Rust", game.results)
	check(game.penalty == Scoring.RUINED_PENALTY and not game.score.is_spotless(), game.penalty)
	check(has_earned([Achievement.SEASONED]), game.achievements)
	check(game.note == Deed.COMPLAINTS[Deed.WASHED_PAN], game.note)


func test_disposal_grabs_the_hand() -> void:
	await start(0, ["bowl"])
	var bowl := game.dishes[0]
	bowl.teleport(Vector3(6, 6, -6))
	await click(Kitchen.SINK_FLOOR)
	check(game._caught <= 0, "it isn't running")
	await click(Kitchen.DISPOSAL + Vector3(0, 0.25, 0))
	await click(Kitchen.SINK_FLOOR)
	check(game._caught > 0)
	# No getting away.
	var resting := bowl.position.y
	point(bowl.position)
	await grip(true)
	await run(1)
	check(game._caught > 0 and absf(bowl.position.y - resting) < 0.05, bowl.position)
	check(game.kitchen.camera.position != Kitchen.CAMERA_POSITION and game.penalty == 0)
	await grip(false)
	await run(1.5)
	check(game._caught <= 0 and game._hand.bandage.visible)
	check(game.kitchen.camera.position == Kitchen.CAMERA_POSITION)
	check(game.penalty == Scoring.CAUGHT_PENALTY, game.penalty)
	check(has_earned([Achievement.HANDS_ON]), game.achievements)
	await grip(true)
	await run(1)
	check(bowl.position.y > resting + 0.1, "and back to work")


func test_disposal_spits_out_the_pan() -> void:
	await start(0, ["bowl"], 0, true)
	game.dishes[0].teleport(Vector3(6, 6, -6))
	await click(Kitchen.DISPOSAL + Vector3(0, 0.25, 0))
	await run(6)
	check(game.clutter.any(func(prop: Prop) -> bool: return prop.clutter == ClutterKind.PAN))
	check(not Deed.FED_DISPOSAL in game._deeds)


func test_cannot_close_with_nothing_loaded() -> void:
	await start(0, ["bowl"])
	for i in 2:
		await shove()
		check(game.phase == Game.Phase.PLAYING and "Nothing to wash" in game.message, game.message)


## Puts a dish face down in the open front of the rack.
func set_in_rack(dish: Prop, x: float) -> void:
	dish.teleport(Kitchen.RACK_HOME + Vector3(x, 0.7, 1.3), Quaternion(Vector3.BACK, PI))


func test_closing_with_dishes_left_out() -> void:
	await start(0, ["bowl", "mug", "glass"])
	set_in_rack(game.dishes[0], -2)
	await run(1)
	await shove()
	check(game.phase == Game.Phase.PLAYING and "2 dishes still to load" in game.message, game.message)
	await run(Game.WARNING_TIME)
	check(game.message == "", game.message)
	await shove()
	check(game.phase == Game.Phase.PLAYING and "2 dishes still to load" in game.message, "the warning expires")
	await shove()
	check(game.phase == Game.Phase.CLOSING, game.message)

	# One on the open door and one where it's about to come back down.
	game.dishes[1].teleport(Kitchen.RACK_HOME + Vector3(0, -0.2, 2))
	await run(3)
	game.dishes[2].teleport(Kitchen.RACK_HOME + Vector3(1, 0.5, 2))
	check(has_earned([]))
	await run(5)
	check(game.phase == Game.Phase.DONE)
	check(has_earned([Achievement.GOOD_ENOUGH]), game.achievements)
	check(", ".join(game.results) == "Bowl: Clean, Mug: Still dirty: left out, Glass: Still dirty: left out", game.results)
	check(game.penalty == 2 * Scoring.LEFT_OUT_PENALTY, game.penalty)
	check(game.points() == Scoring.Score.new(1, 3, game.total(), Level.ALL[0]).points(), game.points())
	check(game.dishes.slice(1).all(func(prop: Prop) -> bool: return prop.position.y > Kitchen.SINK_FLOOR.y), "off the door")
	check(game.note == Deed.COMPLAINTS[Deed.LEFT_SOME_OUT] and not (game.score and game.score.is_spotless()), game.note)


func test_warns_again_when_the_number_left_out_changes() -> void:
	await start(0, ["bowl", "mug", "glass"])
	set_in_rack(game.dishes[0], -2)
	await run(1)
	await shove()
	set_in_rack(game.dishes[1], 0)
	await run(0.5)
	await shove()
	check(game.phase == Game.Phase.PLAYING and "1 dish still to load" in game.message, game.message)
	await shove()
	check(game.phase == Game.Phase.CLOSING, game.message)


func test_grabbing_the_rack_without_pushing_does_nothing() -> void:
	await start(0, ["bowl"])
	await click(game.kitchen.rack.transform * Vector3(1, 0.65, 2.7))
	check(game.message == "" and is_equal_approx(game.kitchen.rack.position.z, Kitchen.RACK_HOME.z), game.message)
	await shove()
	check("Nothing to wash" in game.message, game.message)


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
	check(has_earned([Achievement.BATH_BOMB]), "counts mid-round")


## Starts a round with only a radio on the counter, counting its clicks.
func start_radio() -> Array:
	await start(0, ["bowl"])
	var clicks := []
	game.radio_clicked.connect(func() -> void: clicks.append(true))
	return clicks


func test_radio_click_toggles_and_hold_carries() -> void:
	var clicks: Array = await start_radio()
	var spot := game.radio.position
	point(spot)
	await run(0.8)
	# The second time, the hand is already there.
	await click(spot)
	await click(spot)
	check(clicks.size() == 2 and game.radio.position.distance_to(spot) < 0.1, "%d clicks" % clicks.size())
	check(game.radio.power_light.visible)
	game.is_radio_on = false
	await run(0.1)
	check(not game.radio.power_light.visible)

	await grip(true)
	await run(1)
	point(Vector3(1.5, Kitchen.COUNTER_TOP, -4.5))
	await run(2)
	check(game.radio.position.x < 4, "should come along with the hand: %s" % game.radio.position)
	await grip(false)
	check(clicks.size() == 2, "carrying isn't clicking")


func test_radio_in_the_sink() -> void:
	for is_on: bool in [true, false]:
		await start_radio()
		game.is_radio_on = is_on
		game.radio.teleport(Kitchen.SINK_FLOOR + Vector3(2, 1, 1))
		await run(1)
		check(game.is_radio_dead and not game.radio.power_light.visible)
		check(game.is_dark == is_on and ("zap" in sounds) == is_on, sounds)
		check(has_earned([Achievement.UNPLUGGED]), game.achievements)
		check(game._deeds.keys() == [Deed.KILLED_RADIO], game._deeds)


func test_radio_dies_on_the_floor() -> void:
	var clicks: Array = await start_radio()
	game.radio.teleport(Vector3(-3, 5, 3))
	await run(2)
	check(game.is_radio_dead and game.message == ClutterKind.RADIO.epitaph, game.message)
	game._click_radio()
	check(clicks.is_empty() and "dead" in game.message, game.message)
	await run(5)
	check(not is_instance_valid(game.radio), "swept up")


func test_radio_can_be_washed() -> void:
	await wash("radio")
	check(game.is_radio_dead and game.results[1] == "Radio: Easy listening. Very easy.", game.results)
	check(game.note == Deed.COMPLAINTS[Deed.KILLED_RADIO], game.note)


func test_disposal_spits_out_the_radio() -> void:
	await start_radio()
	# Out of the disposal's reach.
	game.dishes[0].teleport(Kitchen.RACK_HOME + Vector3(-2, 0.7, 1.3))
	game.radio.teleport(Kitchen.SINK_FLOOR + Vector3(0, 1, 0))
	await run(0.5)
	game._grinding = 5
	await run(5)
	check(is_instance_valid(game.radio) and not Deed.FED_DISPOSAL in game._deeds)


## Never reads or writes the player's settings.
class LoanerJukebox extends Jukebox:
	func _ready() -> void:
		is_playing = true
		add_child(_music)
		_music.stream = _looping("ragtime")
		_music.play()


func test_dead_radio_silences_the_music_but_not_the_setting() -> void:
	var jukebox := LoanerJukebox.new()
	root.add_child(jukebox)
	check(not jukebox._music.stream_paused)
	jukebox.is_radio_dead = true
	jukebox.play("plate-break")
	await run(3)
	check(jukebox._music.stream_paused and jukebox.is_playing)
	jukebox.is_radio_dead = false
	check(not jukebox._music.stream_paused, "back for the next round")
	jukebox.free()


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


func test_untouched_overflow_brings_down_the_floor() -> void:
	# The 1974 floods the place by itself.
	await start(2, ["bowl", "pot", "plate"], 9)
	game.until_leak = 0
	# About 6 s to fill the sink, then a minute of overflow.
	await run(64)
	check(game.phase == Game.Phase.PLAYING and game.flood_time > 55, game.flood_time)
	check(game._collapse._cracks != null)
	await run(4)
	check(game.phase == Game.Phase.COLLAPSING, game.flood_time)
	var penalty := game.penalty
	await run(4)
	check(game.phase == Game.Phase.DONE and game.is_lost and game.penalty == penalty, game.message)
	check(not game.is_bursting and game.overflow == null)
	check(game.note == Deed.COMPLAINTS[Deed.COLLAPSED] and not (game.score and game.score.is_spotless()), game.note)
	check(not game.beats(INF), "a lost round is never a best time")
	check(game.is_radio_dead, "the radio fell too")
	check(has_earned([Achievement.OPEN_CONCEPT]), "falling isn't unplugging")
	check(game._collapse._pieces.all(func(piece: Collapse.Piece) -> bool: return not piece.node.visible), "everything fell")


func test_turning_off_the_tap_saves_the_floor() -> void:
	await start(0, ["bowl"])
	game.dishes[0].teleport(Kitchen.RACK_HOME + Vector3(-2, 0.7, 1.3), Quaternion(Vector3.BACK, PI))
	game.is_faucet_on = true
	await run(35)
	game.is_faucet_on = false
	await run(1)
	var damage := game.flood_time
	check(damage > 20 and damage < 30, damage)
	check("scratch" in sounds)
	await run(40)
	check(game.phase == Game.Phase.PLAYING and game.flood_time == damage, "a dry floor holds, but doesn't heal")

	# Closing the door in time saves it too.
	game.flood_time = Collapse.GIVING_WAY - 8
	game.is_faucet_on = true
	game.water_depth = Kitchen.BRIMMING
	await shove()
	check(game.phase == Game.Phase.CLOSING, game.message)
	await run(8)
	check(game.phase == Game.Phase.DONE and not game.is_lost and game.beats(INF), game.results)
	check(game.total() > 60 and has_earned([Achievement.DID_THE_DISHES]), "spotless, but slow")


func test_flood_damage_adds_up() -> void:
	await start(0, ["bowl"])
	game.is_faucet_on = true
	await run(50)
	game.is_faucet_on = false
	await run(6)
	check(game.phase == Game.Phase.PLAYING)
	game.is_faucet_on = true
	await run(33)
	check(game.phase == Game.Phase.COLLAPSING or game.is_lost, game.flood_time)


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
		# The radio is extra.
		check(game.clutter.size() == count + 1)
		check(game.clutter.all(func(prop: Prop) -> bool: return prop.position.y > Kitchen.COUNTER_TOP))
		var toaster := game.clutter[0]
		toaster.teleport(Vector3(-3, 5, 3))
		await run(6)
		check(not is_instance_valid(toaster), "swept up")
		check(game.clutter.size() == count)
		var stray := game.radio.position - Vector3(ClutterKind.RADIO_SPOT.x, game.radio.position.y, ClutterKind.RADIO_SPOT.y)
		check(stray.length() < 0.1, "the radio's spot stays clear")


## Puts one of the clutter kinds in the open front of the rack, next to a clean bowl, and runs the wash.
func wash(kind: String) -> void:
	await start(0, ["bowl"], 7)
	game.dishes[0].teleport(Kitchen.RACK_HOME + Vector3(-2, 0.7, 1.3), Quaternion(Vector3.BACK, PI))
	# The hand could knock anything else into the rack on its way.
	for prop in game.clutter.duplicate():
		if prop.title() != kind:
			game._remove(prop)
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
	check(game.score.is_spotless(), "clutter doesn't count")
	check(has_earned([Achievement.BUBBLE_TROUBLE, Achievement.DID_THE_DISHES, Achievement.SPEED_CYCLE]), game.achievements)


func test_dish_soap_in_the_sink_only_makes_suds() -> void:
	await start(0, ["bowl"], 7)
	check(game.suds == null)
	clutter("dish soap").teleport(Kitchen.SINK_FLOOR + Vector3(2, 1.2, 1))
	await run(1.5)
	var suds := game.suds
	check(suds != null and "Suds" in game.message, game.message)
	check(has_earned([Achievement.FASHIONED_WAY]), game.achievements)
	check(game.penalty == 0 and game.foam == null)

	await click(Kitchen.FAUCET + Vector3(0, 1, 0.4))
	await run(5)
	check(game.suds == suds, "once is enough")
	check(game.water_depth > Kitchen.SHALLOW + 0.2)
	check(absf(suds.position.y - Kitchen.SINK_FLOOR.y - game.water_depth) < 0.01, suds.position)


func test_broken_dishes_count_against_the_score() -> void:
	await start(1, ["bowl", "glass"])
	set_in_rack(game.dishes[0], -1.5)
	game.dishes[1].teleport(Vector3(0, 7, 4.5))
	await run(2)
	check(game.dishes.size() == 1)
	await shove()
	check(game.phase == Game.Phase.CLOSING and game.score == null, game.message)
	await run(7)
	check(game.points() == Scoring.Score.new(1, 2, game.total(), Level.ALL[1]).points() and game.points() > 150, game.points())


## The whole game, with its settings kept in a temporary folder.
func start_main(folder: DirAccess, settings := "") -> Node:
	Settings._path = folder.get_current_dir().path_join("settings.cfg")
	FileAccess.open(Settings._path, FileAccess.WRITE).store_string(settings)
	Settings._file = Settings._load()
	var main: Node = load("res://main.tscn").instantiate()
	root.add_child(main)
	return main


func test_best_time_and_best_points_are_separate() -> void:
	var folder := DirAccess.create_temp("dishwasher")
	# As saved before there were points.
	var main := start_main(folder, '[game]\n\n"best The New One"=61.25\n')
	check(main._bests[0].text == "Best 1:01.3", main._bests[0].text)
	var play := func(clean: int, time: float, is_lost := false) -> void:
		main._start(Level.ALL[0])
		main._game.time = time
		main._game.is_lost = is_lost
		main._game.score = null if is_lost else Scoring.Score.new(clean, 6, time, Level.ALL[0])
		main._show_results()
		main._show_menu()
	play.call(6, 100.0)
	check(main._bests[0].text == "Best 1:01.3\n1000 points", main._bests[0].text)
	play.call(1, 50.0)
	check(main._bests[0].text == "Best 0:50.0\n1000 points", main._bests[0].text)
	play.call(0, 1.0, true)
	Settings._file = Settings._load()
	check(Settings.read("best The New One", INF) == 50.0 and Settings.read("points The New One", 0) == 1000)
	main.free()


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
	check(has_earned([Achievement.FEEDING_TIME]), game.achievements)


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
	check(not game.achievements.has(Achievement.NOT_MY_CAT), "it was shooed")
	await run(5)
	check(game.cat == null)
	# Anything it pushed into the rack would jam the door.
	for prop in game.clutter.duplicate():
		game._remove(prop)
	await run(0.5)
	await shove()
	check(game.phase == Game.Phase.CLOSING, game.message)


func test_cat_gets_no_credit_for_the_radio() -> void:
	# The radio is the only thing up there to push.
	await start(0, ["bowl"], 0)
	game.until_cat = 0
	for i in 60:
		await run(0.5)
		if game.is_radio_dead:
			break
	check(game.is_radio_dead and has_earned([]), game.achievements)


## Waits for the cat to settle in the rack.
func invite_cat() -> void:
	game.until_cat = 0
	for i in 60:
		await run(0.5)
		if game.cat and game.cat.mood == Cat.Mood.NAPPING:
			break
	check(game.cat and game.cat.mood == Cat.Mood.NAPPING)


## Waits for the cat to settle in the rack, picks it up, and lets go of it over there.
func drop_cat(spot: Vector3) -> void:
	await start(0, ["bowl"])
	# Out of the cat's reach, or it would push the radio off.
	game.radio.teleport(Vector3(-11, Kitchen.COUNTER_TOP + 0.7, -6))
	await invite_cat()
	point(game.cat.position + Vector3(0, 0.9, 0))
	await run(0.5)
	await grip(true)
	await run(1)
	check(game.cat.mood == Cat.Mood.HELD, game.cat.mood)
	point(spot)
	await run(2)
	check(game.cat.position.y > Kitchen.COUNTER_TOP, "clear of the counter")
	await grip(false)


func test_cat_in_the_sink() -> void:
	await drop_cat(Kitchen.SINK_FLOOR + Vector3.UP)
	check(game.cat.mood == Cat.Mood.LANDING)
	await run(0.6)
	check(game.cat.mood == Cat.Mood.LEAVING)
	check(has_earned([Achievement.SEEK_HELP]) and "WRONG" in game.message, game.message)
	check(game.penalty == 0)
	await run(3)
	check(game.cat == null, "gone, in one piece")

	set_in_rack(game.dishes[0], -2)
	await run(1)
	await shove()
	await run(9)
	check(game.note == Deed.COMPLAINTS[Deed.SOAKED_CAT], game.note)


func test_cat_shows_off_first() -> void:
	await start(0, ["bowl"])
	game.radio.teleport(Vector3(-11, Kitchen.COUNTER_TOP + 0.7, -6))
	game.until_cat = 0
	await run(0.1)
	game.cat.is_shameless = true
	for i in 60:
		if game.cat.mood == Cat.Mood.SHOWING_OFF:
			break
		await run(0.5)
	await run(1)
	check(game.cat.mood == Cat.Mood.SHOWING_OFF, game.cat.mood)
	check(game.cat.basis.z.z < -0.95, "its back is turned")
	await run(4)
	check(game.cat.mood == Cat.Mood.NAPPING, game.cat.mood)


func test_cat_put_down_anywhere_else_just_leaves() -> void:
	for spot: Vector3 in [Vector3(4, Kitchen.COUNTER_TOP, -6), Vector3(3, Kitchen.COUNTER_TOP, 1)]:
		await drop_cat(spot)
		await run(0.6)
		check(game.cat.mood == Cat.Mood.LEAVING and has_earned([]))
		await run(5)
		check(game.cat == null)


func test_cat_finishes_its_nap() -> void:
	await start(0, ["bowl"])
	await invite_cat()
	await run(13)
	check(not game.achievements.has(Achievement.NOT_MY_CAT))
	await run(1.5)
	check(game.cat.mood == Cat.Mood.LEAVING and game.achievements.has(Achievement.NOT_MY_CAT))


func test_slammed_cat_earns_nothing() -> void:
	await start(2, ["bowl"])
	game._until_slam = INF
	await invite_cat()
	game._until_slam = 5
	await run(6)
	check(game.cat.mood == Cat.Mood.LEAVING and not game.achievements.has(Achievement.NOT_MY_CAT))


func test_spotless_on_the_1974() -> void:
	await start(2, ["bowl"])
	set_in_rack(game.dishes[0], -2)
	await run(1)
	for i in 3:
		await shove()
		await run(1)
	check(game.phase == Game.Phase.CLOSING, game.message)
	await run(7)
	check(has_earned([Achievement.DID_THE_DISHES, Achievement.LIKE_THIS, Achievement.SPEED_CYCLE]), game.results)


func test_breaking_three_dishes() -> void:
	await start(0, ["glass", "glass", "glass"])
	for broken: int in [1, 2, 3]:
		game.dishes[0].teleport(Vector3(0, 7, 4.5))
		await run(2)
		check(game.dishes.size() == 3 - broken)
		check(has_earned([Achievement.GREEK_WEDDING] if broken == 3 else []), game.achievements)
	check(game.phase == Game.Phase.PLAYING)


func press(key: Key) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.pressed = true
	root.push_input(event)


func test_achievements_pop_up_and_get_listed() -> void:
	var folder := DirAccess.create_temp("dishwasher")
	var main := start_main(folder)
	check(main._list_button.text == "Achievements 0/16", main._list_button.text)
	main._start(Level.ALL[0])
	main._game.until_cat = INF
	await run(0.5)
	check(not main._popup.is_visible_in_tree())
	main._game._deeds[Deed.ZAPPED] = true
	main._game._deeds[Deed.FED_DISPOSAL] = true
	await run(1)
	check(main._popup.is_visible_in_tree() and main._popup_label.text == "Achievement: Bath Bomb", main._popup_label.text)
	check(main._popup.mouse_filter == Control.MOUSE_FILTER_IGNORE and main._popup_label.mouse_filter == Control.MOUSE_FILTER_IGNORE)
	await run(3)
	check(main._popup.is_visible_in_tree() and main._popup_label.text == "Achievement: Feeding Time", main._popup_label.text)
	await run(3)
	check(not main._popup.is_visible_in_tree())

	# Quitting right away still counts.
	main._game._deeds[Deed.KILLED_RADIO] = true
	await run(0.1)
	press(KEY_ESCAPE)
	main._options.quit.emit()
	check(main._menu.visible and main._list_button.text == "Achievements 3/16", main._list_button.text)
	main._list_button.pressed.emit()
	check(main._list.visible and not main._menu.visible)
	var lines: Array = main._list_grid.get_children().map(
		func(entry: Node) -> String: return "%s: %s" % [entry.get_child(0).text, entry.get_child(1).text])
	check(lines.size() == 16 and "Bath Bomb: Gave the toaster a bath." in lines and "Good Enough: Not yet." in lines, lines)
	press(KEY_ESCAPE)
	check(main._menu.visible and not main._list.visible)
	main.free()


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

	await start(2, ["pot", "bowl"])
	game.dishes[0].teleport(Kitchen.RACK_HOME + Vector3(-1.2, 1, 1.2))
	await run(1)
	for expected: String in ["still to load", "stuck", "stuck"]:
		await shove()
		check(game.phase == Game.Phase.PLAYING and expected in game.message, game.message)
		await run(1)
	await shove()
	check(game.phase == Game.Phase.CLOSING, "warned once, then three shoves: %s" % game.message)

	await start(2, ["pot"])
	await run(17.2)
	check(game.message == "SLAM!", game.message)
