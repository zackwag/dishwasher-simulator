class_name Game
extends Node3D
## One round.

signal sounded(sound: String)
signal finished
signal earned(achievement: int)
## Someone wants the music on or off.
signal radio_clicked

enum Phase { PLAYING, CLOSING, WASHING, OPENING, COLLAPSING, DONE }

## Slow enough for the hand to keep up.
const CLOSING_TIME := 2.0
## How long the player has to confirm leaving dishes out.
const WARNING_TIME := 6.0
## Hold the radio or the cat longer than this to pick it up.
const TAP_TIME := 0.35
## On the floor beside the open rack, clear of its side.
const CAT_DOOR := Vector3(8.5, 0, 2.5)
## How long the disposal holds on to a hand.
const CAUGHT_TIME := 2.5

# Player input, written by whoever runs the round.
var ray_origin := Vector3(0, 17, -2)
var ray_direction := Vector3.DOWN
## How the wrist is being turned: x for tilt, y for roll, each from -1 to 1.
var twist := Vector2.ZERO
var is_gripping := false
## Whether the music is playing, as far as the settings go.
var is_radio_on := true

# What the player sees.
var phase := Phase.PLAYING
var time := 0.0
var penalty := 0
var message := ""
var is_bursting := false
var is_faucet_on := false
## The breaker has tripped.
var is_dark := false
var is_radio_dead := false
var results: Array[String] = []
## The floor went, so there's no time to record.
var is_lost := false
## Only once the round is over, and never for a lost one.
var score: Scoring.Score
var note := ""
## A set of this round's `Achievement`s, whether or not it's the first time.
var achievements := {}

var level: Level
var kitchen: Kitchen
var dishes: Array[Prop] = []
var clutter: Array[Prop] = []
var radio: Prop
var cat: Cat
var foam: Foam
## In the sink, riding on the water.
var suds: Foam
var water_depth := Kitchen.SHALLOW
var overflow: Node3D
## Seconds the sink has spent overflowing. Turning it off doesn't dry the floor.
var flood_time := 0.0
## Seconds until the plumbing gives out, if this level's does.
var until_leak: float
var until_cat := randf_range(15, 40)

var _hand := Hand.new()
## Set before the round starts. Its results name it.
var speed: int:
	get:
		return _hand.speed
	set(choice):
		_hand.speed = choice
var _collapse := Collapse.new()
var _broken := 0
var _sparkling: Array[Prop] = []
var _held: Prop
# How the held prop sits in the hand. The grip is in the prop's space.
var _held_offset := Vector3.ZERO
var _held_twist := Quaternion.IDENTITY
var _held_grip := Vector3.ZERO
## Clicked and on its way to the hand.
var _reaching: Prop
var _reaching_grip := Vector3.ZERO
var _reach_time := 0.0
## The mouse went down on the cat. Either a shoo or the start of something worse.
var _is_on_cat := false
var _was_gripping := false
var _roll := 0.0
var _tilt := 0.0
## Off the counter but not yet landed.
var _falling: Array[Prop] = []
## Shards and particles by node, each with the age to remove it at.
var _temporary: Dictionary[Node, float] = {}
var _age := 0.0
var _phase_time := 0.0
var _message_time := 0.0
var _shoves := 0
## How many left-out dishes the player was last warned about, until when, and how many they agreed to.
var _warned_left := 0
var _warning_ends := 0.0
var _agreed_left := 0
## Dishes the rack went in without.
var _left_out: Array[Prop] = []
var _is_pushing := false
## How far into a shove the rack is, from 0 to 1.
var _push := 0.0
# Where along the rack's front rail the hand is, and the cursor's depth when it got there.
var _push_x := 0.0
var _push_start := 0.0
var _jolt_time := 0.4
var _until_slam: float
var _puddle: MeshInstance3D
var _until_drip := 0.0
var _spray: Node3D
var _dark_time := 0.0
## A set of `Deed`s.
var _deeds := {}
## Your roommate still blames you for these, but they earn nothing.
var _cats_deeds := {}
## Clutter that went through the wash.
var _washed: Array[Prop] = []
## Seconds of disposal left to run, and until its next bite.
var _grinding := 0.0
var _until_bite := 0.0
## Seconds until the disposal gives the hand back.
var _caught := 0.0
var _victim: Prop


func _init(which: Level, kinds: Array[DishKind] = [], clutter_count := -1, has_pan := kinds.is_empty() and randf() < which.pan_chance) -> void:
	level = which
	kitchen = Kitchen.new(level)
	add_child(kitchen)
	add_child(_hand)
	add_child(_collapse)
	_until_slam = level.slam_interval
	until_leak = INF if level.leak == Level.Leak.NONE else randf_range(8, 30)

	for kind in kinds if kinds else level.random_dishes():
		dishes.append(Prop.make_dish(kind))
	# Heavy things tumble in first, spaced out because overlapping dishes get flung apart.
	var by_weight := dishes.duplicate()
	by_weight.sort_custom(func(a: Prop, b: Prop) -> bool: return a.mass > b.mass)
	if has_pan:
		by_weight.push_front(Prop.make_clutter(ClutterKind.PAN))
	for i in by_weight.size():
		_place(by_weight[i], i, 0.8 + i * 0.9)
		add_child(by_weight[i])
	var fence := kitchen.make_sink_fence()
	add_child(fence)
	_temporary[fence] = 2.0

	clutter = ClutterKind.scatter(level.clutter_count if clutter_count < 0 else clutter_count)
	radio = clutter.back()
	for prop in clutter:
		add_child(prop)
	if has_pan:
		clutter.append(by_weight[0])


func total() -> float:
	return time + penalty


func points() -> int:
	return score.points() if score else 0


func beats(best: float) -> bool:
	return not is_lost and total() < best


