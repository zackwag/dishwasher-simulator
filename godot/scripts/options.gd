class_name Options
extends ColorRect
## Volumes and the hand, over the menu or a paused round.

signal closed
signal restarted
signal quit
signal look_changed

const Main := preload("res://scripts/main.gd")


## The back of the player's hand.
class Picture extends Control:
	func _init() -> void:
		custom_minimum_size = Vector2(64, 64)

	func _draw() -> void:
		var paint := Main._card(Hand.TONES.values()[Hand.saved_tone()], 5, 0)
		paint.border_color = Color(0.09, 0.2, 0.31)
		paint.set_border_width_all(2)
		var flip := Vector2(-1 if Settings.read("left hand", false) else 1, 1)
		draw_set_transform_matrix(Transform2D(0, flip, 0, size / 2) * Transform2D(-PI / 4, Vector2(-19, 8)))
		draw_style_box(paint, Rect2(-5, -13, 10, 26))
		draw_set_transform(size / 2, 0, flip)
		for finger in 4:
			draw_style_box(paint, Rect2(finger * 9 - 18, -29, 10, 32))
		draw_style_box(paint, Rect2(-18, -4, 37, 32))


## Reaches up to the wrist of the hand in the row above.
class Sleeve extends Control:
	func _init() -> void:
		custom_minimum_size = Vector2(64, 26)

	func _draw() -> void:
		var paint := Main._card(Hand.SHIRTS.values()[Hand.saved_shirt()], 5, 0)
		paint.border_color = Color(0.09, 0.2, 0.31)
		paint.set_border_width_all(2)
		draw_style_box(paint, Rect2(size.x / 2 - 15, size.y - 50, 30, 50))


var _is_mid_round := false
## The round's own speed, and the saved one when this opened.
var _round_speed := 0
var _old_speed := 0

var _title := Main._centered(Main._label("", 32, true))
var _card := PanelContainer.new()
var _effects := HSlider.new()
var _music := HSlider.new()
var _speed_picker := OptionButton.new()
var _side_picker := OptionButton.new()
var _tone := HSlider.new()
var _shirt := HSlider.new()
var _picture := Picture.new()
var _sleeve := Sleeve.new()
var _close_button := Main._button("", _close)
var _restart_button := Main._button("Restart", restarted.emit)
var _quit_button := Main._button("Quit to Menu", quit.emit)
var _question := PanelContainer.new()
var _question_label := Main._centered(Main._label("", 17))


func _init(jukebox: Jukebox) -> void:
	color = Color(0, 0, 0, 0.4)
	Main._fill(self)
	hide()
	var rows := GridContainer.new()
	rows.columns = 2
	rows.add_theme_constant_override("h_separation", 24)
	rows.add_theme_constant_override("v_separation", 14)
	for slider: HSlider in [_effects, _music]:
		slider.max_value = 1
		slider.step = 0.01
		slider.custom_minimum_size.x = 280
	for slider: HSlider in [_effects, _music, _tone, _shirt]:
		slider.size_flags_vertical = Control.SIZE_SHRINK_CENTER
		slider.add_theme_stylebox_override("slider", Main._card(Color(0.78, 0.68, 0.51), 4, 4))
		for part: String in ["grabber_area", "grabber_area_highlight"]:
			slider.add_theme_stylebox_override(part, Main._card(Color(0.45, 0.37, 0.25), 4, 4))
	_effects.accessibility_name = "Effects volume"
	_music.accessibility_name = "Music volume"
	_effects.value_changed.connect(func(volume: float) -> void: Settings.write("effects volume", volume))
	_effects.drag_ended.connect(func(_is_changed: bool) -> void: jukebox.play("meow"))
	_music.value_changed.connect(func(volume: float) -> void:
		Settings.write("music volume", volume)
		jukebox.update_volume())
	Main._style(_speed_picker)
	for speed: Dictionary in Hand.SPEEDS:
		_speed_picker.add_item(speed.name)
	_speed_picker.item_selected.connect(func(i: int) -> void: Settings.write("hand speed", Hand.SPEEDS[i].name))
	Main._style(_side_picker)
	_side_picker.add_item("Right")
	_side_picker.add_item("Left")
	_side_picker.item_selected.connect(func(i: int) -> void: _change_look("left hand", i == 1))
	var tone_row := _make_look_row(_tone, "Skin tone", Hand.TONES.size(), _picture)
	var shirt_row := _make_look_row(_shirt, "Shirt color", Hand.SHIRTS.size(), _sleeve)
	for row: Array in [["Effects", _effects], ["Music", _music], ["Hand speed", _speed_picker], ["Hand", _side_picker], ["Skin tone", tone_row], ["Shirt color", shirt_row]]:
		rows.add_child(Main._label(row[0], 17))
		rows.add_child(row[1])
	_fill_card(_card, [_title, rows], [_close_button, _restart_button, _quit_button])

	_question_label.autowrap_mode = TextServer.AUTOWRAP_WORD_SMART
	_question_label.custom_minimum_size.x = 400
	_fill_card(_question, [Main._centered(Main._label("Restart with the new hand speed?", 24, true)), _question_label],
		[Main._button("Restart", restarted.emit), Main._button("Keep Playing", closed.emit)])


