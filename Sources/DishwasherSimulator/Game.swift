import AppKit
import Combine
import DishwasherCore
import RealityKit

/// Player input, written by the view and read once per frame.
struct Input {
    var rayOrigin = Hand.start + [0, 10, 0]
    var rayDirection: simd_float3 = [0, -1, 0]
    var keys: Set<Character> = []
    var gripping = false
}

struct Snapshot: Equatable {
    enum Phase { case playing, closing, washing, opening, collapsing, done }

    var phase = Phase.playing
    var time: Float = 0
    var penalty: Float = 0
    var message = ""
    var isBursting = false
    var isFaucetOn = false
    /// The breaker has tripped.
    var isDark = false
    var isRadioDead = false
    var results: [String] = []
    /// The floor went, so there's no time to record.
    var isLost = false
    /// Only once the round is over, and never for a lost one.
    var score: Score?
    /// This round, whether or not it's the first time.
    var earned: Set<Achievement> = []
    var note = ""
    var total: Float { time + penalty }
    var points: Int { score?.points ?? 0 }

    func beats(_ best: Float) -> Bool { !isLost && total < best }
}

/// One round. Whoever displays `kitchen.root` calls `update` on every `SceneEvents.Update`.
@MainActor
final class Game {
    /// Anything the hand can pick up.
    @MainActor
    private class Prop {
        let entity: ModelEntity
        /// Velocity after the last tick, so the next one can see what a collision did to it.
        var lastVelocity: simd_float3 = .zero
        var wasHit = false
        var floorTime: Float?

        init(_ entity: ModelEntity) { self.entity = entity }

        /// Its box around its own center, when turned this way.
        func bounds(_ orientation: simd_quatf) -> (min: simd_float3, max: simd_float3) { (.zero, .zero) }
    }

    private final class Item: Prop {
        let kind: DishKind

        init(_ kind: DishKind) {
            self.kind = kind
            super.init(kind.makeEntity())
        }

        override func bounds(_ orientation: simd_quatf) -> (min: simd_float3, max: simd_float3) {
            Dish(kind, orientation: orientation).bounds
        }
    }

    private final class Junk: Prop {
        let kind: Clutter
        var isFried = false
        /// Pushed by the cat, and not picked up since.
        var isCatsFault = false

        init(_ kind: Clutter, _ entity: ModelEntity) {
            self.kind = kind
            super.init(entity)
        }

        override func bounds(_ orientation: simd_quatf) -> (min: simd_float3, max: simd_float3) {
            let half = kind.size / 2
            let axes = simd_float3x3(orientation)
            let reach = abs(axes.columns.0) * half.x + abs(axes.columns.1) * half.y + abs(axes.columns.2) * half.z
            return (-reach, reach)
        }
    }

    private struct Hold {
        let item: Prop
        let offset: simd_float3
        let twist: simd_quatf
        /// Grip point in dish space.
        let grip: simd_float3
    }

    let level: Level
    let kitchen: Kitchen
    var input = Input()
    var onChange: (Snapshot) -> Void = { _ in }
    var onSound: (String) -> Void = { _ in }
    /// Someone wants the music on or off.
    var onRadioClick: () -> Void = {}
    /// Whether the music is playing, as far as the settings go.
    var isRadioOn = true

    private(set) var state = Snapshot()
    private let hand: Hand
    var speed: HandSpeed { hand.speed }
    var handLook: HandLook {
        get { hand.look }
        set { hand.look = newValue }
    }
    /// RealityKit can't pause a scene, so this stops whatever moves by itself.
    var isPaused = false {
        didSet {
            guard isPaused != oldValue else {
                return
            }
            input.keys = []
            input.gripping = false
            if isPaused {
                freeze(kitchen.root)
            } else {
                thaw()
            }
        }
    }
    private var frozen: [(entity: Entity, motion: PhysicsMotionComponent)] = []
    private var stilled: [Entity] = []
    private var items: [Item] = []
    private var broken = 0
    private var sparkling: [Item] = []
    private var held: Hold?
    private var wasGripping = false
    /// Clicked and on its way to the hand. `grip` is in dish space.
    private var reaching: (item: Prop, grip: simd_float3)?
    private var reachTime: Float = 0
    /// The mouse went down on the cat. Either a shoo or the start of something worse.
    private var isOnCat = false
    /// Hold the radio or the cat longer than this to pick it up.
    private static let tapTime: Float = 0.35
    private var roll: Float = 0
    private var pitch: Float = 0

    private var contacts: [any Cancellable] = []
    private var junk: [Junk] = []
    private var radio: Junk?
    /// Off the counter but not yet landed.
    private var falling: [Junk] = []
    var clutter: [(kind: Clutter, entity: ModelEntity)] { junk.map { ($0.kind, $0.entity) } }
    /// Shards and particles, removed once their time is up.
    private var temporary: [(entity: Entity, expires: Float)] = []
    private var age: Float = 0
    private var phaseTime: Float = 0
    private var messageTime: Float = 0
    private var shoves = 0
    /// How long the player has to confirm leaving dishes out.
    private static let warningTime: Float = 6
    /// How many left-out dishes the player was last warned about, until when, and how many they agreed to.
    private var warnedLeft = 0
    private var warningEnds: Float = 0
    private var agreedLeft = 0
    /// Dishes the rack went in without.
    private var leftOut: [Item] = []
    /// Slow enough for the hand to keep up.
    private static let closingTime: Float = 2
    private(set) var isPushing = false
    /// How far into a shove the rack is, from 0 to 1.
    private var push: Float = 0
    /// Where along the rack's front rail the hand is, and the cursor's depth when it got there.
    private var pushX: Float = 0
    private var pushStart: Float = 0
    /// The door's angle, from 0 when open to a quarter turn back when shut.
    private var doorSwing: Float = 0 {
        didSet { kitchen.door.orientation = simd_quatf(angle: doorSwing, axis: [1, 0, 0]) }
    }
    private var joltTime: Float = 1
    private var untilSlam: Float
    private var published = Snapshot()
    /// Seconds until the plumbing gives out, if this level's does.
    var untilLeak: Float
    private var puddle: ModelEntity?
    private var untilDrip: Float = 0
    private var spray: Entity?
    private(set) var waterDepth = Kitchen.shallow
    private var overflow: Entity?
    /// Seconds the sink has spent overflowing. Turning it off doesn't dry the floor.
    var floodTime: Float = 0
    let collapse: Collapse
    var isOverflowing: Bool { overflow != nil }
    private var darkTime: Float = 0
    private var deeds: Set<Deed> = [] {
        didSet { state.earned.formUnion(deeds.subtracting(catsDeeds).compactMap(Achievement.init)) }
    }
    /// Your roommate still blames you for these, but they earn nothing.
    private var catsDeeds: Set<Deed> = []
    /// Clutter that went through the wash.
    private var washed: [Junk] = []
    private(set) var foam: Foam?
    /// In the sink, riding on the water.
    private(set) var suds: Foam?
    /// Seconds of disposal left to run, and until its next bite.
    private var grinding: Float = 0
    private var untilBite: Float = 0
    /// Seconds until the disposal gives the hand back.
    private var caught: Float = 0
    private static let caughtTime: Float = 2.5
    var isHandCaught: Bool { caught > 0 }
    var isHandBandaged: Bool { hand.isBandaged }
    private(set) var cat: Cat?
    var untilCat = Float.random(in: 15...40)
    private var victim: Junk?

