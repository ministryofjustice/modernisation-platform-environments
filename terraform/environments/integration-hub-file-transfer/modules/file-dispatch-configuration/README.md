# File dispatch configuration

Use this module to configure a route for a transfer identity and source prefix.
The `action` says where a clean file goes. `failure_notifications` identifies who to notify if the transfer fails.
For presigned pickup, `pickup` specifies which groups may read the retained file.
Receiving a Slack notice does not grant pickup access.

Edit the route in the file for its environment, for example
[locals-development.tf](locals-development.tf) or [locals-test.tf](locals-test.tf).
The parent component and delivery components read the same module but have
separate Terraform states. The parent seeds each dispatch secret on creation.
**For an existing route, update the live secret in AWS Secrets Manager through
the approved configuration process:** Terraform ignores later secret-value
changes. Keep credentials and sensitive notification values out of the repository.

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

`push-to-s3-with-hosted-pickup` delivers a clean object to an Integration Hub
managed bucket. This action does not provision a customer pickup role.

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

## Notifications and pickup

Each configured notification method has a `recipient_id`. This is the service's
name for the destination, not a Slack channel name. The dispatch secret stores
the ID (or `null`); Terraform uses the method's other settings to connect the
destination. For example:

```hcl
failure_notifications = {
  email = null
  slack = {
    recipient_id = "partner-alerts"
    workspace_id = "<workspace ID>"
    channel_id   = "<channel ID>"
  }
  teams = null
}
```

The [sender failure notifier](../../README.md#sender-failure-notifications) is
configured for Slack routes in the development environment. Routes can specify
other methods independently of Slack, but there is no email or Teams failure
notifier. Use the same recipient ID, workspace and channel on routes authorised
to share a destination. Set `slack = null` if no Slack failure notice is wanted.

**Failure notices only:** keep the route's delivery action and omit `pickup`.
Connect the authorised workspace to the AWS account and apply the parent
file-transfer component. It creates the failure topic and subscribes the channel
if pickup does not already manage it. This route grants no pickup access.

**Presigned pickup:** configure the recipient independently inside `pickup`.
For pickup only, omit `failure_notifications` or set `failure_notifications.slack = null`. To notify both audiences,
configure both blocks. For example, alongside the sender settings above:

```hcl
pickup = {
  recipient_id     = "partner-pickup"
  slack_team_id    = "<pickup workspace ID>"
  slack_channel_id = "<pickup channel ID>"
  authorised_groups = {
    partner = "<Identity Center group ID>"
  }
}
```

The groups must already be assigned to the web app. Pickup grants them read-only
access to `<recipient_id>/*`. Keep the pickup recipient ID stable: it names the
pickup folder and Terraform resources. The failure recipient receives no grants.

**Existing dispatch secrets:** leave `notifications.slack` in Secrets Manager
set to the **pickup** recipient ID (or `null` without pickup). To enable sender
notices, set the separate `failure_notifications.slack` field in the same live
secret to the **sender** recipient ID. For example, with the blocks above the
two values are `partner-pickup` and `partner-alerts`, respectively. Terraform
seeds new secrets but ignores subsequent value changes. An existing pickup
secret without `failure_notifications` does not authorise failure notices.

For a channel shared by pickup and failure notices, authorise it for both
audiences. Apply the parent first, then the pickup component: the latter owns
the existing Slack connection and subscribes it to the failure topic.

## Outputs

| Output | Used for |
| --- | --- |
| `prefixes` | The parent creates dispatch secrets from each route's `action` and notification recipient IDs. Slack workspace IDs, channel IDs and pickup grants stay out of the secret. |
| `entries` | Delivery components select actions by identity and source prefix. Changing destination settings preserves the route key; changing the identity or prefix creates a different route. |
| `failure_notification_routes` | Failure notifiers select routes by configured method and sender recipient ID. Routes with no configured method are omitted. |
| `pickup_recipients` | The pickup component provisions Slack delivery and access grants for routes with a `pickup` block. |
| `slack_failure_topic_names`, `slack_failure_only_channels` | The parent and pickup components use these to subscribe the intended channel without creating a second connection for a shared destination. |
