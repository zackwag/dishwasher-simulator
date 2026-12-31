extends "res://tests/suite.gd"
## Plays through the real screens with real mouse and key events.
## Run with: godot --headless --path godot --fixed-fps 60 --script tests/ui.gd [-- filter]

const Main := preload("res://scripts/main.gd")

var main: Main


func _initialize() -> void:
	Settings._path = OS.get_temp_dir().path_join("dishwasher-ui-test-%d.cfg" % OS.get_process_id())
	super()


func _finalize() -> void:
	if main:
		main.free()
	DirAccess.remove_absolute(Settings._path)


## Launches the game with these settings saved, and no others.
func launch(saved := {}) -> void:
	if main:
		main.free()
	# Headless windows start out tiny.
	root.size = Vector2i(1280, 800)
	Settings._file = ConfigFile.new()
	for key: String in saved:
		Settings.write(key, saved[key])
	main = load("res://main.tscn").instantiate()
	root.add_child(main)
	await run(0.1)


func run(seconds: float) -> void:
	for i in int(seconds * 60):
		await physics_frame


func send(event: InputEvent) -> void:
	Input.parse_input_event(event)
	await run(0.05)


func hold(key: Key, is_down: bool) -> void:
	var event := InputEventKey.new()
	event.keycode = key
	event.physical_keycode = key
	event.pressed = is_down
	await send(event)


func press(key: Key) -> void:
	await hold(key, true)
	await hold(key, false)


func move(at: Vector2) -> void:
	var event := InputEventMouseMotion.new()
	event.position = at
	event.global_position = at
	await send(event)


func mouse(at: Vector2, is_down: bool) -> void:
	await move(at)
	var event := InputEventMouseButton.new()
	event.button_index = MOUSE_BUTTON_LEFT
	event.position = at
	event.global_position = at
	event.pressed = is_down
	await send(event)


func click(control: Control) -> void:
	if not control:
		return
	var at := control.get_global_rect().get_center()
	await mouse(at, true)
	await mouse(at, false)


## Everything readable on screen.
func words() -> String:
	var texts: Array[String] = []
	for node: Control in main.find_children("*", "Control", true, false):
		if node.is_visible_in_tree() and (node is Label or node is Button):
			texts.append(node.text)
	return "\n".join(texts)


## The visible button that says this, itself or on a label inside.
func button(text: String) -> Button:
	for node: Button in main.find_children("*", "Button", true, false):
		var labels := node.find_children("*", "Label", true, false)
		if node.is_visible_in_tree() and (node.text == text or labels.any(func(label: Label) -> bool: return label.text == text)):
			return node
	check(false, "no button says " + text)
	return null


func start(level: Level) -> void:
	await click(button(level.name))
	check(main._game != null, level.name + " should start")
	main._game.until_cat = INF
	main._game.until_leak = INF


## Leaves a round by way of the options.
func quit_round() -> void:
	await press(KEY_ESCAPE)
	await click(button("Quit to Menu"))


## Puts every dish in the rack and shoves it shut with the mouse.
func finish_round() -> void:
	var game := main._game
	await run(3)
	# Twice, because one that had just hit the floor gets sent back to the sink.
	for i in 2:
		for dish in game.dishes:
			dish.freeze = true
			dish.teleport(Kitchen.RACK_HOME + Vector3(0, 1.2, 0))
		await run(1.5)
	var camera := game.kitchen.camera
	var rail := game.kitchen.rack.transform * Vector3(-1.5, 0.65, game.level.rack_size.z / 2)
	await move(camera.unproject_position(rail))
	await run(0.5)
	await mouse(camera.unproject_position(rail), true)
	await run(0.8)
	await move(camera.unproject_position(rail + Vector3(0, 0, -1.5)))
	await run(1)
	await mouse(camera.unproject_position(rail + Vector3(0, 0, -1.5)), false)
	await run(8)
	check(game.phase == Game.Phase.DONE, "the round should be over: " + game.message)


