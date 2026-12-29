# Integration Hub Ardoq API

This component contains the development infrastructure for the Ardoq
authentication proof of concept. It adds an Ardoq route and Lambda to the
existing HTTP API owned by `benefit-checker-api`; it does not create another API
Gateway or manage its default stage.

## Endpoint

```text
POST /v1/ardoq/reports
```

Consumers send an Entra access token in the `Authorization` header and their
own Ardoq token in `X-Ardoq-Token`.

The API Gateway JWT authorizer checks the Entra token's signature, issuer,
audience and lifetime. The application must also check that it is an
application token with the `IH.Ardoq.Access` role and an approved `azp` client
ID, and that it has no delegated `scp` claim.

The consumer's Ardoq token is supplied with each request; it is not stored in
Terraform, Secrets Manager or Lambda environment variables. The application
must not log either token or forward the Entra token to Ardoq. The
service-to-service request does not need a CORS change.

The development Ardoq reports URL is set in `application_variables.json` and
passed to the Lambda as `ARDOQ_API_URL`. Terraform initially deploys a bootstrap
Lambda that returns `503 application_not_deployed` until the application
package is deployed.

## Deployment order

The Ardoq component reads the gateway details from Benefit Checker's Terraform
state. The CI workflow can run component jobs in parallel, so deploy the
components separately:

1. Merge the Benefit Checker gateway outputs change and make sure it has been
   applied successfully in development.
2. Confirm the shared gateway outputs are in its state before planning or
   applying this component.
3. Apply this component to create the Ardoq route and bootstrap Lambda.
4. Configure the `integration-hub-api-ardoq-api-development` GitHub environment
   with `AWS_DEPLOY_ROLE_ARN` and `ARDOQ_REPORT_FUNCTION_NAME` from the outputs.
5. Deploy the application package from `integration-hub-api-platform`.
