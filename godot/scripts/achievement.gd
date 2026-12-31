class_name Achievement
## Each is earned once and saved by name.

enum { DID_THE_DISHES, LIKE_THIS, SPEED_CYCLE, GOOD_ENOUGH, BATH_BOMB, UNPLUGGED, BUBBLE_TROUBLE, FEEDING_TIME, OPEN_CONCEPT, NOT_MY_CAT, GREEK_WEDDING, FASHIONED_WAY, SEASONED, HANDS_ON, SEEK_HELP, FULL_SET }

const NAMES: Array[String] = [
	"Actually Did the Dishes",
	"They Don't Make Them Like This",
	"Speed Cycle",
	"Good Enough",
	"Bath Bomb",
	"Unplugged",
	"Bubble Trouble",
	"Feeding Time",
	"Open Concept",
	"Not My Cat",
	"Greek Wedding",
	"The Good Ol' Fashioned Way",
	"Seasoned",
	"Hands-On Learning",
	"Seek Help",
	"Full Set",
]

## Only shown once it's earned.
const HOW: Array[String] = [
	"Every dish clean, none broken.",
	"The 1974, spotless.",
	"Spotless in under a minute.",
	"Left some dishes out.",
	"Gave the toaster a bath.",
	"Destroyed the radio.",
	"Washed the dish soap.",
	"Fed the disposal.",
	"Removed the floor.",
	"Let the cat finish its nap.",
	"Broke three dishes in one round.",
	"Put the dish soap in the sink.",
	"Washed the cast iron.",
	"Put your hand in the disposal.",
	"Put the cat in the sink.",
	"Everything else on this list.",
]

## What some deeds earn on the spot.
const BY_DEED := {
	Deed.ZAPPED: BATH_BOMB,
	Deed.KILLED_RADIO: UNPLUGGED,
	Deed.FOAMED: BUBBLE_TROUBLE,
	Deed.FED_DISPOSAL: FEEDING_TIME,
	Deed.COLLAPSED: OPEN_CONCEPT,
	Deed.BROKE_LOTS: GREEK_WEDDING,
	Deed.SOAPED_SINK: FASHIONED_WAY,
	Deed.WASHED_PAN: SEASONED,
	Deed.CAUGHT_HAND: HANDS_ON,
	Deed.SOAKED_CAT: SEEK_HELP,
}


## The names earned so far.
static func earned() -> Array:
	return Settings.read("achievements", []).filter(func(title: Variant) -> bool: return title in NAMES)


## Saves this one, and returns the names that are new. Earning the last one completes the set.
static func earn(achievement: int) -> Array[String]:
	var saved := earned()
	var fresh: Array[String] = []
	if NAMES[achievement] not in saved:
		fresh.append(NAMES[achievement])
		# Anyone who finished an earlier, shorter list already has it.
		if NAMES[FULL_SET] not in saved and saved.size() + 2 == NAMES.size():
			fresh.append(NAMES[FULL_SET])
		Settings.write("achievements", saved + fresh)
	return fresh
