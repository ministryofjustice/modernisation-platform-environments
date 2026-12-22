# File Transfer API

The [development API](https://api.development.file-transfer.service.justice.gov.uk)
gives authorised applications upload tickets. An application requests a ticket,
then sends the file directly to S3 using the URLs and headers in the response.
The [File Transfer Service](../../integration-hub-file-transfer) scans the file
and routes it. The API does not provide download URLs or a transfer-status endpoint.

Staff can browse the [Swagger UI](https://api.development.file-transfer.service.justice.gov.uk/docs)
or read the [OpenAPI contract](https://api.development.file-transfer.service.justice.gov.uk/openapi.yaml)
with a Staff Identity account that has the `Internal.User` role. Access to the
documentation does not grant permission to upload files.

## Uploading a file

Call `POST /transfer-tickets` with an Entra application access token. API Gateway
validates the token's signature, issuer, audience and lifetime. The upload
handler checks that it is an application token with the `FileTransfer.Upload`
role and that the caller maps to a configured transfer client. The Products PoC
application maps to `products-poc`. Its upload prefix and size limit come from
[server-side configuration](application_variables.json); the caller cannot choose
them. Basic authentication and static bearer credentials do not authorise uploads.

How the application uses the ticket depends on the file size:

- **Below 1 GiB:** send the file in a single `PUT` to the presigned URL, using
  the headers the API returns.
- **1 GiB or larger:** upload the file in parts. Use the `partSizeBytes` from the
  response: the default is 100 MiB, but larger files may need larger parts.
  Request further part URLs at `POST /transfer-tickets/{transferTicket}/parts`
  and finish with `POST /transfer-tickets/{transferTicket}/complete`. To cancel
  the multipart upload, use `DELETE /transfer-tickets/{transferTicket}`.

## After upload

An upload ticket authorises an upload; it is not a delivery receipt. The
development configuration designates a Slack recipient for Products PoC. If the
file is quarantined, routed for investigation or a delivery action fails, the
File Transfer Service uses the matching route's recipient for the failure
notice. The notice gives an MFT support reference, not the filename. A route
without a Slack destination sends no Slack notice. See the
[sender notification guide](../../integration-hub-file-transfer/README.md#sender-failure-notifications)
for the checks that apply before a notice is sent.

## Maintaining the API

| Responsibility | Where it lives |
| --- | --- |
| API infrastructure | This Terraform component manages API Gateway, Lambda configuration, DynamoDB tables (including multipart sessions), Secrets Manager containers and monitoring. Its state in `integration-hub-api-development` uses the path `environments/members/integration-hub-api/file-transfer-api`. The [outputs](outputs.tf) list endpoints and monitoring resources. |
| Application code | [integration-hub-file-transfer-api](https://github.com/ministryofjustice/integration-hub-file-transfer-api) owns the Lambda handlers, OpenAPI contract, Bruno collection and application tests. Its `deploy-development` workflow publishes the handlers using OIDC. The Lambda packages in this Terraform component are bootstrap placeholders. |
| File storage and access | The [File Transfer Service](../../integration-hub-file-transfer) owns the incoming bucket and its encryption key. The API upload role can access only the configured client prefixes. |

### Documentation sign-in

The docs Lambda serves both Swagger UI and the OpenAPI contract. It uses the
[Staff Identity DEVL web registration](https://github.com/ministryofjustice/staff-identity-idam-entra-infra/tree/main/terraform/envs/devl/justice-digital-integration-hub)
named `Integration Hub File Transfer API Docs - Development`. Its callback is
`/docs`. The GET fallback also accepts `/docs/` and returns 404 for unrecognised
paths.

In the [API configuration](application_variables.json), `entra.docs_client_id`
identifies the documentation web app, not the upload API audience or the
Products PoC application. The docs Lambda reads its `client_secret` for Entra
and a separate Fernet `cookie_key` for browser cookies from
`integration-hub-api-file-transfer-api-development-docs-entra`. Terraform
manages the secret container and read permissions, not the secret values.

For alarms, upload investigations, multipart cleanup, capacity testing and
rollback, use the [operations runbook](OPERATIONS.md).
