class_name Cheer
## What to shout about a line of the results, such as "Bowl: Clean". Clutter has its own punchlines already.

const LINES := {
	Scoring.CLEAN: ["Yay! Clean %s!", "Ooh, shiny %s!", "Look at that %s sparkle!"],
	Scoring.GROSS_WATER: ["Eww, %s soup.", "Anyone thirsty? No?"],
	Scoring.BLOCKED: ["Aww, dirty %s.", "The %s needed some space."],
	Scoring.FLAT: ["Aww, dirty %s.", "The %s slept through it."],
	Scoring.LEFT_OUT: ["You forgot the %s!", "No bath for the %s."],
}


static func options(line: String) -> Array:
	var title := line.get_slice(": ", 0).to_lower()
	var verdict := line.substr(title.length() + 2)
	var choices: Array = LINES.get(verdict, [line])
	if title == "broken":
		title = "1 dish" if verdict == "1" else verdict + " dishes"
		choices = ["Rest in pieces, %s.", "%s down the drain."]
	return choices.map(func(text: String) -> String: return text.replace("%s", title))
