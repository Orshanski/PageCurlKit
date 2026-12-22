import Foundation
import QuartzCore
import os
import simd

/// Where a share of an evenly sampled table falls: `f` of the way from sample `i` to the next one.
private struct TablePlace {
    let i: Int
    let f: Double

    init(share: Double, count: Int) {
        let place = min(max(share, 0), 1) * Double(count - 1)
        i = min(Int(place), count - 2)
        f = place - Double(i)
    }

    func value(in table: [Double]) -> Double {
        table[i] + (table[i + 1] - table[i]) * f
    }

    func value(in table: [SIMD3<Double>]) -> SIMD3<Double> {
        table[i] + (table[i + 1] - table[i]) * f
    }
}

/// The cross-section of a sheet of paper folded over: the curvature follows √sin of the slope, so
/// the bend starts and ends softly. Lengths are in bend radii.
enum PaperFold {
    private static let samples = 4096
    /// Slope of the paper, from 0 to π, evenly along its length.
    private static let slopes: [Double] = made.slopes
    private static let curvatureScale: Double = made.curvatureScale
    /// Length of the paper from lying flat to lying face down.
    static let length: Double = made.length

    private static let made: (slopes: [Double], curvatureScale: Double, length: Double) = {
        let count = 4000
        let step = Double.pi / Double(count)
        func slope(_ u: Double) -> Double { .pi * (1 - cos(u)) / 2 }
        var scale = 0.0
        for i in 0..<count {
            let u = (Double(i) + 0.5) * step
            scale += sin(slope(u)).squareRoot() * (slope(Double(i + 1) * step) - slope(Double(i) * step)) / 2
        }
        var lengths = [0.0]
        for i in 0..<count {
            let u = (Double(i) + 0.5) * step
            lengths.append(lengths[i] + .pi * sin(u) / 2 * step / (scale * sin(slope(u)).squareRoot()))
        }
        let total = lengths[count]
        var even: [Double] = []
        var i = 0
        for sample in 0...samples {
            let t = total * Double(sample) / Double(samples)
            while i < count - 1, lengths[i + 1] < t { i += 1 }
            let share = min((t - lengths[i]) / (lengths[i + 1] - lengths[i]), 1)
            let from = slope(Double(i) * step)
            even.append(from + (slope(Double(i + 1) * step) - from) * share)
        }
        return (even, scale, total)
    }()

    static func slope(at t: Double) -> Double {
        TablePlace(share: t / length, count: samples + 1).value(in: slopes)
    }

    static func curvature(at t: Double) -> Double {
        curvatureScale * max(sin(slope(at: t)), 0).squareRoot()
    }
}

struct RollingLeafPose {
    /// The fold's distance from the spine at the top edge, points.
    var fold: Double
    /// How much of the bend is already used up at the spine, in bend radii.
    var used: Double
    /// Length of the bend still ahead, in bend radii.
    var span: Double
    /// Tilt of the fold line, radians.
    var tilt: Double
    /// Half-opening of the cone the leaf rolls on, radians.
    var opening: Double
}

/// The way of the leaf's top corner from one side to the other.
private enum CornerArc {
    /// How low the corner is after this share of the way, as a share of the arc's depth.
    static func drop(at share: Double) -> Double {
        sin(.pi * share)
    }

    /// The share of the way where `drop` is largest.
    static let lowest = 0.5
}

/// The sheet and the way it rolls: all that the corner's path depends on.
struct RollingLeafSheet: Hashable, Sendable {
    let width: Double
    let height: Double
    /// x is counted from the leaf's axis.
    let eye: SIMD3<Double>
    /// Points.
    let bendRadius: Double
    /// As asked for; the leaf goes no lower than `deepestArc`.
    let arcDepth: Double

    init(stage: CurlStage, style: RollingLeafStyle) {
        width = Double(stage.sheetWidth)
        height = Double(stage.sheetHeight)
        eye = SIMD3(Double(stage.eye.x - stage.originX), Double(stage.eye.y), Double(stage.eye.z))
        bendRadius = Double(style.bendRadius) * width
        arcDepth = Double(style.arcDepth) * height
    }

    /// How far the leaf rolls from lying on one side to lying on the other.
    var path: Double {
        width + PaperFold.length * bendRadius
    }