    var dishes: [(kind: DishKind, entity: ModelEntity)] { items.map { ($0.kind, $0.entity) } }

    init(level: Level, speed: HandSpeed = .verySnappy, kinds: [DishKind]? = nil, clutterCount: Int? = nil, hasPan: Bool? = nil) {
        self.level = level
        kitchen = Kitchen(level: level)
        hand = Hand(in: kitchen.root, speed: speed)
        collapse = Collapse(in: kitchen.root)
        untilSlam = level.slamInterval ?? .infinity
        untilLeak = level.leak == nil ? .infinity : .random(in: 8...30)
        var rng = SystemRandomNumberGenerator()
        items = (kinds ?? level.randomDishes(using: &rng)).map { Item($0) }
        let hasPan = hasPan ?? (kinds == nil && .random(in: 0..<1) < level.panChance)
        let pan = hasPan ? [Junk(.pan, Clutter.pan.makeEntity())] : []
        // Heavy things tumble in first, spaced out because overlapping dishes get flung apart.
        for (i, item) in (pan + items.sorted { $0.kind.mass > $1.kind.mass } as [Prop]).enumerated() {
            place(item, slot: i, height: 0.8 + Float(i) * 0.9)
            kitchen.root.addChild(item.entity)
        }
        let fence = kitchen.makeSinkFence()
        kitchen.root.addChild(fence)
        temporary.append((fence, 2))

        junk = Clutter.scatter(clutterCount ?? level.clutterCount).map { Junk($0.kind, $0.entity) }
        radio = junk.last
        junk.forEach { kitchen.root.addChild($0.entity) }
        junk += pan
    }

    private func place(_ item: Prop, slot: Int, height: Float) {
        let column = Float(slot % 4) - 1.5
        let row = Float(slot / 4 % 2) - 0.5
        // Long things lie front to back, with handles at the back, where they fit the rack.
        let shape = item.bounds(simd_quatf(ix: 0, iy: 0, iz: 0, r: 1))
        let turn: Float = shape.max.x - shape.min.x > 2.5 ? .pi / 2 : 0
        let orientation = simd_quatf(angle: turn + .random(in: -0.3...0.3), axis: [0, 1, 0])
        var position = Kitchen.sinkFloor + [column * 1.8, height, row * 2.6]

        // Nudged inside, since a dish that starts in a wall gets flung out.
        let bounds = item.bounds(orientation)
        let (low, high) = (bounds.min + position, bounds.max + position)
        let room = simd_float3(Kitchen.sinkSize.x, 0, Kitchen.sinkSize.y) / 2 - 0.25
        let nudge = simd_max(Kitchen.sinkFloor - room - low, .zero) + simd_min(Kitchen.sinkFloor + room - high, .zero)
        position += nudge * [1, 0, 1]
        item.entity.position = position
        item.entity.orientation = orientation
    }

    // MARK: Pausing

    private func freeze(_ entity: Entity) {
        if entity.components[PhysicsBodyComponent.self]?.mode == .dynamic {
            frozen.append((entity, entity.components[PhysicsMotionComponent.self] ?? PhysicsMotionComponent()))
            entity.components[PhysicsBodyComponent.self]?.mode = .static
        }
        if entity.components[ParticleEmitterComponent.self]?.simulationState == .play {
            stilled.append(entity)
            entity.components[ParticleEmitterComponent.self]?.simulationState = .pause
        }
        entity.children.forEach(freeze)
    }

    private func thaw() {
        for (entity, motion) in frozen {
            entity.components[PhysicsBodyComponent.self]?.mode = .dynamic
            entity.components.set(motion)
        }
        for entity in stilled {
            entity.components[ParticleEmitterComponent.self]?.simulationState = .play
        }
        frozen = []
        stilled = []
    }

    // MARK: Frame loop

    func update(_ event: SceneEvents.Update) {
        if contacts.isEmpty {
            contacts = [
                event.scene.subscribe(to: CollisionEvents.Began.self) { [weak self] in self?.note($0.entityA, $0.entityB) },
                event.scene.subscribe(to: CollisionEvents.Updated.self) { [weak self] in self?.note($0.entityA, $0.entityB) },
            ]
        }
        let dt = Float(min(event.deltaTime, 1.0 / 20))
        guard dt > 0, !isPaused else {
            return
        }
        tick(dt, event.scene)
        if state != published {
            published = state
            onChange(state)
        }
    }

    /// Points the hand at a spot in the view, measured from its bottom left.
    func aim(at point: CGPoint, in size: CGSize) {
        guard size.width > 0, size.height > 0 else {
            return
        }
        let slope = tan(kitchen.camera.camera.fieldOfViewInDegrees * .pi / 360)
        let x = Float(point.x / size.width * 2 - 1) * Float(size.width / size.height) * slope
        let y = Float(point.y / size.height * 2 - 1) * slope
        input.rayOrigin = kitchen.camera.position
        input.rayDirection = normalize(kitchen.camera.orientation.act([x, y, -1]))
    }

    private func tick(_ dt: Float, _ scene: Scene) {
        age += dt
        phaseTime += dt
        messageTime -= dt
        if messageTime < 0 {
            state.message = ""
        }
        let now = input
        if state.phase == .playing {
            handleImpacts(dt)
        }
        rescueLeftOut()
        moveHand(now, dt, scene)
        aimMarker(scene)
        for item in temporary where item.expires < age {
            item.entity.removeFromParent()
        }
        temporary.removeAll { $0.expires < age }
        dropClutter()
        radio?.entity.findEntity(named: "light")?.isEnabled = isRadioOn && !state.isRadioDead
        darkTime -= dt
        state.isDark = darkTime > 0

        updateCat(dt)
        foam?.update(dt)
        suds?.update(dt)
        suds?.entity.position.y = Kitchen.sinkFloor.y + waterDepth

        switch state.phase {
        case .playing:
            state.time += dt
            attackWithDoor(dt)
            pushRack(now, dt)
            leak(dt)
            runWater(dt)
            fryToasters()
            soapSink()
            runDisposal(dt)
        case .closing:
            setRack(open: 1 - phaseTime / Self.closingTime)
            if phaseTime > Self.closingTime {
                enter(.washing)
                hand.isEnabled = false
                show(Effects.suds(width: level.rackSize.x), at: [Kitchen.rackHome.x, 4.1, -2.4], for: 6)
                onSound("Submarine")
                washClutter()
            }
        case .washing:
            kitchen.machine.position.x = sin(phaseTime * 45) * 0.05
            if phaseTime > 3.5 {
                kitchen.machine.position.x = 0
                revealResults()
                enter(.opening)
                show(Effects.steam(width: level.rackSize.x), at: [Kitchen.rackHome.x, 2.5, -3.4], for: 5)
            }
        case .opening:
            setRack(open: phaseTime / 1.2)
            if phaseTime > 1.2 {
                finish()
            }
        case .collapsing:
            collapse.update(dt, kitchen.camera)
            if phaseTime > 4 {
                // Someone found the shutoff valve.
                stopBurst()
                state.isFaucetOn = false
                runWater(0)
                finish()
            }
        case .done:
            break
        }
        for prop in items + junk + falling as [Prop] {
            prop.lastVelocity = velocity(of: prop)
        }
    }

