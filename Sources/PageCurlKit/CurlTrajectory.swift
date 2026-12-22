import Foundation

/// Field order and types must match `CurlUniforms` in the shader.
struct CurlUniforms {
    /// Cone angle, radians; π/2 is a flat sheet.
    var theta: Float = .pi / 2
    /// Cone apex on the spine line, sheet points from the top edge; always above the sheet.
    var apexY: Float = 0
    /// Rotation of the whole leaf about the spine, radians.
    var rotation: Float = 0
    /// +1 — the cone tight at the top corner, 0 — the cylinder, −1 — the cone tight at the bottom.
    var conic: Float = 0
    var cylinderRadius: Float = 0
    var width: Float = 0
    var height: Float = 0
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

/// A pose of the leaf in the units of Microsoft's Project Austin: angles in degrees, the apex in
/// steps of their page grid, which is 30 steps wide and 40 tall.
struct CurlPose: Equatable {
    var theta: Float
    var apexY: Float
    var rotation: Float
    var conic: Float

    static let gridHeight: Float = 40
}

/// Austin's page curl (journal/views/page_curl.cpp, Apache 2.0), driven by a finger that nobody
/// holds: it is played once at their 60 frames per second and kept as a list of poses.
struct CurlPoseTrack {
    /// Austin's `paperParams`: finger x from 1 (outer edge) to 0 (spine) gives θ, Ay and the rotation.
    private static let fingerX: [Float] = [0, 0.1666, 0.3333, 0.8333, 0.95, 1]
    /// Austin drops θ from 90° to 60° at full slope as soon as the finger moves, which bends the
    /// whole leaf at once; here θ leaves 90° with no slope, so the leaf starts to bend gradually.
    private static let theta = MonotoneCurve(
        x: fingerX, y: [20, 25, 45, 55, 60, 90], startsFlatAtLastPoint: true
    )
    private static let apexY = MonotoneCurve(x: fingerX, y: [-40, -30, -10, -4, -5, -20])
    private static let rotation = MonotoneCurve(x: fingerX, y: [95, 60, 35, 13, 0, 0])

    /// How long the finger travels from the outer edge to the spine, in Austin's milliseconds.
    static let fingerMilliseconds: Float = 800

    private static let frameMilliseconds: Float = 1000 / 60
    private static let maxStep: Float = 5

    static func paperPose(fingerX x: Float, fingerY y: Float) -> CurlPose {
        CurlPose(theta: theta(x), apexY: apexY(x), rotation: rotation(x), conic: y)
    }

    /// Austin's `onRender`: one frame moves the pose at most `maxStep` toward the target.
    static func step(from current: CurlPose, toward next: CurlPose) -> CurlPose {
        let d = (
            next.theta - current.theta, next.apexY - current.apexY,
            next.rotation - current.rotation, next.conic - current.conic
        )
        let distance = (d.0 * d.0 + d.1 * d.1 + d.2 * d.2 + d.3 * d.3).squareRoot()
        guard distance >= maxStep else { return next }
        let scale = maxStep / distance
        return CurlPose(
            theta: current.theta + scale * d.0, apexY: current.apexY + scale * d.1,
            rotation: current.rotation + scale * d.2, conic: current.conic + scale * d.3
        )
    }

    let poses: [CurlPose]
    /// How far the leaf has gone at each pose, counting the bend (θ) and the turn about the spine
    /// (ρ) in degrees.
    let travelled: [Float]

