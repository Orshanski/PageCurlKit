import CoreGraphics

/// The sheet the motion was worked out on, in points. Lengths given for it are kept as shares of it.
enum RollingLeafModel {
    static let width: CGFloat = 688
    static let height: CGFloat = 1032
}

public struct RollingLeafStyle: Equatable, Sendable {
    /// Radius of the fold, as a share of the sheet's width.
    public var bendRadius: CGFloat = 130 / RollingLeafModel.width
    /// How far down the top corner dips on its way across, as a share of the sheet's height. No sheet
    /// goes lower than `PageCurlConfiguration.deepestArc(sizePoints:isSpread:)`.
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

    /// Nil when the leaf does not roll.
    var rollingLeafStyle: RollingLeafStyle? {
        guard case .rollingLeaf(let style) = motion else { return nil }
        return style
    }

    /// The largest `RollingLeafStyle.arcDepth` the leaf can follow in a container of this size with
    /// the configuration's bend radius and eye distance; a deeper arc is played at this depth. Nil
    /// when the leaf does not roll or the size is empty.
    public func deepestArc(sizePoints: CGSize, isSpread: Bool) -> CGFloat? {
        guard let style = rollingLeafStyle, sizePoints.width > 0, sizePoints.height > 0 else { return nil }
        let stage = CurlStage.ahead(sizePoints: sizePoints, isSpread: isSpread, configuration: self)
        let sheet = RollingLeafSheet(stage: stage, style: style)
        return CGFloat(sheet.deepestArc / sheet.height)
    }
}
