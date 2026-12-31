# File dispatch configuration

This module keeps file dispatch configuration in one place. The parent file-transfer component uses it to create dispatch secrets, while each delivery pattern uses it to create only the resources needed for that pattern.

These components have separate Terraform state. Keeping the configuration in a local module means each component can read the same source directly. We do not have to copy the configuration between components or make one deployment depend on another component's state.

Sensitive notification values and credentials must not be committed here. Terraform creates each dispatch secret with an initial value and ignores subsequent secret-value changes so that operators can populate sensitive values directly in AWS Secrets Manager.

## Outputs

`prefixes` supplies the parent component with each route's `action`, pickup `notifications` and, for opted-in routes, `failure_notifications`. Notification destinations in the dispatch secret are recipient IDs; Slack workspace and channel IDs stay in Terraform.

`entries` presents the same non-sensitive action settings in a form suited to Terraform resources. Each entry is keyed by a short identifier derived from its identity and source prefix. Delivery patterns can filter this map by action and use it directly with `for_each`.

The identifier keeps resource addresses stable when destination settings change and avoids putting identity names or path characters into AWS resource names. Changing the identity or source prefix creates a new logical entry, which is intentional because it changes which files the entry applies to.

Only information needed by delivery-pattern resources is included in each entry: the identity, source prefix, and action. Secret names and other derived values are built where they are used instead of being repeated in this module's interface.

## Action configuration

Each transfer identity contains one or more source prefixes. Prefixes must start and end with `/`; `/` configures the identity root.

`push-to-s3` delivers a clean object to a customer-managed bucket:

```hcl
action = {
  name = "push-to-s3"
  push_to_s3 = {
    bucket_id              = "customer-bucket"
    bucket_region          = "eu-west-2"
    destination_account_id = "123456789012"
    destination_prefix     = "bag-end/"
    kms_key_arn            = "arn:aws:kms:eu-west-2:123456789012:key/example"
  }
}
```

`destination_account_id` must be the 12-digit AWS account ID that owns `bucket_id`. The `push-to-s3` component enforces it in IAM (`aws:ResourceAccount`) and on destination S3 API calls (`ExpectedBucketOwner`), which supports buckets outside our AWS organisation while preventing delivery if a bucket moves to another account.

`push-to-s3-with-hosted-pickup` delivers a clean object to an Integration Hub managed bucket. The customer pickup role is intentionally not part of the initial implementation until its trusted principal contract is agreed.

```hcl
action = {
  name = "push-to-s3-with-hosted-pickup"
  push_to_s3_with_hosted_pickup = {
    destination_prefix = "bagshot-row/"
    retention_days     = 30
  }
}
```

The default region for both S3 patterns is `eu-west-2`.

`push-to-sftp` delivers a clean object to a customer-managed SFTP server using SSH key authentication:

```hcl
action = {
  name = "push-to-sftp"
  push_to_sftp = {
    hostname           = "sftp.customer.example"
    port               = 22
    username           = "example"
    destination_prefix = "incoming/"
    write_mode         = "posix" # optional: "posix" (default) or "direct"
    host_public_keys = [
      "ssh-ed25519 <verified-server-public-key-base64>",
    ]
    destination_cidr_blocks = ["203.0.113.10/32"]
  }
}
```

Replace the example CIDR with the recipient's approved IPv4 CIDRs and the host-key placeholder with the server public key verified through an independent channel. The port defaults to `22`. The destination prefix is relative to the SFTP account's starting directory and must be empty or end with `/`; a non-empty base directory must already exist.

`write_mode` defaults to `"posix"`, which streams to a temporary `.mft-*.part` file, checks its remote size and atomically replaces the destination via `posix-rename@openssh.com`. Set `write_mode = "direct"` only for S3-backed AWS Transfer Family or write-only SFTP recipients that require sequential direct streaming to the final filename and do not support temporary-file rename.

Keep the SSH client keypair in the delivery component's separate private/public Secrets Manager secrets, not in this action. The shared SFTP pipeline is always enabled, including when there are no configured entries; requests without an authorised entry are rejected. Complete recipient onboarding and interoperability checks before sending files through a configured route. See the
[SFTP component](../../push-to-sftp/README.md) for deployment and credential handling.

## Notifications

