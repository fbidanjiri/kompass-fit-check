# Kompass Fit Check on OCI

The same tool as `aws/`, on Oracle Cloud. Same page, same submission behavior (validate, save,
email each recipient with Reply-To set to the customer).

| AWS (`aws/template.yaml`)        | OCI (this folder)                                                        |
|----------------------------------|--------------------------------------------------------------------------|
| S3 + CloudFront                  | Object Storage (private) served by API Gateway via a read-only PAR       |
| API Gateway `POST /submissions`  | API Gateway deployment, route `POST /submissions`                        |
| Lambda (inline Node.js)          | OCI Functions, container image built from `function/`                    |
| DynamoDB                         | NoSQL Database table `kompass_fit_check_submissions` (on-demand)         |
| SES + DKIM in Route 53           | Email Delivery (HTTPS submit) + email domain with DKIM                   |
| IAM role                         | Dynamic group (this function only) + policies, resource principal auth  |
| CloudWatch Logs (30 days)        | OCI Logging, function invoke log (30 days)                               |

Page and API share one hostname:
`https://<gateway-host>/fit-check/kompass-fit-check-78f701d1.html` and `.../fit-check/submissions`.
Terraform rewrites the page's `API_URL` to this endpoint when it uploads it; `site/` itself is untouched.

## Live deployment

- **Page:** https://dghm36bf3zrjlca6nhn2ax7oku.apigateway.us-sanjose-1.oci.customer-oci.com/fit-check/kompass-fit-check-78f701d1.html
- **Region / compartment:** us-sanjose-1, `sales-demo/kompass-fit-check`
- **Resource Manager stack:** `kompass-fit-check` (`ocid1.ormstack.oc1.us-sanjose-1.amaaaaaaynzzqiaajsbblpnwzfgtlu7l6nw6jbknatcqfscntqujm4uw6zca`)
- **Function image:** `sjc.ocir.io/fri6szgshbny/kompass-fit-check/submissions:1.0.2`
- **DKIM:** CNAME `kompass-fit-check-202612._domainkey.sales-sandbox.zesty.co` →
  `kompass-fit-check-202612.sales-sandbox.zesty.co.dkim.sjc1.oracleemaildelivery.com` (Route 53)

To change it, update the stack (new zip of `oci/` + `site/` from `git archive`, or new variables),
run a plan job, review, then apply from that plan.

## Deploy

Prerequisites: Terraform 1.5+ (or OCI Resource Manager), Docker, an OCI user that can manage
networking, Object Storage, NoSQL, Email Delivery, Functions, API Gateway, Logging and IAM
(dynamic groups and policies are created at tenancy level).

1. **Build and push the function image** to OCIR. `<key>` is the region key (e.g. `iad` for
   us-ashburn-1); log in with an [auth token](https://docs.oracle.com/iaas/Content/Registry/Tasks/registrygettingauthtoken.htm).

   ```bash
   docker login <key>.ocir.io -u '<namespace>/<your-oci-username>'
   docker build --platform linux/amd64 --provenance=false --sbom=false -t <key>.ocir.io/<namespace>/kompass-fit-check/submissions:1.0.0 oci/function
   docker push <key>.ocir.io/<namespace>/kompass-fit-check/submissions:1.0.0
   ```

2. **Apply the Terraform.**

   ```bash
   cd oci
   cp terraform.tfvars.example terraform.tfvars   # fill in tenancy, region, compartment, image
   terraform init
   terraform apply
   ```

   With Resource Manager instead: zip the repo root (it needs `site/` too), create a stack from it
   with working directory `oci`, and set `function_image`.

3. **Add the DKIM record.** `terraform output dkim_cname` gives a CNAME to add to the
   `sales-sandbox.zesty.co` zone in Route 53 (zone `Z08352323OHVWU171IEDM`, Zesty AWS account). It sits
   alongside the SES DKIM records; the selector (`dkim_selector`) is different, so they don't clash.
   OCI activates DKIM once it sees the record.

4. **Test.** Open `terraform output page_url`, submit a test response, and check the email arrives
   (not in spam) with Reply-To set to the address you entered.

## Updating

- **Page:** edit `site/kompass-fit-check-78f701d1.html` and run `terraform apply`. The PAR keeps working
  across re-uploads, and the object is `no-cache`, so there is nothing to invalidate.
- **Function:** push a new image tag, set `function_image`, `terraform apply`.
- **Recipients:** `to_emails` (defaults to the same three people as the live AWS stack).

## Things that differ from AWS

- **No CDN.** API Gateway serves the page from one region. Fine for one HTML file at this traffic.
- **Cold starts.** An idle OCI function can take a few seconds to start, more than Lambda; the
  submit button just waits. Provisioned concurrency removes this, at a cost.
- **Email limits.** New tenancies start with low Email Delivery sending limits; request an increase
  if needed.
- **PAR expiry.** The link API Gateway uses to read the page expires on `page_par_expires`
  (2031-01-01). Change the date and apply before then.
- **Function service policy.** `create_functions_service_policy` adds `Allow service faas to read repos
  in tenancy` (and VCN use). Set it to `false` if your tenancy already has these.

## Function tests

No OCI access needed; the clients are stubbed.

```bash
cd oci/function && npm install && npm test
# or without Node installed:
docker run --rm -v "$PWD":/w -w /w node:20-slim sh -c 'npm ci && npm test'
```
