import Foundation

/// Each is earned once and saved by name.
enum Achievement: String, CaseIterable {
    case didTheDishes = "Actually Did the Dishes"
    case likeThis = "They Don't Make Them Like This"
    case speedCycle = "Speed Cycle"
    case goodEnough = "Good Enough"
    case bathBomb = "Bath Bomb"
    case unplugged = "Unplugged"
    case bubbleTrouble = "Bubble Trouble"
    case feedingTime = "Feeding Time"
    case openConcept = "Open Concept"
    case notMyCat = "Not My Cat"
    case greekWedding = "Greek Wedding"
    case fashionedWay = "The Good Ol' Fashioned Way"
    case seasoned = "Seasoned"
    case handsOn = "Hands-On Learning"
    case seekHelp = "Seek Help"
    case fullSet = "Full Set"

    /// Only shown once it's earned.
    var how: String {
        switch self {
        case .didTheDishes: "Every dish clean, none broken."
        case .likeThis: "The 1974, spotless."
        case .speedCycle: "Spotless in under a minute."
        case .goodEnough: "Left some dishes out."
        case .bathBomb: "Gave the toaster a bath."
        case .unplugged: "Destroyed the radio."
        case .bubbleTrouble: "Washed the dish soap."
        case .feedingTime: "Fed the disposal."
        case .openConcept: "Removed the floor."
        case .notMyCat: "Let the cat finish its nap."
        case .greekWedding: "Broke three dishes in one round."
        case .fashionedWay: "Put the dish soap in the sink."
        case .seasoned: "Washed the cast iron."
        case .handsOn: "Put your hand in the disposal."
        case .seekHelp: "Put the cat in the sink."
        case .fullSet: "Everything else on this list."
        }
    }

    /// What a deed earns on the spot, if anything.
    init?(_ deed: Deed) {
        switch deed {
        case .zapped: self = .bathBomb
        case .killedRadio: self = .unplugged
        case .foamed: self = .bubbleTrouble
        case .fedDisposal: self = .feedingTime
        case .collapsed: self = .openConcept
        case .brokeLots: self = .greekWedding
        case .soapedSink: self = .fashionedWay
        case .washedPan: self = .seasoned
        case .caughtHand: self = .handsOn
        case .soakedCat: self = .seekHelp
        default: return nil
        }
    }

    static var earned: Set<Achievement> {
        Set((UserDefaults.standard.stringArray(forKey: "achievements") ?? []).compactMap(Achievement.init))
    }

    /// Saves these, and returns the ones that are new. Earning the last one completes the set.
    static func earn(_ claimed: Set<Achievement>) -> [Achievement] {
        let before = earned
        var after = before.union(claimed)
        if after.union([.fullSet]).count == allCases.count {
            after.insert(.fullSet)
        }
        if after != before {
            UserDefaults.standard.set(allCases.filter(after.contains).map(\.rawValue), forKey: "achievements")
        }
        return allCases.filter { after.contains($0) && !before.contains($0) }
    }
}