    private func finish() {
        enter(.done)
        if !state.isLost {
            state.score = Score(clean: sparkling.count, of: items.count + broken, time: state.total, level: level, isPanRuined: deeds.contains(.washedPan))
        }
        let isSpotless = state.score?.isSpotless == true
        if isSpotless {
            state.earned.insert(.didTheDishes)
            if level == .seventies {
                state.earned.insert(.likeThis)
            }
            if state.total < 60 {
                state.earned.insert(.speedCycle)
            }
        }
        if !leftOut.isEmpty {
            state.earned.insert(.goodEnough)
        }
        state.note = Deed.note(for: deeds, isSpotless: isSpotless)
        for item in sparkling {
            show(Effects.sparkle(), at: item.entity.position(relativeTo: nil), for: 3)
        }
    }

    private func velocity(of item: Prop) -> simd_float3 {
        item.entity.physicsMotion?.linearVelocity ?? .zero
    }

    private func enter(_ phase: Snapshot.Phase) {
        state.phase = phase
        phaseTime = 0
    }

    private func say(_ text: String, for seconds: Float = 2.5) {
        state.message = text
        messageTime = seconds
    }

    // MARK: Hand

    private func moveHand(_ input: Input, _ dt: Float, _ scene: Scene) {
        func axis(_ plus: Character, _ minus: Character) -> Float {
            (input.keys.contains(plus) ? 1 : 0) - (input.keys.contains(minus) ? 1 : 0)
        }
        roll += axis("a", "d") * 2.4 * dt
        pitch += axis("w", "s") * 2.4 * dt
        let wrist = simd_quatf(angle: roll, axis: [0, 0, 1]) * simd_quatf(angle: pitch, axis: [1, 0, 0])

        if !input.gripping {
            release()
            if let radio, reaching?.item === radio {
                clickRadio()
            }
            reaching = nil
            isPushing = false
            letGoOfCat()
        } else if !wasGripping, state.phase == .playing, !isHandCaught {
            if state.isBursting, isFaucetUnderCursor(input) {
                stopBurst()
                say("Phew.")
                onSound("Pop")
            } else if let cat, isUnderCursor(cat.entity.position + [0, 0.9, 0], input, within: 1), cat.isCatchable {
                isOnCat = true
                reachTime = 0
            } else if grinding > 0, isUnderCursor(Kitchen.sinkFloor, input, within: 0.6) {
                caught = Self.caughtTime
                grinding = max(grinding, caught + 0.1)
                untilBite = 0.4
                say("It's got your hand!")
                onSound("disposal")
                onSound("gasp")
            } else if isRailUnderCursor(input, scene) {
                let spot = cursorPoint(input, atHeight: railPoint.y)
                isPushing = true
                pushX = spot.x - Kitchen.rackHome.x
                pushStart = spot.z
            } else {
                reaching = propUnderCursor(input, scene)
                reachTime = 0
                if reaching == nil, isFaucetUnderCursor(input) {
                    state.isFaucetOn.toggle()
                    onSound("Pop")
                } else if reaching == nil, grinding <= 0, isUnderCursor(Kitchen.disposal + [0, 0.25, 0], input, within: 0.6) {
                    grinding = 5
                    onSound("disposal")
                }
            }
        }
        wasGripping = input.gripping

        var target: simd_float3
        if state.phase == .closing {
            // Sees the rack in, then lifts the door shut.
            target = railPoint
            if doorSwing < 0 {
                // Aims ahead of the door, because the hand trails whatever it chases.
                let ahead = simd_quatf(angle: max(doorSwing - 0.5, -.pi / 2), axis: [1, 0, 0])
                target = kitchen.door.position + ahead.act([0, 0, 4.4])
            }
            target -= Hand.gripOffset
        } else if isHandCaught {
            target = Kitchen.sinkFloor - Hand.gripOffset + [sin(age * 47), 0, cos(age * 39)] * 0.8
        } else if isPushing {
            target = railPoint - Hand.gripOffset
        } else if let held {
            target = carryPosition(held, input, wrist) - wrist.act(held.offset)
        } else if isOnCat, let cat {
            // High enough to dangle it over the counter.
            target = (cat.mood == .held ? cursorPoint(input, atHeight: Kitchen.counterTop) + [0, 2.6, 0] : cat.scruff) - Hand.gripOffset
        } else if let reaching {
            target = reaching.item.entity.convert(position: reaching.grip, to: nil) - Hand.gripOffset
        } else {
            target = cursorHit(input, scene).point - Hand.gripOffset + [0, 1, 0]
        }
        target = simd_clamp(target, [-13, 0.3, -10], [12, 10, 6])
        hand.drive(to: target, orientation: wrist, gripping: input.gripping, isCarrying: held != nil || cat?.mood == .held, dt: dt)

        reachTime += dt
        carryCat()
        let isTap = reaching?.item === radio && reachTime < Self.tapTime
        if let reaching, !isTap {
            let point = reaching.item.entity.convert(position: reaching.grip, to: nil)
            if distance(point, hand.gripPoint) < 0.35 {
                grab(reaching.item, at: reaching.grip)
            }
        }
        pullHeldDish(dt)
    }

    private func clickRadio() {
        if state.isRadioDead {
            mournRadio()
            return
        }
        onSound("Pop")
        onRadioClick()
    }

    func mournRadio() {
        say("The radio is dead. Enjoy the quiet.")
    }

    private func killRadio(isCatsFault: Bool = false) {
        state.isRadioDead = true
        commit(.killedRadio, isCatsFault: isCatsFault)
    }

    private func commit(_ deed: Deed, isCatsFault: Bool) {
        if isCatsFault, !deeds.contains(deed) {
            catsDeeds.insert(deed)
        }
        deeds.insert(deed)
    }

    private var railPoint: simd_float3 {
        kitchen.rack.convert(position: [pushX, 0.65, level.rackSize.z / 2], to: nil)
    }

    /// The rack's front edge, unless something is in the way.
    private func isRailUnderCursor(_ input: Input, _ scene: Scene) -> Bool {
        let rail = railPoint
        let spot = cursorPoint(input, atHeight: rail.y)
        guard abs(spot.x - Kitchen.rackHome.x) < level.rackSize.x / 2 + 0.3, abs(spot.z - rail.z) < 0.5 else {
            return false
        }
        let hit = cursorHit(input, scene).entity
        return !(items + junk as [Prop]).contains { $0.entity === hit }
    }

    /// Where the cursor's ray meets a level plane.
    private func cursorPoint(_ input: Input, atHeight y: Float) -> simd_float3 {
        guard input.rayDirection.y < -0.01 else {
            return Hand.start
        }
        return input.rayOrigin + input.rayDirection * ((y - input.rayOrigin.y) / input.rayDirection.y)
    }