func _place(prop: Prop, slot: int, height: float) -> void:
	var column := slot % 4 - 1.5
	@warning_ignore("integer_division")
	var row := slot / 4 % 2 - 0.5
	# Long things lie front to back, with handles at the back, where they fit the rack.
	var turn := PI / 2 if prop.bounds(Basis.IDENTITY).size.x > 2.5 else 0.0
	var pose := Quaternion(Vector3.UP, turn + randf_range(-0.3, 0.3))
	var at := Kitchen.SINK_FLOOR + Vector3(column * 1.8, height, row * 2.6)

	# Nudged inside, since a dish that starts in a wall gets flung out.
	var box := prop.bounds(Basis(pose))
	var room := Vector3(Kitchen.SINK_SIZE.x / 2 - 0.25, 0, Kitchen.SINK_SIZE.y / 2 - 0.25)
	var nudge := (Kitchen.SINK_FLOOR - room - at - box.position).max(Vector3.ZERO) + (Kitchen.SINK_FLOOR + room - at - box.end).min(Vector3.ZERO)
	at += Vector3(nudge.x, 0, nudge.z)
	if prop.is_inside_tree():
		prop.teleport(at, pose)
	else:
		prop.transform = Transform3D(Basis(pose), at)


# --- Frame loop ---

func _physics_process(dt: float) -> void:
	_age += dt
	_phase_time += dt
	_message_time -= dt
	if _message_time < 0:
		message = ""
	for prop in dishes + _falling:
		prop.update_contacts()
	if phase == Phase.PLAYING:
		_handle_impacts(dt)
	_rescue_left_out()
	_move_hand(dt)
	_aim_marker()
	for node: Node in _temporary.keys():
		if _temporary[node] < _age:
			_temporary.erase(node)
			node.queue_free()
	_drop_clutter()
	if is_instance_valid(radio):
		radio.power_light.visible = is_radio_on and not is_radio_dead
	_dark_time -= dt
	is_dark = _dark_time > 0
	_update_cat(dt)
	if foam:
		foam.update(dt)
	if suds:
		suds.update(dt)
		suds.position.y = Kitchen.SINK_FLOOR.y + water_depth

	match phase:
		Phase.PLAYING:
			time += dt
			_attack_with_door(dt)
			_push_rack(dt)
			_leak(dt)
			_run_water(dt)
			_fry_toasters()
			_soap_sink()
			_run_disposal(dt)
		Phase.CLOSING:
			_set_rack(1 - _phase_time / CLOSING_TIME)
			if _phase_time > CLOSING_TIME:
				_enter(Phase.WASHING)
				_hand.visible = false
				_show(Effects.suds(level.rack_size.x), Vector3(Kitchen.RACK_HOME.x, 4.1, -2.4), 6)
				sounded.emit("wash")
				_wash_clutter()
		Phase.WASHING:
			kitchen.machine.position.x = sin(_phase_time * 45) * 0.05
			if _phase_time > 3.5:
				kitchen.machine.position.x = 0
				_reveal_results()
				_enter(Phase.OPENING)
				_show(Effects.steam(level.rack_size.x), Vector3(Kitchen.RACK_HOME.x, 2.5, -3.4), 5)
		Phase.OPENING:
			_set_rack(_phase_time / 1.2)
			if _phase_time > 1.2:
				_finish()
		Phase.COLLAPSING:
			_collapse.update(dt, kitchen.camera)
			if _phase_time > 4:
				# Someone found the shutoff valve.
				_stop_burst()
				is_faucet_on = false
				_run_water(0)
				_finish()
	for prop in dishes + clutter + _falling:
		prop.last_velocity = prop.linear_velocity
	for deed: int in Achievement.BY_DEED:
		if _deeds.has(deed) and not _cats_deeds.has(deed):
			_earn(Achievement.BY_DEED[deed])


func _earn(achievement: int) -> void:
	if not achievements.has(achievement):
		achievements[achievement] = true
		earned.emit(achievement)


func _finish() -> void:
	_enter(Phase.DONE)
	if not is_lost:
		score = Scoring.Score.new(_sparkling.size(), dishes.size() + _broken, total(), level, _deeds.has(Deed.WASHED_PAN))
	var is_spotless := score != null and score.is_spotless()
	if is_spotless:
		_earn(Achievement.DID_THE_DISHES)
		if level == Level.ALL[2]:
			_earn(Achievement.LIKE_THIS)
		if total() < 60:
			_earn(Achievement.SPEED_CYCLE)
	if _left_out:
		_earn(Achievement.GOOD_ENOUGH)
	note = Deed.note(_deeds, is_spotless)
	for prop in _sparkling:
		_show(Effects.sparkle(), prop.visual.global_position, 3)
	finished.emit()


func _enter(next: Phase) -> void:
	phase = next
	_phase_time = 0


func _say(text: String, seconds := 2.5) -> void:
	message = text
	_message_time = seconds


func _show(effect: Node3D, at: Vector3, seconds: float) -> void:
	effect.position = at
	add_child(effect)
	_temporary[effect] = _age + seconds


# --- Hand ---

func _move_hand(dt: float) -> void:
	_roll += twist.y * 2.4 * dt
	_tilt += twist.x * 2.4 * dt
	var wrist := Quaternion(Vector3.BACK, _roll) * Quaternion(Vector3.RIGHT, _tilt)

	if not is_gripping:
		_release()
		if _reaching and _reaching == radio:
			_click_radio()
		_reaching = null
		_is_pushing = false
		_let_go_of_cat()
	elif not _was_gripping and phase == Phase.PLAYING and _caught <= 0:
		_click()
	_was_gripping = is_gripping

	var target: Vector3
	if phase == Phase.CLOSING:
		# Sees the rack in, then lifts the door shut.
		target = _rail_point()
		var swing := kitchen.door.rotation.x
		if swing < 0:
			# Aims ahead of the door, because the hand trails whatever it chases.
			target = kitchen.door.position + Vector3(0, 0, 4.4).rotated(Vector3.RIGHT, maxf(swing - 0.5, -PI / 2))
		target -= Hand.GRIP_OFFSET
	elif _caught > 0:
		target = Kitchen.SINK_FLOOR - Hand.GRIP_OFFSET + Vector3(sin(_age * 47), 0, cos(_age * 39)) * 0.8
	elif _is_pushing:
		target = _rail_point() - Hand.GRIP_OFFSET
	elif _held:
		target = _carry_position(wrist) - wrist * _held_offset
	elif _is_on_cat and cat:
		# High enough to dangle it over the counter.
		target = (_cursor_point(Kitchen.COUNTER_TOP) + Vector3(0, 2.6, 0) if cat.mood == Cat.Mood.HELD else cat.scruff()) - Hand.GRIP_OFFSET
	elif _reaching:
		target = _reaching.transform * _reaching_grip - Hand.GRIP_OFFSET
	else:
		target = _cursor_hit().position - Hand.GRIP_OFFSET + Vector3.UP
	_hand.drive(target.clamp(Vector3(-13, 0.3, -10), Vector3(12, 10, 6)), wrist, is_gripping, _held != null or (cat and cat.mood == Cat.Mood.HELD), dt)

	_reach_time += dt
	_carry_cat()
	var is_tap := _reaching == radio and _reach_time < TAP_TIME
	if _reaching and not is_tap and (_reaching.transform * _reaching_grip).distance_to(_hand.grip_point()) < 0.35:
		_grab(_reaching, _reaching_grip)
	_pull_held(dt)