    /// The pose after rolling `rolled` points with the leaf turned by `turn`. At first the tilt of
    /// the fold gives the whole turn; near the spine the tilt is gone and the cone gives it.
    func pose(rolled: Double, turn: Double) -> RollingLeafPose {
        let used = min(max((rolled - width) / bendRadius, 0), PaperFold.length)
        let span = PaperFold.length - used
        let start = width * Self.tiltFadeStart
        let u = min(max((rolled - start) / (width - start), 0), 1)
        let tilt = turn / 2 * (1 - u * u * u * (u * (6 * u - 15) + 10))
        // On a tall sheet with a tight bend a wider cone would bring its apex onto the sheet: at the
        // sheet's tight edge at least a tenth of the bend's radius is left.
        let widest = min(0.9 * bendRadius / radiusChange(tilt: tilt), 0.2)
        let opening = span > RollingLeafSurface.shortestSpan
            ? atan(min(max((turn - 2 * tilt) / span, -widest), widest))
            : 0
        return RollingLeafPose(
            fold: max(width - rolled, 0), used: used, span: span, tilt: tilt,
            // An opening of zero would put the apex at infinity.
            opening: max(opening, 1e-3)
        )
    }

    /// Half way down the sheet the bend's radius is `bendRadius` whatever the opening; at the ends of
    /// the fold line it differs by this much, times the tangent of the opening.
    func radiusChange(tilt: Double) -> Double {
        height / cos(tilt) / 2
    }

    private static let tiltFadeStart = 100 / Double(RollingLeafModel.width)
    static let sharpestTurn = Double.pi / 4

    /// Where the leaf's top corner is seen; x runs from `width` at the start to `-width` at the end.
    func corner(rolled: Double, turn: Double) -> SIMD2<Double> {
        screen(RollingLeafSurface(pose(rolled: rolled, turn: turn), sheet: self).point(width, 0))
    }

    /// Which share of the way across the corner has gone.
    func shareAcross(_ corner: SIMD2<Double>) -> Double {
        min(max((width - corner.x) / (2 * width), 0), 1)
    }

    /// How far down the sharpest turn brings the corner where an arc is lowest. Points.
    var deepestArc: Double {
        var before = 0.0
        var after = path
        for _ in 0..<20 {
            let middle = (before + after) / 2
            let share = shareAcross(corner(rolled: middle, turn: Self.sharpestTurn))
            if share < CornerArc.lowest { before = middle } else { after = middle }
        }
        return max(corner(rolled: (before + after) / 2, turn: Self.sharpestTurn).y, 0)
    }

    /// `seenAt` in the shared shaders, with x counted from the leaf's axis.
    func screen(_ p: SIMD3<Double>) -> SIMD2<Double> {
        let above = SIMD2(eye.x, eye.y)
        return above + (SIMD2(p.x, p.y) - above) * (eye.z / (eye.z - p.z))
    }
}

/// The leaf in space at one pose: a cone whose cross-section is `PaperFold`. The apex may be
/// hundreds of thousands of points away, so every point is counted from the fold line and the
/// distance to the apex never enters a difference.
struct RollingLeafSurface {
    static let steps = 256
    /// Less than this left of the bend is none, in bend radii.
    static let shortestSpan = 1e-6

    private let foldX: Double
    private let height: Double
    /// Along the fold line, away from the apex.
    private let along: SIMD3<Double>
    /// Across the fold line, away from the spine.
    private let across: SIMD3<Double>
    private let apexDistance: Double
    private let tangent: Double
    private let span: Double
    /// Across the bend: the way travelled from the fold line and the direction there.
    private var travelled: [SIMD3<Double>]
    private var directions: [SIMD3<Double>]

    init(_ pose: RollingLeafPose, sheet: RollingLeafSheet) {
        height = sheet.height
        foldX = pose.fold + height * tan(pose.tilt)
        along = SIMD3(sin(pose.tilt), cos(pose.tilt), 0)
        across = SIMD3(cos(pose.tilt), -sin(pose.tilt), 0)
        tangent = tan(pose.opening)
        let radius = sheet.bendRadius + sheet.radiusChange(tilt: pose.tilt) * tangent
        apexDistance = radius / tangent
        span = pose.span

        let slope = PaperFold.slope(at: pose.used)
        let up = SIMD3<Double>(0, 0, 1)
        var direction = cos(slope) * across + sin(slope) * up
        var normal = cos(slope) * up - sin(slope) * across
        var way = SIMD3<Double>.zero
        travelled = [way]
        directions = [direction]
        travelled.reserveCapacity(Self.steps + 1)
        directions.reserveCapacity(Self.steps + 1)
        let step = span / Double(Self.steps)
        for i in 0..<Self.steps {
            // The exact turn of the frame over a step of even curvature.
            let curvature = PaperFold.curvature(at: pose.used + (Double(i) + 0.5) * step)
            let rate = (tangent * tangent + curvature * curvature).squareRoot()
            let s = sin(rate * step) / rate
            let half = sin(rate * step / 2) / rate
            let c = 2 * half * half
            let ruling = along + tangent * way
            let change = curvature * normal - tangent * ruling
            way += s * direction + c * change
            normal -= curvature * (s * direction + c * change)
            direction += s * change - c * rate * rate * direction
            travelled.append(way)
            directions.append(direction)
        }
    }

