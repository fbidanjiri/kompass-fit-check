// Run: node --test test.js  (no OCI access needed; clients are stubbed)
const test = require("node:test");
const assert = require("node:assert");
const { makeHandler } = require("./func.js");

function setup({ saveErr, emailErr } = {}) {
  const rows = [], emails = [];
  const handle = makeHandler({
    compartmentId: "ocid1.compartment.oc1..test",
    from: "fit-check@sales-sandbox.zesty.co",
    to: ["a@zesty.co", "b@zesty.co"],
    saveRow: async r => { if (saveErr) throw saveErr; rows.push(r); },
    sendEmail: async e => { if (emailErr) throw emailErr; emails.push(e); },
  });
  const res = { headers: {} };
  const ctx = { httpGateway: {
    set statusCode(s) { res.status = s; },
    setResponseHeader(k, v) { res.headers[k] = v; },
  } };
  const call = async input => Object.assign(res, { body: JSON.parse(await handle(input, ctx)) });
  return { call, rows, emails };
}

const valid = { companyName: "Acme", filledByName: "Jo", filledByEmail: "jo@acme.com", verdict: "Good fit", summaryText: "summary" };

test("saves and emails every recipient with Reply-To", async () => {
  const { call, rows, emails } = setup();
  const res = await call(JSON.stringify(valid));
  assert.strictEqual(res.status, 200);
  assert.strictEqual(res.body.ok, true);
  assert.strictEqual(rows.length, 1);
  assert.strictEqual(rows[0].doc.companyName, "Acme");
  assert.strictEqual(rows[0].submissionId, res.body.submissionId);
  assert.deepStrictEqual(emails.map(e => e.recipients.to[0].email), ["a@zesty.co", "b@zesty.co"]);
  assert.strictEqual(emails[0].subject, "Kompass fit check - Acme - Good fit");
  assert.deepStrictEqual(emails[0].replyTo, [{ email: "jo@acme.com" }]);
  assert.strictEqual(emails[0].sender.senderAddress.email, "fit-check@sales-sandbox.zesty.co");
  assert.strictEqual(emails[0].bodyText, "summary");
});

test("400 on a missing required field, nothing saved", async () => {
  const { call, rows } = setup();
  const res = await call(JSON.stringify({ companyName: "Acme" }));
  assert.strictEqual(res.status, 400);
  assert.strictEqual(res.body.error, "Missing filledByName");
  assert.strictEqual(rows.length, 0);
});

test("no Reply-To for a non-plain address", async () => {
  const { call, emails } = setup();
  await call(JSON.stringify(Object.assign({}, valid, { filledByEmail: "Jo <jo@acme.com>" })));
  assert.strictEqual(emails[0].replyTo, undefined);
});

test("email failure still returns 200 (submission saved)", async () => {
  const { call, rows } = setup({ emailErr: new Error("ses down") });
  const res = await call(JSON.stringify(valid));
  assert.strictEqual(res.status, 200);
  assert.strictEqual(rows.length, 1);
});

test("500 on bad JSON or save failure", async () => {
  assert.strictEqual((await setup().call("{not json")).status, 500);
  assert.strictEqual((await setup({ saveErr: new Error("db") }).call(JSON.stringify(valid))).status, 500);
});