func _click() -> void:
	if is_bursting and _is_faucet_under_cursor():
		_stop_burst()
		_say("Phew.")
		sounded.emit("pop")
		return
	if cat and cat.is_catchable() and _is_under_cursor(cat.position + Vector3(0, 0.9, 0), 1):
		_is_on_cat = true
		_reach_time = 0
		return
	if _grinding > 0 and _is_under_cursor(Kitchen.SINK_FLOOR, 0.6):
		_caught = CAUGHT_TIME
		_grinding = maxf(_grinding, _caught + 0.1)
		_until_bite = 0.4
		_say("It's got your hand!")
		sounded.emit("disposal")
		sounded.emit("gasp")
		return
	if _is_rail_under_cursor():
		_is_pushing = true
		_push_x = _cursor_point(_rail_point().y).x - Kitchen.RACK_HOME.x
		_push_start = _cursor_point(_rail_point().y).z
		return
	_reach_for_prop()
	_reach_time = 0
	if _reaching:
		return
	if _is_faucet_under_cursor():
		is_faucet_on = not is_faucet_on
		sounded.emit("pop")
	elif _grinding <= 0 and _is_under_cursor(Kitchen.DISPOSAL + Vector3(0, 0.25, 0), 0.6):
		_grinding = 5
		sounded.emit("disposal")


func _click_radio() -> void:
	if is_radio_dead:
		mourn_radio()
		return
	sounded.emit("pop")
	radio_clicked.emit()


func mourn_radio() -> void:
	_say("The radio is dead. Enjoy the quiet.")


func _kill_radio(is_cats_fault := false) -> void:
	is_radio_dead = true
	_commit(Deed.KILLED_RADIO, is_cats_fault)


func _commit(deed: int, is_cats_fault: bool) -> void:
	if is_cats_fault and not _deeds.has(deed):
		_cats_deeds[deed] = true
	_deeds[deed] = true


## The rack's front edge, unless something is in the way.
func _is_rail_under_cursor() -> bool:
	var rail := _rail_point()
	var spot := _cursor_point(rail.y)
	return (absf(spot.x - Kitchen.RACK_HOME.x) < level.rack_size.x / 2 + 0.3 and absf(spot.z - rail.z) < 0.5
		and not _cursor_hit().collider is Prop)


func _rail_point() -> Vector3:
	return kitchen.rack.transform * Vector3(_push_x, 0.65, level.rack_size.z / 2)


func _is_faucet_under_cursor() -> bool:
	return _is_under_cursor(Kitchen.FAUCET + Vector3(0, 1, 0.4), 1.4)


func _is_under_cursor(spot: Vector3, radius: float) -> bool:
	return ray_direction.cross(spot - ray_origin).length() < radius


## Where the cursor's ray meets a level plane.
func _cursor_point(height: float) -> Vector3:
	if ray_direction.y > -0.01:
		return Hand.START
	return ray_origin + ray_direction * ((height - ray_origin.y) / ray_direction.y)


## The `position` under the cursor and the `collider` there, or null.
func _cursor_hit() -> Dictionary:
	var query := PhysicsRayQueryParameters3D.create(
		ray_origin, ray_origin + ray_direction * 100, Prop.Layer.SOLID | Prop.Layer.DISH | Prop.Layer.CLUTTER)
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	return hit if hit else {position = _cursor_point(Kitchen.SINK_FLOOR.y), collider = null}


## Goes for the thing being pointed at, or failing that one the cursor only just missed.
func _reach_for_prop() -> void:
	var hit := _cursor_hit()
	var best_miss := 0.5
	for prop in dishes + clutter:
		var local: Vector3 = prop.transform.affine_inverse() * hit.position
		var nearest := local.clamp(prop.box.position, prop.box.end)
		var miss := -1.0 if prop == hit.collider else local.distance_to(nearest)
		if miss < best_miss:
			best_miss = miss
			_reaching = prop
			_reaching_grip = nearest


## Centers the dish on the cursor, lifting it over the rack and any dish along the way.
func _carry_position(wrist: Quaternion) -> Vector3:
	var now := _held.position
	var shape := _held.bounds(Basis(wrist * _held_twist))
	var center := _cursor_point(Kitchen.COUNTER_TOP)
	if center.z > Kitchen.COUNTER_EDGE:
		# In front of the counter the cursor means the rack below, kept clear of the overhang.
		center = _cursor_point(Kitchen.RACK_HOME.y + 0.6)
		center.z = maxf(center.z, Kitchen.COUNTER_EDGE + 0.05 - shape.position.z)
	center = center.clamp(Vector3(-12.5, 0, -9.5), Vector3(11.5, 9, 5))
	# The box this dish sweeps through on its way there.
	var low := now.min(center) + shape.position
	var high := now.max(center) + shape.end

	var home := Kitchen.RACK_HOME
	var half_width := level.rack_size.x / 2
	# With no tines or rack walls in the way, hang low enough to set the dish down gently.
	var is_over_open_rack := (low.x > home.x - half_width and high.x < home.x + half_width
		and low.z > home.z + kitchen.tine_edge() and high.z < home.z + level.rack_size.z / 2)
	var clearance := 0.1 if is_over_open_rack else 1.05
	var surface := -INF
	for x: float in [now.x, center.x]:
		# Follows the rack's sag.
		var local := clampf(x - home.x, -half_width, half_width)
		surface = maxf(surface, (kitchen.rack.transform * Vector3(local, clearance, 0)).y)
	if low.z < Kitchen.COUNTER_EDGE:
		surface = maxf(surface, Kitchen.COUNTER_TOP)
	for other in dishes + clutter.filter(_is_in_rack):
		if other == _held:
			continue
		var box: AABB = other.world_bounds()
		# A slight overlap is a neighbor to squeeze past, not something to climb over.
		var squeeze := box.size.min(shape.size) / 4
		var overlap := high.min(box.end) - low.max(box.position)
		if overlap.x > squeeze.x and overlap.z > squeeze.z:
			surface = maxf(surface, box.end.y)
	center.y = surface + 0.3 - shape.position.y
	# Up first, then across.
	if center.y - now.y > 0.25:
		center.x = now.x
		center.z = now.z
	return center


