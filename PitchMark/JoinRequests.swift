//
//  JoinRequests.swift
//  PitchMark
//
//  Family joiners are confirmed by the coach (2026-12-02, user's call). A
//  family code asks to join (`teams/{teamId}/joinRequests/{uid}`); the
//  team's creator approves - adding the member - or declines; the family
//  can cancel. A request opens nothing. The Scheduler's single-use link
//  still joins directly (it goes to one person the coach chose).
//
//  Rules: firestore.rules JOIN REQUESTS; tests:
//  rules-tests/tests/joinRequests.test.mjs (J1-J9).
//

import Foundation
import SwiftUI
import Combine
import FirebaseAuth
import FirebaseFirestore

struct TeamJoinRequest: Identifiable, Equatable {
    var uid: String
    var name: String
    var teamName: String
    var roles: [String]
    var teamId: String
    var requestedAt: Date?

    var id: String { "\(teamId)|\(uid)" }

    init(uid: String, name: String, teamName: String, roles: [String], teamId: String, requestedAt: Date? = nil) {
        self.uid = uid
        self.name = name
        self.teamName = teamName
        self.roles = roles
        self.teamId = teamId
        self.requestedAt = requestedAt
    }

    init?(teamId: String, data: [String: Any]) {
        guard let uid = data["uid"] as? String, !uid.isEmpty else { return nil }
        self.init(uid: uid,
                  name: (data["name"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "A family",
                  teamName: (data["teamName"] as? String).flatMap { $0.isEmpty ? nil : $0 } ?? "the team",
                  roles: data["roles"] as? [String] ?? ["parent"],
                  teamId: teamId,
                  requestedAt: (data["requestedAt"] as? Timestamp)?.dateValue())
    }
}

enum JoinRequestRules {
    /// A code that asks rather than joins: the reusable Family code.
    static func asksToJoin(roles: [String], multiUse: Bool) -> Bool {
        multiUse && roles == [TeamRole.parent.rawValue]
    }

    /// The membership written on approval: exactly the role asked for.
    static func membership(approving request: TeamJoinRequest, by coachUid: String) -> TeamMembership {
        TeamMembership(id: request.uid, uid: request.uid,
                       roles: request.roles.compactMap(TeamRole.init(rawValue:)).filter { $0 == .parent },
                       joinedAt: Date(), addedByUid: coachUid, inviteToken: nil,
                       name: request.name == "A family" ? nil : request.name)
    }

    /// The request a family writes - only the fields the rules allow.
    static func requestData(uid: String, name: String?, teamName: String?, token: String) -> [String: Any] {
        ["uid": uid, "name": name ?? "", "teamName": teamName ?? "", "roles": [TeamRole.parent.rawValue],
         "inviteToken": token, "requestedAt": FieldValue.serverTimestamp()]
    }
}

extension AuthManager {
    private func joinRequestsCollection(_ teamId: String) -> CollectionReference {
        Firestore.firestore().collection("teams").document(teamId).collection("joinRequests")
    }

    /// A family code: ask to join. Already asked = nothing new to write.
    func requestToJoinTeam(teamId: String, teamName: String?, token: String,
                           completion: @escaping (Result<String, Error>) -> Void) {
        guard let user else {
            return completion(.failure(NSError(domain: "Auth", code: 401,
                                               userInfo: [NSLocalizedDescriptionKey: "Not signed in"])))
        }
        let name = teamName.flatMap { $0.isEmpty ? nil : $0 } ?? "the team"
        let ref = joinRequestsCollection(teamId).document(user.uid)
        let data = JoinRequestRules.requestData(
            uid: user.uid, name: TeamAccessRules.memberName(displayName: user.displayName, email: user.email),
            teamName: teamName, token: token)
        ref.setData(data) { error in
            DispatchQueue.main.async {
                if let error {
                    // Already on the team: the rules refuse a request.
                    let members = Firestore.firestore().collection("teams").document(teamId).collection("members")
                    members.document(user.uid).getDocument { snap, _ in
                        DispatchQueue.main.async {
                            if snap?.exists == true {
                                completion(.failure(NSError(domain: "Invite", code: 409, userInfo: [
                                    NSLocalizedDescriptionKey: "You're already on \(name)."])))
                            } else {
                                completion(.failure(error))
                            }
                        }
                    }
                    return
                }
                completion(.success(name))
            }
        }
    }

    /// The coach's list of a team's waiting families.
    func listenJoinRequests(teamId: String, onChange: @escaping ([TeamJoinRequest]) -> Void) -> ListenerRegistration {
        joinRequestsCollection(teamId).addSnapshotListener { snapshot, error in
            if let error { debugLog("⚠️ join requests:", error.localizedDescription) }
            let list = (snapshot?.documents ?? []).compactMap { TeamJoinRequest(teamId: teamId, data: $0.data()) }
                .sorted { ($0.requestedAt ?? .distantPast) < ($1.requestedAt ?? .distantPast) }
            DispatchQueue.main.async { onChange(list) }
        }
    }

    /// Approve: add the member (the role they asked for), then clear the
    /// request.
    func approveJoinRequest(_ request: TeamJoinRequest, completion: @escaping (Error?) -> Void) {
        guard let user else { return completion(nil) }
        let membership = JoinRequestRules.membership(approving: request, by: user.uid)
        let team = Firestore.firestore().collection("teams").document(request.teamId)
        do {
            try team.collection("members").document(request.uid).setData(from: membership) { error in
                if let error { return DispatchQueue.main.async { completion(error) } }
                self.joinRequestsCollection(request.teamId).document(request.uid).delete { error in
                    DispatchQueue.main.async { completion(error) }
                }
            }
        } catch {
            completion(error)
        }
    }

    /// Decline (the coach) or cancel (the family): the request goes.
    func removeJoinRequest(teamId: String, uid: String, completion: @escaping (Error?) -> Void = { _ in }) {
        joinRequestsCollection(teamId).document(uid).delete { error in
            DispatchQueue.main.async { completion(error) }
        }
    }

    /// This family's own waiting requests, across teams (needs the
    /// joinRequests.uid collection-group index).
    func loadMyJoinRequests(completion: @escaping ([TeamJoinRequest]) -> Void) {
        guard let user else { return completion([]) }
        Firestore.firestore().collectionGroup("joinRequests").whereField("uid", isEqualTo: user.uid)
            .getDocuments { snapshot, error in
                if let error { debugLog("⚠️ my join requests:", error.localizedDescription) }
                let list = (snapshot?.documents ?? []).compactMap { doc -> TeamJoinRequest? in
                    guard let teamId = doc.reference.parent.parent?.documentID else { return nil }
                    return TeamJoinRequest(teamId: teamId, data: doc.data())
                }
                DispatchQueue.main.async { completion(list) }
            }
    }
}

// MARK: - Home

/// The coach's waiting families per team, for the badge on Home's team
/// rows. One listener per team the coach created.
@MainActor
final class JoinRequestBadges: ObservableObject {
    static let shared = JoinRequestBadges()
    @Published private(set) var countByTeam: [String: Int] = [:]
    private var listeners: [String: ListenerRegistration] = [:]

    func start(teamIds: [String], authManager: AuthManager) {
        let wanted = Set(teamIds)
        for (id, listener) in listeners where !wanted.contains(id) {
            listener.remove()
            listeners[id] = nil
            countByTeam[id] = nil
        }
        for id in wanted where listeners[id] == nil {
            listeners[id] = authManager.listenJoinRequests(teamId: id) { [weak self] list in
                self?.countByTeam[id] = list.count
            }
        }
    }

    func count(_ teamId: String?) -> Int { countByTeam[teamId ?? ""] ?? 0 }
}

/// "2 asking" on a team row.
struct JoinRequestBadge: View {
    let count: Int

    var body: some View {
        if count > 0 {
            Text("\(count) asking")
                .font(.caption2.weight(.bold))
                .foregroundStyle(.white)
                .padding(.horizontal, 7)
                .padding(.vertical, 3)
                .background(Capsule().fill(Color.orange))
                .accessibilityLabel("\(count) asking to join")
                .accessibilityIdentifier("team.requestsBadge")
        }
    }
}

/// A family's row for a team they asked to join: waiting, with Cancel.
struct WaitingJoinRow: View {
    let request: TeamJoinRequest
    let onCancel: () -> Void

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                Text(request.teamName)
                    .font(.subheadline.weight(.semibold))
                Text("Waiting for the coach to approve")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            Button("Cancel", role: .destructive, action: onCancel)
                .font(.caption.weight(.semibold))
                .buttonStyle(.bordered)
                .accessibilityIdentifier("teams.waiting.cancel")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 10)
        .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("teams.waiting")
    }
}

