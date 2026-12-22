import UIKit
import PageCurlKit

/// A minimal PageCurlKit host, the working version of the README recipe. Landscape shows a spread,
/// portrait a single page. Tap the left third to go back, the right third to go forward.
@MainActor
final class DemoReaderViewController: UIViewController {

    private let pageCount = 8
    private var firstPage = 0
    private var spreadView: UIView?
    /// The whole book laid out for the screen and for the screen turned on its side: nothing is built
    /// while pages turn. Only while the window is being resized are there no more than the spreads
    /// already shown.
    private var layouts: [BookLayout] = []
    /// Waits until the window stops changing its size.
    private var settling: Task<Void, Never>?
    private var curl: PageCurlController<DemoReaderViewController>?
    private var lastLaidOutSize: CGSize = .zero
    private let pagesContainer = UIView()
    private let settingsPanel = DemoSettingsPanel()
    private let settingsButton = UIButton(type: .system)

    private var transitionQueue: Task<Void, Never>?

    private struct BookLayout {
        let size: CGSize
        /// By the first page.
        var spreads: [Int: UIView] = [:]
    }

    private static let pageMargins = UIEdgeInsets(top: 64, left: 56, bottom: 32, right: 56)
    private static let gapAboveNumber: CGFloat = 24

    private var pagesPerSpread: Int { Self.pagesPerSpread(in: view.bounds.size) }

    private static func pagesPerSpread(in size: CGSize) -> Int {
        size.width > size.height ? 2 : 1
    }

    let paperColor = UIColor(red: 0.98, green: 0.955, blue: 0.90, alpha: 1)

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = paperColor
        pagesContainer.backgroundColor = paperColor
        pagesContainer.frame = view.bounds
        pagesContainer.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(pagesContainer)
        let curl = PageCurlController(host: self, container: pagesContainer)
        self.curl = curl
        curl.configuration = settingsPanel.configuration
        curl.warmUp()
        let tap = UITapGestureRecognizer(target: self, action: #selector(handleTap(_:)))
        tap.delegate = self
        view.addGestureRecognizer(tap)

        settingsPanel.onSettled = { [weak self] in
            // The next turn finds what it needs for the new values ready.
            self?.curl?.prefetch()
        }
        settingsPanel.onChange = { [weak self] config in
            guard let self else { return }
            self.curl?.configuration = config
            // The spine band follows the lamp and the shadow's strength too.
            for spread in layouts.flatMap(\.spreads.values) { applySpineShadow(config, to: spread) }
        }
        settingsPanel.deepestArc = { [weak self] in self?.deepestArc($0) }
        settingsPanel.isHidden = true
        view.addSubview(settingsPanel)

        settingsButton.setImage(UIImage(systemName: "gearshape.fill"), for: .normal)
        settingsButton.tintColor = .darkGray
        settingsButton.translatesAutoresizingMaskIntoConstraints = false
        settingsButton.addTarget(self, action: #selector(toggleSettings), for: .touchUpInside)
        view.addSubview(settingsButton)

        NSLayoutConstraint.activate([
            settingsButton.topAnchor.constraint(equalTo: view.safeAreaLayoutGuide.topAnchor, constant: 8),
            settingsButton.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16),
            settingsButton.widthAnchor.constraint(equalToConstant: 36),
            settingsButton.heightAnchor.constraint(equalToConstant: 36),
            settingsPanel.topAnchor.constraint(equalTo: settingsButton.bottomAnchor, constant: 8),
            settingsPanel.trailingAnchor.constraint(equalTo: view.safeAreaLayoutGuide.trailingAnchor, constant: -16),
            settingsPanel.bottomAnchor.constraint(lessThanOrEqualTo: view.safeAreaLayoutGuide.bottomAnchor, constant: -16),
        ])
    }

    @objc private func toggleSettings() {
        if settingsPanel.isHidden {
            settingsPanel.reload()
        }
        settingsPanel.isHidden.toggle()
    }

    /// Of the whole screen held either way, so that turning the device or resizing the window does not
    /// move the slider's end.
    private func deepestArc(_ configuration: PageCurlConfiguration) -> CGFloat? {
        guard let screen = view.window?.windowScene?.screen.bounds.size else { return nil }
        return [screen, CGSize(width: screen.height, height: screen.width)].compactMap {
            configuration.deepestArc(sizePoints: $0, isSpread: Self.pagesPerSpread(in: $0) == 2)
        }.min()
    }