    private func cursorHit(_ input: Input, _ scene: Scene) -> (point: simd_float3, entity: Entity?) {
        let hit = scene.raycast(origin: input.rayOrigin, direction: input.rayDirection, query: .nearest, mask: [.solid, .dish, .clutter]).first
        return (hit?.position ?? cursorPoint(input, atHeight: Kitchen.sinkFloor.y), hit?.entity)
    }

    /// The thing being pointed at, or failing that one the cursor only just missed.
    private func propUnderCursor(_ input: Input, _ scene: Scene) -> (item: Prop, grip: simd_float3)? {
        let hit = cursorHit(input, scene)
        let options = (items + junk as [Prop]).map { item -> (item: Prop, grip: simd_float3, miss: Float) in
            let local = item.entity.convert(position: hit.point, from: nil)
            let box = item.entity.visualBounds(relativeTo: item.entity)
            let nearest = simd_clamp(local, box.min, box.max)
            return (item, nearest, item.entity === hit.entity ? -1 : distance(local, nearest))
        }
        guard let best = options.min(by: { $0.miss < $1.miss }), best.miss < 0.5 else {
            return nil
        }
        return (best.item, best.grip)
    }

    /// Centers the dish on the cursor, lifting it over the rack and any dish along the way.
    private func carryPosition(_ held: Hold, _ input: Input, _ wrist: simd_quatf) -> simd_float3 {
        let now = held.item.entity.position
        let shape = held.item.bounds(wrist * held.twist)
        var center = cursorPoint(input, atHeight: Kitchen.counterTop)
        if center.z > Kitchen.counterEdge {
            // In front of the counter the cursor means the rack below, kept clear of the overhang.
            center = cursorPoint(input, atHeight: Kitchen.rackHome.y + 0.6)
            center.z = max(center.z, Kitchen.counterEdge + 0.05 - shape.min.z)
        }
        center = simd_clamp(center, [-12.5, 0, -9.5], [11.5, 9, 5])
        // The box this dish sweeps through on its way there.
        let low = simd_min(now, center) + shape.min
        let high = simd_max(now, center) + shape.max

        let halfWidth = level.rackSize.x / 2
        // With no tines or rack walls in the way, hang low enough to set the dish down gently.
        let isOverOpenRack = low.x > Kitchen.rackHome.x - halfWidth && high.x < Kitchen.rackHome.x + halfWidth
            && low.z > Kitchen.rackHome.z + Kitchen.tineEdge(level) && high.z < Kitchen.rackHome.z + level.rackSize.z / 2
        let clearance: Float = isOverOpenRack ? 0.1 : 1.05
        var surface = [now.x, center.x].map { (x: Float) -> Float in
            // Follows the rack's sag.
            let local = simd_clamp(x - Kitchen.rackHome.x, -halfWidth, halfWidth)
            return kitchen.rack.convert(position: [local, clearance, 0], to: nil).y
        }.max() ?? 0
        if low.z < Kitchen.counterEdge {
            surface = max(surface, Kitchen.counterTop)
        }
        let loadedJunk = junk.filter { isInRack($0) }
        for other in items + loadedJunk as [Prop] where other !== held.item {
            var bounds = other.bounds(other.entity.orientation)
            bounds.min += other.entity.position
            bounds.max += other.entity.position
            // A slight overlap is a neighbor to squeeze past, not something to climb over.
            let squeeze = simd_min(bounds.max - bounds.min, shape.max - shape.min) / 4
            let overlap = simd_min(high, bounds.max) - simd_max(low, bounds.min)
            if overlap.x > squeeze.x, overlap.z > squeeze.z {
                surface = max(surface, bounds.max.y)
            }
        }
        center.y = surface + 0.3 - shape.min.y
        // Up first, then across.
        if center.y - now.y > 0.25 {
            center.x = now.x
            center.z = now.z
        }
        return center
    }

    private func aimMarker(_ scene: Scene) {
        let from = hand.gripPoint
        let hit = scene.raycast(from: from, to: [from.x, -1, from.z], query: .all, mask: [.solid, .dish])
            .filter { $0.entity !== held?.item.entity }
            .max { $0.position.y < $1.position.y }
        hand.marker.position = [from.x, (hit?.position.y ?? 0) + 0.05, from.z]
    }

    private func grab(_ item: Prop, at grip: simd_float3) {
        // Lines the dish up with the rack, since a crooked pan fits no slot and no key turns it.
        let side = item.entity.orientation.act([1, 0, 0])
        let yaw = atan2(-side.z, side.x)
        let quarter = Float.pi / 2
        let isLevel = abs(side.y) < 0.7
        let square = simd_quatf(angle: isLevel ? (yaw / quarter).rounded() * quarter - yaw : 0, axis: [0, 1, 0])

        let unturn = hand.palm.orientation.inverse
        held = Hold(
            item: item,
            offset: unturn.act(square.act(item.entity.position - hand.palm.position)),
            twist: unturn * square * item.entity.orientation,
            grip: grip
        )
        reaching = nil
        item.floorTime = nil
        (item as? Junk)?.isCatsFault = false
        onSound("Pop")
    }

    private func release() {
        guard let held else {
            return
        }
        // Dishes mostly drop where you point instead of flying off with the swing. Clutter is for throwing.
        let follow: Float = held.item is Item ? 0.25 : 0.6
        if let motion = held.item.entity.physicsMotion {
            held.item.entity.physicsMotion = PhysicsMotionComponent(
                linearVelocity: motion.linearVelocity * follow, angularVelocity: motion.angularVelocity * follow
            )
        }
        self.held = nil
        roll = 0
        pitch = 0
    }

    /// A soft spring rather than a joint: dishes lag, wobble, and droop from the grip point.
    private func pullHeldDish(_ dt: Float) {
        guard let held, let motion = held.item.entity.physicsMotion else {
            return
        }
        let (pose, palm) = (held.item.entity, hand.palm)
        let reach = palm.position + palm.orientation.act(held.offset) - pose.position
        // Wet dishes can't take a fast swing.
        guard length(reach) < (state.isBursting ? 0.9 : 1.8) else {
            release()
            say("It slipped!")
            return
        }
        let turn = rotationVector(from: pose.orientation, to: palm.orientation * held.twist)
        let droop = cross(pose.orientation.act(-held.grip), [0, -1, 0]) * 14
        held.item.entity.physicsMotion = PhysicsMotionComponent(
            linearVelocity: motion.linearVelocity + (reach * 160 - motion.linearVelocity * 11) * dt,
            angularVelocity: motion.angularVelocity + (turn * 110 + droop - motion.angularVelocity * 10) * dt
        )
    }

    // MARK: Things going wrong

    /// Headed for the floor, clutter stops being an obstacle.
    private func dropClutter() {
        let dropped = junk.filter { $0.entity.position.y < Kitchen.sinkFloor.y - 0.3 && held?.item !== $0 && !isInRack($0) }
        for item in dropped {
            item.entity.collision?.filter = .init(group: .shard, mask: .solid)
            item.wasHit = false
            falling.append(item)
            temporary.append((item.entity, age + 5))
            if reaching?.item === item {
                reaching = nil
            }
        }
        junk.removeAll { item in dropped.contains { $0 === item } }

        let landed = falling.filter { $0.wasHit && distance(velocity(of: $0), $0.lastVelocity) > 3 }
        for item in landed {
            say(item.kind.epitaph)
            if item.kind == .plant {
                deeds.insert(.smashedPlant)
            } else if item === radio {
                killRadio(isCatsFault: item.isCatsFault)
            }
            if let color = item.kind.debris {
                item.entity.removeFromParent()
                scatterDebris(at: item.entity.position, material(color, roughness: 0.5))
                onSound(item.kind == .cereal ? "thud" : "plate-break")
                onSound("gasp")
            } else {
                onSound("thud")
            }
        }
        falling.removeAll { item in item.entity.parent == nil || landed.contains { $0 === item } }
    }

