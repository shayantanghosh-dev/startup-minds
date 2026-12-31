import test from "node:test";
import assert from "node:assert/strict";
import { sendEmail } from "../lib/email/transport.ts";
const message = { from: "sender@example.invalid", to: "demo@example.invalid", subject: "Demo", html: "<p>Demo</p>" };
test("skips email when key is missing or placeholder", async () => {
  const never = async () => { throw new Error("unexpected provider call"); };
  assert.equal(await sendEmail(message, "", never), null);
  assert.equal(await sendEmail(message, "re_placeholder", never), null);
});
test("sends only the documented JSON to the provider and returns id", async () => {
  const mock = async (url, init) => {
    assert.equal(url, "https://api.resend.com/emails");
    assert.equal(init.method, "POST");
    assert.equal(init.headers.Authorization, "Bearer test-key");
    assert.deepEqual(JSON.parse(init.body), message);
    return Response.json({ id: "mail-demo" });
  };
  assert.deepEqual(await sendEmail(message, "test-key", mock), { data: { id: "mail-demo" }, error: null });
});
test("provider rejection, invalid response, and network error fail closed", async () => {
  const reject = async () => Response.json({ message: "private data" }, {status: 429});
  assert.deepEqual(await sendEmail(message, "test-key", reject), { data: null, error: { message: "Email provider rejected request", status: 429 } });
  assert.ok((await sendEmail(message, "test-key", async () => Response.json({ unexpected: true }))).error);
  assert.ok((await sendEmail(message, "test-key", async () => { throw new Error("test"); })).error);
});