func _aim_marker() -> void:
	var from := _hand.grip_point()
	var query := PhysicsRayQueryParameters3D.create(from, Vector3(from.x, -1, from.z), Prop.Layer.SOLID | Prop.Layer.DISH)
	if _held:
		query.exclude = [_held.get_rid()]
	var hit := get_world_3d().direct_space_state.intersect_ray(query)
	_hand.marker.position = Vector3(from.x, (hit.position.y if hit else 0.0) + 0.05, from.z)


func _grab(prop: Prop, grip: Vector3) -> void:
	# Lines the dish up with the rack, since a crooked pan fits no slot and no key turns it.
	var side := prop.basis.x
	var yaw := atan2(-side.z, side.x)
	var is_level := absf(side.y) < 0.7
	var square := Quaternion(Vector3.UP, roundf(yaw / (PI / 2)) * PI / 2 - yaw if is_level else 0.0)

	var unturn := _hand.palm.quaternion.inverse()
	_held = prop
	_held_offset = unturn * (square * (prop.position - _hand.palm.position))
	_held_twist = (unturn * square * prop.quaternion).normalized()
	_held_grip = grip
	_reaching = null
	prop.floor_time = -1
	prop.is_cats_fault = false
	sounded.emit("pop")


func _release() -> void:
	if not _held:
		return
	# Dishes mostly drop where you point instead of flying off with the swing. Clutter is for throwing.
	var follow := 0.25 if _held.dish else 0.6
	_held.linear_velocity *= follow
	_held.angular_velocity *= follow
	_held = null
	_roll = 0
	_tilt = 0


## A soft spring rather than a joint: dishes lag, wobble, and droop from the grip point.
func _pull_held(dt: float) -> void:
	if not _held:
		return
	var palm := _hand.palm
	var reach := palm.position + palm.quaternion * _held_offset - _held.position
	# Wet dishes can't take a fast swing.
	if reach.length() >= (0.9 if is_bursting else 1.8):
		_release()
		_say("It slipped!")
		return
	var turn := Hand.rotation_vector(_held.quaternion, palm.quaternion * _held_twist)
	var droop := (_held.basis * -_held_grip).cross(Vector3.DOWN) * 14
	_held.linear_velocity += (reach * 160 - _held.linear_velocity * 11) * dt
	_held.angular_velocity += (turn * 110 + droop - _held.angular_velocity * 10) * dt


# --- Things going wrong ---

## Headed for the floor, clutter stops being an obstacle.
func _drop_clutter() -> void:
	for prop in clutter.duplicate():
		if prop.position.y < Kitchen.SINK_FLOOR.y - 0.3 and prop != _held and not _is_in_rack(prop):
			prop.collision_layer = Prop.Layer.SHARD
			prop.collision_mask = Prop.Layer.SOLID
			prop.was_hit = false
			clutter.erase(prop)
			_falling.append(prop)
			_temporary[prop] = _age + 5
			if _reaching == prop:
				_reaching = null

	for prop in _falling.duplicate():
		if not prop.was_hit or prop.linear_velocity.distance_to(prop.last_velocity) <= 3:
			continue
		_falling.erase(prop)
		_say(prop.clutter.epitaph)
		if prop.clutter.name == "plant":
			_deeds[Deed.SMASHED_PLANT] = true
		elif prop == radio:
			_kill_radio(prop.is_cats_fault)
		if prop.clutter.debris.a > 0:
			_scatter_debris(prop.position, Shapes.plain(prop.clutter.debris, 0.5))
			_remove(prop)
			sounded.emit("thud" if prop.clutter.name == "cereal" else "plate-break")
			sounded.emit("gasp")
		else:
			sounded.emit("thud")


func _remove(prop: Prop) -> void:
	_temporary.erase(prop)
	dishes.erase(prop)
	clutter.erase(prop)
	_falling.erase(prop)
	if _reaching == prop:
		_reaching = null
	prop.queue_free()


func _handle_impacts(dt: float) -> void:
	for prop in dishes.duplicate():
		# Measured directly, so the limits are plain speeds whatever the dish weighs.
		var speed: float = prop.linear_velocity.distance_to(prop.last_velocity) if prop.was_hit else 0.0
		prop.was_hit = false
		# The opening pile-up is free.
		var hardness := 1.0 if prop.floor_time < 0 else 0.75
		if _age > 3 and not _is_in_sink(prop) and speed > prop.dish.breaking_speed * hardness:
			_shatter(prop)
			continue
		var p: Vector3 = prop.position
		if p.y < -1 or absf(p.x) > 14 or absf(p.z) > 11:
			prop.floor_time = 2
		if prop.floor_time < 0 or prop == _held:
			continue
		prop.floor_time += dt
		if prop.floor_time > 1:
			_return_to_sink(prop)


## Water cushions the pile, which can shift long after the round starts.
func _is_in_sink(prop: Prop) -> bool:
	var offset := (prop.position - Kitchen.SINK_FLOOR).abs()
	return offset.x < Kitchen.SINK_SIZE.x / 2 and offset.z < Kitchen.SINK_SIZE.y / 2 and offset.y < 1.6


