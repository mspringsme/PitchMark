// Join requests (approved 2026-12-02, user's call: family joiners are
// confirmed by the coach; the Scheduler's single-use link still joins).
//   J1 with a valid, unexpired family code for this team you can ask to
//      join - only for yourself, only as Family
//   J2 a family code never makes you a member by itself
//   J3 an expired code or another team's code can't ask
//   J4 only the coach reads/lists a team's requests; you read only your own
//   J5 the coach approves by adding the member - only someone who asked,
//      with no more than the role asked for; never someone who didn't ask
//   J6 the coach declines (deletes); you can cancel your own; nobody else
//   J7 a waiting family has no member access (roster, team tourneys,
//      team games, the coach's tracked games)
//   J8 you find your own waiting requests across teams, nobody else's
//   J9 the Scheduler's single-use link still joins directly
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
  Timestamp, collection, collectionGroup, deleteDoc, doc, getDoc, getDocs, query, setDoc, updateDoc, where,
} from "firebase/firestore";

const TEAM = "reds";
const OTHER = "hawks";

let env;
const db = (uid) => env.authenticatedContext(uid).firestore();
const admin = (fn) => env.withSecurityRulesDisabled((ctx) => fn(ctx.firestore()));
const put = (path, data) => admin((f) => setDoc(doc(f, path), data));
const future = () => Timestamp.fromMillis(Date.now() + 86_400_000);
const past = () => Timestamp.fromMillis(Date.now() - 86_400_000);

const token = (extra = {}) => ({
  teamId: TEAM, roles: ["parent"], createdByUid: "coach", expiresAt: future(), multiUse: true, ...extra,
});
const request = (uid, roles = ["parent"], inviteToken = "fam") => ({
  uid, name: uid, teamName: "Reds", roles, inviteToken,
});
const member = (uid, roles = ["parent"]) => ({ uid, roles, addedByUid: "coach", name: uid });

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
  await put(`teams/${OTHER}`, { createdByUid: "othercoach", name: "Hawks" });
  await put(`teams/${TEAM}/members/coach`, { uid: "coach", roles: ["coach"], addedByUid: "coach" });
  await put("teamInviteTokens/fam", token());
  await put("teamInviteTokens/famOld", token({ expiresAt: past() }));
  await put("teamInviteTokens/famHawks", token({ teamId: OTHER, createdByUid: "othercoach" }));
  await put("teamInviteTokens/sched", token({ roles: ["assistant"], multiUse: false }));
  await put(`teams/${TEAM}/players/p1`, { name: "Maya" });
  await put(`teams/${TEAM}/tourneys/t1`, { name: "Slam", teamId: TEAM, games: [] });
  await put(`teams/${TEAM}/games/g1`, { teamId: TEAM, opponent: "Sycos" });
  await put("users/coach/games/cg", { teamId: TEAM, opponent: "Sycos" });
});

const ask = (uid) => setDoc(doc(db(uid), `teams/${TEAM}/joinRequests/${uid}`), request(uid));

describe("J1 asking with the family code", () => {
  it("for yourself, as Family", async () => {
    await assertSucceeds(ask("fam1"));
  });
  it("not for someone else", async () => {
    await assertFails(setDoc(doc(db("fam1"), `teams/${TEAM}/joinRequests/fam2`), request("fam2")));
    await assertFails(setDoc(doc(db("fam1"), `teams/${TEAM}/joinRequests/fam1`), request("fam2")));
  });
  it("not as a Scheduler or Coach, and no extra fields", async () => {
    await assertFails(setDoc(doc(db("fam1"), `teams/${TEAM}/joinRequests/fam1`), request("fam1", ["assistant"])));
    await assertFails(setDoc(doc(db("fam1"), `teams/${TEAM}/joinRequests/fam1`), request("fam1", ["parent", "coach"])));
    await assertFails(setDoc(doc(db("fam1"), `teams/${TEAM}/joinRequests/fam1`), { ...request("fam1"), status: "approved" }));
  });
  it("not once you're already a member", async () => {
    await put(`teams/${TEAM}/members/fam1`, member("fam1"));
    await assertFails(ask("fam1"));
  });
});

describe("J2 a family code is never a membership by itself", () => {
  it("joining directly fails", async () => {
    await assertFails(setDoc(doc(db("fam1"), `teams/${TEAM}/members/fam1`),
      { ...member("fam1"), inviteToken: "fam" }));
  });
  it("asking doesn't add you either", async () => {
    await ask("fam1");
    await assertFails(setDoc(doc(db("fam1"), `teams/${TEAM}/members/fam1`),
      { ...member("fam1"), inviteToken: "fam" }), "can't approve yourself");
  });
});

