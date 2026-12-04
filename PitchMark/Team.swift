//
//  Team.swift
//  PitchMark
//
//  Phase 1 of the Team/Player/Role foundation described in the 2026-09-24
//  product direction (Coach / Parent / Family). Deliberately kept out of the
//  "Pitchmark Display" target's membershipExceptions in project.pbxproj —
//  Display never needs any of this.
//

import SwiftUI
import FirebaseFirestore
import FirebaseAuth

// MARK: - Models

enum TeamRole: String, Codable, CaseIterable {
    case coach
    case parent
    case assistant
    /// Off-site follower of the team's game feeds (2026-11-24). Never a
    /// member - followers live in teams/{id}/followers (GameFeedService).
    case follower

    var displayName: String {
        switch self {
        case .coach: return "Coach"
        case .parent: return "Parent"
        case .assistant: return "Assistant"
        case .follower: return "Follower"
        }
    }
}

struct Team: Identifiable, Codable {
    @DocumentID var id: String?
    var name: String
    var createdByUid: String
    var createdAt: Date = Date()
    var archivedAt: Date? = nil

    // Designation (2026-10-21). Mandatory at every creation path, but the
    // five fields are genuinely Optional here because teams created before
    // the designation existed have none of them - a non-optional field (or
    // a hand-written Decodable init) would make those documents fail to
    // decode entirely and drop the team off "my teams". `designation`
    // returns nil for them and the UI simply shows no stamp.
    var seasonStart: TeamSeason? = nil
    var seasonEnd: TeamSeason? = nil
    var startYear: Int? = nil
    var ageGroup: TeamAgeGroup? = nil
    var division: TeamDivision? = nil
    /// The team's reusable family invite (2026-11-22) - one code for every
    /// family; Reset makes a new one and the old stops working.
    var familyInviteToken: String? = nil

    /// All-or-nothing on purpose: a half-filled stamp ("16U" with no season)
    /// is worse than none, since the whole point is telling two same-named
    /// teams apart.
    /// How every team list is ordered: newest season first - by start year,
    /// then where the start season falls in that calendar year (Fall '26
    /// above Summer '26 above Spring '26), then by end (a Fall–Winter team
    /// running into '27 above a plain Fall '26), then name A-Z. Teams with
    /// no designation (created before it existed) go last, by name. The id
    /// breaks a full tie so the order is always stable.
    static func listOrder(_ lhs: Team, _ rhs: Team) -> Bool {
        let l = lhs.chronologyKey, r = rhs.chronologyKey
        switch (l, r) {
        case let (l?, r?) where l != r:
            return l.lexicographicallyPrecedes(r) == false
        case (_?, nil):
            return true
        case (nil, _?):
            return false
        default:
            let byName = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
            if byName != .orderedSame { return byName == .orderedAscending }
            return (lhs.id ?? "") < (rhs.id ?? "")
        }
    }

    /// [start year, start season, end year, end season] - compared
    /// newest-first by `listOrder`. A season that's missing sorts as the
    /// earliest point of its year.
    private var chronologyKey: [Int]? {
        guard let startYear else { return nil }
        let endYear = designation?.endYear ?? startYear
        return [
            startYear,
            seasonStart?.calendarIndex ?? -1,
            endYear,
            seasonEnd?.calendarIndex ?? -1
        ]
    }

    /// "14U B" / "16U Open" - the class, for telling two sides of a game
    /// apart. Nil for a team with no age group set.
    var classLabel: String? {
        guard let ageGroup else { return nil }
        guard let division else { return ageGroup.rawValue }
        return "\(ageGroup.rawValue) \(division.rawValue)"
    }

    /// "Reds 14U B", or just "Reds" with no class set.
    var nameWithClass: String {
        guard let classLabel else { return name }
        return "\(name) \(classLabel)"
    }

    var designation: TeamDesignation? {
        guard let seasonStart, let seasonEnd, let startYear, let ageGroup, let division else { return nil }
        return TeamDesignation(
            seasonStart: seasonStart,
            seasonEnd: seasonEnd,
            startYear: startYear,
            ageGroup: ageGroup,
            division: division
        )
    }

    /// "Reds · Fall–Winter '25–'26 · 16U · A", falling back to just the
    /// name for a pre-designation team.
    var displayNameWithDesignation: String {
        guard let designation else { return name }
        return "\(name) · \(designation.inlineText)"
    }
}

