//
//  TeamEventViews.swift
//  PitchMark
//
//  A practice or other team event: its card (when, where, directions,
//  notes) and its editor - from the Team Schedule, Home's Games list and
//  Home's + card (2026-11-30). Model and rules: TeamEvent.swift.
//

import SwiftUI

/// Adds or edits a practice / event. From Home the team is picked here
/// (only teams this user schedules for); from a team page it's fixed.
struct TeamEventEditor: View {
    let isNew: Bool
    /// Teams it may go on. One team (a team page) shows no picker.
    let teams: [TourneyStore.TeamAccess]
    /// Which teams are in My Teams - listed first, like a new game's Our
    /// team picker (TeamPickerOrder). Nil = one list by name.
    var mineTeamIds: Set<String>? = nil
    let onSave: (TeamEvent) -> Void
    var onDelete: ((TeamEvent) -> Void)? = nil

    @Environment(\.dismiss) private var dismiss
    @State private var event: TeamEvent
    @State private var searchingPlace = false

    init(event: TeamEvent, isNew: Bool, teams: [TourneyStore.TeamAccess], mineTeamIds: Set<String>? = nil,
         onSave: @escaping (TeamEvent) -> Void, onDelete: ((TeamEvent) -> Void)? = nil) {
        var start = event
        // A new one starts on the first of My Teams.
        if start.teamId.isEmpty,
           let first = TeamPickerOrder.scheduleGroups(teams, mineTeamIds: mineTeamIds).first?.teams.first {
            start.teamId = first.id
        }
        _event = State(initialValue: start)
        self.isNew = isNew
        self.teams = teams
        self.mineTeamIds = mineTeamIds
        self.onSave = onSave
        self.onDelete = onDelete
    }

    private var canSave: Bool {
        !event.teamId.isEmpty && (event.end.map { $0 > event.start } ?? true)
    }

    var body: some View {
        NavigationStack {
            Form {
                Picker("Type", selection: $event.kind) {
                    ForEach(TeamEventKind.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                .accessibilityIdentifier("teamEvent.kind")
                if teams.count > 1 {
                    Picker("Team", selection: $event.teamId) {
                        ForEach(Array(TeamPickerOrder.scheduleGroups(teams, mineTeamIds: mineTeamIds).enumerated()),
                                id: \.offset) { _, group in
                            Section {
                                ForEach(group.teams) { Text($0.name).tag($0.id) }
                            } header: {
                                if let title = group.title { Text(title) }
                            }
                        }
                    }
                    .accessibilityIdentifier("teamEvent.team")
                }
                TextField(event.kind == .practice ? "Title (optional, e.g. Hitting practice)" : "What is it? (e.g. Team photos)",
                          text: $event.title)
                    .accessibilityIdentifier("teamEvent.title")
                DatePicker("Starts", selection: $event.start, displayedComponents: [.date, .hourAndMinute])
                    .accessibilityIdentifier("teamEvent.start")
                TourneyOptionalDateRow(title: "Ends", value: $event.end, components: [.hourAndMinute],
                                       defaultDate: event.start.addingTimeInterval(5400))
                if let end = event.end, end <= event.start {
                    Text("Ends before it starts.")
                        .font(.caption)
                        .foregroundStyle(.red)
                }
                Section("Where") {
                    Button {
                        searchingPlace = true
                    } label: {
                        Label(event.place.isEmpty ? "Find the field, park or gym"
                                : (event.place.name.isEmpty ? event.place.address : event.place.name),
                              systemImage: "mappin.and.ellipse")
                    }
                    HStack {
                        Text("Spot").foregroundStyle(.secondary)
                        TextField("Field, cage, room", text: $event.spot)
                    }
                }
                Section("Notes") {
                    TextField("What to bring, what you'll work on", text: $event.notes, axis: .vertical)
                        .lineLimit(2...6)
                        .accessibilityIdentifier("teamEvent.notes")
                }
                Section {
                    Toggle("Canceled", isOn: $event.canceled)
                        .accessibilityIdentifier("teamEvent.canceled")
                } footer: {
                    Text("A canceled \(event.kind.title.lowercased()) stays on the schedule, marked Canceled, so families see it.")
                }
                if !isNew, let onDelete {
                    Section {
                        Button("Remove \(event.kind.title)", role: .destructive) {
                            onDelete(event)
                            dismiss()
                        }
                    } footer: {
                        Text("For one added by mistake. If it was called off, mark it Canceled instead.")
                    }
                }
            }
            .navigationTitle(isNew ? "Add \(event.kind.title)" : event.displayTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        onSave(event)
                        dismiss()
                    }
                    .fontWeight(.semibold)
                    .disabled(!canSave)
                    .accessibilityIdentifier("teamEvent.save")
                }
            }
        }
        .presentationDetents([.large])
        .appSheet(isPresented: $searchingPlace, chrome: .handle) {
            TourneyPlaceSearchSheet(initialQuery: event.place.name) { place in
                event.place = place
            }
        }
    }
}

