# EQuiP AWS WorkSpaces — eucs-appstream

## Overview

This environment provisions Amazon WorkSpaces Personal desktops for the EQuiP application within the MoJ Modernisation Platform. Users are authenticated against the `equip.local` Active Directory domain via an AD Connector — there is no SAML federation to WorkSpaces itself. Entra ID serves only as a launch portal; all desktop authentication is handled by the on-premises AD.

The Terraform is structured as a reusable local module so that adding or removing workspaces is a single JSON edit.

---

## Architecture

```text
User → Entra App (launch portal) → AWS WorkSpaces Web Access
                                        │
                                        ▼
                                  WorkSpaces Directory
                                        │
                                        ▼
                                    AD Connector
                                        │
                                        ▼
                                equip.local Domain Controllers
                                   (LDAP / Kerberos)
```

SAML, IAM federation (the SAML provider and IAM role), and networking (VPC, subnets, routing) are managed outside this Terraform — they are pre-provisioned by the Modernisation Platform and/or other teams.

---

## File Structure

```text
eucs-appstream/
├── application_variables.json          # Per-environment configuration
├── locals.tf                           # deploy_workspaces flag, merged workspace_users
├── secrets.tf                          # AD connector password and WorkSpaces users secret
├── equip-workspaces.tf                 # Root module call
├── nexthink.tf                         # IAM role for the Nexthink AWS WorkSpaces connector
├── outputs.tf                          # Registration code, directory ID, SG ID, Nexthink role ARN
├── modules/
│   └── workspaces/
│       ├── main.tf                     # All AWS resources
│       ├── variables.tf                # Module inputs
│       └── outputs.tf                  # Module outputs
│
│   (Platform-managed — do not edit)
├── platform_backend.tf
├── platform_base_variables.tf
├── platform_data.tf
├── platform_locals.tf
├── platform_providers.tf
├── platform_secrets.tf
├── networking.auto.tfvars.json
├── versions.tf
├── data.tf
└── README.md
```

---

## How the Modernisation Platform Environment Pattern Works

There are no `.tfvars` files per environment. Instead, Terraform **workspaces** represent environments. The CI/CD pipeline selects the workspace (e.g. `eucs-appstream-development`, `eucs-appstream-production`) and the same `.tf` files execute in each.

- `terraform.workspace` → `"eucs-appstream-production"`
- `platform_locals.tf` strips the app name to derive `local.environment` → `"production"`
- `application_variables.json` holds config per environment in an `accounts` map
- Values are accessed via `local.application_data.accounts[local.environment].your_key`

This means `application_variables.json` is the single place to configure environment-specific settings.

---

## What Each File Does

### `application_variables.json`

The central configuration file. Contains an `accounts` object keyed by environment name (`development`, `test`, `preproduction`, `production`). Each environment can define:

