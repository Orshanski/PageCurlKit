import CoreGraphics

/// The sheet the motion was worked out on, in points. Lengths given for it are kept as shares of it.
enum RollingLeafModel {
    static let width: CGFloat = 688
    static let height: CGFloat = 1032
}

public struct RollingLeafStyle: Equatable, Sendable {
    /// Radius of the fold, as a share of the sheet's width.
    public var bendRadius: CGFloat = 130 / RollingLeafModel.width
    /// How far down the top corner dips on its way across, as a share of the sheet's height.
    public var arcDepth: CGFloat = 90 / RollingLeafModel.height
    /// Thickness of the line along the lifted leaf's border, in points.
    public var edgeLineWidth: CGFloat = 1
    /// How dark that line is; 0 turns it off.
    public var edgeLineDarkness: CGFloat = 0.35

    public init() {}
}

extension PageCurlConfiguration {
    /// The rolling leaf with its own defaults.
    public static var rollingLeaf: PageCurlConfiguration {
        var configuration = PageCurlConfiguration()
        configuration.motion = .rollingLeaf(RollingLeafStyle())
        configuration.lampAngle = 150
        return configuration
    }
}
