# 2. Data Flow

Database access and the one-time snapshot restore that provisioned the instance. The S3
Data Pump and cross-account replication paths were removed under STB-4967.

```mermaid
flowchart LR
    WS["LZ Workspaces"] -->|"1 . SQL Developer 1521<br/>(troubleshooting only)"| RDS[("RDS Oracle 19c EE<br/>db.m6i.2xlarge")]
    SNAP["Remote account 758955050340<br/>snapshot"] -.->|"2 . restore from snapshot<br/>(one-time provisioning)"| RDS
    RDS -.->|"3 . master password<br/>persists across applies"| SM[("Secrets Manager")]
```

## Key facts

| | |
| --- | --- |
| **No application tier** | Unlike `oas`, this is a database-only workload — step 1 is a direct, troubleshooting-only path, not a production integration |
| **Data Pump path** | Removed under STB-4967: no S3 bucket, no `rds-s3-access-role`, no cross-account replication from account `258180561819` |
| **Provisioning** | The instance was created once from a snapshot in account `758955050340` — `terraform apply` ignores changes to `snapshot_identifier` afterwards, so this never re-runs |
| **Secrets** | Master password generated once, stored in Secrets Manager, `ignore_changes` prevents accidental regeneration |

[← General Infrastructure](01-general-infrastructure.md) · [Back to index](README.md)