func _return_to_sink(prop: Prop) -> void:
	prop.floor_time = -1
	_place(prop, randi() % 8, 1.5)
	if prop in _left_out:
		return
	penalty += Scoring.DROPPED_PENALTY
	_say("Five-second rule! +%ds" % Scoring.DROPPED_PENALTY)


## The rack and door move through anything below the counter.
func _rescue_left_out() -> void:
	for prop in _left_out:
		if prop.position.y < Kitchen.SINK_FLOOR.y - 0.3:
			_return_to_sink(prop)


func _shatter(prop: Prop) -> void:
	if _held == prop:
		_release()
	_remove(prop)
	_broken += 1
	if _broken > 2:
		_deeds[Deed.BROKE_LOTS] = true
	penalty += Scoring.BROKEN_PENALTY
	_say("You broke the %s! +%ds" % [prop.dish.name, Scoring.BROKEN_PENALTY])
	sounded.emit("glass-break" if prop.dish.name == "glass" else "plate-break")
	sounded.emit("gasp")
	_scatter_debris(prop.position, prop.look())


func _scatter_debris(center: Vector3, look: Material) -> void:
	for i in 12:
		var size := Vector3(randf_range(0.08, 0.35), 0.06, randf_range(0.08, 0.35))
		var shard := RigidBody3D.new()
		shard.mass = 0.05
		shard.collision_layer = Prop.Layer.SHARD
		shard.collision_mask = Prop.Layer.SOLID
		Shapes.add_box(shard, size, Vector3.ZERO, look)
		Shapes.add_shape(shard, Shapes.box_shape(size))
		shard.position = center + _random_vector(0.4)
		shard.linear_velocity = _random_vector(4) + Vector3(0, 4, 0)
		shard.angular_velocity = _random_vector(9)
		add_child(shard)
		_temporary[shard] = _age + 4
	_show(Effects.dust(), center, 2)


func _random_vector(reach: float) -> Vector3:
	return Vector3(randf_range(-reach, reach), randf_range(-reach, reach), randf_range(-reach, reach))


# --- Plumbing ---

func _leak(dt: float) -> void:
	until_leak -= dt
	if until_leak > 0:
		return
	if level.leak == Level.Leak.DRIP:
		if not _puddle:
			_say("Is the sink leaking?")
		_grow_puddle(dt * 0.08)
		_until_drip -= dt
		if _until_drip <= 0:
			_until_drip = 2.5
			sounded.emit("drip")
	elif not _spray and _until_slam > 4 and _jolt_time >= 0.4:
		# One crisis at a time: this waits until the door isn't about to slam.
		until_leak = INF
		_spray = Effects.spray()
		_spray.position = Kitchen.FAUCET + Vector3(0, 1.5, 0.3)
		add_child(_spray)
		is_bursting = true
		_say("The faucet burst! Click it to shut it off!", 5)


func _stop_burst() -> void:
	if _spray:
		_spray.queue_free()
		_spray = null
	is_bursting = false


## Fills the sink while anything runs, spills once it's full, and drains when it stops.
func _run_water(dt: float) -> void:
	var is_running := is_faucet_on or is_bursting
	var change := -0.15
	if is_running:
		change = 0.12 if is_bursting else 0.07
	water_depth = clampf(water_depth + change * dt, Kitchen.SHALLOW, Kitchen.BRIMMING)
	kitchen.set_water(water_depth, is_faucet_on)

	if is_running and water_depth == Kitchen.BRIMMING:
		if not overflow:
			overflow = Kitchen.make_overflow()
			add_child(overflow)
			_say("The sink is overflowing!")
			_deeds[Deed.FLOODED] = true
		_grow_puddle(dt * 0.4)
		_damage_floor(dt)
	elif overflow:
		overflow.queue_free()
		overflow = null
	_skate_on_puddle()
	_float_dishes(dt)


func _damage_floor(dt: float) -> void:
	var before := flood_time
	flood_time += dt
	if before < Collapse.SOFT and flood_time >= Collapse.SOFT:
		_say("The floor feels soft.", 5)
		sounded.emit("scratch")
	if before < Collapse.CRACKING and flood_time >= Collapse.CRACKING:
		_say("The floor is cracking! Turn the water off!", 5)
		sounded.emit("scratch")
		sounded.emit("thud")
	if flood_time >= Collapse.GIVING_WAY:
		_give_way()
	elif flood_time >= Collapse.CRACKING:
		_collapse.crack(flood_time / Collapse.GIVING_WAY)


func _give_way() -> void:
	_release()
	_reaching = null
	_is_pushing = false
	_is_on_cat = false
	_caught = 0
	_hand.marker.hide()
	_puddle.queue_free()
	_puddle = null
	var loose: Array[Node3D] = []
	loose.assign(dishes + clutter)
	for node: Node in _temporary.keys():
		if node is RigidBody3D:
			_temporary.erase(node)
			loose.append(node)
	# Out of play, so nothing breaks, bounces back or costs anything on the way down.
	dishes.clear()
	clutter.clear()
	_falling.clear()
	_collapse.give_way(kitchen, loose)
	for z: float in [-1.5, 0.5, 2.5]:
		_show(Effects.steam(Collapse.REACH.x * 1.8), Vector3(Collapse.CENTER.x, 0, z), 5)
	for i in 8:
		_show(Effects.dust(), Collapse.CENTER + Vector3(randf_range(-6, 6), 0.3, randf_range(-2, 2)), 2)
	for sound: String in ["thud", "plate-break", "glass-break"]:
		sounded.emit(sound)
	# The radio goes down with everything else.
	is_radio_dead = true
	is_lost = true
	_deeds[Deed.COLLAPSED] = true
	results = ["Dishes: Downstairs", "Rack: Also downstairs", "Security deposit: Gone"]
	_say("There goes the floor.", 4)
	_enter(Phase.COLLAPSING)


