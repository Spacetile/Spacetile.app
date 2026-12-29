/// How to move windows between Spaces from macOS 27.3 on, which stopped letting one app move another
/// app's window. Two ways are left: assign an app to a Space, which moves all its windows at once and
/// unseen, or have the Dock carry one window through a Space switch, which shows.
public enum SpaceMovePlan {
    public struct Window: Equatable, Sendable {
        public var id: WindowID
        public var app: Int32
        public var space: Int

        public init(id: WindowID, app: Int32, space: Int) {
            self.id = id
            self.app = app
            self.space = space
        }
    }

    public enum Step: Equatable, Sendable {
        case assign(app: Int32, windows: [WindowID], to: Int)
        case carry(WindowID, from: Int, to: Int)
    }

    /// The steps that put each window in `targets` on its Space and leave every other window where it
    /// is, with as few carries as possible. `windows` holds every window of the apps involved, since
    /// assigning an app moves them all. Assignments come first, then carries grouped by where they start.
    public static func steps(moving targets: [WindowID: Int], windows: [Window]) -> [Step] {
        var assigns: [Step] = [], carries: [(from: Int, step: Step)] = []
        let apps = Dictionary(grouping: windows, by: \.app)
        for (app, windows) in apps.sorted(by: { $0.key < $1.key }) {
            let goals = windows.map { (window: $0, goal: targets[$0.id] ?? $0.space) }
            let movers = goals.filter { $0.goal != $0.window.space }
            guard !movers.isEmpty else { continue }
            // Assigning to the Space most windows end on leaves the fewest to carry from there
            let counts = Dictionary(goals.map { ($0.goal, 1) }, uniquingKeysWith: +)
            let (gathered, count) = counts.max { ($0.value, $1.key) < ($1.value, $0.key) }!
            let assigning = goals.count - count < movers.count
            if assigning { assigns.append(.assign(app: app, windows: windows.map(\.id), to: gathered)) }
            for (window, goal) in goals {
                let from = assigning ? gathered : window.space
                if goal != from { carries.append((from, .carry(window.id, from: from, to: goal))) }
            }
        }
        return assigns + carries.enumerated().sorted { ($0.element.from, $0.offset) < ($1.element.from, $1.offset) }.map(\.element.step)
    }
}
