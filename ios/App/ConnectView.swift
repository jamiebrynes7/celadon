import SwiftUI

/// Asks where the player's server is.
struct ConnectView: View {
    @Bindable var app: AppModel
    @FocusState private var isTyping: Bool
    /// Without the keyboard, which makes room for itself.
    @State private var height: CGFloat = 0
    /// How far from the top of the screen the form begins.
    @State private var top: CGFloat = 0
    private static let iconSize: CGFloat = 120

    var body: some View {
        NavigationStack {
            Form {
                // Its middle is two thirds up the screen.
                VStack(spacing: 14) {
                    Image(.icon).resizable().frame(width: Self.iconSize, height: Self.iconSize).clipShape(.rect(cornerRadius: Self.iconSize * 0.225)).accessibilityHidden(true)
                    Text("Celadon").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                }
                .frame(maxWidth: .infinity)
                .padding(.top, max(0, height / 3 - top - Self.iconSize / 2))
                .listRowInsets(EdgeInsets())
                .listRowBackground(Color.clear)
                Group {
                    Section {
                        TextField("https://celadon.example.com", text: $app.typed)
                            .keyboardType(.URL)
                            .textContentType(.URL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .submitLabel(.go)
                            .focused($isTyping)
                            .onSubmit(connect)
                            .accessibilityLabel("Address of your server")
                    } header: { Text("Address of your server") } footer: {
                        if let refusal = app.refusal { Text(refusal).font(.subheadline).foregroundStyle(.red) } else {
                            Text("It’s the one where you open Celadon in a browser")
                        }
                    }
                    Button(action: connect) {
                        HStack {
                            Text(app.isLooking ? "Looking for Celadon" : "Connect")
                            Spacer()
                            if app.isLooking { ProgressView() }
                        }
                    }
                    .disabled(app.isLooking)
                }
                .listRowBackground(Color.band)
            }
            .contentMargins(.top, 0, for: .scrollContent)
            .scrollContentBackground(.hidden)
            .onGeometryChange(for: CGRect.self) { $0.frame(in: .global) } action: {
                top = $0.minY
                height = max(height, $0.maxY)
            }
            .background(.night)
            .toolbar {
                if app.connection != nil { ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: app.keepAddress).disabled(app.isLooking) } }
            }
        }
        .onChange(of: app.refusal) { if let refusal = app.refusal { AccessibilityNotification.Announcement(refusal).post() } }
    }

    private func connect() {
        isTyping = false
        Task { await app.connect() }
    }
}