/// Doc id == the member's uid. `uid` is also stored as a plain field so the
/// "my teams" lookup can run as a collectionGroup query constrained by
/// `request.query.where("uid", "==", ...)`, matching the query-constraint
/// pattern firestore.rules already uses for joinCodes/inviteTokens.
struct TeamMembership: Identifiable, Codable {
    @DocumentID var id: String?
    var uid: String
    var roles: [TeamRole]
    var linkedPlayerIds: [String] = []
    var joinedAt: Date = Date()
    var addedByUid: String
    /// The team invite this membership was joined with; the rules require
    /// it unless you created the team.
    var inviteToken: String? = nil
    /// Who joined, for the coach's Team Members list (their name or email).
    var name: String? = nil

    /// What the members list calls their role.
    var roleTitle: String { TeamMembership.roleTitle(roles) }

    static func roleTitle(_ roles: [TeamRole]) -> String {
        if roles.contains(.coach) { return "Coach" }
        if roles.contains(.assistant) { return "Scheduler" }
        return "Family"
    }
}

/// A team's roster entry. Separate from `Pitcher` on purpose: a player who
/// doesn't pitch has no `pitcherId`, and a player who does keeps using the
/// existing Pitcher/pitchEvents/stats machinery untouched via that link.
struct TeamPlayer: Identifiable, Codable {
    @DocumentID var id: String?
    var name: String
    var jerseyNumber: String? = nil
    var pitcherId: String? = nil
    // The canonical cross-team identity (Player.swift) - the same Player can
    // be linked from a TeamPlayer row on more than one Team, which is what
    // lets one kid's stats span multiple seasons/teams. `pitcherId` above
    // stays a denormalized copy of Player.pitcherId so every existing
    // pitcherId-filtering call site (PitchTrackerView's away-roster picker
    // in particular) needs zero changes.
    var playerId: String? = nil
    // Denormalized copy of Player.hitterId, same reasoning as pitcherId.
    var hitterId: String? = nil
    // Positions/battingSide are seeded from the linked Player at creation/
    // link time, but edited here team-locally afterward (updateTeamPlayer) -
    // deliberately not pushed back to the canonical Player, since a kid can
    // legitimately play a different position on a different team.
    var positions: [FieldPosition]? = nil
    var battingSide: BattingSide? = nil
    var createdByUid: String
    var createdAt: Date = Date()
    var archivedAt: Date? = nil
}

// MARK: - AuthManager CRUD

extension AuthManager {
    private func teamsCollection() -> CollectionReference {
        Firestore.firestore().collection("teams")
    }

    /// `designation` is a required parameter, not an optional one: every
    /// creation path in the app (Home's Teams section, the tracker's Set My
    /// Team / Set Opponent Team sheets) collects all four choices before
    /// calling, so there is no way to mint a team without a stamp.
    func createTeam(name: String, designation: TeamDesignation, completion: @escaping (Result<Team, Error>) -> Void) {
        guard let user = user else {
            completion(.failure(NSError(domain: "Auth", code: 401, userInfo: [NSLocalizedDescriptionKey: "Not signed in"])))
            return
        }

        let ref = teamsCollection().document()
        let team = Team(
            id: ref.documentID,
            name: name,
            createdByUid: user.uid,
            createdAt: Date(),
            seasonStart: designation.seasonStart,
            seasonEnd: designation.seasonEnd,
            startYear: designation.startYear,
            ageGroup: designation.ageGroup,
            division: designation.division
        )

        do {
            try ref.setData(from: team) { error in
                if let error {
                    completion(.failure(error))
                    return
                }
                let membership = TeamMembership(
                    id: user.uid,
                    uid: user.uid,
                    roles: [.coach],
                    joinedAt: Date(),
                    addedByUid: user.uid
                )
                do {
                    try ref.collection("members").document(user.uid).setData(from: membership) { memberError in
                        if let memberError {
                            completion(.failure(memberError))
                        } else {
                            completion(.success(team))
                        }
                    }
                } catch {
                    completion(.failure(error))
                }
            }
        } catch {
            completion(.failure(error))
        }
    }

