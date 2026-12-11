//
//  HomeGames.swift
//  PitchMark
//
//  Home's Games list, the New Game form's details and My Teams vs
//  Opponents (2026-11-24, user's calls):
//  - Games + offers Game, Tournament or Pitching Practice Session. A Game
//    asks for everything (type, teams, time, arrive by, where, field,
//    notes); for one of your teams it also goes on the team schedule.
//  - One Games list: tracked games and scheduled ones (team games, tourney
//    games) together - upcoming first, soonest first, then past. A third
//    line names the tourney, or the type. Tapping an upcoming game opens
//    its card (Start Tracking, Edit); a tracked game replaces its entry.
//  - Teams split into My Teams and Opponents, worked out from how each
//    team is used; the coach can move one, and that wins.
//
//  Plain rules here, kept out of SettingsView so they can be tested.
//

import Foundation
import FirebaseFirestore
import Combine

// MARK: - The Games list

enum HomeGameList {
    /// One row on Home's Games list.
    enum Item: Identifiable, Equatable {
        /// A game this user is tracking (or has made), with the schedule
        /// entry it came from, if any.
        case tracked(Game, entry: TeamSchedule.Entry?)
        /// A scheduled game nobody here has started tracking yet.
        case scheduled(TeamSchedule.Entry)
        /// A practice or other team event (TeamEvent.swift) - never tracked.
        case event(TeamEvent)
        /// A game the coach of a team you joined tracked (2026-12-10) -
        /// view only, opens its pitch cards (`JoinedGameView`).
        case coach(Game, team: Team)

        var id: String {
            switch self {
            case .tracked(let game, _): return "g-" + (game.id ?? "")
            case .scheduled(let entry): return "s-" + entry.id
            case .event(let event): return "e-" + event.id
            case .coach(let game, _): return "c-" + (game.id ?? "")
            }
        }

        var date: Date {
            switch self {
            case .tracked(let game, _): return game.date
            case .scheduled(let entry): return entry.time
            case .event(let event): return event.start
            case .coach(let game, _): return game.date
            }
        }

        var canceled: Bool {
            switch self {
            case .tracked(_, let entry): return entry?.canceled ?? false
            case .scheduled(let entry): return entry.canceled
            case .event(let event): return event.canceled
            case .coach: return false
            }
        }

        var isEvent: Bool {
            if case .event = self { return true }
            return false
        }

        /// The third line: the tourney's name, or a Friendly / Scrimmage.
        /// A plain Game needs none.
        var detail: String? {
            switch self {
            case .tracked(let game, let entry):
                if case .tourney(_, let name)? = entry?.source { return name }
                if case .sharedTourney(_, let name)? = entry?.source { return name }
                if let kind = game.kind, kind != .game { return kind.title }
                return nil
            case .scheduled(let entry):
                if case .tourney(_, let name) = entry.source { return name }
                if case .sharedTourney(_, let name) = entry.source { return name }
                return entry.label == GameKind.game.title ? nil : entry.label
            case .event(let event):
                // "Practice" under a titled event; an untitled one is
                // already called that.
                return event.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? nil : event.kind.title
            case .coach(let game, _):
                if let kind = game.kind, kind != .game { return kind.title }
                return nil
            }
        }

        static func == (lhs: Item, rhs: Item) -> Bool { lhs.id == rhs.id && lhs.date == rhs.date }
    }

    /// Tracked and scheduled games together, a tracked one once (it
    /// replaces the entry it was tracked from): upcoming (from the start
    /// of today) soonest first, then past most recent first.
    static func items(tracked: [Game], scheduled: [TeamSchedule.Entry], events: [TeamEvent] = [],
                      coachGames: [CoachGame] = [], now: Date,
                      calendar: Calendar = .current) -> (upcoming: [Item], past: [Item]) {
        let entriesById = Dictionary(scheduled.map { ($0.id, $0) }, uniquingKeysWith: { first, _ in first })
        let trackedItems = tracked.map { game in
            Item.tracked(game, entry: game.scheduledGameId.flatMap { entriesById[$0] })
        }
        let scheduledItems = TeamSchedule.calendarEntries(scheduled, trackedGames: tracked).map(Item.scheduled)
        var seenEvents = Set<String>()
        let eventItems = events.filter { seenEvents.insert($0.id).inserted }.map(Item.event)
        let coachItems = coachOnly(coachGames, tracked: tracked, scheduled: scheduled).map { Item.coach($0.game, team: $0.team) }
        let all = trackedItems + scheduledItems + eventItems + coachItems
        let today = calendar.startOfDay(for: now)
        let upcoming = all.filter { $0.date >= today }.sorted { $0.date < $1.date }
        let past = all.filter { $0.date < today }.sorted { $0.date > $1.date }
        return (upcoming, past)
    }

