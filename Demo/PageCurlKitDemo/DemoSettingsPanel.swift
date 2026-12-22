import UIKit
import PageCurlKit

/// Sliders for tuning the curl, a tab for each kind of turn. Changes go to the live controller
/// configuration and apply from the next turn.
@MainActor
final class DemoSettingsPanel: UIView {

    private var settings = DemoCurlSettings()
    var configuration: PageCurlConfiguration { settings.configuration }
    var onChange: ((PageCurlConfiguration) -> Void)?
    /// The values are not being dragged any more.
    var onSettled: (() -> Void)?
    /// The deepest arc this device has room for with these values; nil — they have no arc.
    var deepestArc: ((PageCurlConfiguration) -> CGFloat?)?

    private struct SliderRow {
        let title: String
        let range: ClosedRange<Float>
        /// The slider stops at the deepest arc even if its range goes on.
        var isArcDepth = false
        let read: (PageCurlConfiguration) -> Float
        let write: (inout PageCurlConfiguration, Float) -> Void
    }

    private static let durationRow = SliderRow(
        title: "Duration, s", range: 0.15...10,
        read: { Float($0.duration) },
        write: { $0.duration = CFTimeInterval($1) }
    )

    private static let lampAngleRow = SliderRow(
        title: "Lamp angle, ° (0 right, 90 top)", range: 0...360,
        read: { Float($0.lampAngle) },
        write: { $0.lampAngle = CGFloat($1) }
    )

    private static let rollingLeafRows: [SliderRow] = [
        durationRow,
        rollingLeafRow("Bend radius, sheet widths", 0.08...0.4, \.bendRadius),
        rollingLeafRow("Arc depth, sheet heights", 0...0.3, \.arcDepth, isArcDepth: true),
        lampAngleRow,
        rollingLeafRow("Edge line width, pt", 0...4, \.edgeLineWidth),
        rollingLeafRow("Edge line darkness", 0...1, \.edgeLineDarkness),
    ]

    private static let coneRows: [SliderRow] = [
        durationRow,
        SliderRow(
            title: "Cone (−1 bottom · 0 cylinder · +1 top)", range: -1...1,
            read: { Float($0.coneShare) },
            write: { $0.coneShare = CGFloat($1) }
        ),
        SliderRow(
            title: "Cylinder radius, × Microsoft", range: 0.3...2,
            read: { Float($0.cylinderRadiusScale) },
            write: { $0.cylinderRadiusScale = CGFloat($1) }
        ),
        SliderRow(
            title: "Eye distance, screen heights", range: 0.5...10,
            read: { Float($0.eyeDistance) },
            write: { $0.eyeDistance = CGFloat($1) }
        ),
        lampAngleRow,
        SliderRow(
            title: "Lamp elevation, ° (90 straight above)", range: 5...90,
            read: { Float($0.lampElevation) },
            write: { $0.lampElevation = CGFloat($1) }
        ),
        SliderRow(
            title: "Leaf tone", range: 0...1,
            read: { Float($0.leafTone) },
            write: { $0.leafTone = CGFloat($1) }
        ),
        DemoSettingsPanel.shadowRow("Shadow strength", 0...0.6, \.strength),
        DemoSettingsPanel.shadowRow("Softening per height", 0...1.5, \.softening),
        DemoSettingsPanel.shadowRow("Shadow max width, pt", 0...250, \.maxWidth),
        DemoSettingsPanel.shadowRow("Shadow min width, pt", 0...40, \.minimumWidth),
        SliderRow(
            title: "Back mirror opacity", range: 0...1,
            read: { Float($0.backMirrorOpacity) },
            write: { $0.backMirrorOpacity = CGFloat($1) }
        ),
    ]

    @MainActor
    private struct TabContent {
        let rows: [SliderRow]
        let stack = UIStackView()
        var sliders: [UISlider] = []
        var valueLabels: [UILabel] = []
    }

    private var tabs: [DemoCurlSettings.Tab: TabContent] = [
        .cone: TabContent(rows: coneRows),
        .rollingLeaf: TabContent(rows: rollingLeafRows),
    ]
    private let tabControl = UISegmentedControl(items: DemoCurlSettings.Tab.allCases.map(\.title))
    private let framesControl = UISegmentedControl(items: ["Auto", "60", "120"])