    /// The teams this user coaches - created, or a Coach member. A team
    /// joined as a Scheduler or Family isn't one of "my teams": every
    /// roster, picker and player list reads this, and a family's Home must
    /// not fill with the coach's roster (2026-11-22). `includeJoined`
    /// returns those too (the schedule, Tourney Info).
    func loadMyTeams(includeJoined: Bool = false,
                     completion: @escaping ([(team: Team, membership: TeamMembership)], Error?) -> Void) {
        guard let user = user else {
            debugLog("⚠️ loadMyTeams: user=nil")
            DispatchQueue.main.async { completion([], nil) }
            return
        }

        Firestore.firestore().collectionGroup("members")
            .whereField("uid", isEqualTo: user.uid)
            .getDocuments { snapshot, error in
                if let error {
                    debugLog("❌ loadMyTeams (members) error:", error.localizedDescription)
                    DispatchQueue.main.async { completion([], error) }
                    return
                }

                let memberDocs = snapshot?.documents ?? []
                guard !memberDocs.isEmpty else {
                    DispatchQueue.main.async { completion([], nil) }
                    return
                }

                let group = DispatchGroup()
                var results: [(team: Team, membership: TeamMembership)] = []
                let lock = NSLock()

                for doc in memberDocs {
                    guard let membership = try? doc.data(as: TeamMembership.self),
                          let teamRef = doc.reference.parent.parent else { continue }

                    group.enter()
                    teamRef.getDocument { teamSnap, teamError in
                        defer { group.leave() }
                        if let teamError {
                            debugLog("❌ loadMyTeams (team) error:", teamError.localizedDescription)
                            return
                        }
                        guard let teamSnap, let team = try? teamSnap.data(as: Team.self) else { return }
                        guard includeJoined || TeamAccessRules.coaches(team: team, membership: membership, uid: user.uid)
                        else { return }
                        lock.lock()
                        results.append((team, membership))
                        lock.unlock()
                    }
                }

                group.notify(queue: .main) {
                    // Each team doc is a separate read and they finish in a
                    // different order every time, so without this the list
                    // reshuffled on every reload (e.g. closing a team).
                    completion(results.sorted { Team.listOrder($0.team, $1.team) }, nil)
                }
            }
    }

    func loadTeamMembers(teamId: String, completion: @escaping ([TeamMembership]) -> Void) {
        teamsCollection().document(teamId).collection("members")
            .getDocuments { snapshot, error in
                if let error {
                    debugLog("❌ loadTeamMembers error:", error.localizedDescription)
                    DispatchQueue.main.async { completion([]) }
                    return
                }
                let members = (snapshot?.documents ?? []).compactMap { try? $0.data(as: TeamMembership.self) }
                DispatchQueue.main.async { completion(members) }
            }
    }

    func loadTeamPlayers(teamId: String, completion: @escaping ([TeamPlayer]) -> Void) {
        loadTeamPlayersResult(teamId: teamId) { result in
            completion((try? result.get()) ?? [])
        }
    }

    /// `loadTeamPlayers` that keeps a failed read apart from an empty
    /// roster - what a delete decision needs (ProfileMerge.unreferenced).
    func loadTeamPlayersResult(teamId: String, completion: @escaping (Result<[TeamPlayer], Error>) -> Void) {
        teamsCollection().document(teamId).collection("players")
            .getDocuments { snapshot, error in
                if let error {
                    debugLog("❌ loadTeamPlayers error:", error.localizedDescription)
                    DispatchQueue.main.async { completion(.failure(error)) }
                    return
                }
                let players = (snapshot?.documents ?? []).compactMap { try? $0.data(as: TeamPlayer.self) }
                DispatchQueue.main.async { completion(.success(players)) }
            }
    }


    /// "Create new" path for TeamRosterView's Add Player flow - creates a
    /// real cross-team `Player` (with both a linked Pitcher and Hitter,
    /// always, via `createPlayer`) and a `TeamPlayer` row on this team
    /// pointing at it.
    func addTeamPlayerCreatingNewPlayer(
        teamId: String,
        name: String,
        jerseyNumber: String?,
        positions: [FieldPosition]? = nil,
        battingSide: BattingSide? = nil,
        completion: @escaping (Result<TeamPlayer, Error>) -> Void
    ) {
        // A live partner adding to the room's opponent: the records are
        // the coach's (OpponentPartnerAccess.swift).
        if let grant = OpponentPartnerAccess.shared.grant(for: teamId) {
            createPlayerForRoomOwner(name: name, positions: positions, battingSide: battingSide, grant: grant) { result in
                switch result {
                case .success(let player):
                    self.addTeamPlayerLinkingPlayer(teamId: teamId, player: player, jerseyNumber: jerseyNumber, completion: completion)
                case .failure(let error):
                    completion(.failure(error))
                }
            }
            return
        }
        createPlayer(name: name, positions: positions, battingSide: battingSide) { result in
            switch result {
            case .success(let player):
                self.addTeamPlayerLinkingPlayer(teamId: teamId, player: player, jerseyNumber: jerseyNumber, completion: completion)
            case .failure(let error):
                completion(.failure(error))
            }
        }
    }

