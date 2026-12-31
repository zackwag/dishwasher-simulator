extends Node
## The start screen, the round in progress, and everything drawn over it.

const CREAM := Color(0.96, 0.86, 0.68)

var _game: Game
var _reflection: Reflection
var _jukebox := Jukebox.new()
var _is_night: bool = Settings.read("night", false)

var _menu := ColorRect.new()
var _bests: Array[Label] = []
var _song_picker := OptionButton.new()
var _play_button := Button.new()
var _list_button := _button("", _show_list)
var _list := ColorRect.new()
var _list_grid := GridContainer.new()
var _options := Options.new(_jukebox)

var _hud := Control.new()
var _blackout := ColorRect.new()
var _blackout_fade: Tween
var _was_dark := false
var _level_label := _label("", 18)
var _clock_label := _label("", 34, true)
var _penalty_label := _label("", 18, true)
var _message_label := _label("", 28, true)
var _help_label := _label("Hold click to grab   A/D roll   W/S tilt   Push the rack to close   M play/pause   N/B skip song   L dark mode   R restart   Esc pause", 16)
var _results := HBoxContainer.new()
## Goes through the dishes one at a time, before the results.
var _reveal := PanelContainer.new()
var _cheer_label := _centered(_label("", 40, true))
var _line_label := _centered(_label("", 18))
var _tally_label := _centered(_label("", 26, true))
var _reveal_tween: Tween
var _popup := PanelContainer.new()
var _popup_label := _label("", 18, true)
## Achievements waiting to pop up, one at a time.
var _popups: Array[String] = []
var _popup_time := 0.0


func _ready() -> void:
	get_window().min_size = Vector2i(960, 600)
	# Only the round pauses.
	process_mode = Node.PROCESS_MODE_ALWAYS
	add_child(_jukebox)
	var layer := CanvasLayer.new()
	add_child(layer)
	_build_hud(layer)
	_build_menu(layer)
	_build_list(layer)
	layer.add_child(_options)
	_options.closed.connect(_close_options)
	_options.restarted.connect(func() -> void: _start(_game.level))
	_options.quit.connect(_show_menu)
	_options.look_changed.connect(func() -> void:
		if _game:
			_game._hand.apply_look())
	_show_menu()


# --- Rounds ---

func _start(level: Level) -> void:
	_end_round()
	_game = Game.new(level)
	_game.process_mode = Node.PROCESS_MODE_PAUSABLE
	_game.speed = Hand.saved_speed()
	_game.sounded.connect(_jukebox.play)
	_game.radio_clicked.connect(_jukebox.toggle_playing)
	_game.finished.connect(_show_results)
	_game.earned.connect(func(achievement: int) -> void: _popups.append_array(Achievement.earn(achievement)))
	add_child(_game)
	_reflection = Reflection.new(_game.kitchen)
	_game.add_child(_reflection)
	_level_label.text = level.name
	_set_night(_is_night)
	_menu.hide()
	_hud.show()
	_help_label.show()


func _end_round() -> void:
	_close_options()
	if _game:
		_game.queue_free()
		_game = null
	_jukebox.set_water(0)
	_jukebox.is_radio_dead = false
	_results.hide()
	_reveal.hide()
	if _reveal_tween:
		_reveal_tween.kill()
	if _blackout_fade:
		_blackout_fade.kill()
	_blackout.modulate.a = 0
	_was_dark = false


func _open_options() -> void:
	var is_mid_round := _game and _game.phase != Game.Phase.DONE
	if is_mid_round:
		_game.is_gripping = false
		_jukebox.set_water(0)
		get_tree().paused = true
	_options.open(_game if is_mid_round else null)


func _close_options() -> void:
	_options.hide()
	get_tree().paused = false


func _show_menu() -> void:
	_end_round()
	_hud.hide()
	_list.hide()
	_popups.clear()
	_popup_time = 0
	_list_button.text = "Achievements %d/%d" % [Achievement.earned().size(), Achievement.NAMES.size()]
	for i in Level.ALL.size():
		var best: float = Settings.read("best " + Level.ALL[i].name, INF)
		var points: int = Settings.read("points " + Level.ALL[i].name, 0)
		_bests[i].text = "Best " + _clock(best) if is_finite(best) else ""
		if points > 0:
			_bests[i].text += "\n%d points" % points
	_menu.show()


