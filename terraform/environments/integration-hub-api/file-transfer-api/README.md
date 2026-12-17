# File Transfer API (DEVL)

The [development API](https://api.development.file-transfer.service.justice.gov.uk)
issues upload tickets for the File Transfer Service. It does not issue download
URLs. Staff use the documentation through a browser; applications use the upload
routes with their own credentials. Signing in to the docs does not grant upload access.

## Documentation sign-in

The [Swagger UI](https://api.development.file-transfer.service.justice.gov.uk/docs)
and [OpenAPI contract](https://api.development.file-transfer.service.justice.gov.uk/openapi.yaml)
use the same docs Lambda. It authenticates readers through the
[Staff Identity DEVL Web registration](https://github.com/ministryofjustice/staff-identity-idam-entra-infra/tree/main/terraform/envs/devl/justice-digital-integration-hub),
`Integration Hub File Transfer API Docs - Development`, and checks the `Internal.User`
role. `/docs` is the registered sign-in callback. The DEVL configuration uses
a GET fallback for unmatched paths: the docs Lambda accepts `/docs/` as a UI
path and returns 404 for paths it does not recognise.

In [the development configuration](application_variables.json), `entra.docs_client_id`
is the Web app's Application (client) ID, distinct from the upload API audience and
the PoC consumer ID. The docs Lambda reads `integration-hub-api-file-transfer-api-development-docs-entra`
from Secrets Manager. Its `client_secret` authenticates the Web app to Entra;
its independent Fernet `cookie_key` protects the browser cookies. Terraform owns
the secret container and read permission, not the values. The previous Basic-auth
secret still exists but is not configured as the DEVL sign-in method.

## Upload authentication and file transfer

API Gateway validates the Entra access token's signature, issuer, audience and
lifetime. The upload Lambda checks the application token type, the `FileTransfer.Upload`
role and the consumer's mapping to a transfer client. The DEVL PoC consumer maps
to `products-poc`. Its S3 key prefix and size limit come from server-side
configuration, not from the caller. Legacy Basic and static bearer credentials
do not authorise uploads.

Clients upload directly to the incoming S3 bucket using presigned URLs and the
headers returned by the API. Files below 1 GiB use a single PUT. Files of 1 GiB
or more use multipart upload with a default part size of 100 MiB; the API can
return a larger `partSizeBytes` to stay within the part count limit. DynamoDB
tracks multipart sessions. The File Transfer Service handles scanning and routing.

## Component ownership

- **AWS infrastructure:** This Terraform root manages the HTTP API, Lambda
  configuration, DynamoDB tables, secret containers and monitoring. Its state in
  `integration-hub-api-development` is isolated at
  `environments/members/integration-hub-api/file-transfer-api`. The
  [outputs](outputs.tf) expose the custom hostname, AWS-generated endpoint,
  documentation URLs and monitoring resources.
- **Application code:** [integration-hub-file-transfer-api](https://github.com/ministryofjustice/integration-hub-file-transfer-api)
  owns the Lambda handlers, OpenAPI contract, Bruno collection and application
  tests. Its `deploy-development` workflow publishes the handlers using an OIDC
  role. The code packaged here is a bootstrap placeholder, not the application.
- **Cross-account access:** The [File Transfer Service](../../integration-hub-file-transfer)
  owns the incoming bucket and its encryption key. The API upload role has
  access only to configured client prefixes.

The [operations runbook](OPERATIONS.md) covers alarms, upload investigation,
multipart cleanup, capacity testing and rollback.
