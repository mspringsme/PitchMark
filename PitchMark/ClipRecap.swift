//
//  ClipRecap.swift
//  PitchMark
//
//  Clips in the game summary, and game clips filed automatically
//  (2026-12-04, user's calls). A tap mark reviewed into a pitch records that
//  pitch, so the summary's key play gets a Clip button; every clip of the
//  game on this phone is listed under Your Clips. Clips with game info are
//  filed into Moments → Games → one sub-folder per game (found by game id,
//  never by name).
//

import SwiftUI
import AVKit
import FirebaseFirestore
import FirebaseAuth

enum ClipMarkLinks {
    /// `marks` with the one mark linked to its pitch.
    static func link(_ marks: [ClipMark], markId: String, pitchId: String) -> [ClipMark] {
        marks.map { mark in
            var m = mark
            if m.id == markId { m.pitchId = pitchId }
            return m
        }
    }
}

enum ClipRecapRules {
    /// A key play's clip: the clip whose mark was reviewed into this pitch,
    /// and the time into it.
    static func clip(forPitch pitchId: String, in moments: [Moment]) -> (moment: Moment, seconds: Double)? {
        for moment in moments {
            if let mark = moment.clipMarks?.first(where: { $0.pitchId == pitchId }) {
                return (moment, mark.seconds)
            }
        }
        return nil
    }

    /// The clips of a game (any of `gameIds` - the game, and for a family
    /// their own game of the same scheduled game), newest first.
    static func gameClips(_ moments: [Moment], gameIds: Set<String>) -> [Moment] {
        moments.filter { moment in
            guard let id = moment.gameContext?.gameId, !id.isEmpty else { return false }
            return gameIds.contains(id)
        }
        .sorted { $0.createdAt > $1.createdAt }
    }
}

/// The summary's Plays & Clips (2026-12-04, user's call): key plays and
/// this phone's clips in one list, in the order they happened. A clip
/// tied to a play rides on that play's row; any other clip sits at the
/// time it was filmed (its start).
enum PlaysAndClips {
    enum Item: Identifiable, Equatable {
        case play(GameSummary.KeyPlay, clip: ClipTarget?)
        case clip(Moment)

        var id: String {
            switch self {
            case .play(let p, _): return "play-\(p.id)"
            case .clip(let m): return "clip-\(m.id ?? "")"
            }
        }

        static func == (a: Item, b: Item) -> Bool { a.id == b.id }
    }

    /// A standout's clip: the clip of one of their key plays - as the
    /// batter (hitters) or the pitcher (pitchers).
    static func standoutClip(playerId: String, isPitcher: Bool, plays: [GameSummary.KeyPlay],
                             pitches: [PitchEvent], clips: [Moment]) -> ClipTarget? {
        for play in plays {
            guard let pitch = pitches.first(where: { $0.identity == play.id }),
                  (isPitcher ? pitch.pitcherId : pitch.hitterId) == playerId,
                  let found = ClipRecapRules.clip(forPitch: play.id, in: clips) else { continue }
            return ClipTarget(momentId: found.moment.id ?? "", seconds: found.seconds)
        }
        return nil
    }

    /// When a clip started filming.
    static func start(of moment: Moment) -> Date {
        moment.createdAt.addingTimeInterval(-(moment.durationSeconds ?? 0))
    }

    static func timeline(plays: [GameSummary.KeyPlay], clips: [Moment]) -> [Item] {
        var linked = Set<String>()
        var items: [(Date, Item)] = plays.map { play in
            let found = ClipRecapRules.clip(forPitch: play.id, in: clips)
            if let id = found?.moment.id { linked.insert(id) }
            return (play.at, .play(play, clip: found.map { ClipTarget(momentId: $0.moment.id ?? "", seconds: $0.seconds) }))
        }
        items += clips.filter { !linked.contains($0.id ?? "") }.map { (start(of: $0), .clip($0)) }
        return items.sorted { $0.0 < $1.0 }.map(\.1)
    }
}