    /// A game the coach of a team you joined tracked, with that team.
    struct CoachGame {
        let team: Team
        let game: Game
    }

    /// The coach's games that aren't already on the list (2026-12-10, a
    /// family's Home missed the coach's W 14-5): each once (a game can be
    /// on two joined teams), never archived, and never one whose schedule
    /// entry is listed or that this user tracked too (same
    /// `scheduledGameId` - never matched by date). The entry or your own
    /// game is the row then.
    static func coachOnly(_ coach: [CoachGame], tracked: [Game], scheduled: [TeamSchedule.Entry]) -> [CoachGame] {
        let trackedIds = Set(tracked.compactMap(\.id))
        let covered = Set(tracked.compactMap(\.scheduledGameId) + scheduled.map(\.id))
        var seen = Set<String>()
        return coach.filter { item in
            guard let id = item.game.id, !id.isEmpty, !trackedIds.contains(id),
                  item.game.archivedAt == nil, seen.insert(id).inserted else { return false }
            if let entry = item.game.scheduledGameId, !entry.isEmpty, covered.contains(entry) { return false }
            return true
        }
    }

    /// Whether a tap opens a card instead of the tracker: every scheduled
    /// game and event, a tracked game that hasn't started yet, and a
    /// finished one - finalized, or from before today (its summary,
    /// 2026-12-01). Today's unfinished game still opens the tracker.
    static func opensCard(_ item: Item, now: Date, calendar: Calendar = .current) -> Bool {
        switch item {
        case .scheduled, .event, .coach: return true
        case .tracked(let game, _):
            return game.date > now || opensSummary(item, now: now, calendar: calendar)
        }
    }

    /// Whether a tap opens the past game's summary (PastGameCard).
    static func opensSummary(_ item: Item, now: Date, calendar: Calendar = .current) -> Bool {
        switch item {
        case .event, .coach: return false
        case .scheduled(let entry): return entry.time < now || entry.officialFinal != nil
        case .tracked(let game, _):
            return game.finalScore != nil || game.date < calendar.startOfDay(for: now)
        }
    }

    /// The final a row shows (GameRecord.swift): your own, else the team's
    /// official one.
    static func shownFinal(_ item: Item) -> FinalScore? {
        switch item {
        case .tracked(let game, let entry): return GameRecordRules.shown(own: game.finalScore, official: entry?.officialFinal)
        case .scheduled(let entry): return entry.officialFinal
        case .event: return nil
        case .coach(let game, _): return game.finalScore
        }
    }
}

// MARK: - The New Game form

/// What the New Game form asks beyond teams, opponent and time.
struct NewGameDetails: Equatable {
    var arriveAt: Date? = nil
    var venue: TourneyPlace = TourneyPlace()
    var field: String = ""
    var notes: String = ""
}

enum NewGamePlan {
    /// The game the form makes, and - for one of your teams you schedule
    /// for - the matching team-schedule entry (same details, linked by
    /// `scheduledGameId`) so the team's members see it.
    static func make(opponent: String, date: Date, ourTeamId: String?, opponentTeamId: String?,
                     kind: GameKind, trackingMode: TrackingMode, details: NewGameDetails,
                     schedulesForTeam: Bool, entryId: String = UUID().uuidString) -> (game: Game, entry: TeamScheduledGame?) {
        var game = Game(id: nil, opponent: opponent, date: date, jerseyNumbers: [], trackingMode: trackingMode)
        game.teamId = ourTeamId
        game.awayTeamId = opponentTeamId
        game.kind = kind == .game ? nil : kind
        apply(details, to: &game)

        guard let ourTeamId, schedulesForTeam else { return (game, nil) }
        var entry = TeamScheduledGame(id: entryId, teamId: ourTeamId, kind: kind, time: date,
                                      arriveAt: details.arriveAt, opponent: opponent)
        entry.venue = details.venue
        entry.field = details.field
        entry.notes = details.notes
        game.scheduledGameId = entryId
        return (game, entry)
    }