    override func viewDidLayoutSubviews() {
        super.viewDidLayoutSubviews()
        let size = view.bounds.size
        guard size != lastLaidOutSize else { return }
        lastLaidOutSize = size
        firstPage -= firstPage % pagesPerSpread
        settling?.cancel()
        let isLaunch = layouts.isEmpty
        let isReady = layouts.contains { $0.size == size }
        if !isReady { layouts = [BookLayout(size: size)] }
        show(spread(firstPage: firstPage, size: size))
        curl?.invalidate()
        if isReady {
            curl?.prefetch()
        } else if isLaunch {
            layOutBook()
        } else {
            settling = Task { [weak self] in
                try? await Task.sleep(for: .seconds(0.3))
                if !Task.isCancelled { self?.layOutBook() }
            }
        }
    }

    @objc private func handleTap(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended, let curl else { return }
        let x = recognizer.location(in: view).x
        if x < view.bounds.width / 3 {
            curl.turn(forward: false, isSpread: pagesPerSpread == 2)
        } else if x > view.bounds.width * 2 / 3 {
            curl.turn(forward: true, isSpread: pagesPerSpread == 2)
        }
    }

    private func layOutBook() {
        let size = view.bounds.size
        makeSpreads(size: size)
        curl?.prefetch()
        // After the first page is on screen, so that opening does not wait for it.
        DispatchQueue.main.async { [weak self] in
            guard let self, view.bounds.size == size, size.width != size.height else { return }
            let turned = CGSize(width: size.height, height: size.width)
            layouts.append(BookLayout(size: turned))
            makeSpreads(size: turned)
        }
    }

    private func makeSpreads(size: CGSize) {
        for firstPage in stride(from: 0, to: pageCount, by: Self.pagesPerSpread(in: size)) {
            _ = spread(firstPage: firstPage, size: size)
        }
    }

    /// The spread laid out before, or one laid out now.
    private func spread(firstPage: Int, size: CGSize) -> UIView {
        let layout = layouts.firstIndex { $0.size == size }
        if let layout, let ready = layouts[layout].spreads[firstPage] { return ready }
        let spread = makeSpreadView(firstPage: firstPage, size: size)
        applySpineShadow(settingsPanel.configuration, to: spread)
        spread.layoutIfNeeded()
        if let layout { layouts[layout].spreads[firstPage] = spread }
        return spread
    }

    private func show(_ spread: UIView) {
        spreadView?.removeFromSuperview()
        pagesContainer.insertSubview(spread, at: 0)
        spreadView = spread
    }

    private func applySpineShadow(_ configuration: PageCurlConfiguration, to spread: UIView) {
        let existing = spread.subviews.compactMap { $0 as? SpineShadowView }.first
        guard Self.pagesPerSpread(in: spread.bounds.size) == 2, configuration.spineShadow != nil else {
            existing?.removeFromSuperview()
            return
        }
        let shadow = existing ?? {
            let created = SpineShadowView(configuration: configuration)
            spread.addSubview(created)
            return created
        }()
        shadow.configuration = configuration
        shadow.frame = SpineShadowView.frame(forSpreadBounds: spread.bounds, configuration: configuration)
    }

    private func makeSpreadView(firstPage: Int, size: CGSize) -> UIView {
        let spread = UIView(frame: CGRect(origin: .zero, size: size))
        spread.backgroundColor = paperColor
        let capacity = Self.pagesPerSpread(in: size)
        let pageWidth = size.width / CGFloat(capacity)
        for slot in 0..<capacity {
            let index = firstPage + slot
            guard index < pageCount else { break }
            let page = makePageView(index: index, size: CGSize(width: pageWidth, height: size.height))
            page.frame = CGRect(
                x: CGFloat(slot) * pageWidth, y: 0,
                width: pageWidth, height: size.height
            )
            spread.addSubview(page)
        }
        return spread
    }

    private func makePageView(index: Int, size: CGSize) -> UIView {
        let page = UIView()
        page.backgroundColor = paperColor

        let paragraph = NSMutableParagraphStyle()
        paragraph.alignment = .justified
        paragraph.firstLineHeadIndent = 24
        paragraph.lineSpacing = 3
        paragraph.hyphenationFactor = 1
        let font = UIFont(name: "Georgia", size: 19) ?? .systemFont(ofSize: 19)
        let margins = Self.pageMargins
        let number = UILabel()
        number.text = "\(index + 1)"
        number.font = .systemFont(ofSize: 15)
        number.textColor = .gray
        number.textAlignment = .center
        number.translatesAutoresizingMaskIntoConstraints = false
        page.addSubview(number)

        let textHeight = size.height - margins.top - Self.gapAboveNumber
            - number.intrinsicContentSize.height - margins.bottom
        let lines = max(Int(textHeight / (font.lineHeight + paragraph.lineSpacing)), 1)
        // A letter takes about half the type size, so this is a little more than the page holds.
        let textWidth = size.width - margins.left - margins.right
        let letters = lines * max(Int(textWidth / (font.pointSize / 2)), 1)
        let body = NSAttributedString(
            string: String(Self.pageText(index: index).prefix(letters)),
            attributes: [
                .font: font,
                .foregroundColor: UIColor(white: 0.1, alpha: 1),
                .paragraphStyle: paragraph,
            ]
        )
        let text = UILabel()
        text.attributedText = body
        text.numberOfLines = lines
        text.lineBreakMode = .byWordWrapping
        text.translatesAutoresizingMaskIntoConstraints = false
        text.setContentCompressionResistancePriority(.defaultLow, for: .vertical)
        page.addSubview(text)

        NSLayoutConstraint.activate([
            text.topAnchor.constraint(equalTo: page.topAnchor, constant: margins.top),
            text.leftAnchor.constraint(equalTo: page.leftAnchor, constant: margins.left),
            text.rightAnchor.constraint(equalTo: page.rightAnchor, constant: -margins.right),
            text.bottomAnchor.constraint(lessThanOrEqualTo: number.topAnchor, constant: -Self.gapAboveNumber),
            number.centerXAnchor.constraint(equalTo: page.centerXAnchor),
            number.bottomAnchor.constraint(equalTo: page.bottomAnchor, constant: -margins.bottom),
        ])
        return page
    }