    /// "Link existing player" path - the actual cross-team mechanism. Name/
    /// pitcherId/hitterId/positions/battingSide are all copied from the
    /// existing `Player` as this team's starting point (so this team's
    /// picker filtering keeps working unchanged); only the jersey number is
    /// team-specific. Positions/battingSide can then be edited team-locally
    /// afterward via `updateTeamPlayer`.
    func addTeamPlayerLinkingPlayer(
        teamId: String,
        player: Player,
        jerseyNumber: String?,
        completion: @escaping (Result<TeamPlayer, Error>) -> Void
    ) {
        guard let user = user else {
            completion(.failure(NSError(domain: "Auth", code: 401, userInfo: [NSLocalizedDescriptionKey: "Not signed in"])))
            return
        }
        let ref = teamsCollection().document(teamId).collection("players").document()
        let teamPlayer = ProfileMerge.newRosterRow(
            for: player,
            rowId: ref.documentID,
            jerseyNumber: jerseyNumber,
            createdByUid: user.uid,
            createdAt: Date()
        )
        do {
            try ref.setData(from: teamPlayer) { error in
                if let error {
                    completion(.failure(error))
                } else {
                    completion(.success(teamPlayer))
                }
            }
        } catch {
            completion(.failure(error))
        }
    }

    /// Stamps a freshly minted `playerId` onto every roster row that links
    /// the same Pitcher but has no canonical identity yet, so the next team
    /// to link this kid links *that* Player instead of minting a second one.
    /// Best-effort: a roster row on a team someone else created isn't
    /// writable here (firestore.rules gates roster writes on
    /// `isTeamCreator`), and a denial is logged, not surfaced.
    func backfillPlayerIdOnRosterRows(playerId: String, pitcherId: String?, hitterId: String?) {
        guard let pitcherId else { return }
        loadMyTeams { entries, _ in
            for entry in entries {
                guard let teamId = entry.team.id else { continue }
                self.loadTeamPlayers(teamId: teamId) { rows in
                    for row in rows where row.pitcherId == pitcherId && row.playerId == nil {
                        guard let rowId = row.id else { continue }
                        var data: [String: Any] = ["playerId": playerId]
                        if row.hitterId == nil, let hitterId {
                            data["hitterId"] = hitterId
                        }
                        self.teamsCollection()
                            .document(teamId)
                            .collection("players")
                            .document(rowId)
                            .updateData(data) { error in
                                if let error {
                                    debugLog("⚠️ backfillPlayerIdOnRosterRows failed:", error.localizedDescription)
                                }
                            }
                    }
                }
            }
        }
    }

    /// Self-healing backfill for players created before every player always
    /// got both a Pitcher and Hitter: creates whichever is missing and
    /// writes it onto both this TeamPlayer row and (when linked) the
    /// canonical Player, so revisiting a roster is enough to fix it with no
    /// manual designation step. No-ops (completion called immediately) once
    /// both already exist - safe to call on every roster load.
    func ensureTeamPlayerHasPitcherAndHitter(teamId: String, teamPlayer: TeamPlayer, completion: @escaping (TeamPlayer) -> Void) {
        guard let rowId = teamPlayer.id else {
            completion(teamPlayer)
            return
        }
        guard teamPlayer.pitcherId == nil || teamPlayer.hitterId == nil else {
            completion(teamPlayer)
            return
        }

        func finish(pitcherId: String?, hitterId: String?) {
            var updated = teamPlayer
            updated.pitcherId = pitcherId
            updated.hitterId = hitterId
            var data: [String: Any] = [:]
            if let pitcherId { data["pitcherId"] = pitcherId }
            if let hitterId { data["hitterId"] = hitterId }
            guard !data.isEmpty else {
                completion(teamPlayer)
                return
            }
            self.teamsCollection().document(teamId).collection("players").document(rowId).updateData(data) { _ in
                completion(updated)
            }
            if let playerId = teamPlayer.playerId {
                Firestore.firestore().collection("players").document(playerId).updateData(data)
            }
        }

        if teamPlayer.pitcherId == nil {
            createPitcher(name: teamPlayer.name, templateId: nil) { pitcher in
                if teamPlayer.hitterId == nil {
                    self.createHitter(name: teamPlayer.name) { hitter in
                        finish(pitcherId: pitcher?.id, hitterId: hitter?.id)
                    }
                } else {
                    finish(pitcherId: pitcher?.id, hitterId: teamPlayer.hitterId)
                }
            }
        } else {
            createHitter(name: teamPlayer.name) { hitter in
                finish(pitcherId: teamPlayer.pitcherId, hitterId: hitter?.id)
            }
        }
    }

