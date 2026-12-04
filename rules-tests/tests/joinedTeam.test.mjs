// Joined team view (approved 2026-12-01): an invited member (Scheduler or
// Family) sees the team as their own - view only, the creator's games.
//   R1 a member reads the creator's game for their team
//   R2 ...and that game's pitchEvents and runnerEvents
//   R3 a member lists the creator's games filtered to their team
//   R4 a signed-in non-member can't read those games or pitches
//   R5 a member can't read the creator's game for a different team
//   R6 a member can't write, update or delete those games or pitches
//   R7 a member still can't read the creator's /pitchers, /hitters or
//      other users/{creator}/... docs
//   R8 a follower (not a member) can't read them
//   R9 a removed member loses access
//   R10 a parent can't write the coach's player records (/pitchers and
//       /hitters pitch copies) - blend pass 1, 2026-12-02
//   R11 the coach can't read the parent's own tracked game or its pitches
//
// Expected values come from the approved rules list, not from running the
// rules.

import { readFileSync } from "node:fs";
import { after, before, beforeEach, describe, it } from "node:test";
import {
  assertFails,
  assertSucceeds,
  initializeTestEnvironment,
} from "@firebase/rules-unit-testing";
import {
  collection, deleteDoc, doc, getDoc, getDocs, query, setDoc, updateDoc, where,
} from "firebase/firestore";

const TEAM = "reds";
const OTHER = "hawks";
const GAME = "users/coach/games/g1";

let env;
const db = (uid) => env.authenticatedContext(uid).firestore();
const admin = (fn) => env.withSecurityRulesDisabled((ctx) => fn(ctx.firestore()));
const put = (path, data) => admin((f) => setDoc(doc(f, path), data));

before(async () => {
  env = await initializeTestEnvironment({
    projectId: "demo-pitchmark-rules",
    firestore: {
      rules: readFileSync(new URL("../../firestore.rules", import.meta.url), "utf8"),
      host: "127.0.0.1",
      port: 8085,
    },
  });
});

after(async () => {
  await env?.cleanup();
});

beforeEach(async () => {
  await env.clearFirestore();
  await put(`teams/${TEAM}`, { createdByUid: "coach", name: "Reds" });
  await put(`teams/${OTHER}`, { createdByUid: "coach", name: "Hawks" });
  await put(`teams/${TEAM}/members/coach`, { uid: "coach", roles: ["coach"], addedByUid: "coach" });
  await put(`teams/${TEAM}/members/helper`, { uid: "helper", roles: ["assistant"], addedByUid: "coach" });
  await put(`teams/${TEAM}/members/family`, { uid: "family", roles: ["parent"], addedByUid: "coach" });
  await put(`teams/${TEAM}/followers/fan`, { uid: "fan", status: "approved" });
  // Reds' game, a game where Reds were the away side, and one with neither.
  await put(GAME, { opponent: "Storm", teamId: TEAM, date: new Date() });
  await put("users/coach/games/g2", { opponent: "Reds", teamId: "other", awayTeamId: TEAM, date: new Date() });
  await put("users/coach/games/g3", { opponent: "Comets", teamId: OTHER, date: new Date() });
  await put(`${GAME}/pitchEvents/p1`, { pitch: "4 Seam", createdByUid: "coach" });
  await put(`${GAME}/runnerEvents/r1`, { kind: "steal", createdByUid: "coach" });
  await put("users/coach/games/g3/pitchEvents/p9", { pitch: "Curve" });
  await put("pitchers/pc", { ownerUid: "coach", name: "Juju" });
  await put("hitters/hc", { ownerUid: "coach", name: "Juju" });
  await put("users/coach/meta/archive", { teamIds: [] });
  await put("users/coach/practiceSessions/s1", { label: "Practice" });
});

describe("R1 a member reads the creator's game for their team", () => {
  for (const who of ["helper", "family"]) {
    it(`${who} reads it, home or away side`, async () => {
      await assertSucceeds(getDoc(doc(db(who), GAME)));
      await assertSucceeds(getDoc(doc(db(who), "users/coach/games/g2")));
    });
  }
});

describe("R2 the game's pitches and runner events", () => {
  it("a member reads and lists them", async () => {
    await assertSucceeds(getDoc(doc(db("family"), `${GAME}/pitchEvents/p1`)));
    await assertSucceeds(getDocs(collection(db("family"), `${GAME}/pitchEvents`)));
    await assertSucceeds(getDocs(collection(db("helper"), `${GAME}/runnerEvents`)));
  });
});