func _set_night(is_night: bool) -> void:
	_is_night = is_night
	Settings.write("night", is_night)
	if _game:
		_game.kitchen.set_night(is_night)
		_reflection.match_light(_game.kitchen)


func _show_list() -> void:
	for child in _list_grid.get_children():
		child.free()
	var earned := Achievement.earned()
	for i in Achievement.NAMES.size():
		var is_earned := Achievement.NAMES[i] in earned
		var entry := VBoxContainer.new()
		entry.custom_minimum_size.x = 440
		entry.add_theme_constant_override("separation", 0)
		entry.add_child(_label(Achievement.NAMES[i], 21, true))
		entry.add_child(_label(Achievement.HOW[i] if is_earned else "Not yet.", 17))
		entry.modulate.a = 1.0 if is_earned else 0.6
		_list_grid.add_child(entry)
	_menu.hide()
	_list.show()


func _update_popup(dt: float) -> void:
	_popup_time -= dt
	if _popup_time > 0:
		return
	_popup.visible = not _popups.is_empty()
	if _popups:
		_popup_label.text = "Achievement: " + _popups.pop_front()
		_popup_time = 3
		_jukebox.play("pop", 0.4)


func _process(dt: float) -> void:
	_song_picker.selected = Jukebox.SONGS.keys().find(_jukebox.song)
	_play_button.text = "Pause" if _jukebox.is_playing else "Play"
	if not _game or _options.visible:
		return
	_update_popup(dt)
	var camera := _game.kitchen.camera
	var mouse := get_viewport().get_mouse_position()
	_game.ray_origin = camera.project_ray_origin(mouse)
	_game.ray_direction = camera.project_ray_normal(mouse)
	_game.twist = Vector2(_axis(KEY_W, KEY_S), _axis(KEY_A, KEY_D))
	_game.is_radio_on = _jukebox.is_playing
	_jukebox.is_radio_dead = _game.is_radio_dead
	_jukebox.set_water(0.5 if _game.is_bursting else 0.25 if _game.is_faucet_on else 0.0)

	_clock_label.text = _clock(_game.time)
	_penalty_label.text = "+%ds penalties" % _game.penalty if _game.penalty > 0 else ""
	_message_label.text = _game.message
	var ink := Color.WHITE if _is_night else Color.BLACK
	for text: Label in [_level_label, _clock_label, _help_label]:
		text.add_theme_color_override("font_color", ink)
	if _game.is_dark:
		ink = Color.WHITE
	_message_label.add_theme_color_override("font_color", ink)
	# It crosses the window, which is neither light nor dark.
	_message_label.add_theme_color_override("font_outline_color", ink.inverted())
	if _game.is_dark != _was_dark:
		_was_dark = _game.is_dark
		_fade_lights()


## A single fade each way: flickering lights could trigger seizures.
func _fade_lights() -> void:
	if _blackout_fade:
		_blackout_fade.kill()
	_blackout_fade = create_tween()
	if _was_dark:
		# The sparks get a moment to fly first.
		_blackout_fade.tween_property(_blackout, "modulate:a", 0.85, 0.2).set_delay(0.4)
	else:
		_blackout_fade.tween_property(_blackout, "modulate:a", 0.0, 0.8)


func _axis(plus: Key, minus: Key) -> float:
	return float(Input.is_key_pressed(plus)) - float(Input.is_key_pressed(minus))


func _notification(what: int) -> void:
	# The button's release never arrives once another window has focus.
	if what == NOTIFICATION_APPLICATION_FOCUS_OUT and _game:
		_game.is_gripping = false


