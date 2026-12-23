/// How the leaf gets from one side to the other.
public enum PageCurlMotion: Equatable, Sendable {
    /// The leaf bends around a cone or a cylinder and turns about the spine.
    case cone
    /// The leaf rolls over the page: a fold runs from the outer edge to the spine.
    case rollingLeaf(RollingLeafStyle)
}

/// The only place that knows which leaves there are.
enum LeafChoice {
    static var all: [any CurlLeaf.Type] {
        [CurlTrajectory.self, RollingLeafTrajectory.self]
    }

    static func leaf(for configuration: PageCurlConfiguration) -> any CurlLeaf.Type {
        switch configuration.motion {
        case .cone: CurlTrajectory.self
        case .rollingLeaf: RollingLeafTrajectory.self
        }
    }
}