    func updateTeamPlayer(
        teamId: String,
        playerId: String,
        name: String,
        jerseyNumber: String?,
        positions: [FieldPosition]? = nil,
        battingSide: BattingSide? = nil,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        guard user != nil else {
            completion(.failure(NSError(domain: "Auth", code: 401, userInfo: [NSLocalizedDescriptionKey: "Not signed in"])))
            return
        }
        var data: [String: Any] = ["name": name]
        if let jerseyNumber, !jerseyNumber.isEmpty {
            data["jerseyNumber"] = jerseyNumber
        } else {
            data["jerseyNumber"] = FieldValue.delete()
        }
        if let positions, !positions.isEmpty {
            data["positions"] = positions.map { $0.rawValue }
        } else {
            data["positions"] = FieldValue.delete()
        }
        if let battingSide {
            data["battingSide"] = battingSide.rawValue
        } else {
            data["battingSide"] = FieldValue.delete()
        }
        teamsCollection().document(teamId).collection("players").document(playerId).updateData(data) { error in
            if let error {
                completion(.failure(error))
            } else {
                completion(.success(()))
            }
        }
    }

    /// A real delete - used only by Merge Duplicates, for a duplicate's row
    /// on a team the kept profile already covers. Taking a player off a
    /// roster is `setTeamPlayerArchived`.
    func deleteTeamPlayer(teamId: String, playerId: String, completion: @escaping (Result<Void, Error>) -> Void) {
        guard user != nil else {
            completion(.failure(NSError(domain: "Auth", code: 401, userInfo: [NSLocalizedDescriptionKey: "Not signed in"])))
            return
        }
        teamsCollection().document(teamId).collection("players").document(playerId).delete { error in
            if let error {
                completion(.failure(error))
            } else {
                completion(.success(()))
            }
        }
    }

    /// `designation` stays optional here (unlike `createTeam`) only so a
    /// plain rename of a pre-designation team doesn't have to invent one;
    /// passing a designation writes all five fields together.
    func updateTeam(teamId: String, name: String, designation: TeamDesignation? = nil, completion: @escaping (Result<Void, Error>) -> Void) {
        guard user != nil else {
            completion(.failure(NSError(domain: "Auth", code: 401, userInfo: [NSLocalizedDescriptionKey: "Not signed in"])))
            return
        }
        var data: [String: Any] = ["name": name]
        if let designation {
            data["seasonStart"] = designation.seasonStart.rawValue
            data["seasonEnd"] = designation.seasonEnd.rawValue
            data["startYear"] = designation.startYear
            data["ageGroup"] = designation.ageGroup.rawValue
            data["division"] = designation.division.rawValue
        }
        teamsCollection().document(teamId).updateData(data) { error in
            if let error {
                completion(.failure(error))
            } else {
                completion(.success(()))
            }
        }
    }

    /// Takes a player off (or back onto) this team's roster without
    /// deleting anything: the row, the Player, and their stats all stay.
    /// Team-level, unlike team/player archive - the roster is the team's
    /// shared record, so firestore.rules lets only the creator change it.
    /// `loadPlayerRosterEntries` already drops archived rows.
    func setTeamPlayerArchived(
        teamId: String,
        playerId: String,
        archived: Bool,
        completion: @escaping (Result<Void, Error>) -> Void
    ) {
        guard user != nil else {
            completion(.failure(NSError(domain: "Auth", code: 401, userInfo: [NSLocalizedDescriptionKey: "Not signed in"])))
            return
        }
        let value: Any = archived ? FieldValue.serverTimestamp() : FieldValue.delete()
        teamsCollection().document(teamId).collection("players").document(playerId)
            .updateData(["archivedAt": value]) { error in
                if let error {
                    completion(.failure(error))
                } else {
                    completion(.success(()))
                }
            }
    }