func _unhandled_input(event: InputEvent) -> void:
	if _options.visible:
		if event.is_action_pressed("ui_cancel"):
			_options.back()
		return
	if _reveal.visible:
		var is_click: bool = event is InputEventMouseButton and event.pressed
		if is_click or event.is_action_pressed("ui_accept") or event.is_action_pressed("ui_cancel"):
			_end_reveal()
			return
	if event is InputEventMouseButton and event.button_index == MOUSE_BUTTON_LEFT and _game:
		_game.is_gripping = event.pressed
	if not event is InputEventKey or not event.pressed or event.echo:
		return
	if _game and _game.is_radio_dead and event.keycode in [KEY_M, KEY_N, KEY_B]:
		_game.mourn_radio()
		return
	match event.keycode:
		KEY_M:
			_jukebox.toggle_playing()
		KEY_N:
			_jukebox.skip(1)
		KEY_B:
			_jukebox.skip(-1)
		KEY_L:
			_set_night(not _is_night)
		KEY_R when _game:
			_start(_game.level)
		KEY_ESCAPE when _game and _game.phase != Game.Phase.DONE:
			_open_options()
		KEY_ESCAPE when _game or _list.visible:
			_show_menu()


# --- Screens ---

func _show_results() -> void:
	var key := "best " + _game.level.name
	var is_record: bool = _game.beats(Settings.read(key, INF))
	if is_record:
		Settings.write(key, _game.total())
	key = "points " + _game.level.name
	var is_points_record: bool = _game.points() > Settings.read(key, 0)
	if is_points_record:
		Settings.write(key, _game.points())
	for child in _results.get_children():
		child.queue_free()

	var card := PanelContainer.new()
	card.add_theme_stylebox_override("panel", _card(Color(1, 1, 1, 0.94), 16, 24))
	card.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var lines := VBoxContainer.new()
	card.add_child(lines)
	var title := ("New best: " if is_record else "Final time: ") + _clock(_game.total())
	lines.add_child(_label("The floor gave way" if _game.is_lost else title, 28, true))
	lines.add_child(_label(("New best: " if is_points_record else "") + "%d points" % _game.points(), 20, true))
	if _game.score:
		lines.add_child(_label(_game.score.sum(), 15))
	lines.add_child(_label("Hand: " + Hand.SPEEDS[_game.speed].name, 15))
	for line in _game.results:
		lines.add_child(_label(line, 17))
	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	var level := _game.level
	buttons.add_child(_button("Again", func() -> void: _start(level)))
	buttons.add_child(_button("Menu", _show_menu))
	lines.add_child(buttons)
	_results.add_child(card)

	var sticky := PanelContainer.new()
	var paper := _card(Color(1, 0.92, 0.45), 0, 20)
	paper.shadow_color = Color(0, 0, 0, 0.3)
	paper.shadow_size = 6
	sticky.add_theme_stylebox_override("panel", paper)
	sticky.size_flags_vertical = Control.SIZE_SHRINK_CENTER
	var text := _label(_game.note + "\n\n- " + ("downstairs" if _game.is_lost else "your roommate"), 22)
	text.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	text.custom_minimum_size.x = 240
	var scrawl := SystemFont.new()
	scrawl.font_names = ["Marker Felt", "Segoe Print", "Comic Sans MS"]
	text.add_theme_font_override("font", scrawl)
	sticky.add_child(text)
	_results.add_child(sticky)
	_help_label.hide()
	# There's nothing to grade without a floor.
	if _game.is_lost:
		_end_reveal()
	else:
		_start_reveal()


func _start_reveal() -> void:
	_reveal_tween = create_tween()
	var clean := 0
	for line in _game.results:
		var is_clean := line.ends_with(": " + Scoring.CLEAN)
		clean += int(is_clean)
		_reveal_tween.tween_callback(_show_dish.bind(line, is_clean, clean))
		_reveal_tween.tween_method(_pop_cheer, 0.4, 1.0, 0.3).set_trans(Tween.TRANS_BACK).set_ease(Tween.EASE_OUT)
		_reveal_tween.tween_interval(0.6)
	_reveal_tween.tween_callback(_end_reveal)
	_reveal.show()


func _show_dish(line: String, is_clean: bool, clean: int) -> void:
	_cheer_label.text = Cheer.options(line).pick_random()
	_line_label.text = "" if _cheer_label.text == line else line
	_tally_label.text = "%d points" % (clean * Scoring.Score.PER_DISH * _game.level.multiplier)
	_jukebox.play("pop" if is_clean else "thud")


func _pop_cheer(size: float) -> void:
	_cheer_label.pivot_offset = _cheer_label.size / 2
	_cheer_label.scale = Vector2(size, size)


