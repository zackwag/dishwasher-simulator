extends "res://tests/suite.gd"
## Fast checks of the rules and helpers, without playing a round.
## Run with: godot --headless --path godot --script tests/unit.gd [-- filter]

const Main := preload("res://scripts/main.gd")

const ON_EDGE := Basis(Vector3.BACK, PI / 2)
const FACE_DOWN := Basis(Vector3.BACK, PI)

## Deletes itself when the run ends.
var _folder := DirAccess.create_temp("dishwasher")


func _init() -> void:
	# The player's own settings stay out of it.
	Settings._path = _folder.get_current_dir().path_join("settings.cfg")
	Settings._file = ConfigFile.new()


## Starts over from a settings file with this in it, as the next launch would.
func relaunch_with(text: String) -> void:
	FileAccess.open(Settings._path, FileAccess.WRITE).store_string(text)
	Settings._file = Settings._load()


func jukebox() -> Jukebox:
	var player := Jukebox.new()
	root.add_child(player)
	return player


## Leaned over sideways by this many degrees.
func lean(degrees: float) -> Transform3D:
	return Transform3D(Basis(Vector3.BACK, deg_to_rad(degrees)), Vector3.ZERO)


func verdict(kind: String, degrees: float) -> String:
	return Scoring.judge([DishKind.named(kind)], [lean(degrees)])[0]


func are_stacked(a: String, b: String, offset: Vector3, degrees := 0.0) -> bool:
	return Scoring.are_stacked(DishKind.named(a), Transform3D.IDENTITY, DishKind.named(b), lean(degrees).translated(offset))


# --- Scoring ---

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


func test_flat_dishes_have_to_lean_enough() -> void:
	for kind in ["plate", "sheet pan"]:
		for degrees: float in [44, -44, 136, 180]:
			check(verdict(kind, degrees) == Scoring.FLAT, "%s %d" % [kind, degrees])
		for degrees: float in [47, -47, 133]:
			check(verdict(kind, degrees) == Scoring.CLEAN, "%s %d" % [kind, degrees])


func test_everything_else_has_to_drain() -> void:
	for kind in ["bowl", "mug", "glass", "pot"]:
		check(verdict(kind, 83) == Scoring.GROSS_WATER, kind)
		check(verdict(kind, 86) == Scoring.CLEAN, kind)


func test_stacking_needs_the_same_axis_and_no_gap() -> void:
	# Two mugs are 1 tall, with 0.06 to spare, and 0.5 in radius.
	check(are_stacked("mug", "mug", Vector3(0, 1.05, 0)))
	check(are_stacked("mug", "mug", Vector3(0, -1.05, 0)))
	check(not are_stacked("mug", "mug", Vector3(0, 1.07, 0)))
	check(are_stacked("mug", "mug", Vector3(0.39, 0, 0)))
	check(not are_stacked("mug", "mug", Vector3(0.41, 0, 0)))
	check(are_stacked("mug", "mug", Vector3.ZERO, 31))
	check(not are_stacked("mug", "mug", Vector3.ZERO, 33))
	check(are_stacked("mug", "mug", Vector3.ZERO, 180), "facing each other")
	check(are_stacked("mug", "pot", Vector3(0.8, 0, 0)) and are_stacked("pot", "mug", Vector3(0.8, 0, 0)), "the wider one counts")


func test_only_the_stacked_dishes_are_blocked() -> void:
	var mug := DishKind.named("mug")
	var spots: Array[Transform3D] = []
	for x: float in [0, 0.2, 3]:
		spots.append(Transform3D(FACE_DOWN, Vector3(x, 0, 0)))
	check(Scoring.judge([mug, mug, mug], spots) == [Scoring.BLOCKED, Scoring.BLOCKED, Scoring.CLEAN])
	check(Scoring.judge([], []) == [])


func points(clean: int, dishes: int, time: float, level := 0) -> int:
	return Scoring.Score.new(clean, dishes, time, Level.ALL[level]).points()