    /// Start Tracking on a scheduled game: a game with its teams, opponent,
    /// time, type and details, linked back to the entry.
    static func game(from entry: TeamSchedule.Entry, kind: GameKind, trackingMode: TrackingMode = .coach) -> Game {
        var game = Game(id: nil, opponent: entry.opponent.trimmingCharacters(in: .whitespacesAndNewlines),
                        date: entry.time, jerseyNumbers: [], trackingMode: trackingMode)
        game.teamId = entry.teamId ?? entry.game.ourTeamId
        game.awayTeamId = entry.game.opponentTeamId
        game.kind = kind == .game ? nil : kind
        game.scheduledGameId = entry.id
        let details = NewGameDetails(arriveAt: entry.game.arriveAt, venue: entry.venue,
                                     field: entry.game.field, notes: "")
        apply(details, to: &game)
        return game
    }

    private static func apply(_ details: NewGameDetails, to game: inout Game) {
        game.arriveAt = details.arriveAt
        let name = details.venue.name.trimmingCharacters(in: .whitespacesAndNewlines)
        let address = details.venue.address.trimmingCharacters(in: .whitespacesAndNewlines)
        game.venueName = name.isEmpty ? nil : name
        game.venueAddress = address.isEmpty ? nil : address
        game.venueLatitude = details.venue.latitude
        game.venueLongitude = details.venue.longitude
        let field = details.field.trimmingCharacters(in: .whitespacesAndNewlines)
        game.field = field.isEmpty ? nil : field
        let notes = details.notes.trimmingCharacters(in: .whitespacesAndNewlines)
        game.notes = notes.isEmpty ? nil : notes
    }

    /// A tracked game's details back in the form's shape (its card, Edit).
    static func details(of game: Game) -> NewGameDetails {
        NewGameDetails(arriveAt: game.arriveAt,
                       venue: TourneyPlace(name: game.venueName ?? "", address: game.venueAddress ?? "",
                                           latitude: game.venueLatitude, longitude: game.venueLongitude),
                       field: game.field ?? "", notes: game.notes ?? "")
    }
}

// MARK: - My Teams vs Opponents

enum TeamSides {
    enum Side: String { case mine, opponent }

    /// Which group a team is in. The coach's own move wins; otherwise a
    /// team picked as Our team in any game is theirs; one made from the
    /// Opponent picker, or only ever used as an opponent, is an opponent;
    /// anything else (a team made from Teams +) is theirs.
    static func side(teamId: String, movedToMine: Set<String>, movedToOpponents: Set<String>,
                     madeAsOpponent: Set<String>, games: [Game]) -> Side {
        if movedToMine.contains(teamId) { return .mine }
        if movedToOpponents.contains(teamId) { return .opponent }
        if games.contains(where: { $0.teamId == teamId }) { return .mine }
        if madeAsOpponent.contains(teamId) { return .opponent }
        if games.contains(where: { $0.awayTeamId == teamId }) { return .opponent }
        return .mine
    }
}

/// The new-game team menus (2026-11-29, user's call): Our team lists My
/// Teams first, Opponent lists Opponents first, each group by name. Nil
/// `mineTeamIds` = nobody knows the sides; one group, by name.
enum TeamPickerOrder {
    struct Group: Equatable {
        let title: String?
        let teams: [Team]

        static func == (lhs: Group, rhs: Group) -> Bool {
            lhs.title == rhs.title && lhs.teams.map(\.id) == rhs.teams.map(\.id)
        }
    }

    static func groups(_ teams: [Team], forOurTeam: Bool, mineTeamIds: Set<String>?) -> [Group] {
        let sorted = teams.sorted {
            let order = $0.name.localizedCaseInsensitiveCompare($1.name)
            return order == .orderedSame ? ($0.id ?? "") < ($1.id ?? "") : order == .orderedAscending
        }
        guard let mineTeamIds else { return sorted.isEmpty ? [] : [Group(title: nil, teams: sorted)] }
        let mine = Group(title: "My Teams", teams: sorted.filter { mineTeamIds.contains($0.id ?? "") })
        let opponents = Group(title: "Opponents", teams: sorted.filter { !mineTeamIds.contains($0.id ?? "") })
        return (forOurTeam ? [mine, opponents] : [opponents, mine]).filter { !$0.teams.isEmpty }
    }