    /// Every page starts at its own paragraph, so neighbouring pages differ while they turn. The text
    /// is longer than any page.
    private static func pageText(index: Int) -> String {
        let paragraphs = sampleText.components(separatedBy: "\n")
        let shift = index % paragraphs.count
        let round = Array(paragraphs[shift...]) + Array(paragraphs[..<shift])
        return Array(repeating: round, count: 5).flatMap { $0 }.joined(separator: "\n")
    }

    private static let sampleText = """
    Дорога шла вдоль реки, и с каждой верстой берег становился круче. Ямщик молчал, изредка \
    поглядывая на небо, где с запада медленно надвигалась тяжёлая серая туча. Лошади шли ровно, \
    колокольчик под дугой звенел глухо, будто издалека.
    Станционный дом показался только к вечеру: низкий, с покосившимся крыльцом и тусклым огнём \
    в окне. Смотритель долго разглядывал подорожную, потом вздохнул и сказал, что лошадей нет и \
    до утра не будет. Спорить было бесполезно, и путник, отряхнув снег с шинели, прошёл в комнату.
    В комнате пахло дымом и сушёными яблоками. На стене висели картинки в простых рамках, на столе \
    стоял самовар, давно остывший. Хозяйская дочь, девочка лет двенадцати, принесла свечу и, \
    не сказав ни слова, исчезла за перегородкой.
    Путник сел у окна. За стеклом метель уже разыгралась всерьёз: дорогу замело, ближние деревья \
    едва угадывались в белой мгле. Он подумал, что, пожалуй, и к лучшему задержаться здесь: письмо, \
    которое он вёз, могло подождать ещё день, а усталость за последнюю неделю накопилась такая, \
    что хотелось только тишины.
    Смотритель вернулся с охапкой дров, разжёг печь и, присев на лавку, принялся рассказывать о \
    прежних временах, когда по этой дороге ездили чаще, а станция была шумной и людной. Рассказ \
    тянулся неторопливо, как сама дорога, и путник слушал вполуха, глядя на огонь.
    Под утро метель стихла. Небо очистилось, и над лесом поднялось холодное солнце. Лошадей \
    привели, ямщик, другой, помоложе, весело прикрикнул, и сани снова побежали вдоль реки.
    """
}

// MARK: - Taps on the panel and the gear must not turn pages

extension DemoReaderViewController: UIGestureRecognizerDelegate {
    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer, shouldReceive touch: UITouch
    ) -> Bool {
        guard let touched = touch.view else { return true }
        return !touched.isDescendant(of: settingsPanel)
            && !touched.isDescendant(of: settingsButton)
    }
}

// MARK: - PageCurlHost

extension DemoReaderViewController: PageCurlHost {

    var currentPosition: Int { firstPage }

    func canTurn() -> Bool { true }

    func currentSpreadView() -> UIView? {
        spreadView
    }

    func neighbourSpreadView(forward: Bool) -> UIView? {
        neighbourFirstPage(forward: forward).map { spread(firstPage: $0, size: view.bounds.size) }
    }

    func showTarget(forward: Bool) async -> Bool {
        guard let neighbour = neighbourFirstPage(forward: forward) else { return false }
        firstPage = neighbour
        show(spread(firstPage: neighbour, size: view.bounds.size))
        curl?.prefetch()
        return true
    }

    func enqueue(_ step: @escaping @MainActor () async -> Void) {
        let previous = transitionQueue
        transitionQueue = Task { @MainActor in
            await previous?.value
            await step()
        }
    }

    private func neighbourFirstPage(forward: Bool) -> Int? {
        let target = forward ? firstPage + pagesPerSpread : firstPage - pagesPerSpread
        guard target >= 0, target < pageCount else { return nil }
        return target
    }
}