func test_points_add_up() -> void:
	check(points(6, 6, 100) == 600 + 200 + 200)
	check(points(6, 6, 300) == 800)
	check(points(6, 6, 1000) == 800, "slow, but never negative")
	check(points(3, 6, 100) == 300 + 100, "half the dishes, half the speed bonus")
	check(points(0, 6, 10) == 0)
	var rusty := Scoring.Score.new(6, 6, 100, Level.ALL[0], true)
	check(rusty.points() == 600 + 200 and not rusty.is_spotless(), "speed, but not spotless")
	check(points(7, 7, 100, 1) == 1650)
	check(points(8, 8, 100, 2) == 2400)
	check(points(6, 7, 100.4, 1) == 1157, "1156.6 before rounding")
	check(not Scoring.Score.new(5, 6, 10, Level.ALL[0]).is_spotless())
	var sum := Scoring.Score.new(7, 7, 116.6, Level.ALL[1]).sum()
	check(sum == "700 clean + 200 spotless + 183.4 speed, x1.5 for The Rental", sum)
	sum = Scoring.Score.new(1, 8, 400, Level.ALL[2]).sum()
	check(sum == "100 clean, x2 for The 1974", sum)


func test_closing_early_never_beats_finishing() -> void:
	for level in 3:
		var dishes := Level.ALL[level].dish_count
		for broken in 3:
			var whole := dishes - broken
			for loaded in range(1, whole):
				var left := whole - loaded
				for time in range(5, 601, 5):
					var closing := time + broken * Scoring.BROKEN_PENALTY
					var early := points(loaded, dishes, closing + left * Scoring.LEFT_OUT_PENALTY, level)
					for per_dish: int in [3, 15, 30, 60, 120]:
						var full := points(whole, dishes, closing + left * per_dish, level)
						check(full > early, "level %d, %d broken, %d loaded at %d, %d each" % [level, broken, loaded, time, per_dish])


func test_roommate_notes() -> void:
	check(Deed.note({}, true).begins_with("Whoa"))
	check(Deed.note({}, false).begins_with("These"))
	check(Deed.note({Deed.FLOODED: true, Deed.ZAPPED: true, Deed.BLAMED_CAT: true}, true) == Deed.COMPLAINTS[Deed.ZAPPED] + "\n\n" + Deed.COMPLAINTS[Deed.FLOODED])


func test_notes_stop_at_the_two_worst_deeds() -> void:
	check(Deed.COMPLAINTS.size() == Deed.SOAPED_SINK + 1, "one complaint per deed")
	check(Deed.note({Deed.BLAMED_CAT: true}, true) == Deed.COMPLAINTS[Deed.BLAMED_CAT])
	var everything := {}
	for deed in range(Deed.COMPLAINTS.size() - 1, -1, -1):
		everything[deed] = true
	check(Deed.note(everything, false) == Deed.COMPLAINTS[Deed.COLLAPSED], "the neighbor only has the one")
	everything.erase(Deed.COLLAPSED)
	check(Deed.note(everything, false) == Deed.COMPLAINTS[1] + "\n\n" + Deed.COMPLAINTS[2])


# --- Dishwashers and dishes ---

func test_random_dishes_always_fit() -> void:
	for level in Level.ALL:
		for i in 200:
			var kinds := level.random_dishes()
			var area := 0.0
			for kind in kinds:
				area += kind.footprint
			check(kinds.size() == level.dish_count and area <= level.rack_size.x * level.rack_size.z * 0.5 + 0.001, level.name)


func test_harder_dishwashers_have_more_pans() -> void:
	seed(1)
	var counts := Level.ALL.map(func(level: Level) -> int:
		var pans := 0
		for i in 60:
			var game := Game.new(level)
			pans += game.clutter.filter(func(prop: Prop) -> bool: return prop.clutter == ClutterKind.PAN).size()
			game.free()
		return pans)
	randomize()
	check(counts[0] > 0 and counts[0] < counts[1] and counts[1] < counts[2] and counts[2] < 60, counts)


func test_a_tiny_rack_gets_glasses() -> void:
	var level := Level.new({rack_size = Vector3(1, 1, 1), dish_count = 4})
	check(level.random_dishes().map(func(kind: DishKind) -> String: return kind.name) == ["glass", "glass", "glass", "glass"])