    /// The sheet point (x from the spine, y from the top edge) in space; `rollPoint` in the shader
    /// is the same formula.
    func point(_ x: Double, _ y: Double) -> SIMD3<Double> {
        let dx = x - foldX
        let dy = y - height
        let a = dx * along.x + dy * along.y
        let b = dx * across.x + dy * across.y
        guard b >= 0 else { return SIMD3(x, y, 0) }
        let distance = ((apexDistance + a) * (apexDistance + a) + b * b).squareRoot()
        let beyond = (2 * apexDistance * a + a * a + b * b) / (distance + apexDistance)
        let angle = atan2(b, apexDistance + a)
        let place = TablePlace(
            share: span > Self.shortestSpan ? angle / tangent / span : 0, count: Self.steps + 1
        )
        let way = place.value(in: travelled)
        let direction = place.value(in: directions)
        let past = max(angle - span * tangent, 0)
        let half = sin(past / 2)
        let ruling = along + tangent * way
        return SIMD3(foldX, height, 0) + beyond * along + distance * tangent * way
            + distance * (sin(past) * direction - 2 * half * half * ruling)
    }

    /// `RollingLeaf` in the shader from `foldX` on.
    var shaderConstants: [Float] {
        let numbers = [foldX, apexDistance, tangent, span, along.x, along.y, across.x, across.y]
        return (numbers + (travelled + directions).flatMap { [$0.x, $0.y, $0.z] }).map { Float($0) }
    }
}

/// How far the leaf is turned at each point of its roll, so that its top corner follows an arc.
struct RollingLeafTurn: Sendable {
    let sheet: RollingLeafSheet
    private let turns: [Double]

    private static let samples = 1500

    /// `beforeEachPlace` may stop the search by throwing.
    init(sheet: RollingLeafSheet, beforeEachPlace: () throws -> Void) rethrows {
        self.sheet = sheet
        let arcDepth = min(sheet.arcDepth, sheet.deepestArc)
        // How far below the arc the top corner is.
        func miss(rolled: Double, turn: Double) -> Double {
            let corner = sheet.corner(rolled: rolled, turn: turn)
            return corner.y - arcDepth * CornerArc.drop(at: sheet.shareAcross(corner))
        }

        let from = 170 / Double(RollingLeafModel.width) * sheet.width
        let to = sheet.path * 0.93
        var found: [(rolled: Double, turn: Double)] = []
        for i in 0..<70 {
            try beforeEachPlace()
            let rolled = from + (to - from) * Double(i) / 69
            var low = 0.0
            var high = RollingLeafSheet.sharpestTurn
            // Near the ends no turn brings the corner to the arc; those places follow their
            // neighbours.
            guard miss(rolled: rolled, turn: high) >= 0 else { continue }
            for _ in 0..<20 {
                let middle = (low + high) / 2
                if miss(rolled: rolled, turn: middle) > 0 { high = middle } else { low = middle }
            }
            found.append((rolled, (low + high) / 2))
        }
        turns = Self.smoothed(found, path: sheet.path)
    }

    /// The found turns spread evenly over the roll, going to zero at its end, with the corners
    /// smoothed out.
    private static func smoothed(_ found: [(rolled: Double, turn: Double)], path: Double) -> [Double] {
        guard let first = found.first, let last = found.last else {
            return [Double](repeating: 0, count: samples)
        }
        var next = 0
        let even = (0..<samples).map { index -> Double in
            let rolled = path * Double(index) / Double(samples - 1)
            if rolled <= first.rolled { return first.turn }
            if rolled > last.rolled { return last.turn * (path - rolled) / (path - last.rolled) }
            while found[next + 1].rolled < rolled { next += 1 }
            let a = found[next]
            let b = found[next + 1]
            return a.turn + (b.turn - a.turn) * (rolled - a.rolled) / (b.rolled - a.rolled)
        }
        let reach = 90
        let weights = (-reach...reach).map { exp(-0.5 * pow(Double($0) / 30, 2)) }
        let total = weights.reduce(0, +)
        // Past the end the turn goes on with the opposite sign, so the smoothing keeps its zero.
        let padded = [Double](repeating: even[0], count: reach) + even
            + even.dropLast().suffix(reach).reversed().map { -$0 }
        return (0..<samples).map { index in
            var sum = 0.0
            for (offset, weight) in weights.enumerated() { sum += weight * padded[index + offset] }
            return sum / total
        }
    }

    func turn(rolled: Double) -> Double {
        TablePlace(share: rolled / sheet.path, count: Self.samples).value(in: turns)
    }

