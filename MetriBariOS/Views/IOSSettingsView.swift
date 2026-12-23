import MetriBarKit
import SwiftUI

/// The settings tab on iPhone, and the settings sheet on iPad.
struct IOSSettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openURL) private var openURL
    @State private var editing: ServerSheetItem?
    @State private var removal: ServerConfig?
    /// Its own sheet: on iPad, the settings are a sheet already.
    @State private var showsAddServer = false

    var body: some View {
        Form {
            Section("Servers") {
                ForEach(model.servers) { config in
                    Button {
                        editing = ServerSheetItem(id: config.id)
                    } label: {
                        ServerSettingsRow(
                            config: config, health: model.center.monitor(for: config.id)?.health ?? .unknown)
                    }
                    .foregroundStyle(.primary)
                }
                .onDelete { offsets in
                    removal = offsets.first.map { model.servers[$0] }
                }
                .onMove { model.move(fromOffsets: $0, toOffset: $1) }
                Button("Add Server…", systemImage: "plus") { showsAddServer = true }
            }

            Section {
                Picker("Server list", selection: baseBinding) {
                    ForEach(Preferences.baseIntervalChoices, id: \.self) { seconds in
                        Text("Every \(seconds) seconds").tag(seconds)
                    }
                }
                Picker("Server page", selection: liveBinding) {
                    ForEach(Preferences.liveIntervalChoices, id: \.self) { seconds in
                        Text(
                            seconds == 1
                                ? String(localized: "Every second") : String(localized: "Every \(seconds) seconds")
                        )
                        .tag(seconds)
                    }
                }
            } header: {
                Text("Refresh")
            } footer: {
                Text(
                    "MetriBar asks your servers while it is open. With notifications or a widget, it also does so now and then in the background, when the system allows it. It collects no data and sends nothing to anyone else."
                )
            }

            Section {
                NavigationLink {
                    NotificationSettingsView()
                        .navigationTitle("Notifications")
                } label: {
                    Label("Notifications", systemImage: "bell.badge")
                }
                NavigationLink {
                    ThresholdSettingsView()
                        .navigationTitle("Thresholds")
                } label: {
                    Label("Thresholds", systemImage: "slider.horizontal.3")
                }
                Button {
                    openURL(LocalNetworkCheck.settingsURL)
                } label: {
                    Label("Local Network Access", systemImage: "network")
                }
                .foregroundStyle(.primary)
            } footer: {
                Text("Local network access lets MetriBar reach servers in your home or office network.")
            }

            Section("About") {
                LabeledContent("Version", value: AppModel.currentVersion.description)
                Link("Source Code", destination: AboutLinks.sourceURL)
                Link("Report a Problem", destination: AboutLinks.issuesURL)
            }
        }
        .navigationTitle("Settings")
        .sheet(isPresented: $showsAddServer) {
            AddServerSheet()
        }
        .sheet(item: $editing) { item in
            AddServerSheet(editingServerID: item.id)
        }
        .serverRemovalConfirmation($removal)
    }

    private var baseBinding: Binding<Int> {
        Binding(
            get: { model.preferences.baseIntervalSeconds },
            set: { value in model.update { $0.baseIntervalSeconds = value } }
        )
    }

    private var liveBinding: Binding<Int> {
        Binding(
            get: { model.preferences.liveIntervalSeconds },
            set: { value in model.update { $0.liveIntervalSeconds = value } }
        )
    }
}

enum AboutLinks {
    static let sourceURL = URL(string: "https://github.com/schnabstar/MetriBar")!
    static let issuesURL = URL(string: "https://github.com/schnabstar/MetriBar/issues")!
}

private struct ServerSettingsRow: View {
    let config: ServerConfig
    let health: ServerHealth

    var body: some View {
        HStack(spacing: 10) {
            HealthBadge(health: config.isEnabled ? health : .unknown)
            VStack(alignment: .leading, spacing: 2) {
                Text(config.displayName)
                Text(config.url.host() ?? config.url.absoluteString)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .lineLimit(1)
            Spacer(minLength: 8)
            if !config.isEnabled {
                Text("Paused").foregroundStyle(.secondary)
            }
        }
        .contentShape(.rect)
    }
}