func test_menu_offers_levels_and_songs_under_the_logo() -> void:
	await launch()
	for level in Level.ALL:
		check(level.name in words() and level.blurb in words(), level.name)
	check(not "Best" in words())
	var logos := main.find_children("*", "TextureRect", true, false).filter(func(logo: TextureRect) -> bool: return logo.is_visible_in_tree() and logo.texture)
	check(logos.size() == 1 and logos[0].size.x > 300 and logos[0].size.y > 100, logos)
	check(root.get_visible_rect().encloses(main._menu.get_child(0).get_child(0).get_global_rect()), "the menu should fit the window")
	check(main._song_picker.item_count == Jukebox.SONGS.size() and main._song_picker.is_visible_in_tree())


func test_level_buttons_start_their_level() -> void:
	await launch()
	for level in Level.ALL:
		await start(level)
		check(main._game.level == level)
		check(level.name in words() and not "Plates go on edge" in words(), "the menu should make way for the round")
		await run(1)
		check("0:01" in words(), "the clock should run")
		await quit_round()
		check(main._game == null and "Plates go on edge" in words(), "back to the menu")


func test_restart_deals_new_dishes() -> void:
	await launch()
	await start(Level.ALL[1])
	await run(1)
	var old := main._game.get_instance_id()
	await press(KEY_R)
	check(main._game.get_instance_id() != old and main._game.level == Level.ALL[1])
	check(main._game.time < 0.5)
	check(not is_instance_id_valid(old), "the old round should be gone")


func test_dark_mode_key() -> void:
	await launch()
	await press(KEY_L)
	check(Settings.read("night", false), "works on the menu")
	await start(Level.ALL[0])
	check(main._game.kitchen._night.visible, "a round should start in the dark")
	await press(KEY_L)
	check(main._game.kitchen._day.visible and not main._game.kitchen._night.visible)
	check(not Settings.read("night", true))


func test_music_keys_and_controls() -> void:
	await launch()
	var songs := Jukebox.SONGS.keys()
	check(main._jukebox._music.playing and not main._jukebox._music.stream_paused, "music should be on at first")
	await click(button("Pause"))
	check(main._jukebox._music.stream_paused and button("Play") != null)
	main._song_picker.grab_focus()
	for key: Key in [KEY_ENTER, KEY_DOWN, KEY_ENTER]:
		await press(key)
	check(main._jukebox.song == songs[1], "picking a song: " + main._jukebox.song)
	await start(Level.ALL[0])
	await press(KEY_M)
	check(not main._jukebox._music.stream_paused and Settings.read("music", false))
	await press(KEY_N)
	check(main._jukebox.song == songs[2])
	for i in 3:
		await press(KEY_B)
	check(main._jukebox.song == songs[-1], "wraps around")
	await launch({song = songs[3], music = false})
	check(main._song_picker.text == Jukebox.SONGS[songs[3]] and main._jukebox._music.stream_paused, "choices should survive a relaunch")


func test_hand_controls() -> void:
	await launch()
	await start(Level.ALL[0])
	var camera := main._game.kitchen.camera
	var spot := Kitchen.CAMERA_TARGET + Vector3(2, 0, 1)
	await mouse(camera.unproject_position(spot), true)
	var miss := (spot - main._game.ray_origin).cross(main._game.ray_direction).length()
	check(main._game.is_gripping and miss < 0.05, "the hand should aim at the cursor, not %.2f away" % miss)
	await mouse(camera.unproject_position(spot), false)
	check(not main._game.is_gripping)
	for turn: Array in [[KEY_A, Vector2(0, 1)], [KEY_D, Vector2(0, -1)], [KEY_S, Vector2(-1, 0)], [KEY_W, Vector2(1, 0)]]:
		await hold(turn[0], true)
		check(main._game.twist == turn[1], turn)
		await hold(turn[0], false)
		check(main._game.twist == Vector2.ZERO)


