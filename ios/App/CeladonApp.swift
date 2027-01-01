import SwiftUI

@main
struct CeladonApp: App {
    @UIApplicationDelegateAdaptor private var delegate: AppDelegate
    @State private var app = AppModel()
    @Environment(\.scenePhase) private var phase

    var body: some Scene {
        WindowGroup {
            RootView(app: app)
                .preferredColorScheme(.dark)
                .tint(.gold)
                .task { await app.start() }
                .onChange(of: phase, initial: true) {
                    switch phase {
                    case .background: app.leave()
                    case .active: app.comeBack()
                    default: break
                    }
                }
        }
    }
}

private struct RootView: View {
    let app: AppModel

    var body: some View {
        Group { screen }
            .sheet(isPresented: Binding { app.isShowingSettings } set: { if !$0 { app.closeSettings() } }) { SettingsView(app: app) }
    }

    @ViewBuilder private var screen: some View {
        // Over the settings, they show it themselves.
        if app.isAsking, !app.isShowingSettings { ConnectView(app: app) } else if let stage = app.stage {
            TabsView(app: app, stage: stage).id(ObjectIdentifier(stage))
        } else if app.hasNoRenderer {
            ContentUnavailableView {
                Label("No table", systemImage: "exclamationmark.triangle")
            } description: { Text("This phone couldn’t get ready to draw the packs") } actions: { Button("Try again", action: app.tryAgain) }
        }
    }
}
