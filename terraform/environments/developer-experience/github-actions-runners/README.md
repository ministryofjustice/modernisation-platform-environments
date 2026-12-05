# Ephemeral GitHub Actions runners

The development prototype registers on-demand, ephemeral runners in the
`developer-experience-prototype` organisation runner group. The GitHub App and
runner group must be restricted to
`ministryofjustice/developer-experience-github-actions-runners`. At most two
runners are created; each runs one job.

After CI applies Terraform, configure the GitHub App's webhook with the
`runner_webhook_endpoint` Terraform output and the secret stored in
`/github-actions-runners/github-app/webhook-secret`. Enable the webhook and
subscribe to `workflow_job` events. The private subnets must have outbound
access to GitHub and the AWS services needed to bootstrap runners.

Target the prototype with all four labels:

```yaml
runs-on:
  group: developer-experience-prototype
  labels: [self-hosted, linux, x64, developer-experience-prototype]
```

The module and Lambda artefacts are pinned to v8.1.1, including S3 object
versions. Update them together when upgrading. Validate webhook delivery,
job execution and instance termination before expanding access.