    private static func shadowRow(
        _ title: String, _ range: ClosedRange<Float>, _ field: WritableKeyPath<CurlShadowStyle, CGFloat>
    ) -> SliderRow {
        SliderRow(
            title: title, range: range,
            read: { Float($0.shadow[keyPath: field]) },
            write: { config, value in config.shadow[keyPath: field] = CGFloat(value) }
        )
    }

    private static func rollingLeafRow(
        _ title: String, _ range: ClosedRange<Float>, _ field: WritableKeyPath<RollingLeafStyle, CGFloat>,
        isArcDepth: Bool = false
    ) -> SliderRow {
        SliderRow(
            title: title, range: range, isArcDepth: isArcDepth,
            read: { config in
                guard case .rollingLeaf(let style) = config.motion else { return range.lowerBound }
                return Float(style[keyPath: field])
            },
            write: { config, value in
                guard case .rollingLeaf(var style) = config.motion else { return }
                style[keyPath: field] = CGFloat(value)
                config.motion = .rollingLeaf(style)
            }
        )
    }

    private let shadowSwitch = UISwitch()
    private let toneSwitch = UISwitch()
    private let coneReturnSwitch = UISwitch()
    private let spineSwitch = UISwitch()
    private let spineWidthSlider = UISlider()
    private let spineWidthLabel = UILabel()
    private let spineLampSlider = UISlider()
    private let spineLampLabel = UILabel()

