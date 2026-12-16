# Grafana Dashboards

## Directory Structure

Dashboards are automatically created in Grafana based on their location in this folder:

```text
dashboards/
  dashboard.json              → Created at root level (no folder)
  team-name/
    dashboard.json            → Created in team-name's Grafana folder
```

## Adding Dashboards

**Platform-wide dashboards** (landing pages, global overviews):

- Place JSON files at the root level: `dashboards/your-dashboard.json`
- These appear at the top level in Grafana with no folder assignment

**Team-specific dashboards**:

- Place JSON files in team subfolders: `dashboards/{team-name}/your-dashboard.json`
- Team name must match a tenant name from `amg-tenant-environment-configurations.tf`
- These are automatically placed in the team's Grafana folder with appropriate permissions

## Templated Dashboards

Files ending in `.json.tftpl` are rendered with `templatefile()` before upload (see `amg-dashboards.tf`), and receive:

- `team_name`: the team folder name, or `global` for root-level dashboards
- `environment`: `development` or `production`
- `dashboard_uid`: a stable UID of up to 40 characters, derived from the team and file name

See `modernisation-platform/transit-gateway-health.json.tftpl` for an example.