func test_rack_contains_what_is_over_it() -> void:
	# 7 by 5.4, and 3.1 high.
	var level := Level.ALL[0]
	for inside: Vector3 in [Vector3.ZERO, Vector3(3.7, 0, 0), Vector3(-3.7, 0, 0), Vector3(0, 0, 2.9), Vector3(0, 0, -2.9), Vector3(0, -0.2, 0), Vector3(0, 4, 0)]:
		check(level.contains(inside), inside)
	for outside: Vector3 in [Vector3(3.9, 0, 0), Vector3(-3.9, 0, 0), Vector3(0, 0, 3.1), Vector3(0, 0, -3.1), Vector3(0, -0.4, 0), Vector3(0, Kitchen.COUNTER_TOP - Kitchen.RACK_HOME.y + 0.1, 0)]:
		check(not level.contains(outside), outside)


func test_door_jams_on_whatever_sticks_out() -> void:
	for level in Level.ALL:
		var rack := AABB(Vector3(-level.rack_size.x / 2, 0, -level.rack_size.z / 2), level.rack_size)
		check(level.door_clears(rack), level.name)
		for way: Vector3 in [Vector3.LEFT, Vector3.RIGHT, Vector3.UP, Vector3.FORWARD, Vector3.BACK]:
			check(level.door_clears(AABB(rack.position + way * 0.2, rack.size)), "%s %s" % [level.name, way])
			check(not level.door_clears(AABB(rack.position + way * 0.3, rack.size)), "%s %s" % [level.name, way])


func test_dish_bounds_follow_the_turn() -> void:
	var plate := DishKind.named("plate")
	check(plate.bounds(Basis.IDENTITY).is_equal_approx(AABB(Vector3(-1.2, -0.08, -1.2), Vector3(2.4, 0.16, 2.4))))
	check(plate.bounds(ON_EDGE).is_equal_approx(AABB(Vector3(-0.08, -1.2, -1.2), Vector3(0.16, 2.4, 2.4))))
	var tilted := plate.bounds(lean(45).basis)
	check(is_equal_approx(tilted.size.x, 2.56 * sqrt(0.5)) and is_equal_approx(tilted.size.z, 2.4), tilted)
	var pan := DishKind.named("sheet pan")
	check(pan.bounds(Basis(Vector3.UP, PI / 2)).is_equal_approx(AABB(Vector3(-1, -0.08, -1.6), Vector3(2, 0.16, 3.2))))


func test_pot_bounds_include_the_handle() -> void:
	var pot := DishKind.named("pot")
	check(pot.bounds(Basis.IDENTITY).is_equal_approx(AABB(Vector3(-1.05, -0.5, -1.05), Vector3(3.4, 1, 2.1))))
	check(is_equal_approx(pot.bounds(ON_EDGE).end.y, 2.35), "handle up")
	check(is_equal_approx(pot.bounds(Basis(Vector3.UP, PI)).position.x, -2.35), "handle left")


func test_only_metal_survives_anything() -> void:
	for kind in DishKind.ALL:
		check(DishKind.named(kind.name) == kind)
		check(kind.is_breakable() == (kind.name not in ["pot", "sheet pan"]), kind.name)


func test_models_match_their_bounds() -> void:
	# The grime lands somewhere else every time.
	for i in 20 * DishKind.ALL.size():
		var kind := DishKind.ALL[i % DishKind.ALL.size()]
		var prop := Prop.make_dish(kind)
		var bounds := kind.bounds(Basis.IDENTITY)
		# A mug's handle is only for show.
		if kind.name != "mug":
			check(bounds.grow(0.1).encloses(prop.box) and prop.box.grow(0.1).encloses(bounds), "%s %s %s" % [kind.name, prop.box, bounds])
		prop.free()


# --- Clutter ---