enum GameFolderRules {
    /// "Reds vs. Storm · Dec 5"
    static func bucketName(_ context: MomentGameContext) -> String {
        let name = (context.gameName?.trimmingCharacters(in: .whitespacesAndNewlines)).flatMap { $0.isEmpty ? nil : $0 }
            ?? [context.ourName, context.theirName].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " vs. ")
        let title = name.isEmpty ? "Game" : name
        guard let date = context.gameDate else { return title }
        return "\(title) · \(date.formatted(.dateTime.month(.abbreviated).day()))"
    }

    /// A game's sub-folder: by its game id, never its name.
    static func bucket(forGameId gameId: String, in buckets: [MomentBucket]) -> MomentBucket? {
        buckets.first { $0.gameId == gameId }
    }

    /// Filed automatically: a clip with game info that isn't in a folder
    /// yet (a folder the user picked is never overridden).
    static func shouldAutoFile(_ moment: Moment) -> Bool {
        guard let id = moment.gameContext?.gameId, !id.isEmpty else { return false }
        return (moment.momentFolderId ?? "").isEmpty
    }

    /// What "Organize game clips" would move - each once.
    static func toOrganize(_ moments: [Moment]) -> [Moment] {
        moments.filter(shouldAutoFile)
    }
}

extension AuthManager {
    /// Stores a clip's marks (a mark linked to its pitch).
    func updateMomentClipMarks(momentId: String, marks: [ClipMark], completion: @escaping (Error?) -> Void = { _ in }) {
        guard let encoded = try? Firestore.Encoder().encode(marks) as Any else { return completion(nil) }
        updateMomentFields(momentId: momentId, fields: ["clipMarks": encoded], completion: completion)
    }

    func getOrCreateGamesFolder(completion: @escaping (MomentFolder?) -> Void) {
        loadMomentFolders { folders in
            if let existing = folders.first(where: { $0.isGamesFolder == true }) { return completion(existing) }
            guard let user = self.user else { return completion(nil) }
            let ref = Firestore.firestore().collection("users").document(user.uid).collection("momentFolders").document()
            let folder = MomentFolder(id: ref.documentID, name: "Games", createdAt: Date(), isGamesFolder: true)
            do {
                try ref.setData(from: folder) { error in
                    DispatchQueue.main.async { completion(error == nil ? folder : nil) }
                }
            } catch { completion(nil) }
        }
    }

    func getOrCreateGameBucket(folderId: String, context: MomentGameContext, completion: @escaping (MomentBucket?) -> Void) {
        guard let user, let gameId = context.gameId, !gameId.isEmpty else { return completion(nil) }
        loadMomentBuckets(folderId: folderId) { buckets in
            if let existing = GameFolderRules.bucket(forGameId: gameId, in: buckets) { return completion(existing) }
            let ref = Firestore.firestore().collection("users").document(user.uid).collection("momentFolders")
                .document(folderId).collection("buckets").document()
            let bucket = MomentBucket(id: ref.documentID, name: GameFolderRules.bucketName(context),
                                      createdAt: Date(), gameId: gameId)
            do {
                try ref.setData(from: bucket) { error in
                    DispatchQueue.main.async { completion(error == nil ? bucket : nil) }
                }
            } catch { completion(nil) }
        }
    }

    /// Files a game clip into Games → its game, when it isn't in a folder.
    func fileGameMomentIfNeeded(_ moment: Moment, completion: @escaping () -> Void = {}) {
        guard GameFolderRules.shouldAutoFile(moment), let momentId = moment.id, let context = moment.gameContext else {
            return completion()
        }
        getOrCreateGamesFolder { folder in
            guard let folderId = folder?.id else { return completion() }
            self.getOrCreateGameBucket(folderId: folderId, context: context) { bucket in
                self.moveMoment(momentId: momentId, toFolderId: folderId, bucketId: bucket?.id) { _ in completion() }
            }
        }
    }

    /// "Organize game clips": every unfiled game clip on this account, one
    /// at a time (sub-folders are made as they're needed). Hands back how
    /// many were filed.
    func organizeGameClips(completion: @escaping (Int) -> Void) {
        loadMoments { moments in
            let todo = GameFolderRules.toOrganize(moments)
            func next(_ index: Int) {
                guard index < todo.count else { return completion(todo.count) }
                self.fileGameMomentIfNeeded(todo[index]) { next(index + 1) }
            }
            next(0)
        }
    }
}

