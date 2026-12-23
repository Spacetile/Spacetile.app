import CoreGraphics

/// Room, in points, a display keeps free along its edges for another app, such as a bar or
/// sidebar, on every Space. Taken off before padding.
public struct ReservedEdges: Codable, Equatable, Sendable {
    public enum Side: String, CaseIterable, Codable, Sendable {
        case top, right, bottom, left
    }

    public var top: Double?
    public var right: Double?
    public var bottom: Double?
    public var left: Double?

    public init(top: Double? = nil, right: Double? = nil, bottom: Double? = nil, left: Double? = nil) {
        self.top = top
        self.right = right
        self.bottom = bottom
        self.left = left
    }

    /// The side's value as config.json has it: nil when it isn't set.
    public subscript(side: Side) -> Double? {
        get {
            switch side {
            case .top: top
            case .right: right
            case .bottom: bottom
            case .left: left
            }
        }
        set {
            switch side {
            case .top: top = newValue
            case .right: right = newValue
            case .bottom: bottom = newValue
            case .left: left = newValue
            }
        }
    }

    public var isEmpty: Bool { Side.allCases.allSatisfy { (self[$0] ?? 0) <= 0 } }

    /// The narrowest width or height reservations may leave; past that they're ignored.
    public static let minimumLeft: CGFloat = 200

    /// `area`, in top-left coordinates, with the edges taken off, or nil when that would leave under
    /// `minimumLeft` across or down. Negative values count as none.
    public func reserving(from area: CGRect) -> CGRect? {
        func points(_ side: Side) -> CGFloat { CGFloat(max(self[side] ?? 0, 0)) }
        let width = area.width - points(.left) - points(.right)
        let height = area.height - points(.top) - points(.bottom)
        guard width >= Self.minimumLeft, height >= Self.minimumLeft else { return nil }
        return CGRect(x: area.minX + points(.left), y: area.minY + points(.top), width: width, height: height)
    }

    /// These edges with every side `other` sets put in their place.
    public func overridden(by other: ReservedEdges) -> ReservedEdges {
        var merged = self
        for side in Side.allCases { if let value = other[side] { merged[side] = value } }
        return merged
    }
}

extension Settings {
    /// The edges config.json reserves on `display`: its entry by signature, or else by name.
    public func reservedEdges(on display: DisplayIdentity) -> ReservedEdges {
        reserve?[display.signature] ?? reserve?[display.name] ?? ReservedEdges()
    }

    /// Saves `edges` for the display with `signature`. Empty edges remove its entry.
    public mutating func setReservedEdges(_ edges: ReservedEdges, on signature: String) {
        var all = reserve ?? [:]
        all[signature] = edges.isEmpty ? nil : edges
        reserve = all.isEmpty ? nil : all
    }
}
