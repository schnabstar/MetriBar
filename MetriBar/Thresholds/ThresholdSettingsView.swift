import MetriBarKit
import SwiftUI

/// The rules the user set: list, templates and the editor sheet.
struct ThresholdSettingsView: View {
    @Environment(AppModel.self) private var model
    @State private var selection: UUID?
    @State private var sheet: RuleSheet?

    var body: some View {
        content
            .sheet(item: $sheet) { sheet in
                RuleEditorView(rule: sheet.rule, isNew: sheet.isNew) { saved in
                    if let saved {
                        model.saveRule(saved)
                        selection = saved.id
                    }
                    self.sheet = nil
                }
                #if os(macOS)
                    .presentationSizing(.form.fitted(horizontal: false, vertical: true))
                #endif
            }
    }

    #if os(macOS)
        /// A list with + and − below it, as in the panes of System Settings.
        private var content: some View {
            VStack(spacing: 0) {
                if model.rules.isEmpty {
                    emptyState
                        .frame(maxHeight: .infinity)
                } else {
                    List(selection: $selection) {
                        ForEach(model.rules) { rule in
                            RuleRow(rule: rule, serverName: serverName(rule))
                                .tag(rule.id)
                        }
                    }
                    .contextMenu(forSelectionType: UUID.self) { ids in
                        if let id = ids.first, let rule = model.rules.first(where: { $0.id == id }) {
                            Button("Edit…") { edit(rule) }
                            Button("Duplicate") { selection = model.duplicateRule(id) }
                            Divider()
                            Button("Delete", role: .destructive) { delete(id) }
                        }
                    } primaryAction: { ids in
                        if let id = ids.first, let rule = model.rules.first(where: { $0.id == id }) { edit(rule) }
                    }
                    .onDeleteCommand { if let selection { delete(selection) } }
                    Text(Self.footnote)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 8)
                }
                Divider()
                bottomBar
            }
        }

        private var bottomBar: some View {
            HStack(spacing: 2) {
                if !model.rules.isEmpty {
                    addMenu
                        .menuStyle(.button)
                        .labelStyle(.iconOnly)
                        .menuIndicator(.hidden)
                        .frame(width: 24, height: 22)
                        .help("Add Rule")
                    Button("Delete", systemImage: "minus") { if let selection { delete(selection) } }
                        .labelStyle(.iconOnly)
                        .frame(width: 24, height: 22)
                        .disabled(selection == nil)
                        .help("Delete Rule")
                    Spacer()
                    Button("Edit…") {
                        if let rule = model.rules.first(where: { $0.id == selection }) { edit(rule) }
                    }
                    .disabled(selection == nil)
                } else {
                    Spacer()
                }
            }
            .buttonStyle(.borderless)
            .padding(4)
            .padding(.horizontal, 4)
        }
    #else
        /// Rows that open the editor, switches in the rows as in Clock's
        /// alarms, and + in the navigation bar.
        private var content: some View {
            List {
                if !model.rules.isEmpty {
                    Section {
                        ForEach(model.rules) { rule in
                            RuleRow(rule: rule, serverName: serverName(rule)) { edit(rule) }
                                .contextMenu {
                                    Button("Edit…", systemImage: "pencil") { edit(rule) }
                                    Button("Duplicate", systemImage: "plus.square.on.square") {
                                        selection = model.duplicateRule(rule.id)
                                    }
                                    Divider()
                                    Button("Delete", systemImage: "trash", role: .destructive) { delete(rule.id) }
                                }
                        }
                        .onDelete { offsets in
                            for id in offsets.map({ model.rules[$0].id }) { delete(id) }
                        }
                    } footer: {
                        Text(Self.footnote)
                    }
                }
            }
            .overlay {
                if model.rules.isEmpty { emptyState }
            }
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    addMenu
                }
            }
        }
    #endif

    private static let footnote = String(
        localized:
            "Rules only change what MetriBar shows and reports; nothing changes on your servers. A rule that fires changes the status icon like a warning from Glances."
    )

    private var emptyState: some View {
        ContentUnavailableView {
            Label("No Rules", systemImage: "slider.horizontal.3")
        } description: {
            Text(
                "Set your own limits, such as CPU above 90 % for 5 minutes. A rule that fires changes the status icon, and is reported by notifications if they are on."
            )
        } actions: {
            addMenu
                .labelStyle(.titleOnly)
                .fixedSize()
        }
    }

    private var addMenu: some View {
        Menu {
            ForEach(RuleTemplate.all) { template in
                Button(template.title) { sheet = RuleSheet(rule: template.rule, isNew: true) }
            }
            Divider()
            Button("Custom Rule…") {
                sheet = RuleSheet(rule: ThresholdRule(metric: RuleMetric(.cpu), limit: 90), isNew: true)
            }
        } label: {
            Label("Add Rule", systemImage: "plus")
        }
    }

    private func edit(_ rule: ThresholdRule) {
        sheet = RuleSheet(rule: rule, isNew: false)
    }

    /// Deletes the rule and selects its neighbor, as Finder does.
    private func delete(_ id: UUID) {
        let index = model.rules.firstIndex { $0.id == id }
        model.removeRule(id)
        guard selection == id else { return }
        selection = index.flatMap { model.rules.indices.contains($0) ? model.rules[$0].id : model.rules.last?.id }
    }

    private func serverName(_ rule: ThresholdRule) -> String {
        guard let id = rule.serverID else { return String(localized: "All servers") }
        return model.server(id)?.displayName ?? String(localized: "Unknown server")
    }
}

private struct RuleSheet: Identifiable {
    let id = UUID()
    var rule: ThresholdRule
    var isNew: Bool
}

private struct RuleRow: View {
    @Environment(AppModel.self) private var model
    let rule: ThresholdRule
    let serverName: String
    /// Opens the editor; on the Mac, a double click does that instead.
    var onEdit: (() -> Void)?

    var body: some View {
        #if os(macOS)
            HStack(spacing: 10) {
                toggle
                    .controlSize(.small)
                text
            }
            .padding(.vertical, 2)
        #else
            HStack(spacing: 12) {
                Button {
                    onEdit?()
                } label: {
                    text
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(.rect)
                }
                .foregroundStyle(.primary)
                toggle
            }
        #endif
    }

    private var toggle: some View {
        Toggle("Rule is on", isOn: enabled)
            .labelsHidden()
            .toggleStyle(.switch)
    }

    private var text: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(RuleText.summary(rule))
            Text(
                "\(Image(systemName: rule.severity.level.symbolName)) \(RuleText.severityLabel(rule.severity)) · \(serverName)"
            )
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .opacity(rule.isEnabled ? 1 : 0.5)
    }

    private var enabled: Binding<Bool> {
        Binding(
            get: { rule.isEnabled },
            set: { value in
                var changed = rule
                changed.isEnabled = value
                model.saveRule(changed)
            })
    }
}