func test_clutter_never_overlaps_or_starts_in_the_sink() -> void:
	for count: int in [1, 2, 5, 9, 40]:
		for i in 10:
			var props := ClutterKind.scatter(count)
			var toasters := props.filter(func(prop: Prop) -> bool: return prop.clutter.name == "toaster").size()
			check(toasters >= 1, "there's always a toaster")
			check(props.back().title() == "radio" and props.filter(func(prop: Prop) -> bool: return prop.clutter == ClutterKind.RADIO).size() == 1, "there's exactly one radio")
			var loose := props.size() - 1
			check(loose == count if count < 10 else loose < count, "%d of %d" % [loose, count])
			for prop in props:
				var reach := Vector2(prop.clutter.size.x, prop.clutter.size.z).length() / 2
				var spot := prop.position
				check(absf(spot.x - Kitchen.SINK_FLOOR.x) > Kitchen.SINK_SIZE.x / 2 + reach, "%s in the sink" % prop.title())
				check(spot.z + reach <= Kitchen.COUNTER_EDGE and spot.z - reach >= Kitchen.COUNTER_BACK, "%s off the counter" % prop.title())
				check(is_equal_approx(prop.world_bounds().position.y, Kitchen.COUNTER_TOP + 0.01), prop.title())
				for other in props:
					var gap := Vector2(spot.x - other.position.x, spot.z - other.position.z).length()
					check(other == prop or gap > reach + Vector2(other.clutter.size.x, other.clutter.size.z).length() / 2, "%s in %s" % [prop.title(), other.title()])
			for prop in props:
				prop.free()
	var alone := ClutterKind.scatter(0)
	check(alone.size() == 1, "just the radio")
	alone[0].free()


func test_clutter_repeats_only_once_it_runs_out() -> void:
	var names := {}
	var props := ClutterKind.scatter(ClutterKind.ALL.size())
	for prop in props:
		names[prop.title()] = true
		prop.free()
	check(names.size() == props.size(), names.keys())


func test_props_leave_nothing_behind() -> void:
	var before := Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT)
	Prop.make_dish(DishKind.named("mug")).free()
	Prop.make_clutter(ClutterKind.named("plant")).free()
	check(Performance.get_monitor(Performance.OBJECT_ORPHAN_NODE_COUNT) == before)


func test_clutter_bounds_follow_the_turn() -> void:
	var pan := Prop.make_clutter(ClutterKind.PAN)
	check(pan.bounds(Basis.IDENTITY).grow(0.01).encloses(pan.box) and pan.box.grow(0.05).encloses(pan.bounds(Basis.IDENTITY)), pan.box)
	pan.free()
	var cereal := Prop.make_clutter(ClutterKind.named("cereal"))
	cereal.transform = Transform3D(ON_EDGE, Vector3(5, 6, 7))
	check(cereal.world_bounds().is_equal_approx(AABB(Vector3(4, 5.3, 6.75), Vector3(2, 1.4, 0.5))), cereal.world_bounds())
	cereal.free()


func test_only_the_floor_starts_the_floor_timer() -> void:
	var mug := Prop.make_dish(DishKind.named("mug"))
	var body := StaticBody3D.new()
	body.collision_layer = Prop.Layer.SCENERY
	mug._touch(body)
	check(mug.was_hit and mug.floor_time < 0)
	body.collision_layer = Prop.Layer.FLOOR
	mug._touch(body)
	check(mug.floor_time == 0)
	mug.floor_time = 2
	mug._touch(body)
	check(mug.floor_time == 2, "still the same fall")
	body.free()
	mug.free()


# --- Music ---

func test_cheers() -> void:
	check("Yay! Clean sheet pan!" in Cheer.options("Sheet pan: Clean"))
	check("Aww, dirty pot." in Cheer.options("Pot: Still dirty: stacked against another dish"))
	check("You forgot the mug!" in Cheer.options("Mug: Still dirty: left out"))
	check("Rest in pieces, 1 dish." in Cheer.options("Broken: 1"))
	check("3 dishes down the drain." in Cheer.options("Broken: 3"))
	check(Cheer.options("Plant: Hydrated. Traumatized.") == ["Plant: Hydrated. Traumatized."])