func test_losing_focus_lets_go() -> void:
	await launch()
	await start(Level.ALL[0])
	await mouse(Vector2(700, 400), true)
	check(main._game.is_gripping)
	root.propagate_notification(Node.NOTIFICATION_APPLICATION_FOCUS_OUT)
	check(not main._game.is_gripping)


func test_results_and_a_new_best() -> void:
	var level := Level.ALL[0]
	var key := "best " + level.name
	await launch({key: 9999.0})
	check("Best 166:39.0" in words(), words())
	await start(level)
	await finish_round()
	check("Click to skip" in words() and not "New best" in words(), "the dishes come first")
	# Long enough to sit through.
	await run(main._game.results.size() * 0.9 + 0.5)
	check(not "Click to skip" in words())
	var total := main._game.total()
	check("New best" in words() and Main._clock(total) in words(), words())
	check(main._game.note != "" and main._game.note in words(), "the roommate should leave the note")
	check("%d points" % main._game.points() in words(), words())
	check("Hand: Very snappy" in words())
	for line in main._game.results:
		check(line in words(), line)
	check(is_equal_approx(Settings._load().get_value("game", key), total), "should be saved")
	await click(button("Menu"))
	check(main._game == null and "Best " + Main._clock(total) in words(), words())


func test_a_slower_round_is_no_record() -> void:
	var level := Level.ALL[0]
	var key := "best " + level.name
	await launch({key: 1.5, "points " + level.name: 99999})
	await start(level)
	await finish_round()
	await mouse(Vector2(100, 700), true)
	await mouse(Vector2(100, 700), false)
	check("Final time" in words() and not "New best" in words(), words())
	check(Settings._load().get_value("game", key) == 1.5)
	check(Settings._load().get_value("game", "points " + level.name) == 99999)
	var old := main._game.get_instance_id()
	await click(button("Again"))
	check(main._game and main._game.get_instance_id() != old and main._game.level == level)
	check(main._game.time < 0.5 and not "Final time" in words(), "a fresh round")


func test_escape_pauses_the_round() -> void:
	await launch()
	await start(Level.ALL[0])
	var game := main._game
	var pot := game.dishes[0]
	pot.teleport(Vector3(-9, 9, 3))
	await run(0.3)
	await press(KEY_ESCAPE)
	check("Paused" in words())
	var spot := pot.position
	var time := game.time
	var falling := pot.linear_velocity.y
	await run(1)
	check(pot.position == spot and game.time == time and falling < -1, "nothing should move")
	await press(KEY_ESCAPE)
	check(not "Paused" in words() and main._game == game)
	await run(1)
	check(pot.position != spot and game.time > time, "and then carry on")


func test_a_new_hand_speed_waits_for_the_next_round() -> void:
	await launch()
	await start(Level.ALL[0])
	var game := main._game
	check(Hand.SPEEDS[game.speed].name == "Very snappy")
	await press(KEY_ESCAPE)
	Settings.write("hand speed", "Sluggish")
	await click(button("Resume"))
	check("Restart with the new hand speed?" in words() and paused, words())
	await click(button("Keep Playing"))
	check(main._game == game and game.speed == 2 and not paused)

	# Only asks again after another change.
	await press(KEY_ESCAPE)
	await click(button("Resume"))
	check(not main._options.visible)
	await press(KEY_ESCAPE)
	Settings.write("hand speed", "Butterfingers")
	await click(button("Resume"))
	await click(button("Restart"))
	check(main._game != game and Hand.SPEEDS[main._game.speed].name == "Butterfingers" and not paused)
	check(not main._options.visible)