describe("J3 a bad code can't ask", () => {
  it("expired, or another team's", async () => {
    await assertFails(setDoc(doc(db("fam1"), `teams/${TEAM}/joinRequests/fam1`), request("fam1", ["parent"], "famOld")));
    await assertFails(setDoc(doc(db("fam1"), `teams/${TEAM}/joinRequests/fam1`), request("fam1", ["parent"], "famHawks")));
    await assertFails(setDoc(doc(db("fam1"), `teams/${TEAM}/joinRequests/fam1`), request("fam1", ["parent"], "sched")),
      "a Scheduler link isn't a family code");
  });
});

describe("J4 who reads requests", () => {
  it("the coach reads and lists them", async () => {
    await ask("fam1");
    await assertSucceeds(getDoc(doc(db("coach"), `teams/${TEAM}/joinRequests/fam1`)));
    await assertSucceeds(getDocs(collection(db("coach"), `teams/${TEAM}/joinRequests`)));
  });
  it("you read only your own", async () => {
    await ask("fam1");
    await ask("fam2");
    await assertSucceeds(getDoc(doc(db("fam1"), `teams/${TEAM}/joinRequests/fam1`)));
    await assertFails(getDoc(doc(db("fam1"), `teams/${TEAM}/joinRequests/fam2`)));
    await assertFails(getDocs(collection(db("fam1"), `teams/${TEAM}/joinRequests`)));
    await assertFails(getDocs(collection(db("stranger"), `teams/${TEAM}/joinRequests`)));
  });
});

describe("J5 the coach approves", () => {
  it("adds someone who asked, as Family", async () => {
    await ask("fam1");
    await assertSucceeds(setDoc(doc(db("coach"), `teams/${TEAM}/members/fam1`), member("fam1")));
  });
  it("never more than they asked for", async () => {
    await ask("fam1");
    await assertFails(setDoc(doc(db("coach"), `teams/${TEAM}/members/fam1`), member("fam1", ["assistant"])));
    await assertFails(setDoc(doc(db("coach"), `teams/${TEAM}/members/fam1`), member("fam1", ["parent", "coach"])));
  });
  it("never someone who didn't ask", async () => {
    await assertFails(setDoc(doc(db("coach"), `teams/${TEAM}/members/nobody`), member("nobody")));
  });
  it("only the coach approves", async () => {
    await ask("fam1");
    await put(`teams/${TEAM}/members/helper`, member("helper", ["assistant"]));
    await assertFails(setDoc(doc(db("helper"), `teams/${TEAM}/members/fam1`), member("fam1")));
    await assertFails(setDoc(doc(db("othercoach"), `teams/${TEAM}/members/fam1`), member("fam1")));
  });
});

describe("J6 decline and cancel", () => {
  it("the coach declines", async () => {
    await ask("fam1");
    await assertSucceeds(deleteDoc(doc(db("coach"), `teams/${TEAM}/joinRequests/fam1`)));
  });
  it("you cancel your own", async () => {
    await ask("fam1");
    await assertSucceeds(deleteDoc(doc(db("fam1"), `teams/${TEAM}/joinRequests/fam1`)));
  });
  it("nobody else, and nobody edits one", async () => {
    await ask("fam1");
    await assertFails(deleteDoc(doc(db("fam2"), `teams/${TEAM}/joinRequests/fam1`)));
    await assertFails(updateDoc(doc(db("fam1"), `teams/${TEAM}/joinRequests/fam1`), { roles: ["coach"] }));
    await assertFails(updateDoc(doc(db("coach"), `teams/${TEAM}/joinRequests/fam1`), { roles: ["coach"] }));
  });
});

describe("J7 a waiting family sees nothing", () => {
  it("not the roster, tourneys, games or the coach's games", async () => {
    await ask("fam1");
    await assertFails(getDocs(collection(db("fam1"), `teams/${TEAM}/players`)));
    await assertFails(getDocs(collection(db("fam1"), `teams/${TEAM}/tourneys`)));
    await assertFails(getDocs(collection(db("fam1"), `teams/${TEAM}/games`)));
    await assertFails(getDoc(doc(db("fam1"), "users/coach/games/cg")));
    await assertFails(getDoc(doc(db("fam1"), `teams/${TEAM}`)));
  });
});

describe("J8 your own waiting requests", () => {
  it("found across teams; nobody else's", async () => {
    await ask("fam1");
    await ask("fam2");
    await assertSucceeds(getDocs(query(collectionGroup(db("fam1"), "joinRequests"), where("uid", "==", "fam1"))));
    await assertFails(getDocs(query(collectionGroup(db("fam1"), "joinRequests"), where("uid", "==", "fam2"))));
    await assertFails(getDocs(collectionGroup(db("fam1"), "joinRequests")));
  });
});

describe("J9 the Scheduler link still joins directly", () => {
  it("burn, then join as Scheduler - no request", async () => {
    await assertSucceeds(updateDoc(doc(db("newhelper"), "teamInviteTokens/sched"),
      { redeemedByUid: "newhelper", redeemedAt: Timestamp.now() }));
    await assertSucceeds(setDoc(doc(db("newhelper"), `teams/${TEAM}/members/newhelper`),
      { ...member("newhelper", ["assistant"]), inviteToken: "sched" }));
  });
});
