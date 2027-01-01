/// What iOS says about notifications of any kind.
@MainActor public protocol Permission {
    /// Whether the player lets the app send notifications, or nil if they weren't asked yet.
    func isAllowed() async -> Bool?
    /// Has iOS ask the player.
    func ask() async -> Bool
}