    /// Removes the signed-in user's own membership - the only team action a
    /// non-creator member has. Leaves the team doc, its players, and every
    /// other member untouched; firestore.rules permits a member to delete
    /// only their own membership doc, never anyone else's.
    func leaveTeam(teamId: String, completion: @escaping (Result<Void, Error>) -> Void) {
        guard let user = user else {
            completion(.failure(NSError(domain: "Auth", code: 401, userInfo: [NSLocalizedDescriptionKey: "Not signed in"])))
            return
        }
        teamsCollection().document(teamId).collection("members").document(user.uid).delete { error in
            if let error {
                completion(.failure(error))
            } else {
                completion(.success(()))
            }
        }
    }

    /// Removes someone from the team (the creator's Team Members list).
    /// Their access ends at once; the rules let only the creator do this.
    func removeTeamMember(teamId: String, memberUid: String, completion: @escaping (Result<Void, Error>) -> Void) {
        teamsCollection().document(teamId).collection("members").document(memberUid).delete { error in
            DispatchQueue.main.async { error.map { completion(.failure($0)) } ?? completion(.success(())) }
        }
    }

    /// The team's family code: the current one, or a new one if there is
    /// none (or `reset`, which also deletes the old so it stops working).
    func familyInviteToken(for team: Team, reset: Bool = false, completion: @escaping (Result<String, Error>) -> Void) {
        guard let teamId = team.id else { return }
        if !reset, let existing = team.familyInviteToken, !existing.isEmpty {
            completion(.success(existing))
            return
        }
        createTeamInviteToken(teamId: teamId, roles: [.parent], multiUse: true, teamName: team.name) { result in
            guard case .success(let token) = result else { return completion(result) }
            if let old = team.familyInviteToken, !old.isEmpty {
                Firestore.firestore().collection("teamInviteTokens").document(old).delete()
            }
            self.teamsCollection().document(teamId).setData(["familyInviteToken": token], merge: true) { error in
                DispatchQueue.main.async { error.map { completion(.failure($0)) } ?? completion(.success(token)) }
            }
        }
    }

    func createTeamInviteToken(teamId: String, roles: [TeamRole], multiUse: Bool = false, teamName: String? = nil,
                               completion: @escaping (Result<String, Error>) -> Void) {
        guard let user = user else {
            completion(.failure(NSError(domain: "Auth", code: 401, userInfo: [NSLocalizedDescriptionKey: "Not signed in"])))
            return
        }

        let token = randomToken(length: 12)
        let ref = Firestore.firestore().collection("teamInviteTokens").document(token)
        // A Scheduler's invite is single-use for a week; the family code is
        // reusable for a season (TeamAccessRules).
        var data: [String: Any] = [
            "teamId": teamId,
            "roles": roles.map { $0.rawValue },
            "createdByUid": user.uid,
            "createdAt": FieldValue.serverTimestamp(),
            "expiresAt": Timestamp(date: Date().addingTimeInterval(TeamAccessRules.inviteLifetime(multiUse: multiUse))),
            "multiUse": multiUse
        ]
        // So a family waiting for approval can see which team they asked
        // to join (they can't read the team yet).
        if let teamName, !teamName.isEmpty { data["teamName"] = teamName }

        ref.setData(data) { error in
            if let error {
                completion(.failure(error))
            } else {
                completion(.success(token))
            }
        }
    }