describe("R3 listing the creator's games for the team", () => {
  it("filtered to the team works", async () => {
    await assertSucceeds(getDocs(query(collection(db("family"), "users/coach/games"), where("teamId", "==", TEAM))));
    await assertSucceeds(getDocs(query(collection(db("family"), "users/coach/games"), where("awayTeamId", "==", TEAM))));
  });

  it("unfiltered or for another team doesn't", async () => {
    await assertFails(getDocs(collection(db("family"), "users/coach/games")));
    await assertFails(getDocs(query(collection(db("family"), "users/coach/games"), where("teamId", "==", OTHER))));
  });
});

describe("R4 a non-member can't", () => {
  it("not the game, not its pitches", async () => {
    await assertFails(getDoc(doc(db("stranger"), GAME)));
    await assertFails(getDocs(collection(db("stranger"), `${GAME}/pitchEvents`)));
    await assertFails(getDocs(query(collection(db("stranger"), "users/coach/games"), where("teamId", "==", TEAM))));
  });
});

describe("R5 not a game for a different team", () => {
  it("the coach's Hawks game stays closed to a Reds member", async () => {
    await assertFails(getDoc(doc(db("family"), "users/coach/games/g3")));
    await assertFails(getDocs(collection(db("family"), "users/coach/games/g3/pitchEvents")));
  });

  it("a game owned by someone other than the team's creator", async () => {
    await put("users/stranger/games/x", { opponent: "Storm", teamId: TEAM, date: new Date() });
    await assertFails(getDoc(doc(db("family"), "users/stranger/games/x")));
  });
});

describe("R6 view only", () => {
  it("no writes to the game or its pitches", async () => {
    await assertFails(updateDoc(doc(db("helper"), GAME), { opponent: "Changed" }));
    await assertFails(deleteDoc(doc(db("helper"), GAME)));
    await assertFails(setDoc(doc(db("family"), "users/coach/games/new"), { opponent: "X", teamId: TEAM }));
    await assertFails(updateDoc(doc(db("family"), `${GAME}/pitchEvents/p1`), { pitch: "Curve" }));
    await assertFails(deleteDoc(doc(db("family"), `${GAME}/pitchEvents/p1`)));
    await assertFails(setDoc(doc(db("family"), `${GAME}/pitchEvents/p2`), { pitch: "Curve", createdByUid: "family" }));
    await assertFails(setDoc(doc(db("family"), `${GAME}/runnerEvents/r2`), { kind: "steal", createdByUid: "family" }));
  });
});

describe("R7 the rest of the coach's account stays closed", () => {
  it("career records and other docs", async () => {
    await assertFails(getDoc(doc(db("family"), "pitchers/pc")));
    await assertFails(getDoc(doc(db("family"), "hitters/hc")));
    await assertFails(getDoc(doc(db("family"), "users/coach/meta/archive")));
    await assertFails(getDoc(doc(db("helper"), "users/coach/practiceSessions/s1")));
  });
});

describe("R8 a follower isn't a member", () => {
  it("can't read the games or pitches", async () => {
    await assertFails(getDoc(doc(db("fan"), GAME)));
    await assertFails(getDocs(collection(db("fan"), `${GAME}/pitchEvents`)));
  });
});

describe("R9 a removed member loses access", () => {
  it("after the member doc is gone", async () => {
    await assertSucceeds(getDoc(doc(db("family"), GAME)));
    await admin((f) => deleteDoc(doc(f, `teams/${TEAM}/members/family`)));
    await assertFails(getDoc(doc(db("family"), GAME)));
    await assertFails(getDocs(collection(db("family"), `${GAME}/pitchEvents`)));
  });
});

describe("R10 a parent's tracking never writes the coach's player records", () => {
  it("not the pitcher's or hitter's pitch copies", async () => {
    const copy = { pitch: "Rise", createdByUid: "family", gameId: "m1" };
    await assertFails(setDoc(doc(db("family"), "pitchers/pc/pitchEvents/x"), copy));
    await assertFails(setDoc(doc(db("family"), "hitters/hc/pitchEvents/x"), copy));
    await assertFails(setDoc(doc(db("helper"), "hitters/hc/pitchEvents/y"), copy));
  });
});

describe("R11 the parent's own game stays theirs", () => {
  it("the coach can't read it or its pitches", async () => {
    await put("users/family/games/m1", { opponent: "Storm", teamId: TEAM, teamOwnerUid: "coach", date: new Date() });
    await put("users/family/games/m1/pitchEvents/p1", { pitch: "Rise", hitterId: "h-maya" });
    await assertFails(getDoc(doc(db("coach"), "users/family/games/m1")));
    await assertFails(getDocs(collection(db("coach"), "users/family/games/m1/pitchEvents")));
    await assertFails(getDocs(query(collection(db("coach"), "users/family/games"), where("teamId", "==", TEAM))));
    await assertFails(getDoc(doc(db("helper"), "users/family/games/m1")), "nor another member");
    await assertSucceeds(getDoc(doc(db("family"), "users/family/games/m1")), "the parent can");
  });
});
