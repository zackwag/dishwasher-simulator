class_name Scoring

const CLEAN := "Clean"
const GROSS_WATER := "Full of gross water"
const BLOCKED := "Still dirty: stacked against another dish"
const FLAT := "Still dirty: lying flat"
const LEFT_OUT := "Still dirty: left out"

const BROKEN_PENALTY := 30
## As much as breaking one, so giving up early never pays.
const LEFT_OUT_PENALTY := 30
## For washing the cast iron.
const RUINED_PENALTY := 30
const UNCLEAN_PENALTY := 15
const DROPPED_PENALTY := 5
## For feeding the disposal a hand.
const CAUGHT_PENALTY := 10


## A round's points, and how they add up.
class Score:
	const PER_DISH := 100
	const SPOTLESS_BONUS := 200
	## Final times past this many seconds earn no speed bonus.
	const SPEED_LIMIT := 300.0

	var clean: int
	var spotless: int
	var speed: float
	var level: Level

	## `dishes` is how many the round started with, and `time` includes penalties.
	func _init(clean_dishes: int, dishes: int, time: float, which: Level, is_pan_ruined := false) -> void:
		clean = clean_dishes * PER_DISH
		spotless = SPOTLESS_BONUS if clean_dishes == dishes and not is_pan_ruined else 0
		speed = maxf(0, SPEED_LIMIT - time) * clean_dishes / dishes
		level = which

	func is_spotless() -> bool:
		return spotless > 0

	func points() -> int:
		return roundi((clean + spotless + speed) * level.multiplier)

	func sum() -> String:
		var parts := ["%d clean" % clean]
		if is_spotless():
			parts.append("%d spotless" % spotless)
		if speed > 0:
			parts.append("%.1f speed" % speed)
		return "%s, x%s for %s" % [" + ".join(parts), str(level.multiplier).trim_suffix(".0"), level.name]


## Judges every dish after a wash. Poses are in world space, y up.
static func judge(kinds: Array[DishKind], poses: Array[Transform3D]) -> Array[String]:
	var verdicts: Array[String] = []
	for i in kinds.size():
		var is_blocked := range(kinds.size()).any(
			func(j: int) -> bool: return i != j and are_stacked(kinds[i], poses[i], kinds[j], poses[j]))
		var up := poses[i].basis.orthonormalized().y
		if is_blocked:
			verdicts.append(BLOCKED)
		elif kinds[i].is_flat:
			verdicts.append(CLEAN if absf(up.y) < 0.7 else FLAT)
		else:
			verdicts.append(CLEAN if up.y < 0.1 else GROSS_WATER)
	return verdicts


## Two dishes sharing an axis with no room for water between them.
static func are_stacked(a: DishKind, a_pose: Transform3D, b: DishKind, b_pose: Transform3D) -> bool:
	var up := a_pose.basis.orthonormalized().y
	if absf(up.dot(b_pose.basis.orthonormalized().y)) <= 0.85:
		return false
	var offset := b_pose.origin - a_pose.origin
	var along := offset.dot(up)
	var sideways := (offset - along * up).length()
	return absf(along) < (a.height + b.height) / 2 + 0.06 and sideways < maxf(a.radius, b.radius) * 0.8
