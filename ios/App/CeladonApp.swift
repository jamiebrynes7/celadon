import SwiftUI

@main
struct CeladonApp: App {
    var body: some Scene {
        WindowGroup { ContentView() }
    }
}

struct ContentView: View {
    @State private var game: GameModel?
    @State private var problem: String?
    @State private var isSetUp = false
    @Environment(\.scenePhase) private var scenePhase

    var body: some View {
        ZStack {
            Color.black
            if let game {
                GameView(game: game)
                if !game.isPosing { Overlay(game: game, isSetUp: $isSetUp) }
            } else if let problem { Text(problem).padding() }
        }
        .ignoresSafeArea()
        .statusBarHidden(game?.isPosing ?? false)
        .persistentSystemOverlays(.hidden)
        .onChange(of: scenePhase) { if scenePhase == .active { game?.wake() } }
        .task {
            do { game = try GameModel() } catch { problem = "\(error)" }
        }
        .sheet(isPresented: $isSetUp) {
            if let game { SetupView(game: game) }
        }
    }
}

private struct Overlay: View {
    let game: GameModel
    @Binding var isSetUp: Bool

    var body: some View {
        VStack(spacing: 4) {
            HStack {
                if game.showsRate { Text(game.rate).font(.system(size: 12).monospacedDigit()) }
                Spacer()
                Button("Settings", systemImage: "gearshape.fill") { isSetUp = true }.labelStyle(.iconOnly).font(.title3)
            }
            .frame(height: 44)
            Group {
                Text(game.words.title).font(.custom("GillSans-Bold", size: 28))
                Text(game.words.mark).font(.custom("GillSans-SemiBold", size: 18)).foregroundStyle(game.words.isGold ? Color(red: 1, green: 0.8, blue: 0.27) : .secondary)
                Spacer()
                Text(game.words.hint).font(.custom("GillSans", size: 18)).foregroundStyle(.secondary)
            }
            .allowsHitTesting(false)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 20)
        .padding(.top, 56)
        .padding(.bottom, 60)
    }
}

private struct SetupView: View {
    @Bindable var game: GameModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Form {
            Section {
                Button("Open a new pack") { game.begin(); dismiss() }
                Button("Go to the holo") { game.goToHolo(); dismiss() }
                Button("Measure a whole opening") { game.measure(); dismiss() }
            }
            Section {
                Toggle("Haptics", isOn: $game.hasHaptics)
                Toggle("Tilt with the phone", isOn: $game.hasTilt)
                Toggle("Show the frame rate", isOn: $game.showsRate)
                Picker("Pixels per point", selection: $game.sharpness) {
                    Text("2, as the web").tag(2)
                    Text("3, all of them").tag(3)
                }
            }
        }
        .presentationDetents([.medium, .large])
    }
}