    private func note(_ a: Entity, _ b: Entity) {
        for (entity, other) in [(a, b), (b, a)] {
            guard let item = (items + junk + falling as [Prop]).first(where: { $0.entity === entity }) else {
                continue
            }
            item.wasHit = true
            if (other as? ModelEntity)?.collision?.filter.group == .floor, item.floorTime == nil {
                item.floorTime = 0
            }
        }
    }

    private func handleImpacts(_ dt: Float) {
        for item in items {
            // Measured directly, so the limits are plain speeds whatever the dish weighs.
            let speed = item.wasHit ? distance(velocity(of: item), item.lastVelocity) : 0
            item.wasHit = false
            // The opening pile-up is free.
            let hardness: Float = item.floorTime == nil ? 1 : 0.75
            if age > 3, !isInSink(item), let limit = item.kind.breakingSpeed, speed > limit * hardness {
                shatter(item)
                continue
            }
            let p = item.entity.position
            if p.y < -1 || abs(p.x) > 14 || abs(p.z) > 11 {
                item.floorTime = 2
            }
            guard let time = item.floorTime, held?.item !== item else {
                continue
            }
            item.floorTime = time + dt
            if time > 1 {
                returnToSink(item)
            }
        }
    }

    /// Water cushions the pile, which can shift long after the round starts.
    private func isInSink(_ item: Prop) -> Bool {
        let offset = abs(item.entity.position - Kitchen.sinkFloor)
        return offset.x < Kitchen.sinkSize.x / 2 && offset.z < Kitchen.sinkSize.y / 2 && offset.y < 1.6
    }

    private func returnToSink(_ item: Item) {
        item.floorTime = nil
        place(item, slot: Int.random(in: 0..<8), height: 1.5)
        item.entity.physicsMotion = PhysicsMotionComponent()
        item.entity.resetPhysicsTransform()
        if leftOut.contains(where: { $0 === item }) {
            return
        }
        state.penalty += Penalty.dropped
        say("Five-second rule! +\(Int(Penalty.dropped))s")
    }

    /// The rack and door move through anything below the counter.
    private func rescueLeftOut() {
        for item in leftOut where item.entity.position.y < Kitchen.sinkFloor.y - 0.3 {
            returnToSink(item)
        }
    }

    private func shatter(_ item: Item) {
        if held?.item === item {
            release()
        }
        let center = item.entity.position
        item.entity.removeFromParent()
        items.removeAll { $0 === item }
        if reaching?.item === item {
            reaching = nil
        }
        broken += 1
        if broken > 2 {
            deeds.insert(.brokeLots)
        }
        state.penalty += Penalty.broken
        say("You broke the \(item.kind.rawValue)! +\(Int(Penalty.broken))s")
        onSound(item.kind == .glass ? "glass-break" : "plate-break")
        onSound("gasp")

        scatterDebris(at: center, item.kind.look)
    }

    private func scatterDebris(at center: simd_float3, _ look: PhysicallyBasedMaterial) {
        for _ in 0..<12 {
            let size = simd_float3.random(in: 0.08...0.35)
            let extents: simd_float3 = [size.x, 0.06, size.z]
            let shard = ModelEntity(mesh: .generateBox(size: extents), materials: [look])
            shard.position = center + simd_float3.random(in: -0.4...0.4)
            let shape = ShapeResource.generateBox(size: extents)
            shard.collision = CollisionComponent(shapes: [shape], filter: .init(group: .shard, mask: .solid))
            shard.physicsBody = PhysicsBodyComponent(shapes: [shape], mass: 0.05, mode: .dynamic)
            shard.physicsMotion = PhysicsMotionComponent(
                linearVelocity: simd_float3.random(in: -4...4) + [0, 4, 0],
                angularVelocity: simd_float3.random(in: -9...9)
            )
            kitchen.root.addChild(shard)
            temporary.append((shard, age + 4))
        }
        show(Effects.dust(), at: center, for: 2)
    }

    private func show(_ effect: Entity, at position: simd_float3, for seconds: Float) {
        effect.position = position
        effect.components.set(Unreflected())
        kitchen.root.addChild(effect)
        temporary.append((effect, age + seconds))
    }

    // MARK: Plumbing

    private func leak(_ dt: Float) {
        untilLeak -= dt
        guard untilLeak <= 0 else {
            return
        }
        if level.leak == .drip {
            if puddle == nil {
                say("Is the sink leaking?")
            }
            growPuddle(dt * 0.08)
            untilDrip -= dt
            if untilDrip <= 0 {
                untilDrip = 2.5
                onSound("drip")
            }
        } else if spray == nil, untilSlam > 4, joltTime >= 0.4 {
            // One crisis at a time: this waits until the door isn't about to slam.
            untilLeak = .infinity
            let water = Effects.spray()
            water.position = Kitchen.faucet + [0, 1.5, 0.3]
            water.components.set(Unreflected())
            kitchen.root.addChild(water)
            spray = water
            state.isBursting = true
            say("The faucet burst! Click it to shut it off!", for: 5)
        }
    }

    private func stopBurst() {
        spray?.removeFromParent()
        spray = nil
        state.isBursting = false
    }

    private func isFaucetUnderCursor(_ input: Input) -> Bool {
        isUnderCursor(Kitchen.faucet + [0, 1, 0.4], input, within: 1.4)
    }

    private func isUnderCursor(_ spot: simd_float3, _ input: Input, within radius: Float) -> Bool {
        length(cross(input.rayDirection, spot - input.rayOrigin)) < radius
    }

    private func char(_ item: Junk) {
        coat(item, NSColor(white: 0.03, alpha: 1))
    }

    private func coat(_ item: Junk, _ color: NSColor) {
        for part in item.entity.children.compactMap({ $0 as? ModelEntity }) {
            part.model?.materials = [material(color, roughness: 0.95)]
        }
    }