| Key | Type | Purpose |
| --- | --- | --- |
| `deploy_workspaces` | `bool` | Whether to deploy the WorkSpaces infrastructure in this environment. If `false`, nothing is created. |
| `ad_connector_secret_name` | `string` | Name of the Secrets Manager secret holding the AD Connector service account password. |
| `security_group_name` | `string` | Override the security group name (to match existing click-ops resources). If omitted, defaults to `{app}-{env}-workspaces-sg`. |
| `ip_group_name` | `string` | Override the IP access control group name. If omitted, defaults to `{app}-{env}-ip-group`. |
| `ip_group_description` | `string` | Override the IP access control group description. |
| `domain_name` | `string` | The on-premises AD domain (e.g. `equip.local`). |
| `ad_connector_size` | `string` | AD Connector size — `"Small"` or `"Large"`. |
| `ad_connector_username` | `string` | Service account username used by AD Connector for LDAP binds (e.g. `svc_workspaces`). |
| `dns_ips` | `list(string)` | IP addresses of the `equip.local` domain controllers. |
| `default_ou` | `string` | Distinguished Name of the OU where WorkSpaces computer objects are placed. |
| `bundle_id` | `string` | Custom WorkSpaces bundle ID. Leave empty (`""`) until the golden image and bundle have been created via the console. When empty, no individual workspaces are provisioned — infrastructure (AD Connector, directory, SG, IP group) is still created. |
| `running_mode` | `string` | `"AUTO_STOP"` or `"ALWAYS_ON"`. |
| `auto_stop_timeout` | `number` | Minutes of inactivity before an AUTO_STOP workspace is stopped. |
| `ip_group_allowed_cidrs` | `list(object)` | Client IP ranges permitted to connect. Each object has `source` (CIDR) and `description`. |
| `workspace_users` | `map(string)` | Map of identifier keys to AD usernames. Each entry provisions one WorkSpace. Optional — merged with the users secret (see [User Provisioning](#phase-3-user-provisioning)). |
| `workspace_users_secret_name` | `string` | Name of the Secrets Manager secret Terraform creates to hold WorkSpaces users. When omitted, no secret is created. |
| `workspace_users_from_secret` | `bool` | When `true`, users are read from `workspace_users_secret_name` and merged with `workspace_users`. Defaults to `false`. Only enable once the secret has a value. |
| `nexthink_external_id` | `string` | AWS External ID generated by Nexthink for the AWS IAM connector credential. When empty or omitted, the Nexthink connector role is not created. |

Environments set to `"deploy_workspaces": false` (like `test` and `preproduction`) only need that single key — all other keys are ignored.

### `locals.tf`

- **`deploy_workspaces`** — reads `deploy_workspaces` from `application_variables.json` for the current environment, defaulting to `false` via `try()`. Controls whether the module is instantiated and whether the Secrets Manager lookup runs.
- **`workspace_users`** — the final user map passed to the module: `workspace_users` from `application_variables.json` merged with the users secret (when `workspace_users_from_secret` is `true`). Wrapped in `nonsensitive()` so it can drive `for_each`; usernames are not credentials, the secret exists only to keep them out of this public repository.

### `secrets.tf`

Manages the AD connector service account password in AWS Secrets Manager:

- **Secret name:** configured per environment via `ad_connector_secret_name` in `application_variables.json` (currently `equip-local-domain-join-account`)
- Only created when `deploy_workspaces` is `true`
- The secret is created by the CI/CD pipeline with a placeholder value (`CHANGE_ME`)
- After the first deploy, edit the secret value in the console (Secrets Manager → Retrieve secret value → Edit) using the `developer` SSO role
- `lifecycle { ignore_changes = [secret_string] }` ensures Terraform never overwrites the real password
- For environments where the secret already exists, a one-time `import` block is needed on first deploy

Also manages the **WorkSpaces users secret**:

- **Secret name:** `workspace_users_secret_name` in `application_variables.json` (currently `eucs-appstream-workspace-users`), encrypted with the platform `general-hmpps` KMS key
- Terraform creates the secret **container only** — it never writes a value. A `secret_version` resource is deliberately not managed: if Terraform ever recreated it, a placeholder would overwrite the user list and destroy every workspace
- **Value format:** a flat JSON object of workspace key → AD username, e.g. `{"smith-j": "john.smith", "doe-j": "jane.doe"}`. The console's key/value editor produces exactly this
- Read by name at plan time only when `workspace_users_from_secret` is `true`. Postconditions fail the plan (before anything is changed) if the value is not a flat map of non-empty strings, is empty, or contains a key that also exists in `workspace_users` with a different username

### `equip-workspaces.tf`

The root module call. Uses `count` with `local.deploy_workspaces` to conditionally instantiate the module. Passes:

- VPC ID and private subnet IDs (from `platform_data.tf` data sources — the shared `hmpps-{environment}` VPC)
- All configuration from `application_variables.json`
- The AD connector password from Secrets Manager
- The platform tags

### `outputs.tf`

Exposes key values from the module after `terraform apply`:

| Output | Purpose |
| --- | --- |
| `equip_workspaces_registration_code` | The WorkSpaces registration code — needed for the Entra app relay state URL (`https://workspaces.euc-sso.eu-west-2.aws.amazon.com/sso-idp?registrationCode=<CODE>`) |
| `equip_workspaces_directory_id` | The WorkSpaces directory ID |
| `equip_workspaces_security_group_id` | The security group ID attached to WorkSpaces |
| `nexthink_connector_role_arn` | ARN of the Nexthink connector IAM role — paste into the Nexthink credential's **AWS Role ARN** field |

All outputs return `null` when `deploy_workspaces` is `false`.

### `nexthink.tf`

Creates the IAM role used by the [Nexthink AWS WorkSpaces connector](https://docs.nexthink.com/configuring_nexthink/bringing-data-into-your-nexthink-instance/integrating-nexthink-with-third-party-tools/inbound-connectors/connector-for-aws-workspaces) to enrich Nexthink with WorkSpaces VDI data.

- **Role name:** `NexthinkConnector-eucs-appstream-workspaces` (Nexthink requires the `NexthinkConnector-` prefix)
- **Trust:** Nexthink AWS account `884848470805`, restricted by `sts:ExternalId`
- **Permissions:** read-only `workspaces:Describe*` actions listed in the Nexthink documentation
- Only created when `deploy_workspaces` is `true` **and** `nexthink_external_id` is set

Setup:

1. In Nexthink, go to **Administration > Connector credentials > New credential**, choose protocol `AWS IAM`, and copy the generated **AWS External ID**.
2. Set `nexthink_external_id` for the environment in `application_variables.json` and deploy.
3. Copy the `nexthink_connector_role_arn` output into the credential's **AWS Role ARN** field and save.
4. Go to **Administration > Inbound connectors > New connector > AWS WorkSpaces**, select the credential, set **Region** to `eu-west-2`, and run a test.

---

## Module: `modules/workspaces/`

A single-purpose local module containing all AWS resources needed for the WorkSpaces deployment. Called once from the root.

### Resources Created (in `main.tf`)

#### 1. WorkSpaces Service IAM Role (`workspaces_DefaultRole`)

- **Resource:** `aws_iam_role.workspaces_default`
- **What it does:** The IAM role that the WorkSpaces service itself assumes to manage resources on your behalf. Without this role, WorkSpaces cannot provision or manage desktops.
- **Policies attached:**
  - `AmazonWorkSpacesServiceAccess` — allows WorkSpaces to manage EC2 instances, ENIs, and volumes
  - `AmazonWorkSpacesSelfServiceAccess` — allows users to restart/rebuild their own workspace
  - `workspaces-directory-service-access` (inline policy) — grants `ds:AuthorizeApplication`, `ds:UnauthorizeApplication`, `ds:DescribeDirectories`, `ds:CheckAlias`, `ds:CreateAlias`, `ds:DescribeTrusts`, `ds:ListAuthorizedApplications`. Required for the WorkSpaces service to register and authorize itself against the AD Connector directory.
- **Conditional:** controlled by `var.create_service_role` (default `true`). Set to `false` if the role already exists in the account (e.g. if someone has previously used WorkSpaces via the console).

#### 2. AD Connector (`aws_directory_service_directory`)

- **Resource:** `aws_directory_service_directory.ad_connector`
- **Type:** `ADConnector` — a lightweight directory proxy, not a full directory replica
- **What it does:** Connects AWS WorkSpaces to the existing `equip.local` Active Directory. It forwards authentication requests (LDAP/Kerberos) to the on-premises domain controllers. It does not store or replicate any directory data.
- **Key settings:**
  - `customer_dns_ips` — the domain controller IPs (from `dns_ips` in the JSON)
  - `customer_username` — the `svc_workspaces` service account
  - `password` — from Secrets Manager (ignored on subsequent applies via `lifecycle.ignore_changes`)
  - `subnet_ids` — two private subnets in different AZs (eu-west-2a and eu-west-2b)
  - `vpc_id` — the shared HMPPS VPC

#### 3. Security Group (`aws_security_group.workspaces`)

- **Resource:** `aws_security_group.workspaces`
- **What it does:** Network-level access control applied to WorkSpaces instances. Controls what traffic can flow in and out of the desktops.
- **Current rules:**
  - **Egress:** all outbound traffic allowed (required for WorkSpaces to reach domain controllers, the WorkSpaces streaming service, Windows Update, and the EQuiP application backend)
  - **Inbound:** none defined (as per the LLD — WorkSpaces service manages inbound connectivity for streaming)
- The security group name can be overridden via `security_group_name` in `application_variables.json` to match existing click-ops resources.

#### 4. IP Access Control Group (`aws_workspaces_ip_group`)

- **Resource:** `aws_workspaces_ip_group.this`
- **What it does:** Restricts which client IP addresses can connect to WorkSpaces. Only devices on the allowed networks (e.g. MoJ corporate network via Prisma Access) can establish a session.
- **Configuration:** the `ip_group_allowed_cidrs` array in `application_variables.json`. Each entry is a CIDR and description. Currently set to `128.77.75.64/26` (MoJ corporate network).
- Uses `dynamic` blocks so CIDRs are purely data-driven from the JSON.

#### 5. WorkSpaces Directory Registration (`aws_workspaces_directory`)

- **Resource:** `aws_workspaces_directory.this`
- **What it does:** Registers the AD Connector with the WorkSpaces service, making it available for provisioning desktops. This is the bridge between the directory service and WorkSpaces.
- **Self-service permissions:** users can rebuild and restart their own workspace, but cannot change compute type, increase volume size, or switch running mode.
- **Access properties:** only Windows client and web access are allowed. Android, ChromeOS, iOS, Linux, macOS, and zero clients are denied.
- **Creation properties:**
  - Internet access disabled
  - Maintenance mode enabled (AWS auto-patches monthly)
  - Local administrator disabled
  - Default OU set to the EQuiP OU in `equip.local`
  - Custom security group attached
- **IP group:** the IP access control group is attached here, enforcing client IP restrictions.
- **Depends on:** the WorkSpaces service IAM role policy attachments (ensures the role is ready before directory registration).

#### 6. Individual WorkSpaces (`aws_workspaces_workspace`)

- **Resource:** `aws_workspaces_workspace.this`
- **What it does:** Provisions one persistent personal desktop per user. Each workspace is a dedicated Windows Server 2022 virtual machine running the EQuiP application.
- **Conditional:** only created when `bundle_id` is not empty AND `workspace_users` has entries. This allows the infrastructure (AD Connector, directory, SG, IP group) to be deployed first, with workspaces added later once the golden image and custom bundle are ready.
- **`for_each`:** iterates over the merged `workspace_users` map (JSON + secret). The key is a human-readable identifier (e.g. `smith-j`), the value is the AD username (e.g. `john.smith`). The key forms the resource address, so a user keeps the same workspace as long as their key is unchanged — regardless of whether it lives in JSON or the secret.
- **Properties:**
  - `running_mode` — `AUTO_STOP` by default (stops after 1 hour of inactivity to save costs)
  - `bundle_id` — references the custom bundle built from the golden image

### Module Inputs (`variables.tf`)

| Variable | Type | Description |
| --- | --- | --- |
| `application_name` | `string` | Used for resource naming (e.g. `eucs-appstream`) |
| `environment` | `string` | Current environment (e.g. `development`, `production`) |
| `vpc_id` | `string` | The shared HMPPS VPC ID |
| `subnet_ids` | `list(string)` | Two private subnets in different AZs |
| `domain_name` | `string` | AD domain name (`equip.local`) |
| `ad_connector_size` | `string` | `"Small"` or `"Large"` |
| `ad_connector_username` | `string` | Service account for AD Connector |
| `ad_connector_password` | `string` (sensitive) | Service account password from Secrets Manager |
| `dns_ips` | `list(string)` | Domain controller IP addresses |
| `default_ou` | `string` | OU for WorkSpaces computer objects |
| `bundle_id` | `string` | Custom bundle ID (empty = skip workspace provisioning) |
| `running_mode` | `string` | `AUTO_STOP` or `ALWAYS_ON` |
| `auto_stop_timeout` | `number` | Inactivity timeout in minutes |
| `compute_type_name` | `string` | Workspace compute type (default `POWER`, must match bundle) |
| `root_volume_size_gib` | `number` | Root volume size in GiB (default `175`, must match/exceed bundle) |
| `user_volume_size_gib` | `number` | User volume size in GiB (default `100`, must match/exceed bundle) |
| `ip_group_allowed_cidrs` | `list(object)` | Allowed client IP ranges |
| `workspace_users` | `map(string)` | User key → AD username mapping |
| `security_group_name` | `string` | Override SG name (for importing existing resources) |
| `ip_group_name` | `string` | Override IP group name |
| `ip_group_description` | `string` | Override IP group description |
| `tags` | `map(string)` | Resource tags (passed from platform) |
| `create_service_role` | `bool` | Whether to create the `workspaces_DefaultRole` IAM role |

### Module Outputs (`outputs.tf`)

| Output | Description |
| --- | --- |
| `directory_id` | The AD Connector directory ID |
| `equip_workspaces_directory_id` | The WorkSpaces directory registration ID |
| `registration_code` | The WorkSpaces registration code — used in the Entra app relay state URL and by the WorkSpaces client |
| `security_group_id` | The WorkSpaces security group ID |
| `ip_group_id` | The IP access control group ID |

---

## Deployment Workflow

### Phase 1: Infrastructure

1. The Secrets Manager secret is created automatically by the CI/CD pipeline. After the first deploy, edit the secret value in the console with the real `svc_workspaces` password
2. Add the Prisma Access egress CIDRs to `ip_group_allowed_cidrs` in `application_variables.json`
3. Merge and deploy — this creates the AD Connector, WorkSpaces directory, security group, and IP access control group
4. Note the `registration_code` output — this is needed for the Entra app relay state URL

### Phase 2: Golden Image & Bundle

1. Provision a temporary WorkSpace from a standard AWS bundle via the console
2. Install the EQuiP Authors Client, remove Firefox/Edge, set registry keys, configure shortcuts
3. Create an image from the WorkSpace (Console → WorkSpaces → Actions → Create Image)
4. Create a custom bundle from that image (Console → WorkSpaces → Bundles → Create Bundle) with: Power compute (4 vCPU / 16 GB RAM), 175 GB root volume, 100 GB user volume
5. Copy the bundle ID and set it as `bundle_id` in `application_variables.json`

### Phase 3: User Provisioning

Users come from the merged result of two sources:

1. **The users secret (preferred)** — `eucs-appstream-workspace-users` in the environment's account, when `workspace_users_from_secret` is `true`
2. **`workspace_users` in `application_variables.json` (legacy)** — kept so users can be migrated gradually

Each entry gets a persistent personal desktop. The value of both is the same shape:

```json
{
  "smith-j": "john.smith",
  "doe-j": "jane.doe"
}
```

**Adding a user (secret-enabled environments):** Secrets Manager → `eucs-appstream-workspace-users` → Retrieve secret value → Edit → add a key/value row → Save. Then re-run the environment's workflow (Actions → `eucs-appstream` → Run workflow on `main`). No code change is needed. Always review the plan: only the expected workspace should be created.

> Editing the secret does **not** trigger a pipeline run, but the next run of the workflow, whatever triggered it, will apply the change. Make edits immediately before running the workflow.

### Migrating users from JSON into the secret

Moving a user is a no-op for Terraform as long as the **key and username are unchanged**, so no workspace is rebuilt. Repeat per environment, development first:

1. **Create the secret** — set `workspace_users_secret_name` (with `workspace_users_from_secret: false`) and deploy. Terraform creates the empty secret. *(Done for development and production.)*
2. **Populate the secret** — in the console, choose *Plaintext* and paste the current `workspace_users` object from `application_variables.json` (or add only new users when trialling).
3. **Enable reading** — set `"workspace_users_from_secret": true` and raise a PR. The plan must show **no changes** to existing `aws_workspaces_workspace` resources (plus any new users added in step 2).
4. **Remove the JSON users** — delete the `workspace_users` block from `application_variables.json`. The plan must again show **no changes**. Steps 3 and 4 can be combined into one PR once proven in development.

The development PR is applied automatically from the feature branch; production is plan-only until merge, so the production plan on the PR is the final check before apply.

### Decommissioning a WorkSpace

Remove the user's entry from the secret (or from `workspace_users` if still in JSON) and run the workflow. Terraform will destroy that workspace. To prevent accidental mass deletion, the plan fails if the secret is emptied; to genuinely remove every secret-managed user, set `workspace_users_from_secret` to `false`.

---

## What Is NOT Managed Here

| Component | Managed By |
| --- | --- |
| VPC, subnets, routing | Modernisation Platform (core-vpc) |
| SAML identity provider in AWS | Pre-provisioned (IAM) |
| IAM role for SAML federation | Pre-provisioned (IAM) |
| Entra enterprise application | Azure / Entra ID team |
| Entra security group | Azure / Entra ID team |
| equip.local Active Directory | On-premises AD team |
| Golden image / custom bundle | Manual process via AWS console |

---

## Service Runbook

### **Last review date:**

2026-08-12

### **Description:**

Amazon WorkSpaces Personal desktops delivering the EQuiP Authoring application to MoJ users, authenticated against the equip.local domain via AD Connector.

### **Service URLs:**

WorkSpaces Web Access: `https://clients.amazonworkspaces.com`

### **Incident response hours:**

Office hours (9am–5pm, working days)

### **Incident contact details:**

EUCS Cloud Platforms team via `#eucs-cloud-platforms` Slack channel

### **Service team contact:**

EUCS Cloud Platforms team via `#eucs-cloud-platforms` Slack channel

### **Hosting environment:**

Modernisation Platform (AWS, eu-west-2)

### **Restrictions on access:**

- WorkSpaces access is IP-restricted to the MoJ corporate network (Prisma Access) via IP Access Control Groups
- Desktop authentication requires valid `equip.local` domain credentials
- Users must be assigned to the `MoJO-G-Users-AWS-EQuiP` Entra security group

### **Impact of an outage:**

EQuiP authors cannot access the EQuiP Authoring application. No alternative access method exists.

### **Services consumed by this:**

- equip.local Active Directory (authentication)
- Microsoft Entra ID (launch portal)
- MoJ corporate network / Prisma Access (connectivity)

### **How to resolve specific issues:**

| Issue | Check |
| --- | --- |
| User cannot see the Entra app | Verify user is in the `MoJO-G-Users-AWS-EQuiP` Entra group |
| User cannot log in to desktop | Verify equip.local credentials; check AD Connector health in AWS console |
| WorkSpace stuck launching | Check AD Connector connectivity, subnet routing, and domain controller availability |
| Cannot connect from device | Verify client IP is in the IP access control group allowed CIDRs |
| Slow login / poor performance | Check latency to domain controllers; review compute type sizing |