func _end_reveal() -> void:
	if _reveal_tween:
		_reveal_tween.kill()
	_reveal.hide()
	_results.show()
	_jukebox.play("applause" if _game.score and _game.score.is_spotless() else "gasp")


func _build_hud(layer: CanvasLayer) -> void:
	_blackout.color = Color.BLACK
	_blackout.modulate.a = 0
	_fill(_blackout)
	_blackout.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(_blackout)
	_fill(_hud)
	_hud.mouse_filter = Control.MOUSE_FILTER_IGNORE
	layer.add_child(_hud)

	_pin(_level_label, Control.PRESET_TOP_LEFT)
	var corner := VBoxContainer.new()
	_clock_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_penalty_label.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
	_penalty_label.add_theme_color_override("font_color", Color(0.85, 0.1, 0.1))
	corner.add_child(_clock_label)
	corner.add_child(_penalty_label)
	_pin(corner, Control.PRESET_TOP_RIGHT)
	_pin(_message_label, Control.PRESET_CENTER_TOP)
	_message_label.position.y += 40
	_message_label.add_theme_constant_override("outline_size", 8)
	_pin(_help_label, Control.PRESET_CENTER_BOTTOM)
	_results.add_theme_constant_override("separation", 32)
	_pin(_results, Control.PRESET_CENTER)
	_reveal.add_theme_stylebox_override("panel", _card(Color(1, 1, 1, 0.94), 16, 28))
	var words := VBoxContainer.new()
	words.mouse_filter = Control.MOUSE_FILTER_IGNORE
	for line: Label in [_cheer_label, _line_label, _tally_label, _centered(_label("Click to skip", 15))]:
		words.add_child(line)
	_reveal.add_child(words)
	_reveal.hide()
	_pin(_reveal, Control.PRESET_CENTER)
	var paper := _card(Color(1, 0.92, 0.45), 8, 6)
	paper.content_margin_left = 16
	paper.content_margin_right = 16
	paper.shadow_color = Color(0, 0, 0, 0.3)
	paper.shadow_size = 4
	_popup.add_theme_stylebox_override("panel", paper)
	_popup.add_child(_popup_label)
	_popup.hide()
	_pin(_popup, Control.PRESET_CENTER_TOP)


## Anchored to a corner, edge or the middle, and growing away from it.
func _pin(control: Control, preset: Control.LayoutPreset) -> void:
	control.mouse_filter = Control.MOUSE_FILTER_IGNORE
	_hud.add_child(control)
	control.set_anchors_and_offsets_preset(preset, Control.PRESET_MODE_MINSIZE, 24)
	control.grow_horizontal = {
		Control.PRESET_TOP_LEFT: Control.GROW_DIRECTION_END,
		Control.PRESET_TOP_RIGHT: Control.GROW_DIRECTION_BEGIN,
	}.get(preset, Control.GROW_DIRECTION_BOTH)
	if preset == Control.PRESET_CENTER:
		control.grow_vertical = Control.GROW_DIRECTION_BOTH
	elif preset == Control.PRESET_CENTER_BOTTOM:
		control.grow_vertical = Control.GROW_DIRECTION_BEGIN