    /// `fingerHeight` from −1 (bottom edge) to +1 (top edge); Austin takes it as the cone share.
    /// With `conicReturns` the shape goes back to a full cone after the release, as in Austin.
    init(fingerHeight: Float, conicReturns: Bool) {
        typealias Track = CurlPoseTrack
        var poses: [CurlPose] = []
        let frames = Int((Track.fingerMilliseconds / Track.frameMilliseconds).rounded())
        var current = Track.paperPose(fingerX: 1, fingerY: fingerHeight)
        for frame in 0...frames {
            let u = Float(frame) / Float(frames)
            // The finger starts from rest and reaches the spine still moving.
            current = Track.step(
                from: current, toward: Track.paperPose(fingerX: 1 - u * u, fingerY: fingerHeight)
            )
            poses.append(current)
        }

        // Austin's `startAutoCurl` lets the page fall from rest. Here its clock starts where the fall
        // is as fast as the finger was, so the leaf does not stop at the release.
        let fingerSpeed = poses[poses.count - 1].rotation - poses[poses.count - 2].rotation
        var time = (max(fingerSpeed, 0) * 200_000).squareRoot()
        // Austin stops at 100° and hides the page; ours keeps falling until it lies on the other
        // side. Past 100° θ opens to 90° along ρ, starting at the slope Austin's rule had there.
        var opening: (theta: Float, slope: Float)?
        while current.rotation < 180 {
            let gain = time * time
            var next = current
            next.rotation = min(current.rotation + gain / 200_000, 180)
            if next.rotation <= 100 {
                next.theta = min(current.theta + gain / 800_000, 50)
            } else {
                let start = opening ?? (current.theta, current.theta < 50 ? 0.25 : 0)
                opening = start
                next.theta = Track.hermite(
                    from: start.theta, to: 90, startSlope: start.slope * 80, endSlope: 0,
                    at: (next.rotation - 100) / 80
                )
            }
            if conicReturns {
                next.conic = current.conic > 0
                    ? min(current.conic + gain / 100_000, 1)
                    : max(current.conic - gain / 100_000, -1)
            }
            current = Track.step(from: current, toward: next)
            poses.append(current)
            time += Track.frameMilliseconds
        }
        self.poses = poses
        var travelled: [Float] = [0]
        for (a, b) in zip(poses, poses.dropFirst()) {
            let step = ((b.theta - a.theta) * (b.theta - a.theta)
                + (b.rotation - a.rotation) * (b.rotation - a.rotation)).squareRoot()
            travelled.append(travelled[travelled.count - 1] + step)
        }
        self.travelled = travelled
    }

    /// The pose at a share of the turn, between Austin's frames by straight lines and at an even
    /// pace rather than that of Austin's finger.
    func pose(atProgress progress: Float) -> CurlPose {
        let target = CurlPace.distanceShare(atProgress: progress) * travelled[travelled.count - 1]
        var low = 0
        var high = travelled.count - 1
        while high - low > 1 {
            let middle = (low + high) / 2
            if travelled[middle] <= target { low = middle } else { high = middle }
        }
        let span = travelled[high] - travelled[low]
        let f = span > 0 ? min(max((target - travelled[low]) / span, 0), 1) : 0
        let a = poses[low]
        let b = poses[high]
        return CurlPose(
            theta: a.theta + (b.theta - a.theta) * f,
            apexY: a.apexY + (b.apexY - a.apexY) * f,
            rotation: a.rotation + (b.rotation - a.rotation) * f,
            conic: a.conic + (b.conic - a.conic) * f
        )
    }

    private static func hermite(
        from p0: Float, to p1: Float, startSlope m0: Float, endSlope m1: Float, at s: Float
    ) -> Float {
        let s2 = s * s
        let s3 = s2 * s
        return (2 * s3 - 3 * s2 + 1) * p0 + (s3 - 2 * s2 + s) * m0
            + (-2 * s3 + 3 * s2) * p1 + (s3 - s2) * m1
    }
}

/// A smooth curve through points that never swings past its neighbours (Fritsch–Carlson).
struct MonotoneCurve {
    let x: [Float]
    let y: [Float]
    let slopes: [Float]

    init(x: [Float], y: [Float], startsFlatAtLastPoint: Bool = false) {
        let n = x.count
        let h = (0..<(n - 1)).map { x[$0 + 1] - x[$0] }
        let d = (0..<(n - 1)).map { (y[$0 + 1] - y[$0]) / h[$0] }
        var m = [Float](repeating: 0, count: n)
        m[0] = d[0]
        m[n - 1] = d[n - 2]
        for i in 1..<(n - 1) where d[i - 1] * d[i] > 0 {
            let w1 = 2 * h[i] + h[i - 1]
            let w2 = h[i] + 2 * h[i - 1]
            m[i] = (w1 + w2) / (w1 / d[i - 1] + w2 / d[i])
        }
        self.x = x
        self.y = y
        if startsFlatAtLastPoint {
            m[n - 1] = 0
        }
        slopes = m
    }

    func callAsFunction(_ t: Float) -> Float {
        let t = min(max(t, x[0]), x[x.count - 1])
        var i = 0
        while i < x.count - 2, t > x[i + 1] { i += 1 }
        let h = x[i + 1] - x[i]
        let s = (t - x[i]) / h
        let s2 = s * s
        let s3 = s2 * s
        return (2 * s3 - 3 * s2 + 1) * y[i] + (s3 - 2 * s2 + s) * h * slopes[i]
            + (-2 * s3 + 3 * s2) * y[i + 1] + (s3 - s2) * h * slopes[i + 1]
    }
}

/// One turn: the poses of `CurlPoseTrack` laid onto a sheet of a given size.
struct CurlTrajectory: CurlLeaf {
    static let look = LeafLook(
        name: "cone",
        source: pageCurlShaderSource,
        silhouetteVertex: "shadow_vertex",
        silhouetteFragment: "shadow_fragment",
        silhouetteChannels: 2,
        steps: [
            LeafLook.Step(content: .pages, vertex: "background_vertex", fragment: "background_fragment"),
            LeafLook.Step(content: .leaf, vertex: "leaf_vertex", fragment: "leaf_fragment"),
        ]
    )

