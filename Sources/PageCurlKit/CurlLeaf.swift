import CoreGraphics

/// The leaf of one turn: its shape, motion, light and drawing. The curl view plays any leaf through
/// this and knows nothing else about it.
protocol CurlLeaf {
    static var look: LeafLook { get }
    /// What turns of these stages need worked out; nil — nothing.
    static func workAhead(for stages: [CurlStage], configuration: PageCurlConfiguration) -> LeafWork?

    /// `ready` is what the last finished work gave, perhaps for other values; nil — nothing yet.
    static func leaf(
        stage: CurlStage, configuration: PageCurlConfiguration, ready: (any Sendable)?
    ) -> Self

    var stage: CurlStage { get }
    /// Bound for the fragment functions for the whole turn.
    var tables: [Float] { get }
    /// `hasSilhouette` false — there are no textures for the leaf's silhouette, so nothing may
    /// depend on it.
    func frame(atProgress progress: Float, hasSilhouette: Bool) -> LeafFrame
}

extension CurlLeaf {
    static func workAhead(for stages: [CurlStage], configuration: PageCurlConfiguration) -> LeafWork? {
        nil
    }

    var sheetWidth: Float { stage.sheetWidth }
    var sheetHeight: Float { stage.sheetHeight }
    var screenHalfWidth: Float { stage.screenHalfWidth }
}

/// Something worked out off the main thread before a turn needs it.
struct LeafWork {
    /// The same for works that give the same result.
    let id: AnyHashable
    /// Throws when its task is cancelled.
    let run: @Sendable () throws -> any Sendable
}

struct LeafFrame {
    /// Bound for all of the leaf's functions.
    let constants: [Float]
    let drawsSilhouette: Bool

    init(constants: [Float], stage: StageUniforms) {
        self.constants = constants
        drawsSilhouette = stage.shadowStrength > 0
    }

    /// The fields of a struct made of floats alone.
    static func floats<Uniforms>(of uniforms: Uniforms) -> [Float] {
        withUnsafeBytes(of: uniforms) { Array($0.bindMemory(to: Float.self)) }
    }
}

/// The shader functions of a kind of leaf and the order they draw in.
///
/// Buffers: 0 — the grid's vertices or the quad's, 1 — the frame's constants, 2 — the leaf's
/// tables (fragment only), 3 — whether the snapshots have the spine band (fragment only).
/// Textures: a page's snapshot at 0 and the silhouette's levels from 1; the leaf's face at 0, its
/// back at 1 and the levels from 2.
struct LeafLook: Sendable {
    struct Step: Sendable {
        enum Content: Sendable {
            /// The snapshots lying under the leaf.
            case pages
            case leaf
            /// Triangle strips the vertex function makes up by itself.
            case strips(count: Int, vertexCount: Int)
        }

        let content: Content
        let vertex: String
        let fragment: String
        /// A translucent layer; it does not hide what is drawn after it.
        var isOverlay = false
    }

    let name: String
    let source: String
    let silhouetteVertex: String
    let silhouetteFragment: String
    /// Two or four: each pair says where something is and how high.
    let silhouetteChannels: Int
    let steps: [Step]
}