    /// The same order for a schedule picker (a practice's team, 2026-11-30):
    /// My Teams first, then the rest, each by name. Nil = one list.
    static func scheduleGroups(_ teams: [TourneyStore.TeamAccess],
                               mineTeamIds: Set<String>?) -> [(title: String?, teams: [TourneyStore.TeamAccess])] {
        let sorted = teams.sorted {
            let order = $0.name.localizedCaseInsensitiveCompare($1.name)
            return order == .orderedSame ? $0.id < $1.id : order == .orderedAscending
        }
        guard let mineTeamIds else { return sorted.isEmpty ? [] : [(nil, sorted)] }
        let groups: [(title: String?, teams: [TourneyStore.TeamAccess])] = [
            ("My Teams", sorted.filter { mineTeamIds.contains($0.id) }),
            ("Other Teams", sorted.filter { !mineTeamIds.contains($0.id) })
        ]
        return groups.filter { !$0.teams.isEmpty }
    }
}

/// The coach's own My Teams / Opponents settings, at
/// `users/{uid}/meta/teamSides` (the meta rule): teams they moved, and
/// teams made from the Opponent picker.
@MainActor
final class TeamSidesStore: ObservableObject {
    static let shared = TeamSidesStore()

    @Published private(set) var movedToMine: Set<String> = []
    @Published private(set) var movedToOpponents: Set<String> = []
    @Published private(set) var madeAsOpponent: Set<String> = []

    private var listener: ListenerRegistration? = nil
    private var uid: String? = nil

    func start(uid: String?) {
        guard uid != self.uid else { return }
        listener?.remove()
        listener = nil
        self.uid = uid
        movedToMine = []
        movedToOpponents = []
        madeAsOpponent = []
        guard let uid, !uid.isEmpty else { return }
        listener = ref(uid).addSnapshotListener { [weak self] snapshot, _ in
            let data = snapshot?.data() ?? [:]
            Task { @MainActor in
                self?.movedToMine = Set(data["movedToMine"] as? [String] ?? [])
                self?.movedToOpponents = Set(data["movedToOpponents"] as? [String] ?? [])
                self?.madeAsOpponent = Set(data["madeAsOpponent"] as? [String] ?? [])
            }
        }
    }

    /// The teams in My Teams, for the new-game menus (TeamPickerOrder).
    func mineTeamIds(_ teams: [Team], games: [Game]) -> Set<String> {
        Set(teams.compactMap { $0.id }.filter { side(of: $0, games: games) == .mine })
    }

    func side(of teamId: String, games: [Game]) -> TeamSides.Side {
        TeamSides.side(teamId: teamId, movedToMine: movedToMine, movedToOpponents: movedToOpponents,
                       madeAsOpponent: madeAsOpponent, games: games)
    }

    /// Moves a team to My Teams or Opponents.
    func move(_ teamId: String, to side: TeamSides.Side) {
        if side == .mine {
            movedToMine.insert(teamId)
            movedToOpponents.remove(teamId)
        } else {
            movedToOpponents.insert(teamId)
            movedToMine.remove(teamId)
        }
        write([
            "movedToMine": side == .mine ? FieldValue.arrayUnion([teamId]) : FieldValue.arrayRemove([teamId]),
            "movedToOpponents": side == .opponent ? FieldValue.arrayUnion([teamId]) : FieldValue.arrayRemove([teamId])
        ])
    }

    /// A team made from the Opponent picker starts under Opponents.
    func markMadeAsOpponent(_ teamId: String) {
        madeAsOpponent.insert(teamId)
        write(["madeAsOpponent": FieldValue.arrayUnion([teamId])])
    }

    private func write(_ fields: [String: Any]) {
        guard let uid else { return }
        ref(uid).setData(fields, merge: true)
    }

    private func ref(_ uid: String) -> DocumentReference {
        Firestore.firestore().collection("users").document(uid).collection("meta").document("teamSides")
    }
}