func _float_dishes(dt: float) -> void:
	if water_depth <= Kitchen.SHALLOW + 0.05:
		return
	var surface := Kitchen.SINK_FLOOR.y + water_depth
	for prop in dishes + clutter:
		# Pots and pans sink.
		var is_buoyant: bool = prop.mass < 1 if prop.dish else prop.clutter.name == "fruit"
		var depth: float = surface - prop.position.y
		if is_buoyant and depth > 0 and _is_in_sink(prop) and prop != _held:
			prop.linear_velocity += (Vector3(0, 20 + depth * 12, 0) - prop.linear_velocity * 3) * dt


func _is_in_water(prop: Prop) -> bool:
	return prop != _held and _is_in_sink(prop) and prop.world_bounds().position.y < Kitchen.SINK_FLOOR.y + water_depth


## Doesn't clean anything, or nobody would need the dishwasher.
func _soap_sink() -> void:
	if suds:
		return
	for prop in clutter:
		if prop.clutter.name == "dish soap" and _is_in_water(prop):
			suds = Foam.in_sink(prop.position)
			suds.position = Vector3(Kitchen.SINK_FLOOR.x, Kitchen.SINK_FLOOR.y + water_depth, Kitchen.SINK_FLOOR.z)
			add_child(suds)
			_commit(Deed.SOAPED_SINK, prop.is_cats_fault)
			sounded.emit("drip")
			_say("Suds! Now you could just wash them by hand.", 4)
			return


func _fry_toasters() -> void:
	for prop in clutter:
		if prop.clutter.name not in ["toaster", "radio"] or prop.is_fried or not _is_in_water(prop):
			continue
		prop.is_fried = true
		if prop == radio:
			var was_playing := is_radio_on and not is_radio_dead
			_kill_radio(prop.is_cats_fault)
			if not was_playing:
				continue
		prop.char_black()
		_show(Effects.sparks(), prop.position + Vector3(0, 0.5, 0), 3)
		_release()
		for dish in dishes:
			if _is_in_sink(dish):
				dish.linear_velocity = Vector3(randf_range(-1.5, 1.5), randf_range(4, 7), randf_range(-1, 1))
		_dark_time = 2.5
		if prop != radio:
			_commit(Deed.ZAPPED, prop.is_cats_fault)
		sounded.emit("zap")
		sounded.emit("gasp")
		_say("ZAP! There goes the breaker.")


## Drags whatever is in the sink to the drain and chews it up, a bite at a time.
func _run_disposal(dt: float) -> void:
	if _grinding <= 0:
		return
	_grinding -= dt
	_until_bite -= dt
	water_depth -= dt * 0.3
	# It only chews on one thing at a time.
	if _caught > 0:
		_chew_hand(dt)
		return
	for prop: Prop in dishes + clutter:
		if not _is_in_sink(prop) or prop == _held:
			continue
		var pull := (Kitchen.SINK_FLOOR - prop.position) * Vector3(1, 0, 1)
		var distance := pull.length()
		if distance > 0.1 and distance < 2.4:
			prop.linear_velocity += pull / distance * 30 * dt
		if distance >= 0.75 or _until_bite > 0:
			continue
		_until_bite = 0.8
		if prop.dish and prop.dish.is_breakable():
			_shatter(prop)
			_say("The disposal ate the %s! +%ds" % [prop.title(), Scoring.BROKEN_PENALTY])
			_deeds[Deed.FED_DISPOSAL] = true
		elif prop.clutter and not prop.clutter.is_metal():
			var color := prop.clutter.debris if prop.clutter.debris.a > 0 else Color.WHITE
			_remove(prop)
			_scatter_debris(prop.position, Shapes.plain(color, 0.5))
			_say("Smoothie." if prop.title() == "fruit" else "The disposal ate the %s." % prop.title())
			sounded.emit("thud")
			_deeds[Deed.FED_DISPOSAL] = true
		else:
			# Too tough to eat, so it gets spat back.
			prop.linear_velocity = Vector3(randf_range(-2, 2), 5, randf_range(-1, 1))
			sounded.emit("thud")


func _chew_hand(dt: float) -> void:
	_caught -= dt
	if _caught > 0:
		if _until_bite <= 0:
			_until_bite = 0.4
			sounded.emit("thud")
		kitchen.camera.position = Kitchen.CAMERA_POSITION + Vector3(sin(_age * 31), sin(_age * 37), 0) * 0.08
		return
	kitchen.camera.position = Kitchen.CAMERA_POSITION
	_hand.bandage.show()
	penalty += Scoring.CAUGHT_PENALTY
	_deeds[Deed.CAUGHT_HAND] = true
	_say("It's called a DISPOSAL. +%ds" % Scoring.CAUGHT_PENALTY, 4)
	sounded.emit("pop")


func _grow_puddle(growth: float) -> void:
	if not _puddle:
		_puddle = Shapes.add(self, Shapes.puddle(), Shapes.glossy(Color(0.2, 0.22, 0.22), 0.04, 0.35), Kitchen.PUDDLE + Vector3(0, 0.012, 0))
		_puddle.scale = Vector3(0.2, 1, 0.16)
		_puddle.layers = Shapes.UNREFLECTED
		_puddle.cast_shadow = GeometryInstance3D.SHADOW_CASTING_SETTING_OFF
	var radius := minf(_puddle.scale.x + growth, 2.8)
	_puddle.scale = Vector3(radius, 1, radius * 0.8)


func _skate_on_puddle() -> void:
	if not _puddle:
		return
	for prop in dishes:
		if prop.floor_time < 0 or prop == _held or prop.position.y >= 1.5:
			continue
		var offset := (prop.position - _puddle.position) / _puddle.scale
		var across := prop.linear_velocity * Vector3(1, 0, 1)
		if Vector2(offset.x, offset.z).length() < 1 and across.length() > 0.2:
			# Wet floor: whatever lands here skates off the way it was going.
			prop.linear_velocity = across.normalized() * maxf(across.length(), 6) + Vector3(0, prop.linear_velocity.y, 0)


# --- The cat ---

func _carry_cat() -> void:
	if not _is_on_cat or not cat:
		return
	if (cat.mood != Cat.Mood.HELD and cat.is_catchable() and _reach_time > TAP_TIME
		and cat.scruff().distance_to(_hand.grip_point()) < 0.6):
		_victim = null
		cat.become(Cat.Mood.HELD)
		_say("The cat did not agree to this.")
		sounded.emit("meow")
	if cat.mood == Cat.Mood.HELD:
		cat.dangle(_hand.grip_point(), _hand._side)