    /// Takes too long for a frame.
    static func workOut(
        _ sheet: RollingLeafSheet, beforeEachPlace: () throws -> Void
    ) rethrows -> RollingLeafTurn {
        let startedAt = CACurrentMediaTime()
        let made = try RollingLeafTurn(sheet: sheet, beforeEachPlace: beforeEachPlace)
        let milliseconds = (CACurrentMediaTime() - startedAt) * 1000
        let onMain = Thread.isMainThread
        curlLog.notice("leaf turn worked out in \(milliseconds, format: .fixed(precision: 1)) ms, main thread: \(onMain)")
        return made
    }
}

struct RollingLeafTrajectory: CurlLeaf {
    static let look = LeafLook(
        name: "rolling leaf",
        source: rollingLeafShaders,
        silhouetteVertex: "roll_shadow_vertex",
        silhouetteFragment: "roll_shadow_fragment",
        silhouetteChannels: 4,
        steps: [
            LeafLook.Step(content: .pages, vertex: "background_vertex", fragment: "roll_page_fragment"),
            LeafLook.Step(content: .leaf, vertex: "roll_leaf_vertex", fragment: "roll_leaf_fragment"),
            LeafLook.Step(
                content: .strips(count: LeafEdgeStrips.count, vertexCount: LeafEdgeStrips.vertexCount),
                vertex: "roll_edge_vertex", fragment: "roll_edge_fragment", isOverlay: true
            ),
        ]
    )

    static func workAhead(for stages: [CurlStage], configuration: PageCurlConfiguration) -> LeafWork? {
        let style = style(of: configuration)
        let sheets = stages.map { RollingLeafSheet(stage: $0, style: style) }
        return LeafWork(id: sheets) {
            try sheets.map { try RollingLeafTurn.workOut($0, beforeEachPlace: Task.checkCancellation) }
        }
    }

    static func leaf(
        stage: CurlStage, configuration: PageCurlConfiguration, ready: (any Sendable)?
    ) -> RollingLeafTrajectory {
        let style = style(of: configuration)
        let sheet = RollingLeafSheet(stage: stage, style: style)
        return RollingLeafTrajectory(
            stage: stage, style: style, turn: turn(for: sheet, ready: ready as? [RollingLeafTurn] ?? []),
            // The tone is deepest where the paper is turned as far from the lamp as a page lying face
            // down.
            tables: PageLight.shaderTable(configuration, darkestCosine: -stage.lamp.z)
        )
    }

    /// The last turn worked out as its leaf was about to move. A curl view used without the
    /// controller lives for one turn and never has anything ready.
    private static let lastWorkedOutLate = OSAllocatedUnfairLock<RollingLeafTurn?>(initialState: nil)

    private static func turn(for sheet: RollingLeafSheet, ready: [RollingLeafTurn]) -> RollingLeafTurn {
        if let turn = ready.first(where: { $0.sheet == sheet }) { return turn }
        if let last = lastWorkedOutLate.withLock({ $0 }), last.sheet == sheet { return last }
        let made = RollingLeafTurn.workOut(sheet) {}
        lastWorkedOutLate.withLock { $0 = made }
        return made
    }

    private static func style(of configuration: PageCurlConfiguration) -> RollingLeafStyle {
        guard let style = configuration.rollingLeafStyle else {
            preconditionFailure("LeafChoice gives this leaf only to a configuration that asks for it")
        }
        return style
    }

    let stage: CurlStage
    let style: RollingLeafStyle
    let turn: RollingLeafTurn
    let tables: [Float]

    func surface(atProgress progress: Float) -> RollingLeafSurface {
        let sheet = turn.sheet
        let rolled = sheet.path * Double(CurlPace.distanceShare(atProgress: progress))
        return RollingLeafSurface(sheet.pose(rolled: rolled, turn: turn.turn(rolled: rolled)), sheet: sheet)
    }

    func frame(atProgress progress: Float, hasSilhouette: Bool) -> LeafFrame {
        let surface = surface(atProgress: progress)
        let uniforms = stage.uniforms(rise: Float(rise(of: surface)), hasSilhouette: hasSilhouette)
        return LeafFrame(
            constants: LeafFrame.floats(of: uniforms)
                + [Float(style.edgeLineWidth), Float(style.edgeLineDarkness)]
                + surface.shaderConstants,
            stage: uniforms
        )
    }

    /// The leaf is made of straight lines that end at its borders, so its highest point is there.
    private func rise(of surface: RollingLeafSurface) -> Double {
        let sheet = turn.sheet
        let count = 40
        var highest = 0.0
        for i in 0...count {
            let share = Double(i) / Double(count)
            highest = max(
                highest,
                surface.point(share * sheet.width, 0).z,
                surface.point(share * sheet.width, sheet.height).z,
                surface.point(sheet.width, share * sheet.height).z
            )
        }
        return highest
    }
}