    /// Drags whatever is in the sink to the drain and chews it up, a bite at a time.
    private func runDisposal(_ dt: Float) {
        guard grinding > 0 else {
            return
        }
        grinding -= dt
        untilBite -= dt
        waterDepth -= dt * 0.3
        // It only chews on one thing at a time.
        if isHandCaught {
            chewHand(dt)
            return
        }
        for prop in items + junk as [Prop] where isInSink(prop) && held?.item !== prop {
            var pull = Kitchen.sinkFloor - prop.entity.position
            pull.y = 0
            let distance = length(pull)
            if distance > 0.1, distance < 2.4 {
                prop.entity.physicsMotion?.linearVelocity += normalize(pull) * 30 * dt
            }
            guard distance < 0.75, untilBite <= 0 else {
                continue
            }
            untilBite = 0.8
            if let item = prop as? Item, item.kind.breakingSpeed != nil {
                shatter(item)
                say("The disposal ate the \(item.kind.rawValue)! +\(Int(Penalty.broken))s")
                deeds.insert(.fedDisposal)
            } else if let item = prop as? Junk, !item.kind.isMetal {
                junk.removeAll { $0 === item }
                item.entity.removeFromParent()
                scatterDebris(at: item.entity.position, material(item.kind.debris ?? .white, roughness: 0.5))
                say(item.kind == .fruit ? "Smoothie." : "The disposal ate the \(item.kind.name).")
                onSound("thud")
                deeds.insert(.fedDisposal)
            } else {
                // Too tough to eat, so it gets spat back.
                prop.entity.physicsMotion?.linearVelocity = [.random(in: -2...2), 5, .random(in: -1...1)]
                onSound("thud")
            }
            // The lists just changed.
            break
        }
    }

    private func chewHand(_ dt: Float) {
        caught -= dt
        if isHandCaught {
            if untilBite <= 0 {
                untilBite = 0.4
                onSound("thud")
            }
            let shake: simd_float3 = [sin(age * 31), sin(age * 37), 0]
            kitchen.camera.position = Kitchen.cameraPosition + shake * 0.08
            return
        }
        kitchen.camera.position = Kitchen.cameraPosition
        hand.isBandaged = true
        state.penalty += Penalty.caught
        deeds.insert(.caughtHand)
        say("It's called a DISPOSAL. +\(Int(Penalty.caught))s", for: 4)
        onSound("Pop")
    }

    // MARK: The cat

    private func carryCat() {
        guard isOnCat, let cat else {
            return
        }
        if cat.mood != .held, cat.isCatchable, reachTime > Self.tapTime, distance(cat.scruff, hand.gripPoint) < 0.6 {
            victim = nil
            cat.become(.held)
            say("The cat did not agree to this.")
            onSound("meow")
        }
        if cat.mood == .held {
            cat.dangle(from: hand.gripPoint, isLeftHand: hand.look.isLeft)
        }
    }

    private func letGoOfCat() {
        guard isOnCat else {
            return
        }
        isOnCat = false
        guard let cat, cat.isCatchable else {
            return
        }
        guard cat.mood == .held else {
            say("Shoo!")
            shooCat()
            return
        }
        let spot = cat.scruff
        let offset = spot - Kitchen.sinkFloor
        let room = Kitchen.sinkSize / 2
        if abs(offset.x) < room.x, abs(offset.z) < room.y {
            // Clear of the sides.
            let edge = room - 0.9
            cat.landing = Kitchen.sinkFloor + [simd_clamp(offset.x, -edge.x, edge.x), 0, simd_clamp(offset.z, -edge.y, edge.y)]
        } else if spot.z < Kitchen.counterEdge {
            cat.landing = [spot.x, Kitchen.counterTop, max(spot.z, -9)]
        } else {
            cat.landing = Self.catDoor
        }
        cat.become(.landing)
    }

    private func soak(_ cat: Cat) {
        show(Effects.spray(), at: cat.entity.position + [0, 0.5, 0], for: 0.6)
        deeds.insert(.soakedCat)
        say("What is WRONG with you?", for: 4)
        onSound("drip")
        onSound("gasp")
    }

    /// On the floor beside the open rack, clear of its side.
    private static let catDoor: simd_float3 = [8.5, 0, 2.5]

    private func shooCat() {
        victim = nil
        cat?.become(.leaving)
        onSound("meow")
    }

    private func updateCat(_ dt: Float) {
        guard let cat else {
            untilCat -= dt
            if untilCat <= 0, state.phase == .playing {
                untilCat = .infinity
                let visitor = Cat(at: [15, Kitchen.counterTop, -6.5])
                kitchen.root.addChild(visitor.entity)
                cat = visitor
                say("Whose cat is that?")
                onSound("meow")
            }
            return
        }
        cat.idle(dt)
        if state.phase != .playing, cat.mood != .leaving {
            cat.become(.leaving)
        }
        let seat = Kitchen.rackHome + [0, 0, 1.2]

        switch cat.mood {
        case .prowling:
            if victim == nil || !isOnCounter(victim) {
                // Only things it can reach without crossing the sink.
                victim = cat.grudges > 0 ? junk.filter { isOnCounter($0) && $0.entity.position.x > 0 }.randomElement() : nil
            }
            if let victim {
                let spot = victim.entity.position
                if cat.move(to: [spot.x, Kitchen.counterTop, max(spot.z - 1.9, -9.6)], dt) {
                    cat.become(.swatting)
                }
            } else if cat.move(to: [seat.x, Kitchen.counterTop, -3.8], dt) {
                cat.become(cat.isShameless ? .showingOff : .jumpingIn)
            }
        case .showingOff:
            cat.showOff(dt)
            if cat.moodTime > 2.5 {
                say("The cat wanted you to see that.")
                cat.become(.jumpingIn)
            }
        case .swatting:
            // Including whatever its victim bumps into.
            for item in junk where isOnCounter(item) && length(velocity(of: item)) > 0.5 {
                item.isCatsFault = true
            }
            guard let target = victim, isOnCounter(target), cat.moodTime < 4 else {
                victim = nil
                cat.grudges -= 1
                deeds.insert(.blamedCat)
                cat.become(.prowling)
                return
            }
            let spot = target.entity.position
            _ = cat.move(to: [spot.x, Kitchen.counterTop, min(spot.z - 1.5, Kitchen.counterEdge - 1)], dt, speed: 3)
            target.entity.physicsMotion?.linearVelocity = [0, velocity(of: target).y, 3]
        case .jumpingIn:
            // On top of whatever is already loaded there.
            let top = (items + junk as [Prop]).filter { level.contains($0.entity.position - Kitchen.rackHome) && distance($0.entity.position, seat) < 2.2 }
                .map { $0.entity.position.y + $0.bounds($0.entity.orientation).max.y }.max() ?? seat.y
            if cat.move(to: [seat.x, max(top, seat.y) - 0.45, seat.z], dt) {
                cat.become(.napping)
                say("The cat is in the dishwasher.")
            }
        case .napping:
            if cat.moodTime > 14 {
                state.earned.insert(.notMyCat)
                shooCat()
            }
        case .held:
            break
        case .landing:
            if cat.move(to: cat.landing, dt) {
                if cat.landing.y == Kitchen.sinkFloor.y {
                    soak(cat)
                } else {
                    say("The cat has had enough of you.")
                }
                shooCat()
            }
        case .leaving:
            let isUpHigh = cat.entity.position.y > 3
            // Down from the rack first, clear of its side, then off along the floor.
            let exit: simd_float3 = isUpHigh || cat.entity.position.x > 8.4 ? [19, isUpHigh ? Kitchen.counterTop : 0, cat.entity.position.z] : Self.catDoor
            if cat.move(to: exit, dt, speed: 7), exit.x > 18 {
                cat.entity.removeFromParent()
                self.cat = nil
            }
        }
    }

    private func isOnCounter(_ item: Junk?) -> Bool {
        guard let item, item !== held?.item, junk.contains(where: { $0 === item }) else {
            return false
        }
        return item.entity.position.y > Kitchen.counterTop && !isInSink(item)
    }