func _let_go_of_cat() -> void:
	if not _is_on_cat:
		return
	_is_on_cat = false
	if not cat or not cat.is_catchable():
		return
	if cat.mood != Cat.Mood.HELD:
		_say("Shoo!")
		_shoo_cat()
		return
	var spot := cat.scruff()
	var offset := spot - Kitchen.SINK_FLOOR
	var room := Kitchen.SINK_SIZE / 2
	if absf(offset.x) < room.x and absf(offset.z) < room.y:
		# Clear of the sides.
		var edge := room - Vector2(0.9, 0.9)
		cat.landing = Kitchen.SINK_FLOOR + Vector3(clampf(offset.x, -edge.x, edge.x), 0, clampf(offset.z, -edge.y, edge.y))
	elif spot.z < Kitchen.COUNTER_EDGE:
		cat.landing = Vector3(spot.x, Kitchen.COUNTER_TOP, maxf(spot.z, -9))
	else:
		cat.landing = CAT_DOOR
	cat.become(Cat.Mood.LANDING)


func _soak_cat() -> void:
	_show(Effects.spray(), cat.position + Vector3(0, 0.5, 0), 0.6)
	_deeds[Deed.SOAKED_CAT] = true
	_say("What is WRONG with you?", 4)
	sounded.emit("drip")
	sounded.emit("gasp")


func _shoo_cat() -> void:
	_victim = null
	cat.become(Cat.Mood.LEAVING)
	sounded.emit("meow")


func _update_cat(dt: float) -> void:
	if not cat:
		until_cat -= dt
		if until_cat <= 0 and phase == Phase.PLAYING:
			until_cat = INF
			cat = Cat.new()
			cat.position = Vector3(15, Kitchen.COUNTER_TOP, -6.5)
			add_child(cat)
			_say("Whose cat is that?")
			sounded.emit("meow")
		return
	cat.idle(dt)
	if phase != Phase.PLAYING and cat.mood != Cat.Mood.LEAVING:
		cat.become(Cat.Mood.LEAVING)
	var seat := Kitchen.RACK_HOME + Vector3(0, 0, 1.2)

	match cat.mood:
		Cat.Mood.PROWLING:
			if not _is_on_counter(_victim):
				# Only things it can reach without crossing the sink.
				var options := clutter.filter(func(prop: Prop) -> bool: return _is_on_counter(prop) and prop.position.x > 0)
				_victim = options.pick_random() if options and cat.grudges > 0 else null
			if _victim:
				var spot := _victim.position
				if cat.move_to(Vector3(spot.x, Kitchen.COUNTER_TOP, maxf(spot.z - 1.9, -9.6)), dt):
					cat.become(Cat.Mood.SWATTING)
			elif cat.move_to(Vector3(seat.x, Kitchen.COUNTER_TOP, -3.8), dt):
				cat.become(Cat.Mood.SHOWING_OFF if cat.is_shameless else Cat.Mood.JUMPING_IN)
		Cat.Mood.SHOWING_OFF:
			cat.show_off(dt)
			if cat.mood_time > 2.5:
				_say("The cat wanted you to see that.")
				cat.become(Cat.Mood.JUMPING_IN)
		Cat.Mood.SWATTING:
			# Including whatever its victim bumps into.
			for prop in clutter:
				if _is_on_counter(prop) and prop.linear_velocity.length() > 0.5:
					prop.is_cats_fault = true
			if not _is_on_counter(_victim) or cat.mood_time >= 4:
				_victim = null
				cat.grudges -= 1
				_deeds[Deed.BLAMED_CAT] = true
				cat.become(Cat.Mood.PROWLING)
				return
			var spot := _victim.position
			cat.move_to(Vector3(spot.x, Kitchen.COUNTER_TOP, minf(spot.z - 1.5, Kitchen.COUNTER_EDGE - 1)), dt, 3)
			_victim.linear_velocity = Vector3(0, _victim.linear_velocity.y, 3)
		Cat.Mood.JUMPING_IN:
			# On top of whatever is already loaded there.
			var top := seat.y
			for prop in dishes + clutter:
				if level.contains(prop.position - Kitchen.RACK_HOME) and prop.position.distance_to(seat) < 2.2:
					top = maxf(top, prop.world_bounds().end.y)
			if cat.move_to(Vector3(seat.x, top - 0.45, seat.z), dt):
				cat.become(Cat.Mood.NAPPING)
				_say("The cat is in the dishwasher.")
		Cat.Mood.NAPPING:
			if cat.mood_time > 14:
				_earn(Achievement.NOT_MY_CAT)
				_shoo_cat()
		Cat.Mood.LANDING:
			if cat.move_to(cat.landing, dt):
				if cat.landing.y == Kitchen.SINK_FLOOR.y:
					_soak_cat()
				else:
					_say("The cat has had enough of you.")
				_shoo_cat()
		Cat.Mood.LEAVING:
			var is_up_high := cat.position.y > 3
			# Down from the rack first, clear of its side, then off along the floor.
			var way_out := CAT_DOOR
			if is_up_high or cat.position.x > 8.4:
				way_out = Vector3(19, Kitchen.COUNTER_TOP if is_up_high else 0.0, cat.position.z)
			if cat.move_to(way_out, dt, 7) and way_out.x > 18:
				cat.queue_free()
				cat = null


## `prop` may have been freed since the cat chose it.
func _is_on_counter(prop: Variant) -> bool:
	return (is_instance_valid(prop) and prop != _held and prop in clutter
		and prop.position.y > Kitchen.COUNTER_TOP and not _is_in_sink(prop))


# --- Rack and door ---

func _set_rack(open: float) -> void:
	var z := Kitchen.RACK_HOME.z - (1 - smoothstep(0, 1, open)) * Kitchen.RACK_TRAVEL
	# Carries on from wherever the shove left it.
	kitchen.rack.position.z = minf(z, kitchen.rack.position.z) if phase == Phase.CLOSING else z
	# The door waits for the rack to get out of its way.
	kitchen.door.rotation.x = -PI / 2 * (1 - smoothstep(0, 0.4, open))