// MARK: - The family's phone reacts (2026-12-03)

/// While a family has waiting requests, watches each one: their membership
/// appearing (the coach approved) or the request going away without one
/// (declined, or cancelled elsewhere). The rules let you read both docs
/// for yourself.
@MainActor
final class JoinRequestWatcher {
    enum Change: Equatable { case approved(teamId: String), gone(teamId: String) }

    static let shared = JoinRequestWatcher()
    private var listeners: [String: [ListenerRegistration]] = [:]

    /// What a request's two docs mean together.
    static func change(teamId: String, memberExists: Bool, requestExists: Bool) -> Change? {
        if memberExists { return .approved(teamId: teamId) }
        if !requestExists { return .gone(teamId: teamId) }
        return nil
    }

    func watch(_ requests: [TeamJoinRequest], onChange: @escaping (Change) -> Void) {
        let wanted = Set(requests.map(\.teamId))
        for (teamId, list) in listeners where !wanted.contains(teamId) {
            list.forEach { $0.remove() }
            listeners[teamId] = nil
        }
        for request in requests where listeners[request.teamId] == nil {
            let team = Firestore.firestore().collection("teams").document(request.teamId)
            var memberExists = false
            var requestExists = true
            let report = { [weak self] in
                guard let change = Self.change(teamId: request.teamId, memberExists: memberExists,
                                               requestExists: requestExists) else { return }
                self?.listeners[request.teamId]?.forEach { $0.remove() }
                self?.listeners[request.teamId] = nil
                onChange(change)
            }
            let member = team.collection("members").document(request.uid).addSnapshotListener { snap, _ in
                guard let snap, !snap.metadata.hasPendingWrites else { return }
                Task { @MainActor in
                    memberExists = snap.exists
                    if memberExists { report() }
                }
            }
            let asked = team.collection("joinRequests").document(request.uid).addSnapshotListener { snap, _ in
                guard let snap else { return }
                Task { @MainActor in
                    requestExists = snap.exists
                    // Approval deletes the request right after adding the
                    // member - give the member doc a moment to arrive first.
                    if !requestExists {
                        try? await Task.sleep(nanoseconds: 1_500_000_000)
                        report()
                    }
                }
            }
            listeners[request.teamId] = [member, asked]
        }
    }
}
