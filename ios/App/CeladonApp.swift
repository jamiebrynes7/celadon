import SwiftUI

@main
struct CeladonApp: App {
    @State private var app = AppModel()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView(app: app)
                .preferredColorScheme(.dark)
                .tint(.gold)
                .task { await app.start() }
                .onChange(of: phase) { if phase == .background { app.finishSaving() } }
        }
    }
}

private struct RootView: View {
    let app: AppModel

    var body: some View {
        if app.isAsking { ConnectView(app: app) } else if let packs = app.packs { TabsView(app: app, packs: packs) } else if app.hasNoRenderer {
            ContentUnavailableView {
                Label("No table", systemImage: "exclamationmark.triangle")
            } description: { Text("This phone couldn’t get ready to draw the packs") } actions: { Button("Try again", action: app.tryAgain) }
        }
    }
}