    /// Fills the sink while anything runs, spills once it's full, and drains when it stops.
    private func runWater(_ dt: Float) {
        let isRunning = state.isFaucetOn || state.isBursting
        let change = isRunning ? dt * (state.isBursting ? 0.12 : 0.07) : -dt * 0.15
        waterDepth = simd_clamp(waterDepth + change, Kitchen.shallow, Kitchen.brimming)
        kitchen.setWater(depth: waterDepth, isRunning: state.isFaucetOn)

        if isRunning, waterDepth == Kitchen.brimming {
            if overflow == nil {
                let spill = Kitchen.makeOverflow()
                spill.components.set(Unreflected())
                kitchen.root.addChild(spill)
                overflow = spill
                say("The sink is overflowing!")
                deeds.insert(.flooded)
            }
            growPuddle(dt * 0.4)
            damageFloor(dt)
        } else {
            overflow?.removeFromParent()
            overflow = nil
        }
        skateOnPuddle()
        floatDishes(dt)
    }

    private func damageFloor(_ dt: Float) {
        let before = floodTime
        floodTime += dt
        if before < Collapse.soft, floodTime >= Collapse.soft {
            say("The floor feels soft.", for: 5)
            onSound("scratch")
        }
        if before < Collapse.cracking, floodTime >= Collapse.cracking {
            say("The floor is cracking! Turn the water off!", for: 5)
            onSound("scratch")
            onSound("thud")
        }
        if floodTime >= Collapse.givingWay {
            giveWay()
        } else if floodTime >= Collapse.cracking {
            collapse.crack(floodTime / Collapse.givingWay)
        }
    }

    private func giveWay() {
        release()
        reaching = nil
        isPushing = false
        isOnCat = false
        caught = 0
        hand.marker.isEnabled = false
        puddle?.removeFromParent()
        puddle = nil
        var loose: [Entity] = (items + junk as [Prop]).map(\.entity)
        let debris = temporary.filter { $0.entity.components[PhysicsBodyComponent.self]?.mode == .dynamic }
        loose += debris.map(\.entity)
        temporary.removeAll { scrap in debris.contains { $0.entity === scrap.entity } }
        // Out of play, so nothing breaks, bounces back or costs anything on the way down.
        items = []
        junk = []
        falling = []
        collapse.giveWay(kitchen, loose)
        for z: Float in [-1.5, 0.5, 2.5] {
            show(Effects.steam(width: Collapse.reach.x * 1.8), at: [Collapse.center.x, 0, z], for: 5)
        }
        for _ in 0..<8 {
            show(Effects.dust(), at: Collapse.center + [.random(in: -6...6), 0.3, .random(in: -2...2)], for: 2)
        }
        for sound in ["thud", "plate-break", "glass-break"] {
            onSound(sound)
        }
        // The radio goes down with everything else.
        state.isRadioDead = true
        state.isLost = true
        deeds.insert(.collapsed)
        state.results = ["Dishes: Downstairs", "Rack: Also downstairs", "Security deposit: Gone"]
        say("There goes the floor.", for: 4)
        enter(.collapsing)
    }

    private func floatDishes(_ dt: Float) {
        guard waterDepth > Kitchen.shallow + 0.05 else {
            return
        }
        let surface = Kitchen.sinkFloor.y + waterDepth
        // Pots and pans sink.
        let buoyant = items.filter { $0.kind.mass < 1 } + junk.filter { $0.kind == .fruit } as [Prop]
        for item in buoyant where isInSink(item) && held?.item !== item {
            let depth = surface - item.entity.position.y
            if depth > 0 {
                let velocity = velocity(of: item)
                item.entity.physicsMotion?.linearVelocity = velocity + (simd_float3(0, 20 + depth * 12, 0) - velocity * 3) * dt
            }
        }
    }

    private func isInWater(_ item: Junk) -> Bool {
        let bottom = item.entity.position.y + item.bounds(item.entity.orientation).min.y
        return held?.item !== item && isInSink(item) && bottom < Kitchen.sinkFloor.y + waterDepth
    }

    /// Doesn't clean anything, or nobody would need the dishwasher.
    private func soapSink() {
        guard suds == nil, let soap = junk.first(where: { $0.kind == .soap && isInWater($0) }) else {
            return
        }
        let foam = Foam(inSinkFrom: soap.entity.position)
        kitchen.root.addChild(foam.entity)
        suds = foam
        commit(.soapedSink, isCatsFault: soap.isCatsFault)
        onSound("drip")
        say("Suds! Now you could just wash them by hand.", for: 4)
    }

    private func fryToasters() {
        for item in junk where (item.kind == .toaster || item.kind == .radio) && !item.isFried && isInWater(item) {
            item.isFried = true
            if item === radio {
                let wasPlaying = isRadioOn && !state.isRadioDead
                killRadio(isCatsFault: item.isCatsFault)
                if !wasPlaying {
                    continue
                }
            }
            char(item)
            show(Effects.sparks(), at: item.entity.position + [0, 0.5, 0], for: 3)
            release()
            for dish in items where isInSink(dish) {
                let kick = simd_float3(.random(in: -1.5...1.5), .random(in: 4...7), .random(in: -1...1))
                dish.entity.physicsMotion?.linearVelocity = kick
            }
            darkTime = 2.5
            if item !== radio {
                commit(.zapped, isCatsFault: item.isCatsFault)
            }
            onSound("zap")
            onSound("gasp")
            say("ZAP! There goes the breaker.")
        }
    }

    private func growPuddle(_ growth: Float) {
        if puddle == nil {
            var water = material(NSColor(red: 0.2, green: 0.22, blue: 0.22, alpha: 1), roughness: 0.04, opacity: 0.35)
            water.clearcoat = 1.0
            let pool = ModelEntity(mesh: puddleMesh(), materials: [water])
            pool.position = Kitchen.puddle + [0, 0.012, 0]
            pool.scale = [0.2, 1, 0.16]
            pool.components.set(Unreflected())
            pool.components.set(DynamicLightShadowComponent(castsShadow: false))
            kitchen.root.addChild(pool)
            puddle = pool
        }
        guard let puddle else {
            return
        }
        let radius = min(puddle.scale.x + growth, 2.8)
        puddle.scale = [radius, 1, radius * 0.8]
    }

    private func skateOnPuddle() {
        guard let puddle else {
            return
        }
        for item in items where item.floorTime != nil && held?.item !== item {
            let offset = (item.entity.position - puddle.position) / puddle.scale
            let velocity = velocity(of: item)
            let across = simd_float3(velocity.x, 0, velocity.z)
            if length(simd_float2(offset.x, offset.z)) < 1, item.entity.position.y < 1.5, length(across) > 0.2 {
                // Wet floor: whatever lands here skates off the way it was going.
                item.entity.physicsMotion?.linearVelocity = normalize(across) * max(length(across), 6) + [0, velocity.y, 0]
            }
        }
    }

    // MARK: Rack and door

    private func setRack(open: Float) {
        let z = Kitchen.rackHome.z - (1 - simd_smoothstep(0, 1, open)) * Kitchen.rackTravel
        // Carries on from wherever the shove left it.
        kitchen.rack.position.z = state.phase == .closing ? min(z, kitchen.rack.position.z) : z
        // The door waits for the rack to get out of its way.
        doorSwing = -.pi / 2 * (1 - simd_smoothstep(0, 0.4, open))
    }

