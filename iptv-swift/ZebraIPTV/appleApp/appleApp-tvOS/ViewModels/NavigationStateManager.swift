import Foundation



struct NavigationNode: Identifiable, Hashable {
    enum Kind: String, Hashable {
        case root
        case screen
        case section
    }

    let id: UUID
    let kind: Kind
    let feature: String
    let screenId: String
    let sectionId: String?
    let contentType: String?
    let genreName: String?

    init(
        kind: Kind,
        feature: String,
        screenId: String,
        sectionId: String? = nil,
        contentType: String? = nil,
        genreName: String? = nil,
        id: UUID = UUID()
    ) {
        self.id = id
        self.kind = kind
        self.feature = feature
        self.screenId = screenId
        self.sectionId = sectionId
        self.contentType = contentType
        self.genreName = genreName
    }
}



@MainActor
final class NavigationStateManager: ObservableObject {
    enum BackDecision {
        case closePopup
        case dismissModal
        case pop
        case exitApp
    }

    @Published private(set) var stack: [NavigationNode]
    @Published var isPopupOpen: Bool = false
    @Published var isModalPresented: Bool = false

    init(
        root: NavigationNode = NavigationNode(
            kind: .root,
            feature: "root",
            screenId: "root"
        )
    ) {
        stack = [root]
    }

    var depth: Int { stack.count }
    var canPop: Bool { stack.count > 1 }
    var current: NavigationNode? { stack.last }

    func push(_ node: NavigationNode) {
        stack.append(node)
    }

    @discardableResult
    func pop(node: NavigationNode? = nil) -> NavigationNode? {
        guard stack.count > 1 else { return nil }

        if let node = node {
            guard stack.last == node else { return nil }
        }

        return stack.popLast()
    }

    func replaceRoot(_ node: NavigationNode) {
        stack = [node]
    }

}
