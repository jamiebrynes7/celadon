import Client
import Game
import Phone
import Rendering
import SwiftUI

/// The settings page, over the tab, which waits behind it.
struct SettingsView: View {
    @Bindable var app: AppModel
    /// What can be opened from it.
    enum Page { case licences }
    @Environment(\.openURL) private var openURL
    private var reminder: Reminder { app.reminder }

    var body: some View {
        NavigationStack(path: $app.settingsPath) {
            Form {
                Group {
                    Section {
                        Toggle(isOn: Binding { app.isTilting } set: { app.tilt($0) }) { Words("Tilt", "Cards move with your phone") }
                    }
                    if let notifications = app.notifications { self.notifications(notifications) }
                    if let sync = app.stage?.game.sync { Section { todoist(sync) } }
                    if let address = app.address {
                        Section("Server") {
                            Text(address).textSelection(.enabled)
                            Button("Use another address", action: app.askForAddress).foregroundStyle(.gold)
                        }
                    }
                    thisApp
                    Section {
                        NavigationLink("Licences", value: Page.licences)
                    }
                }
                .listRowBackground(Color.band)
            }
            .tint(.gold)
            .contentMargins(.top, 8, for: .scrollContent)
            .scrollContentBackground(.hidden)
            .background(.night)
            .navigationDestination(for: Page.self) { page in
                switch page {
                case .licences: LicencesView()
                }
            }
            .navigationTitle("Settings")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done", action: app.closeSettings) } }
        }
        .foregroundStyle(.ink)
        .presentationBackground(.night)
        .fullScreenCover(isPresented: Binding { app.isAsking } set: { if !$0 { app.keepAddress() } }) { ConnectView(app: app).tint(.gold) }
    }

    private func notifications(_ notifications: ServerNotifications) -> some View {
        Section {
            Toggle(isOn: Binding { notifications.isOn } set: { isOn in Task { await notifications.turn(isOn) } }) { Words("Notifications", notifications.words) }
                .disabled(!notifications.isEnabled)
            if notifications.isDeclined { allow }
            let test = notifications.testView
            if test.isShown {
                VStack(alignment: .leading, spacing: 2) {
                    Button("Send a test notification") { Task { await notifications.test() } }
                        .foregroundStyle(test.isEnabled ? .gold : .secondary)
                        .disabled(!test.isEnabled)
                    // Apart from the button, as it says what to do while that is off.
                    Text(test.words).font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
    }

    private var allow: some View {
        Button("Allow notifications in Settings") { if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) } }.foregroundStyle(.gold)
    }

    private func todoist(_ sync: SyncWords) -> some View {
        HStack {
            Words(sync.title, sync.checked)
            Spacer()
            Circle().fill(sync.isStale ? .red : .green).frame(width: 10, height: 10).accessibilityHidden(true)
        }
        .accessibilityElement(children: .combine)
    }

    private var thisApp: some View {
        Section {
            LabeledContent("Version") { Text(Bundle.main.version).foregroundStyle(.secondary) }
            switch reminder.expiry {
            case .never: Text("This build doesn’t expire")
            case .unknown: Text("Can’t tell when this build stops opening")
            case .on:
                LabeledContent("Stops opening on") { Text(reminder.lastDay ?? "").foregroundStyle(reminder.isNear ? .gold : .secondary) }
                Toggle(isOn: Binding { reminder.isOn } set: { isOn in Task { await reminder.turn(isOn) } }) { Words("Reminder", reminder.words) }
                if reminder.state == .declined { allow }
            }
        } header: { Text("This app") } footer: {
            if case .on = reminder.expiry { Text("Install Celadon again before then, and it opens for longer. Your collection is safe on the server.") }
        }
    }
}

/// A name with a line of explanation.
private struct Words: View {
    let name: String, explanation: String?
    init(_ name: String, _ explanation: String?) {
        self.name = name
        self.explanation = explanation
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(name)
            if let explanation { Text(explanation).font(.subheadline).foregroundStyle(.secondary) }
        }
    }
}

private struct LicencesView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                Text(Licence.threeJS.name).font(.headline).accessibilityAddTraits(.isHeader)
                Text("Parts of how Celadon draws packs and the Poké Ball come from it")
                Text(Licence.threeJS.paragraphs.joined(separator: "\n\n")).font(.footnote).foregroundStyle(.secondary).textSelection(.enabled)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(20)
        }
        .background(.night)
        .navigationTitle("Licences")
        .navigationBarTitleDisplayMode(.inline)
    }
}

private extension Bundle {
    /// The last release, and the commit that it was built from.
    var version: String {
        let release = infoDictionary?["CeladonRelease"] as? String ?? "", commit = infoDictionary?["CeladonCommit"] as? String ?? ""
        return commit.isEmpty ? release : "\(release) (\(commit))"
    }
}
