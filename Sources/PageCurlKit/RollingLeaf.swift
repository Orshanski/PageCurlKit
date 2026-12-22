import CoreGraphics

public struct RollingLeafStyle: Equatable, Sendable {
    /// Radius of the fold, as a share of the sheet's width.
    public var bendRadius: CGFloat = 130 / 688
    /// How far down the top corner dips on its way across, as a share of the sheet's height.
    public var arcDepth: CGFloat = 90 / 1032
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