/// A practice / event's card: when, where, directions, notes. Edit for
/// whoever schedules for the team. Never Start Tracking.
struct TeamEventCard: View {
    let event: TeamEvent
    var teamName: String? = nil
    var onEdit: (() -> Void)? = nil

    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            List {
                if event.canceled {
                    Section {
                        Label("This \(event.kind.title.lowercased()) is canceled", systemImage: "xmark.octagon.fill")
                            .foregroundStyle(.red)
                            .font(.headline)
                    }
                }
                Section {
                    row("When", event.start.formatted(.dateTime.weekday(.wide).month(.abbreviated).day()) + ", " + event.timeText)
                    row("Type", event.kind.title)
                    if let teamName { row("Team", teamName) }
                    let spot = event.spot.trimmingCharacters(in: .whitespaces)
                    if !spot.isEmpty { row("Spot", spot) }
                    let notes = event.notes.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !notes.isEmpty { row("Notes", notes) }
                }
                if !event.place.isEmpty {
                    Section("Directions to \(event.place.name.isEmpty ? "it" : event.place.name)") {
                        TourneyDirectionsRow(place: event.place)
                    }
                }
                if let onEdit {
                    Section {
                        Button {
                            dismiss()
                            onEdit()
                        } label: {
                            Label("Edit", systemImage: "pencil")
                        }
                        .accessibilityIdentifier("teamEvent.edit")
                    }
                }
            }
            .navigationTitle(event.displayTitle)
            .navigationBarTitleDisplayMode(.inline)
            .accessibilityIdentifier("teamEvent.card")
        }
    }

    private func row(_ label: String, _ value: String) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value).multilineTextAlignment(.trailing)
        }
    }
}

/// One practice / event on the Team Schedule, beside the game rows.
struct TeamEventRow: View {
    let event: TeamEvent
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                VStack(alignment: .leading, spacing: 1) {
                    Text(event.start, format: .dateTime.weekday(.abbreviated).month(.abbreviated).day())
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(event.start, format: .dateTime.hour().minute())
                        .font(.subheadline.weight(.semibold))
                }
                .frame(width: 84, alignment: .leading)
                VStack(alignment: .leading, spacing: 3) {
                    Label(event.displayTitle, systemImage: event.kind.systemImage)
                        .font(.subheadline)
                        .foregroundStyle(event.canceled ? .secondary : .primary)
                        .strikethrough(event.canceled)
                    HStack(spacing: 6) {
                        Text(event.kind.title)
                            .font(.caption2.weight(.semibold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Color(.secondarySystemFill), in: Capsule())
                        if event.canceled {
                            Text("Canceled")
                                .font(.caption.weight(.bold))
                                .foregroundStyle(.red)
                        }
                    }
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("teamSchedule.event.\(event.displayTitle)")
    }
}

/// Home's top-left tile (2026-11-30): the next game or practice at a
/// glance (NextUp). Its own struct so Home's type doesn't grow.
struct NextUpTile: View {
    let item: HomeGameList.Item?
    /// "vs Hawks", "Practice · Reds".
    let title: String
    let onTap: () -> Void

    static let size: CGFloat = 104

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 4) {
                    Text("NEXT")
                        .font(.caption2.weight(.heavy))
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    Image(systemName: icon)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                }
                if let item {
                    Text(NextUp.dayText(item.date, now: Date()))
                        .font(.subheadline.weight(.bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.7)
                    Text(item.date.formatted(date: .omitted, time: .shortened))
                        .font(.caption.weight(.semibold))
                        .lineLimit(1)
                    Spacer(minLength: 0)
                    Text(title)
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                        .minimumScaleFactor(0.8)
                } else {
                    Spacer(minLength: 0)
                    Text("Nothing scheduled")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .lineLimit(2)
                    Spacer(minLength: 0)
                }
            }
            .padding(9)
            .frame(width: Self.size, height: Self.size, alignment: .topLeading)
            .background(RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color(.secondarySystemBackground)))
            .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(Color.secondary.opacity(0.25), lineWidth: 1))
            .contentShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(item == nil ? "Next: nothing scheduled" : "Next: \(title)")
        .accessibilityIdentifier("home.nextUp")
    }

    private var icon: String {
        switch item {
        case .event(let event)?: return event.kind.systemImage
        case nil: return "calendar"
        default: return "baseball"
        }
    }
}
