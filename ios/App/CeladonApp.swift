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
                .onChange(of: phase) {
                    switch phase {
                    case .active: app.wake()
                    case .background: app.finishSaving()
                    default: break
                    }
                }
        }
    }
}

private struct RootView: View {
    let app: AppModel

    var body: some View {
        if app.isAsking { ConnectView(app: app) } else if let connection = app.connection {
            if let opening = app.opening { OpeningView(opening: opening, close: app.close) } else { PacksView(app: app, connection: connection) }
        }
    }
}