    init() {
        super.init(frame: .zero)
        backgroundColor = UIColor(white: 0.12, alpha: 0.92)
        layer.cornerRadius = 14
        translatesAutoresizingMaskIntoConstraints = false

        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.alwaysBounceVertical = false
        addSubview(scroll)
        let column = UIStackView()
        column.axis = .vertical
        column.spacing = 10
        column.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(column)
        let content = scroll.contentLayoutGuide
        // The panel is as tall as its rows until the screen runs out; then the rows scroll.
        let fitsRows = scroll.heightAnchor.constraint(equalTo: content.heightAnchor)
        fitsRows.priority = .defaultLow
        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: topAnchor),
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor),
            scroll.bottomAnchor.constraint(equalTo: bottomAnchor),
            column.topAnchor.constraint(equalTo: content.topAnchor, constant: 14),
            column.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 16),
            column.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -16),
            column.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -14),
            column.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -32),
            fitsRows,
            widthAnchor.constraint(equalToConstant: 340),
        ])

        Self.paint(tabControl)
        tabControl.addTarget(self, action: #selector(tabChanged), for: .valueChanged)
        column.addArrangedSubview(tabControl)
        for tab in DemoCurlSettings.Tab.allCases {
            addSliders(to: tab)
            if let content = tabs[tab] { column.addArrangedSubview(content.stack) }
        }
        if let cone = tabs[.cone] { addConeControls(to: cone.stack) }

        let reset = UIButton(type: .system)
        reset.setTitle("Reset to defaults", for: .normal)
        reset.titleLabel?.font = .systemFont(ofSize: 14, weight: .medium)
        reset.addTarget(self, action: #selector(resetTapped), for: .touchUpInside)
        column.addArrangedSubview(reset)
    }

    private static func paint(_ control: UISegmentedControl) {
        control.selectedSegmentTintColor = .systemBlue
        control.setTitleTextAttributes([.foregroundColor: UIColor.white], for: .normal)
    }

    private func addSliders(to tab: DemoCurlSettings.Tab) {
        guard var content = tabs[tab] else { return }
        content.stack.axis = .vertical
        content.stack.spacing = 10
        for (index, row) in content.rows.enumerated() {
            let title = UILabel()
            title.text = row.title
            title.font = .systemFont(ofSize: 13, weight: .medium)
            title.textColor = .white

            let value = UILabel()
            value.font = .monospacedDigitSystemFont(ofSize: 13, weight: .regular)
            value.textColor = UIColor(white: 1, alpha: 0.7)
            value.textAlignment = .right
            content.valueLabels.append(value)

            let header = UIStackView(arrangedSubviews: [title, value])
            header.axis = .horizontal

            let slider = UISlider()
            slider.minimumValue = row.range.lowerBound
            slider.maximumValue = row.range.upperBound
            slider.tag = index
            slider.addTarget(self, action: #selector(sliderChanged(_:)), for: .valueChanged)
            slider.addTarget(
                self, action: #selector(sliderReleased), for: [.touchUpInside, .touchUpOutside, .touchCancel]
            )
            content.sliders.append(slider)

            content.stack.addArrangedSubview(header)
            content.stack.addArrangedSubview(slider)
        }
        tabs[tab] = content
    }

    private func addConeControls(to stack: UIStackView) {
        let shadowTitle = UILabel()
        shadowTitle.text = "Leaf shadow"
        shadowTitle.font = .systemFont(ofSize: 13, weight: .medium)
        shadowTitle.textColor = .white
        shadowSwitch.onTintColor = .systemBlue
        shadowSwitch.addTarget(self, action: #selector(shadowChanged), for: .valueChanged)
        let shadowRow = UIStackView(arrangedSubviews: [shadowTitle, shadowSwitch])
        shadowRow.axis = .horizontal
        stack.addArrangedSubview(shadowRow)

        let toneTitle = UILabel()
        toneTitle.text = "Leaf tone"
        toneTitle.font = .systemFont(ofSize: 13, weight: .medium)
        toneTitle.textColor = .white
        toneSwitch.onTintColor = .systemBlue
        toneSwitch.addTarget(self, action: #selector(toneChanged), for: .valueChanged)
        let toneRow = UIStackView(arrangedSubviews: [toneTitle, toneSwitch])
        toneRow.axis = .horizontal
        stack.addArrangedSubview(toneRow)

        let coneReturnTitle = UILabel()
        coneReturnTitle.text = "Back to a cone after release"
        coneReturnTitle.font = .systemFont(ofSize: 13, weight: .medium)
        coneReturnTitle.textColor = .white
        coneReturnSwitch.onTintColor = .systemBlue
        coneReturnSwitch.addTarget(self, action: #selector(coneReturnChanged), for: .valueChanged)
        let coneReturnRow = UIStackView(arrangedSubviews: [coneReturnTitle, coneReturnSwitch])
        coneReturnRow.axis = .horizontal
        stack.addArrangedSubview(coneReturnRow)

        let framesTitle = UILabel()
        framesTitle.text = "Frames per second"
        framesTitle.font = .systemFont(ofSize: 13, weight: .medium)
        framesTitle.textColor = .white
        stack.addArrangedSubview(framesTitle)
        Self.paint(framesControl)
        framesControl.addTarget(self, action: #selector(framesChanged), for: .valueChanged)
        stack.addArrangedSubview(framesControl)

        let spineTitle = UILabel()
        spineTitle.text = "Spine shadow"
        spineTitle.font = .systemFont(ofSize: 13, weight: .medium)
        spineTitle.textColor = .white
        spineSwitch.onTintColor = .systemBlue
        spineSwitch.addTarget(self, action: #selector(spineChanged), for: .valueChanged)
        let spineHeader = UIStackView(arrangedSubviews: [spineTitle, spineSwitch])
        spineHeader.axis = .horizontal
        stack.addArrangedSubview(spineHeader)

        for (title, slider, label, range) in [
            ("Spine width", spineWidthSlider, spineWidthLabel, Float(10)...Float(100)),
            ("Lamp on the spine", spineLampSlider, spineLampLabel, Float(0)...Float(2)),
        ] {
            let rowTitle = UILabel()
            rowTitle.text = title
            rowTitle.font = .systemFont(ofSize: 13, weight: .medium)
            rowTitle.textColor = .white
            label.font = .monospacedDigitSystemFont(ofSize: 13, weight: .regular)
            label.textColor = UIColor(white: 1, alpha: 0.7)
            label.textAlignment = .right
            let header = UIStackView(arrangedSubviews: [rowTitle, label])
            header.axis = .horizontal
            slider.minimumValue = range.lowerBound
            slider.maximumValue = range.upperBound
            slider.addTarget(self, action: #selector(spineChanged), for: .valueChanged)
            stack.addArrangedSubview(header)
            stack.addArrangedSubview(slider)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    func reload() {
        keepArcWithinReach()
        let config = settings.configuration
        tabControl.selectedSegmentIndex = settings.tab.rawValue
        for (tab, content) in tabs { content.stack.isHidden = tab != settings.tab }
        showSliderValues()
        coneReturnSwitch.isOn = config.coneReturnsAfterRelease
        shadowSwitch.isOn = config.shadow.isEnabled
        toneSwitch.isOn = config.leafTone > 0
        framesControl.selectedSegmentIndex = switch config.preferredFramesPerSecond {
        case 60: 1
        case 120: 2
        default: 0
        }
        // Defaults come from the package rather than being repeated here.
        let spine = config.spineShadow ?? SpineShadowStyle()
        spineSwitch.isOn = config.spineShadow != nil
        spineWidthSlider.value = Float(spine.width)
        spineLampSlider.value = Float(spine.lampInfluence)
        spineLampSlider.isEnabled = config.spineShadow != nil
        spineLampLabel.text = String(format: "%.2f", spineLampSlider.value)
        spineWidthSlider.isEnabled = config.spineShadow != nil
        spineWidthLabel.text = String(format: "%.0f", spineWidthSlider.value)
    }

    private func showSliderValues() {
        guard let open = tabs[settings.tab] else { return }
        for (index, row) in open.rows.enumerated() {
            let value = row.read(settings.configuration)
            open.sliders[index].value = value
            open.valueLabels[index].text = String(format: "%.2f", value)
        }
    }

    private func keepArcWithinReach() {
        guard let open = tabs[settings.tab], let index = open.rows.firstIndex(where: \.isArcDepth),
              let deepest = deepestArc?(settings.configuration)
        else { return }
        let row = open.rows[index]
        let most = min(Float(deepest), row.range.upperBound)
        open.sliders[index].maximumValue = most
        if row.read(settings.configuration) > most { row.write(&settings.configuration, most) }
    }

    private func change(_ edit: (inout PageCurlConfiguration) -> Void) {
        edit(&settings.configuration)
        keepArcWithinReach()
        onChange?(settings.configuration)
    }

    private func settle(_ edit: (inout DemoCurlSettings) -> Void) {
        edit(&settings)
        keepArcWithinReach()
        onChange?(settings.configuration)
        onSettled?()
        reload()
    }

    @objc private func tabChanged() {
        guard let tab = DemoCurlSettings.Tab(rawValue: tabControl.selectedSegmentIndex) else { return }
        settle { $0.tab = tab }
    }

    @objc private func sliderReleased() {
        onSettled?()
    }

    @objc private func spineChanged() {
        var style: SpineShadowStyle?
        if spineSwitch.isOn {
            var on = SpineShadowStyle()
            on.width = CGFloat(spineWidthSlider.value)
            on.lampInfluence = CGFloat(spineLampSlider.value)
            style = on
        }
        spineWidthSlider.isEnabled = spineSwitch.isOn
        spineLampSlider.isEnabled = spineSwitch.isOn
        spineWidthLabel.text = String(format: "%.0f", spineWidthSlider.value)
        spineLampLabel.text = String(format: "%.2f", spineLampSlider.value)
        change { $0.spineShadow = style }
    }

    @objc private func sliderChanged(_ slider: UISlider) {
        guard let open = tabs[settings.tab] else { return }
        change { open.rows[slider.tag].write(&$0, slider.value) }
        showSliderValues()
    }

    @objc private func shadowChanged() {
        settle { $0.configuration.shadow.isEnabled = shadowSwitch.isOn }
    }

    @objc private func toneChanged() {
        change { $0.leafTone = toneSwitch.isOn ? PageCurlConfiguration().leafTone : 0 }
        reload()
    }

    @objc private func coneReturnChanged() {
        change { $0.coneReturnsAfterRelease = coneReturnSwitch.isOn }
    }

    @objc private func framesChanged() {
        change { $0.preferredFramesPerSecond = [0, 60, 120][framesControl.selectedSegmentIndex] }
    }

    @objc private func resetTapped() {
        settle { $0.resetTab() }
    }
}

