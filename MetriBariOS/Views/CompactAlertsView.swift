import MetriBarKit
import SwiftUI

/// The incidents and events of one server as an inset grouped list.
struct CompactAlertsView: View {
    let monitor: ServerMonitor

    var body: some View {
        let snapshot = monitor.snapshot
        if snapshot.alerts == nil {
            FeedPlaceholder(monitor: monitor, feed: .alerts)
        } else if incidents.isEmpty, events.isEmpty, rules.isEmpty {
            ContentUnavailableView(
                "No Alerts", systemImage: "checkmark.circle",
                description: Text(
                    snapshot.incidents?.isInitializing == true
                        ? String(localized: "Glances is still collecting its first values.")
                        : String(localized: "No value has crossed a Glances threshold recently.")))
        } else {
            List {
                if !rules.isEmpty {
                    Section("Your Rules") {
                        ForEach(rules, id: \.self) { condition in
                            RuleConditionRow(condition: condition)
                        }
                    }
                }
                if !incidents.isEmpty {
                    Section("Incidents") {
                        ForEach(Array(incidents.enumerated()), id: \.offset) { _, incident in
                            IncidentRow(incident: incident)
                                .padding(.vertical, 2)
                        }
                    }
                }
                if !events.isEmpty {
                    Section("Events") {
                        ForEach(events) { event in
                            EventListRow(event: event)
                        }
                    }
                }
            }
            .monospacedDigit()
        }
    }

    /// Ongoing first, then the most recent.
    private var incidents: [AlertIncident] {
        (monitor.snapshot.incidents?.incidents ?? []).sorted { lhs, rhs in
            if (lhs.ongoing == true) != (rhs.ongoing == true) { return lhs.ongoing == true }
            return (lhs.beginDate ?? .distantPast) > (rhs.beginDate ?? .distantPast)
        }
    }

    private var events: [EventTableRow] {
        (monitor.snapshot.alerts ?? []).enumerated().map { EventTableRow(index: $0.offset, event: $0.element) }
            .sorted { $0.date > $1.date }
    }

    /// The user's rules that fire on this server.
    private var rules: [Condition] {
        monitor.ruleConditions.filter { $0.level >= .warning }
    }
}

private struct EventListRow: View {
    let event: EventTableRow

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(event.subject)
                Text(Format.time(event.eventDate))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 2) {
                LevelLabel(level: event.level)
                    .font(.footnote)
                if event.value.isFinite {
                    Text(Format.number(event.value, fractionDigits: 1))
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// A rule of the user that fires, with its level.
struct RuleConditionRow: View {
    let condition: Condition

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: condition.level.symbolName)
                .foregroundStyle(condition.level.color)
            Text(condition.rule.map(RuleText.condition) ?? String(localized: "Rule"))
            Spacer(minLength: 8)
            LevelLabel(level: condition.level)
                .labelStyle(.titleOnly)
                .font(.footnote)
        }
        .accessibilityElement(children: .combine)
    }
}
