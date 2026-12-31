import Client
import Game
import SwiftUI

/// The packs that wait and those that are half open, as a plain list.
struct PacksView: View {
    let app: AppModel, connection: Connection
    @Environment(\.scenePhase) private var phase
    private var session: Session { connection.session }

    var body: some View {
        NavigationStack {
            Group {
                if let home = session.home { list(home) } else if let problem = connection.problem {
                    ContentUnavailableView {
                        Label("No answer", systemImage: "wifi.exclamationmark")
                    } description: { Text(problem) } actions: {
                        Button("Try again") { Task { await connection.refresh() } }.buttonStyle(.borderedProminent).foregroundStyle(.night)
                        Button("Use another address", action: app.askForAddress)
                    }
                } else { ProgressView("Fetching your packs") }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(.night)
            .navigationTitle("Packs")
            .toolbar {
                if let home = session.home {
                    ToolbarItemGroup(placement: .topBarTrailing) {
                        Amount(.ticket, home.tickets, home.tickets == 1 ? "ticket" : "tickets")
                        Amount(.coin, home.coins, home.coins == 1 ? "coin" : "coins")
                    }
                }
            }
        }
        // New packs and coins appear by themselves.
        .task(id: phase) {
            while phase == .active, !Task.isCancelled {
                await connection.refresh()
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }

    private func list(_ home: HomeInfo) -> some View {
        List {
            Group {
                if let words = connection.problem ?? app.trouble ?? session.trouble {
                    Section {
                        Label(words, systemImage: "exclamationmark.triangle").foregroundStyle(.red)
                        if connection.problem != nil { Button("Try again") { Task { await connection.refresh() } } }
                    }
                }
                if !home.halfOpen.isEmpty {
                    Section("Half open") {
                        ForEach(home.halfOpen.reversed()) { row(.halfOpen($0.id), $0.wrapper, $0.set, "\($0.seen) of \($0.cards) cards turned over") }
                    }
                }
                Section("Waiting") {
                    ForEach(home.waiting.reversed()) { row(.waiting($0.id), $0.wrapper, $0.set, $0.isGift ? "A gift" : nil) }
                    if home.waiting.isEmpty { Text("No pack waits. Get one in the web game’s store").foregroundStyle(.secondary) }
                }
                Section {
                    Button("Use another address", action: app.askForAddress).disabled(app.upcoming != nil)
                } footer: { Text("Connected to \(connection.server.address.url.absoluteString)") }
            }
            .listRowBackground(Color.band)
        }
        .scrollContentBackground(.hidden)
        .refreshable { await connection.refresh() }
    }

    private func row(_ choice: Session.Choice, _ wrapper: WrapperInfo, _ set: SetInfo, _ about: String?) -> some View {
        Button { Task { await app.open(choice) } } label: {
            HStack(spacing: 14) {
                WrapperPicture(wrapper: wrapper, pictures: connection.pictures)
                VStack(alignment: .leading, spacing: 2) {
                    Text(wrapper.name).font(.headline)
                    Text([set.name, about].compactMap(\.self).joined(separator: " · ")).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                if app.upcoming == choice.pack { ProgressView() } else { Image(systemName: "chevron.forward").foregroundStyle(.tertiary).accessibilityHidden(true) }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(app.upcoming != nil)
    }
}

private struct WrapperPicture: View {
    let wrapper: WrapperInfo, pictures: Pictures
    @State private var image: UIImage?

    var body: some View {
        ZStack {
            Color(hex: wrapper.tint)
            if let image { Image(uiImage: image).resizable() }
        }
        .frame(width: 44, height: 73)
        .accessibilityHidden(true)
        .task(id: wrapper.front) {
            guard let path = wrapper.front, let file = try? await pictures.file(path) else { return }
            image = await UIImage(data: file)?.byPreparingThumbnail(ofSize: CGSize(width: 132, height: 219))
        }
    }
}

/// How many of something the player has.
private struct Amount: View {
    let icon: ImageResource, count: Int, unit: String

    init(_ icon: ImageResource, _ count: Int, _ unit: String) {
        self.icon = icon
        self.count = count
        self.unit = unit
    }

    var body: some View {
        HStack(spacing: 5) {
            Image(icon).resizable().frame(width: 22, height: 22)
            Text("\(count)").monospacedDigit()
        }
        // The toolbar would rather cut the number off.
        .fixedSize()
        .padding(.horizontal, 6)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(count) \(unit)")
    }
}