    private func attackWithDoor(_ dt: Float) {
        let before = untilSlam
        untilSlam -= dt
        if before > 1.5, untilSlam <= 1.5 {
            say("The door is creaking...", for: 1.5)
        }
        if untilSlam <= 0 {
            untilSlam = level.slamInterval ?? .infinity
            if held != nil, hand.palm.position.x > Kitchen.rackHome.x - level.rackSize.x / 2 {
                release()
            }
            say("SLAM!", for: 1)
            if cat?.mood == .napping {
                shooCat()
            }
            isPushing = false
            jolt(strength: 2.5)
        }
        joltTime += dt
        let bump = joltTime < 0.4 ? sin(joltTime / 0.4 * .pi) : 0
        let z = Kitchen.rackHome.z - max(bump, push) * 0.3
        // Moving the rack wakes everything in it, so only when it has somewhere to go.
        if kitchen.rack.position.z != z {
            kitchen.rack.position.z = z
        }
        doorSwing = -bump * 0.12
    }

    /// The rack only gives a little until the hand has pushed far enough to make it a shove.
    private func pushRack(_ input: Input, _ dt: Float) {
        var goal: Float = 0
        if isPushing, distance(hand.gripPoint, railPoint) < 0.8 {
            goal = simd_clamp(pushStart - cursorPoint(input, atHeight: railPoint.y).z, 0, 1)
        }
        push = push < goal ? min(push + dt * 4, goal) : max(push - dt * 4, goal)
        if push == 1 {
            isPushing = false
            shoveRack()
        }
    }

    private func jolt(strength: Float) {
        joltTime = 0
        onSound("Basso")
        for item in items where level.contains(inRack(item)) {
            let kick = simd_float3(.random(in: -0.5...0.5), 1, .random(in: -0.5...0.5)) * strength
            item.entity.applyLinearImpulse((kick - velocity(of: item)) * item.kind.mass, relativeTo: nil)
        }
    }

    private func inRack(_ item: Item) -> Dish {
        let rack = kitchen.rack
        return Dish(
            item.kind,
            at: rack.convert(position: item.entity.position, from: nil),
            orientation: rack.orientation.inverse * item.entity.orientation
        )
    }

    private func isInRack(_ item: Junk) -> Bool {
        level.contains(kitchen.rack.convert(position: item.entity.position, from: nil))
    }

    /// Clutter is judged by the door like anything else.
    private func sticksOut(_ item: Junk) -> Bool {
        let rack = kitchen.rack
        let center = rack.convert(position: item.entity.position, from: nil)
        let (low, high) = item.bounds(rack.orientation.inverse * item.entity.orientation)
        return !level.doorClears(low + center, high + center)
    }

    private func washClutter() {
        for item in washed {
            switch item.kind {
            case .toaster:
                char(item)
                deeds.insert(.washedToaster)
            case .radio:
                killRadio()
            case .plant:
                deeds.insert(.washedPlant)
            case .towels:
                item.entity.isEnabled = false
                deeds.insert(.washedJunk)
            case .soap:
                let suds = Foam(from: [Kitchen.rackHome.x, 0, -3])
                kitchen.root.addChild(suds.entity)
                foam = suds
                deeds.insert(.foamed)
            case .pan:
                coat(item, NSColor(red: 0.38, green: 0.15, blue: 0.05, alpha: 1))
                state.penalty += Penalty.ruined
                deeds.insert(.washedPan)
            case .cereal, .canister, .fruit:
                deeds.insert(.washedJunk)
            }
        }
    }

    private func shoveRack() {
        if cat?.mood == .napping || cat?.mood == .jumpingIn {
            say("Not with the cat in there! Click to shoo it.")
            return
        }
        let loaded = items.filter { level.contains(inRack($0)) }
        guard items.isEmpty || !loaded.isEmpty else {
            say("No dishes in the rack. Nothing to wash!")
            return
        }
        guard mayLeave(items.count - loaded.count) else {
            return
        }
        let loadedJunk = junk.filter { isInRack($0) }
        if let culprit = loaded.first(where: { !level.doorClears(inRack($0)) })?.kind.rawValue ?? loadedJunk.first(where: sticksOut)?.kind.name {
            jolt(strength: 2)
            say("CLUNK. The \(culprit) is sticking out!")
            return
        }
        shoves += 1
        guard shoves >= level.shovesNeeded else {
            jolt(strength: 1.5)
            say("The rack is stuck. Shove it again!")
            return
        }
        washed = loadedJunk
        junk.removeAll { item in loadedJunk.contains { $0 === item } }
        leftOut = items.filter { item in !loaded.contains { $0 === item } }
        for item in loaded + loadedJunk as [Prop] {
            item.entity.physicsBody = nil
            item.entity.physicsMotion = nil
            item.entity.collision = nil
            item.entity.setParent(kitchen.rack, preservingWorldTransform: true)
        }
        state.message = ""
        stopBurst()
        state.isFaucetOn = false
        runWater(0)
        enter(.closing)
    }

    /// Warns first, and asks again whenever the number of dishes left out changes.
    private func mayLeave(_ left: Int) -> Bool {
        if left > 0, left != agreedLeft, left != warnedLeft || age > warningEnds {
            warnedLeft = left
            warningEnds = age + Self.warningTime
            let cost = Int(Penalty.leftOut)
            let warning = left == 1
                ? "1 dish still to load! Shove again to leave it, +\(cost)s"
                : "\(left) dishes still to load! Shove again to leave them, +\(cost)s each"
            say(warning, for: Self.warningTime)
            return false
        }
        agreedLeft = left
        return true
    }

    private func revealResults() {
        let loaded = items.filter { item in !leftOut.contains { $0 === item } }
        let verdicts = judge(loaded.map { Dish($0.kind, at: $0.entity.position(relativeTo: nil), orientation: $0.entity.orientation(relativeTo: nil)) })
        for (item, verdict) in zip(loaded, verdicts) {
            state.results.append("\(item.kind.rawValue.capitalized): \(verdict.rawValue)")
            if verdict == .clean {
                item.entity.findEntity(named: "gunk")?.removeFromParent()
                // Timed for when the rack is back out.
                sparkling.append(item)
                continue
            }
            state.penalty += Penalty.unclean
            if verdict == .grossWater {
                item.entity.addChild(ModelEntity(
                    mesh: .generateCylinder(height: 0.03, radius: item.kind.baseRadius * 0.95),
                    materials: [material(.grime, roughness: 0.1, opacity: 0.9)]
                ))
            }
        }
        for item in leftOut {
            state.results.append("\(item.kind.rawValue.capitalized): \(Verdict.leftOut.rawValue)")
            state.penalty += Penalty.leftOut
            deeds.insert(.leftSomeOut)
        }
        for item in washed {
            state.results.append("\(item.kind.name.prefix(1).uppercased() + item.kind.name.dropFirst()): \(item.kind.washed)")
        }
        if broken > 0 {
            state.results.append("Broken: \(broken)")
        }
    }
}