## A slider that saves its position under its own name, in lowercase.
func _make_look_row(slider: HSlider, title: String, count: int, picture: Control) -> HBoxContainer:
	slider.max_value = count - 1
	slider.tick_count = count
	slider.ticks_on_borders = true
	slider.size_flags_horizontal = Control.SIZE_EXPAND_FILL
	slider.accessibility_name = title
	slider.value_changed.connect(func(choice: float) -> void: _change_look(title.to_lower(), int(choice)))
	var row := HBoxContainer.new()
	row.add_child(slider)
	row.add_child(picture)
	return row


func _fill_card(card: PanelContainer, content: Array, actions: Array) -> void:
	var center := CenterContainer.new()
	Main._fill(center)
	# Two of these overlap, and the front one would take the back one's clicks.
	center.mouse_filter = Control.MOUSE_FILTER_IGNORE
	add_child(center)
	card.add_theme_stylebox_override("panel", Main._card(Main.CREAM, 16, 28))
	center.add_child(card)
	var column := VBoxContainer.new()
	column.add_theme_constant_override("separation", 20)
	card.add_child(column)
	for part: Control in content:
		column.add_child(part)
	var buttons := HBoxContainer.new()
	buttons.alignment = BoxContainer.ALIGNMENT_CENTER
	for button: Button in actions:
		buttons.add_child(button)
	column.add_child(buttons)


func _change_look(key: String, value: Variant) -> void:
	Settings.write(key, value)
	_picture.queue_redraw()
	_sleeve.queue_redraw()
	look_changed.emit()


## Pass the round in progress, if there is one.
func open(game: Game) -> void:
	_is_mid_round = game != null
	_old_speed = Hand.saved_speed()
	_round_speed = game.speed if game else _old_speed
	_title.text = "Paused" if _is_mid_round else "Options"
	_close_button.text = "Resume" if _is_mid_round else "Done"
	_restart_button.visible = _is_mid_round
	_quit_button.visible = _is_mid_round
	_effects.set_value_no_signal(Settings.read("effects volume", Jukebox.VOLUME))
	_music.set_value_no_signal(Settings.read("music volume", Jukebox.VOLUME))
	_speed_picker.selected = _old_speed
	_side_picker.selected = 1 if Settings.read("left hand", false) else 0
	_tone.set_value_no_signal(Hand.saved_tone())
	_shirt.set_value_no_signal(Hand.saved_shirt())
	_card.show()
	_question.hide()
	show()


func _close() -> void:
	var speed := Hand.saved_speed()
	# A round keeps the hand it started with, so its results mean something.
	if _is_mid_round and speed != _old_speed and speed != _round_speed:
		_question_label.text = "This round started with %s. If you keep playing, %s starts with the next one." % [Hand.SPEEDS[_round_speed].name, Hand.SPEEDS[speed].name]
		_card.hide()
		_question.show()
	else:
		closed.emit()


## What Esc does: closes this, or keeps playing.
func back() -> void:
	if _question.visible:
		closed.emit()
	else:
		_close()
