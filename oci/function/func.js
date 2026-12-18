// OCI Functions port of the AWS Lambda in aws/template.yaml: validate, save to NoSQL, email the team.
const { randomUUID } = require("crypto");

const EMAIL_RE = /^[^\s@,<>]+@[^\s@,<>]+\.[^\s@,<>]+$/;

// deps: { saveRow(row), sendEmail(details), compartmentId, from, to[] } — injected so tests can run without OCI.
function makeHandler(deps) {
  return async function handle(input, ctx) {
    const respond = (status, obj) => {
      ctx.httpGateway.statusCode = status;
      ctx.httpGateway.setResponseHeader("Content-Type", "application/json");
      return JSON.stringify(obj);
    };
    try {
      const body = JSON.parse(input || "{}");
      const required = ["companyName", "filledByName", "filledByEmail"];
      for (const f of required) {
        if (!body[f]) return respond(400, { error: "Missing " + f });
      }
      const submissionId = randomUUID();
      const timestamp = new Date().toISOString();

      // Whole submission goes in the JSON column; key fields are also top-level for querying.
      await deps.saveRow({ submissionId, submittedAt: timestamp, companyName: String(body.companyName), doc: Object.assign({ submissionId, timestamp }, body) });

      // Reply-To the customer so replying to the summary reaches them; skip anything that isn't a plain address.
      const replyTo = EMAIL_RE.test(body.filledByEmail) ? [{ email: body.filledByEmail }] : undefined;
      const subject = "Kompass fit check - " + body.companyName + " - " + (body.verdict || "submitted");
      for (const recipient of deps.to) {
        try {
          await deps.sendEmail({
            sender: { senderAddress: { email: deps.from }, compartmentId: deps.compartmentId },
            recipients: { to: [{ email: recipient }] },
            replyTo,
            subject,
            bodyText: body.summaryText || JSON.stringify(body, null, 2),
          });
        } catch (emailErr) {
          console.error("Notification email to " + recipient + " failed, submission was still saved:", emailErr);
        }
      }

      return respond(200, { ok: true, submissionId });
    } catch (err) {
      console.error(err);
      return respond(500, { error: "Internal error" });
    }
  };
}

function ociDeps() {
  const common = require("oci-common");
  const { NosqlClient } = require("oci-nosql");
  const { EmailDPClient } = require("oci-emaildataplane");

  const provider = common.ResourcePrincipalAuthenticationDetailsProvider.builder();
  const nosql = new NosqlClient({ authenticationDetailsProvider: provider });
  const email = new EmailDPClient({ authenticationDetailsProvider: provider });
  const env = process.env;

  return {
    compartmentId: env.COMPARTMENT_ID,
    from: env.FROM_EMAIL,
    to: env.TO_EMAILS.split(",").map(s => s.trim()).filter(Boolean),
    saveRow: value => nosql.updateRow({ tableNameOrId: env.TABLE_ID, updateRowDetails: { value } }),
    sendEmail: submitEmailDetails => email.submitEmail({ submitEmailDetails }),
  };
}

module.exports = { makeHandler };

if (require.main === module) {
  const fdk = require("@fnproject/fdk");
  // Build the OCI clients on the first call, not at startup: a crash before the FDK listens
  // shows up only as "Container failed to initialize", with nothing in the function logs.
  let handler;
  fdk.handle(async (input, ctx) => {
    if (!handler) {
      try {
        handler = makeHandler(ociDeps());
      } catch (err) {
        console.error("Failed to initialise OCI clients:", err);
        ctx.httpGateway.statusCode = 500;
        return JSON.stringify({ error: "Internal error" });
      }
    }
    return handler(input, ctx);
  }, { inputMode: "string" });
}
