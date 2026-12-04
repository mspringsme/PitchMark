//
//  CardReplay.swift
//  PitchMark
//
//  Pitch Replay on the coach / pitch caller's cards (2026-11-28, user's
//  call: both the button and the inline play, on the game screen's cards,
//  the full Cards sheet and the batter popover's strip). The feed shows a
//  follower one at-bat; the coach's phone has every pitch of the game, so
//  the sheet steps through all of that batter's at-bats.
//
//  A card's pitch is turned into the same feed event the follower gets
//  (GameFeedRules.event + PitchReplayRules.feedFacts), so the cards play
//  exactly what the feed plays. PitchMark only - the card view reaches it
//  through the `pitchCardReplay` environment value, which the Display
//  never sets.
//

import SwiftUI

enum CardReplayRules {
    /// The game's pitches a card's pitch belongs to, oldest first. Nil for
    /// a pitch outside a game (practice, older loose pitches).
    static func gamePitches(for event: PitchEvent, in all: [PitchEvent]) -> [PitchEvent]? {
        let gameId = (event.gameId ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        guard event.mode == .game, !gameId.isEmpty else { return nil }
        var pitches = all.filter {
            $0.mode == .game && ($0.gameId ?? "").trimmingCharacters(in: .whitespacesAndNewlines) == gameId
        }
        if !pitches.contains(where: { $0.identity == event.identity }) { pitches.append(event) }
        return pitches.sorted { $0.timestamp < $1.timestamp }
    }

    /// The batter's at-bats in that game and which one holds this pitch.
    static func atBats(for event: PitchEvent, in all: [PitchEvent]) -> (atBats: [ReplayAtBat], index: Int)? {
        guard let game = gamePitches(for: event, in: all) else { return nil }
        let key = PitchReplayRules.batterKey(event)
        let batter = game.filter { PitchReplayRules.batterKey($0) == key }
        let atBats = PitchReplayRules.atBats(batterPitches: batter, gamePitches: game)
        guard let index = atBats.firstIndex(where: { $0.pitches.contains { $0.id == event.identity } }) else {
            return nil
        }
        return (atBats, index)
    }

    /// The pitch as the feed follower gets it (replay facts included).
    static func feedEvent(for event: PitchEvent, in all: [PitchEvent]) -> GameFeedEvent? {
        guard let game = gamePitches(for: event, in: all) else { return nil }
        let facts = PitchReplayRules.feedFacts(gamePitches: game)
        return GameFeedRules.event(from: event, id: event.identity, situation: .init(inning: 1),
                                   batterName: nil, showLastNames: false, replay: facts[event.identity])
    }

    /// What plays inline: the pitch, then the batted ball when there is one.
    static func inline(for event: PitchEvent, in all: [PitchEvent]) -> (pitch: ReplayPitch?, field: PlayAnimationPlan?) {
        guard let feed = feedEvent(for: event, in: all) else { return (nil, nil) }
        return (PitchReplayRules.replayPitch(from: feed), PlayAnimationPlan.make(for: feed))
    }

    /// The field animation alone (ball, runners) for a card's Play
    /// button - nil for a ball, strike or foul, which never animate.
    static func fieldPlan(for event: PitchEvent, in all: [PitchEvent]) -> PlayAnimationPlan? {
        feedEvent(for: event, in: all).flatMap(PlayAnimationPlan.make(for:))
    }

    /// The field plays of every pitch in these at-bats, by pitch id - what
    /// the replay sheet runs after each pitch (2026-12-01).
    static func fieldPlays(for atBats: [ReplayAtBat], in all: [PitchEvent]) -> [String: PlayAnimationPlan] {
        let ids = Set(atBats.flatMap { $0.pitches.map(\.id) })
        var plays: [String: PlayAnimationPlan] = [:]
        for event in all where ids.contains(event.identity) {
            if let plan = fieldPlan(for: event, in: all) { plays[event.identity] = plan }
        }
        return plays
    }

    /// A base-running card's animation, built from the feed's own runner
    /// event so it plays what a follower sees.
    static func fieldPlan(for runner: RunnerEvent) -> PlayAnimationPlan? {
        let feed = GameFeedRules.event(from: runner, id: GameFeedRules.runnerFeedId(runner),
                                       situation: .init(inning: runner.inning ?? 1),
                                       runnerName: nil, showLastNames: false)
        return PlayAnimationPlan.make(for: feed)
    }

    /// A card gets the Pitch button when its pitch is a game pitch - every
    /// game pitch has a spot (the parser falls back to the nearest one).
    static func canReplay(_ event: PitchEvent, in all: [PitchEvent]) -> Bool {
        event.mode == .game && !(event.gameId ?? "").trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    static func title(for event: PitchEvent) -> String {
        let jersey = (event.opponentJersey ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        return jersey.isEmpty ? "At-bat replay" : "#\(jersey) at-bats"
    }
}

/// Plays a card's pitch inline, then its batted ball - the feed row's
/// order and timings.
struct CardPlayAnimationView: View {
    let pitch: ReplayPitch?
    let field: PlayAnimationPlan?
    let onDone: () -> Void
    @State private var showingField = false

    var body: some View {
        Group {
            if !showingField, let pitch {
                FeedPitchAnimationView(pitch: pitch) {
                    if field != nil { showingField = true } else { onDone() }
                }
                .frame(height: 230)
            } else if let field {
                PlayAnimationView(plan: field) { onDone() }
                    .frame(height: 190)
                    .clipShape(RoundedRectangle(cornerRadius: 10))
            }
        }
        .frame(maxWidth: .infinity)
        .accessibilityIdentifier("card.inlineReplay")
        .onAppear {
            if pitch == nil { if field != nil { showingField = true } else { onDone() } }
        }
    }
}

/// The coach's replay sheet: every at-bat of the batter in that game, the
/// tapped pitch's at-bat first.
struct CoachAtBatReplaySheet: View {
    let title: String
    let atBats: [ReplayAtBat]
    let startIndex: Int
    let startPitchId: String?
    /// Each pitch's field play (CardReplayRules.fieldPlan), by pitch id.
    var fieldPlays: [String: PlayAnimationPlan] = [:]
    @State private var index: Int

    init(title: String, atBats: [ReplayAtBat], startIndex: Int, startPitchId: String?,
         fieldPlays: [String: PlayAnimationPlan] = [:]) {
        self.title = title
        self.atBats = atBats
        self.startIndex = startIndex
        self.startPitchId = startPitchId
        self.fieldPlays = fieldPlays
        _index = State(initialValue: startIndex)
    }

    var body: some View {
        VStack(spacing: 0) {
            if atBats.count > 1 {
                Picker("At-bat", selection: $index) {
                    ForEach(atBats.indices, id: \.self) { i in
                        Text("AB \(i + 1)").tag(i)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.top, 44)
                .accessibilityIdentifier("cardReplay.atBats")
            }
            if atBats.indices.contains(index) {
                PitchReplayView(title: title, atBat: atBats[index],
                                startPitchId: index == startIndex ? startPitchId : nil,
                                fieldPlays: fieldPlays)
                    .id(atBats[index].id)
            }
        }
    }
}

/// Puts the replay on every card below it and presents the sheet. A
/// modifier struct so the tracker's own type doesn't grow (CLAUDE.md).
struct CardReplayPresenter: ViewModifier {
    /// The pitch to play inline once (the one just saved); cleared when it
    /// has played.
    @Binding var autoPlayId: String?
    @State private var request: PitchReplayRequestAll? = nil

    func body(content: Content) -> some View {
        content
            .environment(\.pitchCardReplay, PitchCardReplay(
                autoPlayId: autoPlayId,
                canReplay: { event, all in CardReplayRules.canReplay(event, in: all) },
                open: { event, all in
                    guard let found = CardReplayRules.atBats(for: event, in: all) else { return }
                    request = PitchReplayRequestAll(title: CardReplayRules.title(for: event),
                                                    atBats: found.atBats, index: found.index,
                                                    pitchId: event.identity,
                                                    fieldPlays: CardReplayRules.fieldPlays(for: found.atBats, in: all))
                },
                inline: { event, all, done in
                    let parts = CardReplayRules.inline(for: event, in: all)
                    guard parts.pitch != nil || parts.field != nil else { return nil }
                    return AnyView(CardPlayAnimationView(pitch: parts.pitch, field: parts.field, onDone: done))
                },
                finished: { event in
                    if autoPlayId == event.identity { autoPlayId = nil }
                }
            ))
            .environment(\.runnerCardReplay, RunnerCardReplay(
                field: { runner, done in
                    guard let plan = CardReplayRules.fieldPlan(for: runner) else { return nil }
                    return AnyView(PlayAnimationView(plan: plan, onFinish: done)
                        .frame(height: 190)
                        .clipShape(RoundedRectangle(cornerRadius: 10)))
                },
                hasField: { CardReplayRules.fieldPlan(for: $0) != nil }
            ))
            .appSheet(item: $request) { r in
                CoachAtBatReplaySheet(title: r.title, atBats: r.atBats, startIndex: r.index, startPitchId: r.pitchId,
                                      fieldPlays: r.fieldPlays)
            }
    }
}

struct PitchReplayRequestAll: Identifiable {
    let id = UUID()
    let title: String
    let atBats: [ReplayAtBat]
    let index: Int
    let pitchId: String?
    var fieldPlays: [String: PlayAnimationPlan] = [:]
}
