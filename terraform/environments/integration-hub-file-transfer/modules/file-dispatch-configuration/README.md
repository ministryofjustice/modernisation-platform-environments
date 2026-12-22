# File dispatch configuration

This module keeps file dispatch configuration in one place. The parent file-transfer component uses it to create dispatch secrets, while each delivery pattern uses it to create only the resources needed for that pattern.

These components have separate Terraform state. Keeping the configuration in a local module means each component can read the same source directly. We do not have to copy the configuration between components or make one deployment depend on another component's state.

Sensitive notification values and credentials must not be committed here. Terraform creates each dispatch secret with an initial value and ignores subsequent secret-value changes so that operators can populate sensitive values directly in AWS Secrets Manager.

## Outputs

`prefixes` exports the runtime `action` and `notifications` settings only: identities contain source prefixes, and each prefix contains its dispatch settings. This shape is easier to read and edit, and the parent component uses it when creating secrets.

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

## Slack pickup configuration

Configure the ready-to-collect message under `notifications.on_pickup_ready.slack`: set `workspace_id`, `channel_id` and `recipient_id`. In the separate `pickup` block, set the same `recipient_id` and provide `authorised_groups` (group name to Identity Center group ID). For a route without pickup or notifications, use `notifications = {}`.

Terraform rejects `notifications.on_pickup_ready` without a `pickup` block on the same route. A failure alert on its own does not require pickup.

`pickup_recipients` exports those settings with the source prefix, keyed by the recipient ID. The pickup component uses them to configure Slack delivery and read-only grants to `<recipient_id>/*`. The `pickup` block is not written to the dispatch secret. Existing web-app assignments remain in the root configuration; the group IDs here must refer to groups already assigned to that application.

Keep recipient IDs and group names stable: they form resource keys and pickup folder paths. Adding pickup access does not grant upload/delete permission or change the existing incoming-folder grants.

## Slack failure alerts (development)

Set `notifications.on_failure.slack` with its own `recipient_id`, `workspace_id`
and `channel_id` to notify a sender of confirmed quarantine, investigation or
failed delivery. Omit it for no alerts. It grants no pickup access and never
falls back to the pickup channel. Share a channel only if authorised for both audiences.

New dispatch secrets include `failure_notifications.slack` with the sender
recipient ID. For an existing route, update this field through the usual secret
management process; Terraform does not overwrite live secret values. Leave
`notifications.slack` unchanged for pickup. For a shared channel, apply the
parent component (failure topic) before pickup (Slack subscription).

If publication is unconfirmed, preserve the DynamoDB record and investigate the
workflow DLQ rather than forcing another send. SNS acceptance does not prove a
message appeared in Slack.