func test_every_sound_and_song_loads() -> void:
	for sound in ["pop", "wash", "plate-break", "glass-break", "gasp", "applause", "scratch", "spray", "drip", "zap", "thud", "disposal", "meow"] + Jukebox.TRIMS.keys():
		check(load("res://audio/%s.ogg" % sound) is AudioStream, sound)
	for song: String in Jukebox.SONGS:
		var stream: AudioStream = load("res://audio/%s.ogg" % song)
		check(stream and stream.get_length() > 50, song)


func test_skipping_wraps_both_ways() -> void:
	relaunch_with("")
	var player := jukebox()
	var songs := Jukebox.SONGS.keys()
	check(player.song == songs[0])
	player.skip(-1)
	check(player.song == songs[-1], player.song)
	player.skip(1)
	check(player.song == songs[0], player.song)
	for i in songs.size():
		check(player.song == songs[i])
		player.skip(1)
	check(player.song == songs[0], player.song)
	player.free()


func test_music_choices_are_remembered() -> void:
	relaunch_with("")
	var player := jukebox()
	check(player.is_playing and not player._music.stream_paused, "on at first")
	player.select("ragtime")
	player.toggle_playing()
	player.free()
	Settings._file = Settings._load()
	player = jukebox()
	check(player.song == "ragtime" and not player.is_playing and player._music.stream_paused)
	player.free()


func test_unknown_song_falls_back() -> void:
	relaunch_with('[game]\nsong="polka"\n')
	var player := jukebox()
	check(player.song == "buy-something" and player._music.playing, player.song)
	player.free()


func test_music_stops_for_breakage() -> void:
	relaunch_with("")
	for sound in ["plate-break", "glass-break", "zap"]:
		var player := jukebox()
		player.play("pop")
		check(not player._music.stream_paused)
		player.play(sound)
		check(player._music.stream_paused, sound)
		player.skip(1)
		player._process(2.4)
		check(player._music.stream_paused, "skipping doesn't break the silence")
		player._process(0.2)
		check(not player._music.stream_paused, sound)
		player.free()


func test_paused_music_stays_paused_after_breakage() -> void:
	relaunch_with("")
	var player := jukebox()
	player.play("zap")
	player.toggle_playing()
	player._process(3)
	check(player._music.stream_paused, "paused during the silence")
	player.play("zap")
	player._process(3)
	check(player._music.stream_paused, "paused before the silence")
	player.toggle_playing()
	check(not player._music.stream_paused)
	player.free()


# --- Settings ---

func test_settings_survive_a_relaunch() -> void:
	relaunch_with("")
	check(Settings.read("best", INF) == INF and Settings.read("night", false) == false)
	Settings.write("best", 61.25)
	Settings.write("night", true)
	Settings._file = Settings._load()
	check(Settings.read("best", INF) == 61.25 and Settings.read("night", false) == true)


func test_missing_or_damaged_settings_start_over() -> void:
	DirAccess.remove_absolute(Settings._path)
	Settings._file = Settings._load()
	check(Settings.read("song", "none") == "none")
	# Godot logs a parse error here.
	relaunch_with("[game\nsong=")
	check(Settings.read("song", "none") == "none")
	Settings.write("song", "ragtime")
	Settings._file = Settings._load()
	check(Settings.read("song", "none") == "ragtime")


# --- Achievements ---

func test_achievements_are_earned_once() -> void:
	relaunch_with('[game]\n\n"best The New One"=61.25\n')
	check(Achievement.earned() == [])
	check(Achievement.earn(Achievement.BATH_BOMB) == ["Bath Bomb"])
	check(Achievement.earn(Achievement.BATH_BOMB) == [])
	check(Achievement.earn(Achievement.GOOD_ENOUGH) == ["Good Enough"])
	Settings._file = Settings._load()
	check(Achievement.earned() == ["Bath Bomb", "Good Enough"], Achievement.earned())
	check(Achievement.earn(Achievement.BATH_BOMB) == [], "still earned")
	check(Settings.read("best The New One", INF) == 61.25)


