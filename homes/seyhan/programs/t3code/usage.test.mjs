import assert from "node:assert/strict";
import test from "node:test";
import { parseAgyUsage, readAgyUsage } from "./usage.mjs";

const response = buckets => JSON.stringify({
  status: "SUCCESS",
  command: { name: "usage", data: { groups: [{ name: "Gemini", buckets }] } },
});

test("session and weekly quotas keep fractions and optional reset times", () => {
  const reset = "2026-12-19T14:32:12Z";
  const summary = parseAgyUsage(response([
    { id: "gemini-5h", window: "5h", remaining_fraction: 0, reset_time: reset },
    { id: "gemini-weekly", window: "weekly", remaining_fraction: 0.75 },
  ]));
  const [session, weekly] = summary.groups[0].buckets;
  assert.equal(session.remainingFraction, 0);
  assert.equal(session.resetTime, reset);
  assert.equal(weekly.remainingFraction, 0.75);
  assert.equal(weekly.resetTime, undefined);
  assert.equal(weekly.bucketId, "gemini-weekly");
});

test("failed commands and invalid buckets do not report limits", () => {
  assert.throws(() => parseAgyUsage("invalid"), SyntaxError);
  assert.equal(parseAgyUsage('{"status":"ERROR"}'), undefined);
  assert.equal(parseAgyUsage('{"status":"SUCCESS","command":{"name":"usage","data":{}}}'), undefined);
  assert.equal(parseAgyUsage('{"status":"SUCCESS","command":{"name":"usage","data":{"groups":[{"name":"Gemini"}]}}}'), undefined);
  assert.equal(parseAgyUsage(response([
    { id: "bad", remaining_fraction: 2 },
    { id: "bad", remaining_fraction: "1" },
    { remaining_fraction: 1 },
    { id: "off", disabled: true, remaining_fraction: 1 },
  ])), undefined);
});

test("other or missing configured executables do not run", async () => {
  assert.equal(await readAgyUsage(process.execPath, "/missing"), undefined);
  assert.equal(await readAgyUsage("/missing", process.execPath), undefined);
});
