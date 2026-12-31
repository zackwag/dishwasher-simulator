/// Things your roommate will bring up, worst first.
enum Deed: Int, CaseIterable {
    case collapsed, soakedCat, zapped, washedPan, foamed, washedToaster, killedRadio, washedPlant, washedJunk, caughtHand, fedDisposal, flooded, smashedPlant, brokeLots, leftSomeOut, blamedCat, soapedSink

    var complaint: String {
        switch self {
        case .collapsed: "Your dishes are in my bathtub. I was in my bathtub."
        case .soakedCat: "I found you a therapist. She has a cat."
        case .zapped: "We need to talk about the toaster."
        case .washedPan: "That was my grandmother's pan. It survived everything but you."
        case .foamed: "Dish soap is NOT dishwasher soap."
        case .washedToaster: "You washed the toaster. Why did you wash the toaster?"
        case .killedRadio: "You killed the radio. It only wanted to sing."
        case .washedPlant: "Plants get a cup of water. Not the Heavy Duty cycle."
        case .washedJunk: "It's called a DISHwasher."
        case .caughtHand: "There's a sticker on the disposal. It's a hand with a line through it."
        case .fedDisposal: "The disposal is for scraps. SCRAPS."
        case .flooded: "The downstairs neighbors say hi. And 'please stop.'"
        case .smashedPlant: "The plant's name was Gerald."
        case .brokeLots: "I guess we eat off napkins now."
        case .leftSomeOut: "'I'll do the rest later' isn't a cycle."
        case .blamedCat: "Don't blame the cat. (We don't have a cat.)"
        case .soapedSink: "You put soap in the sink. You were SO close to doing the dishes."
        }
    }

    static func note(for deeds: Set<Deed>, isSpotless: Bool) -> String {
        if deeds.contains(.collapsed) {
            // From the neighbor, who only has the one complaint.
            return Deed.collapsed.complaint
        }
        let complaints = allCases.filter(deeds.contains).prefix(2).map(\.complaint)
        if complaints.isEmpty {
            return isSpotless ? "Whoa. Who are you and what did you do with my roommate?" : "These are still dirty. Again."
        }
        return complaints.joined(separator: "\n\n")
    }
}
