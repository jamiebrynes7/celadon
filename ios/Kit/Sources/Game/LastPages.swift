/// The page that each set's binder was left at on this phone, by the set's ID (web/src/collection/last-page.ts).
public struct LastPages {
    package private(set) var pages: [String: Int]
    private let keep: ([String: Int]) throws -> Void

    /// pages is what was kept. If keeping fails, binders open at their first page after a restart.
    public init(_ pages: [String: Int] = [:], keep: @escaping ([String: Int]) throws -> Void = { _ in }) {
        self.pages = pages
        self.keep = keep
    }

    /// One that the binder doesn't have counts as the first.
    func page(of set: String, count: Int) -> Int { pages[set].flatMap { (0 ..< count).contains($0) ? $0 : nil } ?? 0 }

    package mutating func remember(_ page: Int, of set: String) {
        guard pages[set] != page else { return }
        pages[set] = page
        try? keep(pages)
    }
}