func _build_menu(layer: CanvasLayer) -> void:
	_menu.color = CREAM
	_fill(_menu)
	layer.add_child(_menu)
	var center := CenterContainer.new()
	_fill(center)
	_menu.add_child(center)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 16)
	center.add_child(column)
	var logo := TextureRect.new()
	logo.texture = load("res://textures/logo.svg")
	logo.expand_mode = TextureRect.EXPAND_IGNORE_SIZE
	logo.stretch_mode = TextureRect.STRETCH_KEEP_ASPECT_CENTERED
	logo.custom_minimum_size.y = 222
	logo.accessibility_name = "Dishwasher Simulator. Load it. Shove it. Regret it."
	column.add_child(logo)
	for level in Level.ALL:
		var button := _button("", func() -> void: _start(level))
		button.custom_minimum_size = Vector2(600, 68)
		button.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
		var row := HBoxContainer.new()
		_fill(row)
		row.offset_left = 16
		row.offset_right = -16
		row.mouse_filter = Control.MOUSE_FILTER_IGNORE
		var words := VBoxContainer.new()
		words.alignment = BoxContainer.ALIGNMENT_CENTER
		words.add_theme_constant_override("separation", 0)
		words.size_flags_horizontal = Control.SIZE_EXPAND_FILL
		words.mouse_filter = Control.MOUSE_FILTER_IGNORE
		words.add_child(_label(level.name, 21, true))
		words.add_child(_label(level.blurb, 15))
		row.add_child(words)
		var best := _label("", 17)
		best.horizontal_alignment = HORIZONTAL_ALIGNMENT_RIGHT
		best.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		row.add_child(best)
		_bests.append(best)
		button.add_child(row)
		column.add_child(button)

	var music := HBoxContainer.new()
	music.alignment = BoxContainer.ALIGNMENT_CENTER
	_style(_play_button)
	_play_button.custom_minimum_size.x = 80
	_play_button.pressed.connect(_jukebox.toggle_playing)
	music.add_child(_play_button)
	_style(_song_picker)
	for title: String in Jukebox.SONGS.values():
		_song_picker.add_item(title)
	_song_picker.item_selected.connect(func(i: int) -> void: _jukebox.select(Jukebox.SONGS.keys()[i]))
	music.add_child(_song_picker)
	music.add_child(_list_button)
	music.add_child(_button("Options", _open_options))
	column.add_child(music)

	column.add_child(_centered(_label("""Point at something and hold click to grab it. Let go to drop it. Click the faucet, the red button and the radio to use them.
A / D: roll wrist   W / S: tilt wrist   To close: grab the front edge of the rack and push it in
M: play or pause music   N / B: next or previous song   R: restart   L: dark mode   Esc: pause and options""", 15)))
	column.add_child(_centered(_label("Plates go on edge. Everything else goes face down.", 16, true)))


func _build_list(layer: CanvasLayer) -> void:
	_list.color = CREAM
	_fill(_list)
	layer.add_child(_list)
	var center := CenterContainer.new()
	_fill(center)
	_list.add_child(center)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 32)
	center.add_child(column)
	column.add_child(_centered(_label("Achievements", 34, true)))
	_list_grid.columns = 2
	_list_grid.add_theme_constant_override("v_separation", 22)
	column.add_child(_list_grid)
	var back := _button("Back", _show_menu)
	back.size_flags_horizontal = Control.SIZE_SHRINK_CENTER
	column.add_child(back)


static func _fill(control: Control) -> void:
	control.set_anchors_preset(Control.PRESET_FULL_RECT)


static func _centered(label: Label) -> Label:
	label.horizontal_alignment = HORIZONTAL_ALIGNMENT_CENTER
	return label


static func _label(text: String, size: int, is_bold := false) -> Label:
	var label := Label.new()
	label.text = text
	label.add_theme_font_size_override("font_size", size)
	label.add_theme_color_override("font_color", Color.BLACK)
	if is_bold:
		var bold := FontVariation.new()
		bold.base_font = ThemeDB.fallback_font
		bold.variation_embolden = 0.8
		label.add_theme_font_override("font", bold)
	return label


static func _card(color: Color, corner: int, margin: int) -> StyleBoxFlat:
	var card := StyleBoxFlat.new()
	card.bg_color = color
	card.set_corner_radius_all(corner)
	card.set_content_margin_all(margin)
	return card


static func _button(text: String, action: Callable) -> Button:
	var button := Button.new()
	button.text = text
	_style(button)
	button.pressed.connect(action)
	return button


static func _style(button: Button) -> void:
	for state: String in ["normal", "hover", "pressed"]:
		var shade: float = {normal = 1.0, hover = 0.93, pressed = 0.85}[state]
		button.add_theme_stylebox_override(state, _card(Color(shade, shade, shade), 6, 8))
	for state: String in ["font_color", "font_hover_color", "font_pressed_color", "font_focus_color", "font_hover_pressed_color"]:
		button.add_theme_color_override(state, Color.BLACK)
	button.add_theme_font_size_override("font_size", 16)


static func _clock(seconds: float) -> String:
	# Rounded before it's split, or 59.96 would show as 0:60.0.
	var tenths := roundi(seconds * 10)
	return "%d:%02d.%d" % [tenths / 600, tenths / 10 % 60, tenths % 10]
