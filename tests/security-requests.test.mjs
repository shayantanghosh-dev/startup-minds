import { test } from "node:test";
import assert from "node:assert/strict";
import { authorizedCron, extractPitchId, escapeHtml } from "../lib/security/requests.ts";

test("pitch identifier accepts only UUIDs from a JSON object", () => {
  const valid = "00000000-1234-4abc-8def-000000000000";
  assert.equal(extractPitchId({ pitchId: valid }), valid);
  assert.equal(extractPitchId({ pitch_id: valid }), valid);
  for (const body of [null, [], "string", {}, {pitchId: "bad"}, {pitchId: 12}, {pitchId: valid + "x"}]) assert.equal(extractPitchId(body), null);
});
test("cron authorization fails closed for missing secret and invalid credentials", () => {
  assert.equal(authorizedCron(null, undefined), false);
  assert.equal(authorizedCron("Bearer test", undefined), false);
  assert.equal(authorizedCron(null, "test"), false);
  assert.equal(authorizedCron("Bearer wrong", "test"), false);
  assert.equal(authorizedCron("Bearer test", "test"), true);
});
test("email template escapes untrusted values", () => {
  assert.equal(escapeHtml('<a x="y">Dave & Jo\'s</a>'), '&lt;a x=&quot;y&quot;&gt;Dave &amp; Jo&#39;s&lt;/a&gt;');
});
