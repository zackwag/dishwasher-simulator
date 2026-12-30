class_name Scoring

const CLEAN := "Clean"
const GROSS_WATER := "Full of gross water"
const BLOCKED := "Still dirty: stacked against another dish"
const FLAT := "Still dirty: lying flat"
const LEFT_OUT := "Still dirty: left out"

const BROKEN_PENALTY := 30
## As much as breaking one, so giving up early never pays.
const LEFT_OUT_PENALTY := 30
const UNCLEAN_PENALTY := 15
const DROPPED_PENALTY := 5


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
