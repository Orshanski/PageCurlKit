import CoreGraphics

/// Field order and types must match `LeafStage` in the shared shaders.
struct StageUniforms {
    var width: Float = 0
    var height: Float = 0
    var eyeX: Float = 0
    var eyeY: Float = 0
    var eyeDistance: Float = 0
    var direction: Float = 1
    var originX: Float = 0
    var halfWidth: Float = 0
    var isSingle: Float = 0
    var backMix: Float = 0
    var paperR: Float = 1
    var paperG: Float = 1
    var paperB: Float = 1
    /// 0 — no shadow.
    var shadowStrength: Float = 0
    /// Screen points the shadow moves per point of the leaf's height.
    var shadowShiftX: Float = 0
    var shadowShiftY: Float = 0
    var shadowSoftening: Float = 0
    var shadowMaxWidth: Float = 0
    var shadowMinimumWidth: Float = 0
    /// The softest level made for this frame.
    var shadowTopLevel: Float = 0
    /// Toward the lamp, unit length, in screen axes: y down, z toward the reader.
    var lampX: Float = 0
    var lampY: Float = 0
    var lampZ: Float = 1
    /// 0 — the leaf keeps the page's tone.
    var leafTone: Float = 0
    /// 0 — no slope into the binding: a single page, or the spine shadow is off.
    var gutterHalfWidth: Float = 0
}

/// Everything about one turn that does not depend on how the leaf moves: the sheet, the screen, the
/// eye, the paper and the light.
struct CurlStage {
    /// Half the screen for a spread, the whole screen for a single page.
    let sheetWidth: Float
    let sheetHeight: Float
    let screenHalfWidth: Float
    let isSpread: Bool
    /// +1: the leaf moves left of its edge; −1: mirrored.
    let direction: Float
    let paper: (r: Float, g: Float, b: Float)
    let backMirrorOpacity: Float
    /// The eye looks at the screen centre from this far, in screen heights.
    let eyeDistanceToHeight: Float
    let shadow: CurlShadowStyle
    let lamp: SIMD3<Float>
    let leafTone: Float
    let spineShadow: SpineShadowStyle?

    /// Only a spread turned backward curls mirrored: its leaf moves right, away from the spine.
    static func direction(isSpread: Bool, forward: Bool) -> Float {
        (isSpread && !forward) ? -1 : 1
    }

    /// The spread and the single page of one screen.
    static func ahead(sizePoints: CGSize, configuration: PageCurlConfiguration) -> [CurlStage] {
        [true, false].map { ahead(sizePoints: sizePoints, isSpread: $0, configuration: configuration) }
    }

    /// For what is worked out ahead of a turn: none of it depends on the direction or the paper.
    static func ahead(
        sizePoints: CGSize, isSpread: Bool, configuration: PageCurlConfiguration
    ) -> CurlStage {
        CurlStage(
            sizePoints: sizePoints, isSpread: isSpread, forward: true,
            paper: (1, 1, 1), configuration: configuration
        )
    }

    init(
        sizePoints: CGSize, isSpread: Bool, forward: Bool,
        paper: (r: Float, g: Float, b: Float), configuration: PageCurlConfiguration
    ) {
        sheetWidth = isSpread ? Float(sizePoints.width / 2) : Float(sizePoints.width)
        sheetHeight = Float(sizePoints.height)
        screenHalfWidth = Float(sizePoints.width / 2)
        self.isSpread = isSpread
        direction = Self.direction(isSpread: isSpread, forward: forward)
        self.paper = paper
        backMirrorOpacity = Float(configuration.backMirrorOpacity)
        eyeDistanceToHeight = Float(configuration.eyeDistance)
        shadow = configuration.shadow
        lamp = PageLight.lamp(configuration)
        leafTone = Float(configuration.leafTone)
        spineShadow = configuration.spineShadow
    }

    /// In screen points; z is the distance from the screen.
    var eye: SIMD3<Float> {
        // A lifted leaf is never farther from the screen than its width, so the eye stays beyond that.
        SIMD3(screenHalfWidth, sheetHeight / 2, max(sheetHeight * eyeDistanceToHeight, sheetWidth * 1.5))
    }

    /// Screen x of the leaf's axis: the spine of a spread, the left edge of a single page.
    var originX: Float {
        isSpread ? screenHalfWidth : 0
    }

    /// `rise` is how high the leaf stands, in points. Without the silhouette's textures there is
    /// nothing to draw the shadow from.
    func uniforms(rise: Float, hasSilhouette: Bool) -> StageUniforms {
        var u = StageUniforms()
        u.width = sheetWidth
        u.height = sheetHeight
        u.eyeX = eye.x
        u.eyeY = eye.y
        u.eyeDistance = eye.z
        u.direction = direction
        u.originX = originX
        u.halfWidth = screenHalfWidth
        u.isSingle = isSpread ? 0 : 1
        u.backMix = backMirrorOpacity
        u.paperR = paper.r
        u.paperG = paper.g
        u.paperB = paper.b
        u.lampX = lamp.x
        u.lampY = lamp.y
        u.lampZ = lamp.z
        u.leafTone = leafTone
        if isSpread, let spineShadow {
            u.gutterHalfWidth = Float(spineShadow.width) / 2
        }
        if hasSilhouette, let levels = shadow.levels {
            // The whole shadow fades as the leaf comes down flat at either end of the turn, so no
            // line is left along its edge; while the leaf is up, it is full even at the spine.
            let t = min(max(rise / 60, 0), 1)
            u.shadowStrength = Float(shadow.strength) * t * t * (3 - 2 * t)
            // The shadow falls away from the lamp, farther the lower the lamp stands.
            u.shadowShiftX = -lamp.x / lamp.z
            u.shadowShiftY = -lamp.y / lamp.z
            u.shadowSoftening = Float(shadow.softening)
            u.shadowMaxWidth = Float(shadow.maxWidth)
            u.shadowMinimumWidth = Float(shadow.minimumWidth)
            u.shadowTopLevel = Float(levels - 1)
        }
        return u
    }
}

/// How far a turn has gone at a moment of its time.
enum CurlPace {
    /// Share of the run spent speeding up, and as much slowing down at the end.
    private static let easing: Float = 0.2

    /// The leaf speeds up evenly, goes at one speed, then slows down evenly.
    static func distanceShare(atProgress p: Float) -> Float {
        let a = easing
        let top = 1 / (1 - a)
        if p < a { return top * p * p / (2 * a) }
        if p > 1 - a { return 1 - top * (1 - p) * (1 - p) / (2 * a) }
        return top * (a / 2 + p - a)
    }
}