    func redeemTeamInviteToken(_ token: String, completion: @escaping (Result<Team, Error>) -> Void) {
        guard let user = user else {
            completion(.failure(NSError(domain: "Auth", code: 401, userInfo: [NSLocalizedDescriptionKey: "Not signed in"])))
            return
        }

        let db = Firestore.firestore()
        let tokenRef = db.collection("teamInviteTokens").document(token)
        tokenRef.getDocument { snap, error in
            if let error {
                completion(.failure(error))
                return
            }
            guard let snap, snap.exists,
                  let data = snap.data(),
                  let teamId = data["teamId"] as? String,
                  !teamId.isEmpty
            else {
                completion(.failure(NSError(domain: "Invite", code: 404, userInfo: [NSLocalizedDescriptionKey: "Invite not found."])))
                return
            }

            // Single-use, and expired invites are refused (the rules enforce
            // both; these give a readable message first).
            if let expiresAt = (data["expiresAt"] as? Timestamp)?.dateValue(), expiresAt <= Date() {
                completion(.failure(NSError(domain: "Invite", code: 410, userInfo: [NSLocalizedDescriptionKey: "This invite link has expired. Ask for a new one."])))
                return
            }
            let redeemedByUid = data["redeemedByUid"] as? String
            if let redeemedByUid, redeemedByUid != user.uid {
                completion(.failure(NSError(domain: "Invite", code: 409, userInfo: [NSLocalizedDescriptionKey: "This invite link has already been used. Ask for a new one."])))
                return
            }

            let roleStrings = data["roles"] as? [String] ?? ["parent"]
            let roles = roleStrings.compactMap { TeamRole(rawValue: $0) }
            let multiUse = data["multiUse"] as? Bool ?? false

            let teamRef = db.collection("teams").document(teamId)
            let membership = TeamMembership(
                id: user.uid,
                uid: user.uid,
                roles: roles.isEmpty ? [.parent] : roles,
                joinedAt: Date(),
                addedByUid: (data["createdByUid"] as? String) ?? user.uid,
                inviteToken: token,
                name: TeamAccessRules.memberName(displayName: user.displayName, email: user.email)
            )

            // Burn the token, then name it on the membership: the rules only
            // let you join with a team invite you have redeemed, and only
            // with the roles it grants.
            let burn: (@escaping () -> Void) -> Void = { next in
                // A family code is never burned - every family uses it.
                guard redeemedByUid == nil, !multiUse else { return next() }
                tokenRef.setData([
                    "redeemedByUid": user.uid,
                    "redeemedAt": FieldValue.serverTimestamp()
                ], merge: true) { burnErr in
                    if let burnErr {
                        completion(.failure(burnErr))
                        return
                    }
                    next()
                }
            }

            burn {
                do {
                    try teamRef.collection("members").document(user.uid).setData(from: membership, merge: true) { memberError in
                        if let memberError {
                            completion(.failure(memberError))
                            return
                        }
                        teamRef.getDocument { teamSnap, teamError in
                            if let teamError {
                                completion(.failure(teamError))
                                return
                            }
                            guard let teamSnap, let team = try? teamSnap.data(as: Team.self) else {
                                completion(.failure(NSError(domain: "Invite", code: 404, userInfo: [NSLocalizedDescriptionKey: "Team not found."])))
                                return
                            }
                            completion(.success(team))
                        }
                    }
                } catch {
                    completion(.failure(error))
                }
            }
        }
    }
}



// MARK: - Team access rules (2026-11-22)

/// Plain rules for team membership, kept out of the views so they can be
/// tested.
enum TeamAccessRules {
    /// A team that counts as "my team" (rosters, pickers, player lists):
    /// one this user created or coaches.
    static func coaches(team: Team, membership: TeamMembership, uid: String) -> Bool {
        team.createdByUid == uid || membership.roles.contains(.coach)
    }

    /// Who edits the team's schedule: the creator or a Scheduler.
    static func schedules(team: Team, membership: TeamMembership?, uid: String) -> Bool {
        team.createdByUid == uid || (membership?.roles.contains(.assistant) ?? false)
    }

    /// A Scheduler's invite lasts a week; the family code a season.
    static func inviteLifetime(multiUse: Bool) -> TimeInterval {
        multiUse ? 60 * 60 * 24 * 180 : 60 * 60 * 24 * 7
    }

    static func memberName(displayName: String?, email: String?) -> String? {
        let name = displayName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !name.isEmpty { return name }
        let mail = email?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return mail.isEmpty ? nil : mail
    }

    /// The token from a pasted invite: the code itself, or a link ending in it.
    static func inviteToken(from text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        let last = trimmed.split(separator: "/").last.map(String.init) ?? trimmed
        let token = last.filter { $0.isLetter || $0.isNumber }.uppercased()
        return (6...64).contains(token.count) ? token : nil
    }

    /// The token in a team link: https://…/team/{token} or the fallback
    /// page's pitchmark://team/{token}. Nil for any other link.
    static func inviteToken(fromURL url: URL) -> String? {
        let parts = url.pathComponents.filter { $0 != "/" }
        if url.host?.lowercased() == "team", parts.count == 1 { return inviteToken(from: parts[0]) }
        if parts.count == 2, parts[0].lowercased() == "team" { return inviteToken(from: parts[1]) }
        return nil
    }

    static func inviteLink(_ token: String) -> URL {
        URL(string: "https://pitchmark-fb9f8.web.app/team/\(token)")!
    }
}