func test_the_last_achievement_completes_the_set() -> void:
	relaunch_with("")
	check(Achievement.NAMES.size() == Achievement.HOW.size() and Achievement.FULL_SET == Achievement.NAMES.size() - 1)
	var last := Achievement.FULL_SET - 1
	for i in last:
		check(Achievement.earn(i) == [Achievement.NAMES[i]], Achievement.NAMES[i])
	check(Achievement.earn(last) == [Achievement.NAMES[last], "Full Set"])
	check(Achievement.earned().size() == Achievement.NAMES.size())


func test_a_full_set_from_a_shorter_list_isnt_earned_twice() -> void:
	relaunch_with("")
	var newest := Achievement.FULL_SET - 1
	Settings.write("achievements", Achievement.NAMES.slice(0, newest) + ["Full Set"])
	check(Achievement.earn(newest) == [Achievement.NAMES[newest]])
	check(Achievement.earned().size() == Achievement.NAMES.size())


# --- Everything else ---

func test_clock() -> void:
	var expected := {
		0.0: "0:00.0", 5.3: "0:05.3", 59.94: "0:59.9", 59.96: "1:00.0", 60.0: "1:00.0",
		69.98: "1:10.0", 119.97: "2:00.0", 754.3: "12:34.3", 3600.0: "60:00.0",
	}
	for seconds: float in expected:
		check(Main._clock(seconds) == expected[seconds], "%s shows %s" % [seconds, Main._clock(seconds)])


func test_night_dims_the_sun() -> void:
	var kitchen := Kitchen.new(Level.ALL[0])
	var day: float = kitchen._sun.light_energy
	kitchen.set_night(true)
	check(kitchen._sun.light_energy < day and kitchen._night.visible and not kitchen._day.visible)
	kitchen.set_night(false)
	check(kitchen._sun.light_energy == day and kitchen._day.visible)
	kitchen.free()


func test_wrist_turns_the_short_way_round() -> void:
	var turn := func(degrees: float) -> Quaternion: return Quaternion(Vector3.UP, deg_to_rad(degrees))
	check(Hand.rotation_vector(turn.call(10), turn.call(100)).is_equal_approx(Vector3.UP * PI / 2))
	check(Hand.rotation_vector(turn.call(10), turn.call(350)).is_equal_approx(Vector3.DOWN * deg_to_rad(20)))
	check(Hand.rotation_vector(turn.call(10), turn.call(10)) == Vector3.ZERO)
	check(Hand.rotation_vector(turn.call(10), -turn.call(10)) == Vector3.ZERO, "the same turn, negated")


func test_generated_meshes_face_outward() -> void:
	var meshes := {
		box = Shapes.box(Vector3(2, 1, 3), 0.2),
		lathe = Shapes.lathe([Vector2(0, -1), Vector2(1, -1), Vector2(1, 1), Vector2(0, 1)]),
		puddle = Shapes.puddle(),
	}
	for shape: String in meshes:
		var arrays: Array = meshes[shape].surface_get_arrays(0)
		var points: PackedVector3Array = arrays[Mesh.ARRAY_VERTEX]
		var normals: PackedVector3Array = arrays[Mesh.ARRAY_NORMAL]
		var indices: PackedInt32Array = arrays[Mesh.ARRAY_INDEX]
		var inside_out := 0
		for i in range(0, indices.size(), 3):
			var a := points[indices[i]]
			var face := (points[indices[i + 1]] - a).cross(points[indices[i + 2]] - a)
			# Front faces wind clockwise. Slivers at the poles have no direction.
			if face.length() > 1e-6 and face.dot(normals[indices[i]]) > 0:
				inside_out += 1
		check(inside_out == 0, "%s: %d triangles inside out" % [shape, inside_out])


func test_rounded_boxes_keep_their_size() -> void:
	var size := Vector3(2, 0.4, 3)
	# The last corner is more than fits, so it becomes a half circle.
	for corner: float in [0, 0.1, 5]:
		var box := Shapes.box(size, corner).get_aabb()
		check(box.is_equal_approx(AABB(-size / 2, size)), "%s %s" % [corner, box])
