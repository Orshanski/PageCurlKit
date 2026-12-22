import PageCurlKit

/// The panel's tabs: one kind of turn each, with its own values. The open tab's turn is played.
struct DemoCurlSettings {
    enum Tab: Int, CaseIterable {
        case cone
        case rollingLeaf

        var title: String {
            switch self {
            case .cone: "2.0"
            case .rollingLeaf: "Rolling leaf"
            }
        }

        var defaults: PageCurlConfiguration {
            switch self {
            case .cone: PageCurlConfiguration()
            case .rollingLeaf: .rollingLeaf
            }
        }
    }

    var tab = Tab.cone
    private var changed: [Tab: PageCurlConfiguration] = [:]

    var configuration: PageCurlConfiguration {
        get { changed[tab] ?? tab.defaults }
        set { changed[tab] = newValue }
    }

    mutating func resetTab() {
        changed[tab] = nil
    }
}
