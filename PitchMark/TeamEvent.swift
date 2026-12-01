//
//  TeamEvent.swift
//  PitchMark
//
//  Practices and other team events on the schedule (2026-11-30, user's
//  call): date, time, place, notes - beside the team's games, never
//  tracked. Saved at `teams/{teamId}/events/{id}` (its own collection and
//  rule, so older app builds never show a practice as a game); the
//  creator and Schedulers write, every member reads.
//

import Foundation
import FirebaseFirestore

enum TeamEventKind: String, CaseIterable, Identifiable {
    case practice, other

    var id: String { rawValue }

    var title: String {
        switch self {
        case .practice: return "Practice"
        case .other: return "Event"
        }
    }

    var systemImage: String {
        switch self {
        case .practice: return "figure.run"
        case .other: return "calendar"
        }
    }
}

struct TeamEvent: Identifiable, Equatable {
    var id: String = UUID().uuidString
    var teamId: String
    var kind: TeamEventKind = .practice
    /// Optional: "Team photos", "Batting cage". Blank = the kind's name.
    var title: String = ""
    var start: Date
    var end: Date? = nil
    /// Searched like a game's venue, so Directions work.
    var place: TourneyPlace = TourneyPlace()
    /// A field number, cage, room - free text.
    var spot: String = ""
    var notes: String = ""
    /// Called off: stays on the schedule, marked Canceled.
    var canceled: Bool = false

    init(id: String = UUID().uuidString, teamId: String, kind: TeamEventKind = .practice,
         title: String = "", start: Date, end: Date? = nil) {
        self.id = id
        self.teamId = teamId
        self.kind = kind
        self.title = title
        self.start = start
        self.end = end
    }

    /// What lists show: the title, else "Practice" / "Event".
    var displayTitle: String {
        let t = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return t.isEmpty ? kind.title : t
    }

    var firestoreData: [String: Any] {
        var data: [String: Any] = [
            "teamId": teamId, "kind": kind.rawValue, "title": title,
            "start": Timestamp(date: start), "place": place.firestoreData,
            "spot": spot, "notes": notes, "canceled": canceled
        ]
        data["end"] = end.map { Timestamp(date: $0) } ?? NSNull()
        return data
    }

    init?(id: String, firestoreData data: [String: Any]) {
        guard let teamId = data["teamId"] as? String,
              let start = (data["start"] as? Timestamp)?.dateValue() else { return nil }
        self.id = id
        self.teamId = teamId
        kind = TeamEventKind(rawValue: data["kind"] as? String ?? "") ?? .other
        title = data["title"] as? String ?? ""
        self.start = start
        end = (data["end"] as? Timestamp)?.dateValue()
        place = (data["place"] as? [String: Any]).map(TourneyPlace.init(firestoreData:)) ?? TourneyPlace()
        spot = data["spot"] as? String ?? ""
        notes = data["notes"] as? String ?? ""
        canceled = data["canceled"] as? Bool ?? false
    }

    /// "5:30 – 7:00 PM", or just the start.
    var timeText: String {
        let startText = start.formatted(date: .omitted, time: .shortened)
        guard let end, end > start else { return startText }
        return "\(startText) – \(end.formatted(date: .omitted, time: .shortened))"
    }
}

// MARK: - What's next (Home's tile)

/// Home's top-left tile (2026-11-30, user's call): the soonest upcoming
/// game or practice from Home's Games list. Canceled ones are skipped; one
/// that started under `grace` ago still counts, so it's up while you're
/// there. Nil = nothing scheduled (the tile says so).
enum NextUp {
    static let grace: TimeInterval = 2 * 3600

    static func pick(_ items: [HomeGameList.Item], now: Date) -> HomeGameList.Item? {
        let from = now.addingTimeInterval(-grace)
        return items.filter { !$0.canceled && $0.date >= from }.min { $0.date < $1.date }
    }

    /// "Now" (started, inside the grace), "Today", "Tomorrow", else
    /// "Sat 12/6".
    static func dayText(_ date: Date, now: Date, calendar: Calendar = .current) -> String {
        if date <= now { return "Now" }
        if calendar.isDate(date, inSameDayAs: now) { return "Today" }
        if let tomorrow = calendar.date(byAdding: .day, value: 1, to: now),
           calendar.isDate(date, inSameDayAs: tomorrow) { return "Tomorrow" }
        let f = DateFormatter()
        f.calendar = calendar
        f.timeZone = calendar.timeZone
        f.setLocalizedDateFormatFromTemplate("EEE M/d")
        return f.string(from: date)
    }
}

// MARK: - The Team Schedule with events

/// The team page's list: games and practices / events by date, upcoming
/// (from the start of today) soonest first, past most recent first.
enum TeamScheduleRows {
    enum Row: Identifiable, Equatable {
        case game(TeamSchedule.Entry)
        case event(TeamEvent)

        var id: String {
            switch self {
            case .game(let entry): return "g-" + entry.id
            case .event(let event): return "e-" + event.id
            }
        }

        var date: Date {
            switch self {
            case .game(let entry): return entry.time
            case .event(let event): return event.start
            }
        }
    }

    static func split(entries: [TeamSchedule.Entry], events: [TeamEvent], now: Date,
                      calendar: Calendar = .current) -> (upcoming: [Row], past: [Row]) {
        let rows = entries.map(Row.game) + events.map(Row.event)
        let today = calendar.startOfDay(for: now)
        return (rows.filter { $0.date >= today }.sorted { $0.date < $1.date },
                rows.filter { $0.date < today }.sorted { $0.date > $1.date })
    }
}