func test_the_hand_changes_right_away() -> void:
	await launch({"skin tone": 99, "shirt color": 99})
	await start(Level.ALL[0])
	var game := main._game
	var hand := game._hand
	check(hand._knuckles[4].position.x < 0, "a right hand's thumb is on the left")
	check(hand._arm.position.x > hand.palm.position.x, "and its arm comes from the right")
	await press(KEY_ESCAPE)
	var slider := main._options._tone.get_global_rect()
	await mouse(Vector2(slider.position.x + 2, slider.get_center().y), true)
	await mouse(Vector2(slider.position.x + 2, slider.get_center().y), false)
	check(hand._skin.albedo_color == Hand.TONES["Yellow"], hand._skin.albedo_color)
	slider = main._options._shirt.get_global_rect()
	await mouse(Vector2(slider.position.x + 2, slider.get_center().y), true)
	await mouse(Vector2(slider.position.x + 2, slider.get_center().y), false)
	check(hand._sleeve.albedo_color == Hand.SHIRTS["Red"], hand._sleeve.albedo_color)
	main._options._side_picker.select(1)
	main._options._side_picker.item_selected.emit(1)
	await click(button("Resume"))
	await run(0.1)
	check(main._game == game, "only a new speed asks to restart")
	check(hand._knuckles[4].position.x > 0 and hand._arm.position.x < hand.palm.position.x, "all mirrored")


func test_options_on_the_menu() -> void:
	await launch({"music volume": 0.2, "hand speed": "Snappy"})
	check(is_equal_approx(main._jukebox._music.volume_linear, 0.14))
	await click(button("Options"))
	check("Hand speed" in words() and not "Resume" in words())
	check(main._options._speed_picker.text == "Snappy" and is_equal_approx(main._options._music.value, 0.2))
	var slider := main._options._music.get_global_rect()
	await mouse(Vector2(slider.end.x - 2, slider.get_center().y), true)
	await mouse(Vector2(slider.end.x - 2, slider.get_center().y), false)
	check(main._jukebox._music.volume_linear > 0.6 and Settings.read("music volume", 0.0) > 0.9, "the slider should turn it up")
	await click(button("Done"))
	check(not main._options.visible)


func test_achievements_pop_up_and_are_listed() -> void:
	await launch()
	await start(Level.ALL[0])
	# Out of the way, so the toaster can't land on them and stay dry.
	for dish: Prop in main._game.dishes:
		dish.teleport(Vector3(-9, 40, 3))
	if main._game.clutter.back() != main._game.radio:
		main._game._remove(main._game.clutter.back())
	# The toaster is always first.
	main._game.clutter[0].teleport(Kitchen.SINK_FLOOR + Vector3(0, 1, 0))
	await run(0.5)
	check("Achievement: Bath Bomb" in words(), words())
	await quit_round()
	await click(button("Achievements 1/16"))
	check(Achievement.HOW[Achievement.BATH_BOMB] in words(), words())
	check("Full Set" in words() and not Achievement.HOW[Achievement.FULL_SET] in words())
	await click(button("Back"))
	check("Plates go on edge" in words())


func test_every_picture_loads() -> void:
	var files := Array(DirAccess.get_files_at("res://textures")).filter(func(file: String) -> bool: return file.get_extension() in ["jpg", "hdr", "svg"])
	for surface: String in Shapes.DENSITY:
		for map: String in ["color", "normal", "rough"]:
			check("%s-%s.jpg" % [surface, map] in files, surface + " " + map)
	for file: String in ["window-day.jpg", "window-night.jpg", "kitchen-light.hdr", "logo.svg"]:
		check(file in files, file)
	for path: String in files.map(func(file: String) -> String: return "res://textures/" + file) + [ProjectSettings.get_setting("application/config/icon")]:
		var picture := load(path) as Texture2D
		check(picture != null and mini(picture.get_width(), picture.get_height()) >= 128 and picture.get_width() <= 8192, path)
	var room: Texture2D = load("res://textures/kitchen-light.hdr")
	check(room.get_width() == room.get_height() * 2, "a panorama is twice as wide as it's tall")
