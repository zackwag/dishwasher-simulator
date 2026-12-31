class_name Deed
## Things your roommate will bring up, worst first.

enum { COLLAPSED, SOAKED_CAT, ZAPPED, WASHED_PAN, FOAMED, WASHED_TOASTER, KILLED_RADIO, WASHED_PLANT, WASHED_JUNK, CAUGHT_HAND, FED_DISPOSAL, FLOODED, SMASHED_PLANT, BROKE_LOTS, LEFT_SOME_OUT, BLAMED_CAT, SOAPED_SINK }

const COMPLAINTS: Array[String] = [
	"Your dishes are in my bathtub. I was in my bathtub.",
	"I found you a therapist. She has a cat.",
	"We need to talk about the toaster.",
	"That was my grandmother's pan. It survived everything but you.",
	"Dish soap is NOT dishwasher soap.",
	"You washed the toaster. Why did you wash the toaster?",
	"You killed the radio. It only wanted to sing.",
	"Plants get a cup of water. Not the Heavy Duty cycle.",
	"It's called a DISHwasher.",
	"There's a sticker on the disposal. It's a hand with a line through it.",
	"The disposal is for scraps. SCRAPS.",
	"The downstairs neighbors say hi. And 'please stop.'",
	"The plant's name was Gerald.",
	"I guess we eat off napkins now.",
	"'I'll do the rest later' isn't a cycle.",
	"Don't blame the cat. (We don't have a cat.)",
	"You put soap in the sink. You were SO close to doing the dishes.",
]


## `deeds` is used as a set.
static func note(deeds: Dictionary, is_spotless: bool) -> String:
	if deeds.has(COLLAPSED):
		# From the neighbor, who only has the one complaint.
		return COMPLAINTS[COLLAPSED]
	var done := range(COMPLAINTS.size()).filter(func(deed: int) -> bool: return deeds.has(deed))
	if done.is_empty():
		return "Whoa. Who are you and what did you do with my roommate?" if is_spotless else "These are still dirty. Again."
	return "\n\n".join(done.slice(0, 2).map(func(deed: int) -> String: return COMPLAINTS[deed]))