For each source prefix, choose who needs to hear about which outcome:

- `on_pickup_ready` tells the **recipient** that a clean file is ready to collect.
  It requires a `pickup` block on the same route, with a matching `recipient_id`.
- `on_failure` tells the **sender** that the file was quarantined, sent for
  investigation, or could not be delivered after retries.

Slack is the only supported channel. In the example below, pickup links go to
one channel and failure alerts go to another. `recipient_id` is MFT's name for
the destination; `workspace_id` and `channel_id` identify it in Slack.

```hcl
notifications = {
  on_pickup_ready = {
    email = null
    slack = {
      recipient_id = "partner-pickup"
      workspace_id = "<workspace ID>"
      channel_id   = "<pickup channel ID>"
    }
    teams = null
  }
  on_failure = {
    slack = {
      recipient_id = "partner-alerts"
      workspace_id = "<workspace ID>"
      channel_id   = "<sender channel ID>"
    }
  }
}

pickup = {
  recipient_id      = "partner-pickup"
  authorised_groups = { partner = "<Identity Center group ID>" }
}
```

Adapt the example to the route:

- **Pickup only:** leave out `on_failure`, as in the [test pickup route](./locals-test.tf).
  Failures will not be sent to the pickup channel as a fallback.
- **Failure alerts only:** keep `on_failure` and the existing delivery `action`;
  leave out `on_pickup_ready` and `pickup`.
- **Both notices in one channel:** use the same workspace and channel IDs for
  both events, as in the [development route](./locals-development.tf). Only
  share a channel if its members are authorised to receive both messages.
- **Neither:** for a delivery route with no notices, use `notifications = {}`.
  Keep the `pickup` block if files should still be available for presigned
  pickup. See the [existing-route migration](../../pull-from-presigned-url/README.md)
  before disabling pickup messages on an existing secret.

The `pickup` block controls access, not where messages go. Its groups must
already be assigned to the web app. They get read-only access to
`<recipient_id>/*`, not upload or delete access. Keep the pickup recipient ID
and group names stable: Terraform uses them as resource keys.

### Enabling failure alerts on an existing route

1. Apply the parent file-transfer component. It manages one Amazon Q connection
   per Slack workspace/channel pair and attaches the configured pickup and
   failure topics by resource reference. This orders topic creation before
   connection creation or update, including when both settings are new.
   Adding a failure topic to a pickup channel does not require a pickup apply.
2. Add, change or remove `notifications.on_failure.slack` on the route. For
   pickup use `notifications.on_pickup_ready.slack` instead, keeping the same
   pickup recipient and groups. Apply the root and, for pickup changes, the
   presigned pickup component. Do not edit the dispatch secret: its exact
   version still defines the action and pickup identity, not the Slack preference.
3. Use a **new upload** for the [sender failure check](../../README.md#sender-failure-alerts).
   A delayed failure for a file uploaded before the routing change is not a
   valid test: the notifier suppresses it rather than alert a newly assigned channel.

Moving the current-version label back to an older dispatch secret version also
counts as a routing change. Only uploads after the change can use that version.

**Before the first rollout in each environment**, compare each affected route's
live pickup recipient and Slack settings with Terraform. Review any differences
with the route owner without copying secret values into the PR.
Pause uploads, drain outstanding dispatch and pickup work (including failed
requests requiring recovery), then apply both components and resume. Legacy
queued requests do not have a decision receipt; do not replay them to force a send.

Pickup dispatch records the deployed route's topic, preference version and
original upload time in the existing adapter idempotency table. A requested
notice is not proof of publication: the worker saves the file first, then reads
the live preference. It skips the notice if the audience or version differs or
the upload did not land after that preference took effect. If the lookup fails,
the file remains available while notification retries follow the existing
queue policy. When updating an installation already using decision receipts,
deploy the updated pickup worker before the updated dispatcher so it can read
both receipt formats. Failure alerts check the original upload's
STAGE record and the sender route revision instead; a clean-file dispatch is
not required for failures.

An explicit SNS throttle allows a subsequent attempt. If publication is
unconfirmed (for example, the request timed out), preserve the DynamoDB record and investigate the
workflow DLQ rather than forcing another send. SNS acceptance does not prove a
message appeared in Slack.