// MARK: - Views

/// Plays a clip on this phone from a given second.
struct ClipAtTimeSheet: View {
    let momentId: String
    let seconds: Double
    @State private var player: AVPlayer? = nil
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Group {
                if let player {
                    VideoPlayer(player: player)
                        .accessibilityIdentifier("summary.clipPlayer")
                } else {
                    ContentUnavailableView("Clip Not on This Phone", systemImage: "video.slash",
                                           description: Text("The clip was recorded on another phone."))
                }
            }
            .navigationTitle("Clip")
            .navigationBarTitleDisplayMode(.inline)
        }
        .onAppear {
            guard let url = localMomentVideoURL(for: momentId) ?? ClipRecapDemo.videoURL(momentId) else { return }
            let p = AVPlayer(url: url)
            p.seek(to: CMTime(seconds: max(0, seconds - 2), preferredTimescale: 600))
            p.play()
            player = p
        }
        .onDisappear { player?.pause() }
    }
}

struct ClipTarget: Identifiable {
    let momentId: String
    let seconds: Double
    var id: String { "\(momentId)@\(seconds)" }
}

/// Your Clips: every clip of this game on this phone.
struct GameClipsSection: View {
    let clips: [Moment]
    @Binding var open: ClipTarget?

    var body: some View {
        if !clips.isEmpty {
            Section("Your Clips") {
                ForEach(clips, id: \.id) { moment in
                    Button {
                        open = ClipTarget(momentId: moment.id ?? "", seconds: 0)
                    } label: {
                        HStack {
                            Image(systemName: "video.fill").foregroundStyle(.secondary)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(moment.gameContext?.batterName.map { "\($0) at bat" } ?? "Game clip")
                                    .font(.subheadline.weight(.semibold))
                                Text([moment.createdAt.formatted(date: .omitted, time: .shortened),
                                      moment.durationSeconds.map { "\(Int($0.rounded()))s" },
                                      (moment.clipMarks?.isEmpty == false) ? "\(moment.clipMarks?.count ?? 0) marks" : nil]
                                    .compactMap { $0 }.joined(separator: " · "))
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "play.circle").foregroundStyle(.secondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("summary.yourClip")
                }
            }
        }
    }
}

/// `-UITestGameSummary`: a clip with a mark reviewed into Maya's double.
enum ClipRecapDemo {
    static var moments: [Moment] {
        guard GameSummaryDemo.isOn else { return [] }
        var moment = Moment(createdAt: Date().addingTimeInterval(-86_000), durationSeconds: 24, photoCount: 0)
        moment.id = "ui-clip-1"
        var context = MomentGameContext()
        context.gameId = "__summary__"
        context.batterName = "Maya"
        moment.gameContext = context
        moment.clipMarks = [ClipMark(id: "m1", kind: .hit, seconds: 9, pitchId: "gs-1")]
        // One not tied to a play: it sits at the time it was filmed.
        var loose = Moment(createdAt: Date().addingTimeInterval(-85_000), durationSeconds: 15, photoCount: 0)
        loose.id = "ui-clip-2"
        loose.gameContext = context
        return [moment, loose]
    }

    static func videoURL(_ momentId: String) -> URL? { nil }
}

// MARK: - Opening a clip from a summary

/// Set at a summary screen's root (`GameClipPresenter`): a sheet from
/// inside a List section didn't open (same as Replay).
private struct OpenGameClipKey: EnvironmentKey {
    static let defaultValue: ((ClipTarget) -> Void)? = nil
}

extension EnvironmentValues {
    var openGameClip: ((ClipTarget) -> Void)? {
        get { self[OpenGameClipKey.self] }
        set { self[OpenGameClipKey.self] = newValue }
    }
}

struct GameClipPresenter: ViewModifier {
    @State private var target: ClipTarget? = nil

    func body(content: Content) -> some View {
        content
            .environment(\.openGameClip, { target = $0 })
            .appSheet(item: $target) { t in ClipAtTimeSheet(momentId: t.momentId, seconds: t.seconds) }
    }
}