    let stage: CurlStage
    let track: CurlPoseTrack
    let cylinderRadiusScale: Float
    let tables: [Float]

    init(stage: CurlStage, configuration: PageCurlConfiguration) {
        self.stage = stage
        track = CurlPoseTrack(
            fingerHeight: Float(configuration.coneShare),
            conicReturns: configuration.coneReturnsAfterRelease
        )
        cylinderRadiusScale = Float(configuration.cylinderRadiusScale)
        // The tone is deepest where the paper stands edge-on to the lamp.
        tables = PageLight.shaderTable(configuration, darkestCosine: 0)
    }

    func frame(atProgress progress: Float, hasSilhouette: Bool) -> LeafFrame {
        var uniforms = uniforms(atProgress: progress)
        if !hasSilhouette { uniforms.shadowStrength = 0 }
        return LeafFrame(
            constants: LeafFrame.floats(of: uniforms), drawsSilhouette: uniforms.shadowStrength > 0
        )
    }

    func uniforms(atProgress t: Float) -> CurlUniforms {
        uniforms(for: track.pose(atProgress: t))
    }

    func uniforms(for pose: CurlPose) -> CurlUniforms {
        let gridStep = sheetHeight / CurlPose.gridHeight
        let theta = pose.theta * .pi / 180
        let rotation = pose.rotation * .pi / 180
        var u = CurlUniforms(stage.uniforms(rise: sheetWidth * max(sin(rotation), cos(theta))))
        u.theta = theta
        u.apexY = pose.apexY * gridStep
        u.rotation = rotation
        u.conic = pose.conic
        u.cylinderRadius = cylinderRadius(theta: theta, apexY: pose.apexY) * gridStep
            * cylinderRadiusScale
        return u
    }

    /// Austin's cylinder radius, in grid steps: the cone's radius at the far edge, half way down.
    /// As θ opens from 50° to 90° Austin lets it grow to 200 steps; here the bend fades to none
    /// instead, so a leaf at θ = 90° lies exactly flat at both ends of the turn.
    private func cylinderRadius(theta: Float, apexY: Float) -> Float {
        let width = sheetWidth / sheetHeight * CurlPose.gridHeight
        let half = CurlPose.gridHeight / 2 - apexY
        let reach = (width * width + half * half).squareRoot()
        let at50: Float = 50 * .pi / 180
        guard theta > at50 else { return reach * sin(theta) }
        let bendLeft = (.pi / 2 - theta) / (.pi / 2 - at50)
        return reach * sin(at50) / max(bendLeft, 1e-6)
    }
}

extension CurlTrajectory {
    /// The trajectory of one turn on a container of `sizePoints`.
    init(
        sizePoints: CGSize, isSpread: Bool, forward: Bool,
        paper: (r: Float, g: Float, b: Float), configuration: PageCurlConfiguration
    ) {
        self.init(
            stage: CurlStage(
                sizePoints: sizePoints, isSpread: isSpread, forward: forward,
                paper: paper, configuration: configuration
            ),
            configuration: configuration
        )
    }
}

extension CurlUniforms {
    init(_ stage: StageUniforms) {
        self.init()
        width = stage.width
        height = stage.height
        eyeDistance = stage.eyeDistance
        direction = stage.direction
        originX = stage.originX
        halfWidth = stage.halfWidth
        isSingle = stage.isSingle
        backMix = stage.backMix
        paperR = stage.paperR
        paperG = stage.paperG
        paperB = stage.paperB
        shadowStrength = stage.shadowStrength
        shadowShiftX = stage.shadowShiftX
        shadowShiftY = stage.shadowShiftY
        shadowSoftening = stage.shadowSoftening
        shadowMaxWidth = stage.shadowMaxWidth
        shadowMinimumWidth = stage.shadowMinimumWidth
        shadowTopLevel = stage.shadowTopLevel
        lampX = stage.lampX
        lampY = stage.lampY
        lampZ = stage.lampZ
        leafTone = stage.leafTone
        gutterHalfWidth = stage.gutterHalfWidth
    }
}