func _attack_with_door(dt: float) -> void:
	var before := _until_slam
	_until_slam -= dt
	if before > 1.5 and _until_slam <= 1.5:
		_say("The door is creaking...", 1.5)
	if _until_slam <= 0:
		_until_slam = level.slam_interval
		if _held and _hand.palm.position.x > Kitchen.RACK_HOME.x - level.rack_size.x / 2:
			_release()
		_say("SLAM!", 1)
		if cat and cat.mood == Cat.Mood.NAPPING:
			_shoo_cat()
		_is_pushing = false
		_jolt(2.5)
	_jolt_time = minf(_jolt_time + dt, 0.4)
	var bump := sin(_jolt_time / 0.4 * PI)
	kitchen.rack.position.z = Kitchen.RACK_HOME.z - maxf(bump, _push) * 0.3
	kitchen.door.rotation.x = -bump * 0.12


## The rack only gives a little until the hand has pushed far enough to make it a shove.
func _push_rack(dt: float) -> void:
	var goal := 0.0
	if _is_pushing and _hand.grip_point().distance_to(_rail_point()) < 0.8:
		goal = clampf(_push_start - _cursor_point(_rail_point().y).z, 0, 1)
	_push = move_toward(_push, goal, dt * 4)
	if _push == 1:
		_is_pushing = false
		_shove_rack()


func _jolt(strength: float) -> void:
	_jolt_time = 0
	sounded.emit("thud")
	for prop in dishes:
		if _is_in_rack(prop):
			prop.linear_velocity = Vector3(randf_range(-0.5, 0.5), 1, randf_range(-0.5, 0.5)) * strength


func _is_in_rack(prop: Prop) -> bool:
	return level.contains(kitchen.rack.transform.affine_inverse() * prop.position)


func _sticks_out(prop: Prop) -> bool:
	var pose := kitchen.rack.transform.affine_inverse() * prop.transform
	var box := prop.bounds(pose.basis)
	box.position += pose.origin
	return not level.door_clears(box)


func _shove_rack() -> void:
	if cat and cat.mood in [Cat.Mood.NAPPING, Cat.Mood.JUMPING_IN]:
		_say("Not with the cat in there! Click to shoo it.")
		return
	var loaded := dishes.filter(_is_in_rack)
	if dishes and not loaded:
		_say("No dishes in the rack. Nothing to wash!")
		return
	if not _may_leave(dishes.size() - loaded.size()):
		return
	var loaded_clutter := clutter.filter(_is_in_rack)
	var culprits := (loaded + loaded_clutter).filter(_sticks_out)
	if culprits:
		_jolt(2)
		_say("CLUNK. The %s is sticking out!" % culprits[0].title())
		return
	_shoves += 1
	if _shoves < level.shoves_needed:
		_jolt(1.5)
		_say("The rack is stuck. Shove it again!")
		return

	_washed = loaded_clutter
	for prop in _washed:
		clutter.erase(prop)
	_left_out = dishes.filter(func(prop: Prop) -> bool: return prop not in loaded)
	for prop: Prop in loaded + _washed:
		prop.ride(kitchen.rack)
	message = ""
	_stop_burst()
	is_faucet_on = false
	_run_water(0)
	_enter(Phase.CLOSING)


## Warns first, and asks again whenever the number of dishes left out changes.
func _may_leave(left: int) -> bool:
	if left > 0 and left != _agreed_left and (left != _warned_left or _age > _warning_ends):
		_warned_left = left
		_warning_ends = _age + WARNING_TIME
		var cost := Scoring.LEFT_OUT_PENALTY
		_say("1 dish still to load! Shove again to leave it, +%ds" % cost if left == 1
			else "%d dishes still to load! Shove again to leave them, +%ds each" % [left, cost], WARNING_TIME)
		return false
	_agreed_left = left
	return true


func _wash_clutter() -> void:
	for prop in _washed:
		match prop.clutter.name:
			"toaster":
				prop.char_black()
				_deeds[Deed.WASHED_TOASTER] = true
			"radio":
				_kill_radio()
			"plant":
				_deeds[Deed.WASHED_PLANT] = true
			"cast iron pan":
				prop.coat(Color(0.38, 0.15, 0.05))
				penalty += Scoring.RUINED_PENALTY
				_deeds[Deed.WASHED_PAN] = true
			"dish soap":
				foam = Foam.on_floor()
				foam.position = Vector3(Kitchen.RACK_HOME.x, 0, -3)
				add_child(foam)
				_deeds[Deed.FOAMED] = true
			_:
				_deeds[Deed.WASHED_JUNK] = true
				if prop.clutter.name == "paper towels":
					prop.visual.visible = false


func _reveal_results() -> void:
	var kinds: Array[DishKind] = []
	var poses: Array[Transform3D] = []
	var loaded := dishes.filter(func(prop: Prop) -> bool: return prop not in _left_out)
	for prop: Prop in loaded:
		kinds.append(prop.dish)
		poses.append(prop.visual.global_transform)
	var verdicts := Scoring.judge(kinds, poses)
	for i in loaded.size():
		var prop: Prop = loaded[i]
		results.append("%s: %s" % [_capitalized(prop.title()), verdicts[i]])
		if verdicts[i] == Scoring.CLEAN:
			prop.wash_off()
			# Timed for when the rack is back out.
			_sparkling.append(prop)
			continue
		penalty += Scoring.UNCLEAN_PENALTY
		if verdicts[i] == Scoring.GROSS_WATER:
			prop.fill_with_gross_water()
	for prop in _left_out:
		results.append("%s: %s" % [_capitalized(prop.title()), Scoring.LEFT_OUT])
		penalty += Scoring.LEFT_OUT_PENALTY
		_deeds[Deed.LEFT_SOME_OUT] = true
	for prop in _washed:
		results.append("%s: %s" % [_capitalized(prop.title()), prop.clutter.washed])
	if _broken > 0:
		results.append("Broken: %d" % _broken)


func _capitalized(text: String) -> String:
	return text[0].to_upper() + text.substr(1)
