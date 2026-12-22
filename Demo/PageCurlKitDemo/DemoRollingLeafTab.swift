import UIKit
import PageCurlKit

extension DemoSettingsPanel {

    static let rollingLeafRows: [SliderRow] = [
        durationRow,
        rollingLeafRow("Bend radius, sheet widths", { _, _ in 0.08...0.4 }, \.bendRadius),
        rollingLeafRow("Arc depth, sheet heights", arcDepths, \.arcDepth),
        lampAngleRow,
        rollingLeafRow("Edge line width, pt", { _, _ in 0...4 }, \.edgeLineWidth),
        rollingLeafRow("Edge line darkness", { _, _ in 0...1 }, \.edgeLineDarkness),
    ]

    /// Up to what the leaf can follow with the screen held either way, so that turning the device or
    /// resizing the window does not move the slider's end.
    private static func arcDepths(_ configuration: PageCurlConfiguration, screen: CGSize) -> ClosedRange<Float> {
        let deepest = [screen, screen.turned].compactMap {
            configuration.deepestArc(
                sizePoints: $0, isSpread: DemoReaderViewController.pagesPerSpread(in: $0) == 2
            )
        }.min()
        return 0...min(deepest.map { Float($0) } ?? 0.3, 0.3)
    }

    private static func rollingLeafRow(
        _ title: String, _ range: @escaping SliderRow.Range, _ field: WritableKeyPath<RollingLeafStyle, CGFloat>
    ) -> SliderRow {
        SliderRow(
            title: title, range: range,
            read: { config in
                guard case .rollingLeaf(let style) = config.motion else { return 0 }
                return Float(style[keyPath: field])
            },
            write: { config, value in
                guard case .rollingLeaf(var style) = config.motion else { return }
                style[keyPath: field] = CGFloat(value)
                config.motion = .rollingLeaf(style)
            }
        )
    }
}
