import boto3
import json
import logging
import os
from datetime import datetime, timedelta
from urllib.parse import quote

import requests

from botocore.exceptions import ClientError

logger = logging.getLogger()
logger.setLevel(logging.INFO)

sts = boto3.client("sts", region_name=os.getenv("AWS_REGION"))


def get_web_identity_token(audience, duration_seconds, signing_algorithm):
    try:
        response = sts.get_web_identity_token(
            Audience=[audience],
            DurationSeconds=duration_seconds,
            SigningAlgorithm=signing_algorithm,
        )
    except ClientError as error:
        error_code = error.response.get("Error", {}).get("Code", "ClientError")
        error_message = error.response.get("Error", {}).get("Message", str(error))
        logger.error(
            "Failed to obtain web identity token. %s: %s",
            error_code,
            error_message,
        )
        raise RuntimeError(
            f"Failed to obtain web identity token. {error_code}"
        ) from error

    return response["WebIdentityToken"], response["Expiration"]


def get_github_token(audience, github_org, identity, repo, web_identity_token):
    scope = f"{github_org}/{repo}"
    url = (
        f"https://{audience}/sts/exchange"
        f"?scope={quote(scope, safe='/:')}"
        f"&identity={quote(identity, safe='')}"
    )

    try:
        response = requests.get(
            url,
            headers={"Authorization": "Bearer " + web_identity_token},
            timeout=10,
        )
        if response.status_code != 200:
            logger.error(
                "STS exchange failed. status=%s url=%s body=%s",
                response.status_code,
                url,
                response.text,
            )
        response.raise_for_status()
    except requests.RequestException as error:
        raise RuntimeError(f"STS exchange request failed: {error}") from error

    try:
        payload = response.json()
    except ValueError as error:
        logger.error("STS exchange response was not valid JSON")
        raise RuntimeError("STS exchange response was not valid JSON") from error

    github_token = payload.get("token") if isinstance(payload, dict) else None
    if not isinstance(github_token, str) or not github_token.strip():
        logger.error("STS exchange response did not contain a valid token")
        raise RuntimeError("STS exchange response did not contain a valid token")

    return github_token


def get_ignored_findings():
    try:
        findings = json.loads(os.getenv("IGNORE_FINDINGS", "{}"))
    except ValueError as error:
        logger.error("IGNORE_FINDINGS must contain a JSON object")
        raise ValueError("IGNORE_FINDINGS must contain a JSON object") from error

    if not isinstance(findings, dict) or any(
        not isinstance(account, str)
        or not account.strip()
        or not isinstance(description, str)
        or not description.strip()
        for account, description in findings.items()
    ):
        message = (
            "IGNORE_FINDINGS must map non-empty account keys "
            "to non-empty description strings"
        )
        logger.error(message)
        raise ValueError(message)
    return findings


def get_string_set(name, default, allow_empty=False):
    try:
        values = json.loads(os.getenv(name, default))
    except ValueError as error:
        message = f"{name} must contain a JSON array"
        logger.error(message)
        raise ValueError(message) from error

    if (
        not isinstance(values, list)
        or (not values and not allow_empty)
        or any(not isinstance(value, str) or not value.strip() for value in values)
    ):
        message = f"{name} must contain a JSON array of non-empty strings"
        logger.error(message)
        raise ValueError(message)

    return set(values)


def get_finding_severity_labels():
    valid_labels = get_string_set(
        "VALID_SEVERITY_LABELS",
        '["INFORMATIONAL", "LOW", "MEDIUM", "HIGH", "CRITICAL"]',
    )
    labels = get_string_set("FINDING_SEVERITY_LABELS", '["CRITICAL"]')
    if not labels <= valid_labels:
        message = "FINDING_SEVERITY_LABELS must be included in VALID_SEVERITY_LABELS"
        logger.error(message)
        raise ValueError(message)
    return labels


def build_github_issue(finding):
    resource_keys_to_exclude = get_string_set(
        "RESOURCE_KEYS_TO_EXCLUDE", '["Tags", "Details"]', allow_empty=True
    )
    title = finding.get("Title") or "Untitled Security Hub finding"
    severity_details = finding.get("Severity")
    severity = (
        severity_details.get("Label", "UNKNOWN")
        if isinstance(severity_details, dict)
        else "UNKNOWN"
    )
    account_id = finding.get("AwsAccountId", "unknown account")
    issue_title = f"[{severity}] AWS SecurityHub Finding: {title} - {account_id}"

    sections = [
        f"## Severity\n{severity}",
        f"## Account\n{account_id}",
    ]

    for key in ("Region", "Description"):
        if finding.get(key):
            sections.append(f"## {key}\n{finding[key]}")
    if finding.get("Types"):
        sections.append(
            "## Finding types\n" + "\n".join(f"- {item}" for item in finding["Types"])
        )
    if finding.get("Resources"):
        resources = json.dumps(
            [
                {
                    key: value
                    for key, value in resource.items()
                    if key not in resource_keys_to_exclude
                }
                for resource in finding["Resources"]
            ],
            indent=2,
        )
        sections.append(f"## Resources\n```json\n{resources}\n```")
    remediation = finding.get("Remediation")
    recommendation_details = (
        remediation.get("Recommendation") if isinstance(remediation, dict) else None
    )
    recommendation = (
        recommendation_details.get("Text")
        if isinstance(recommendation_details, dict)
        else None
    )
    if recommendation:
        sections.append(f"## Remediation\n{recommendation}")
    if finding.get("Id"):
        finding_id = finding["Id"]
        if finding_id.startswith("arn:"):
            finding_id = finding_id.rsplit("/", 1)[-1].rsplit(":", 1)[-1]
        sections.append(f"## Finding ID\n{finding_id}")

    return {
        "title": issue_title,
        "body": "\n\n".join(sections),
        "labels": ["support", "aws_securityhub_finding"],
    }


def github_headers(github_token):
    return {
        "Authorization": "Bearer " + github_token,
        "Accept": "application/vnd.github+json",
        "X-GitHub-Api-Version": "2022-11-28",
    }


def github_graphql(github_token, query, variables):
    try:
        response = requests.post(
            "https://api.github.com/graphql",
            headers=github_headers(github_token),
            json={"query": query, "variables": variables},
            timeout=10,
        )
        response.raise_for_status()
    except requests.RequestException as error:
        logger.error("GitHub Projects API request failed: %s", error)
        raise RuntimeError("GitHub Projects API request failed") from error

    try:
        payload = response.json()
    except ValueError as error:
        logger.error("GitHub Projects API response was not valid JSON")
        raise RuntimeError("GitHub Projects API response was not valid JSON") from error
    if (
        not isinstance(payload, dict)
        or payload.get("errors")
        or not isinstance(payload.get("data"), dict)
    ):
        logger.error("GitHub Projects API returned errors: %s", payload)
        raise RuntimeError("GitHub Projects API returned errors or invalid data")
    return payload["data"]


def get_github_project_source(github_org, github_token, project_number, source):
    message = "GITHUB_PROJECT_FIELDS_PAGE_SIZE must be a whole number between 1 and 100"
    try:
        page_size = int(os.getenv("GITHUB_PROJECT_FIELDS_PAGE_SIZE", "30"))
    except ValueError as error:
        logger.error(message)
        raise ValueError(message) from error
    if not 1 <= page_size <= 100:
        logger.error(message)
        raise ValueError(message)
    query = """
        query($org: String!, $number: Int!, $first: Int!, $after: String) {
          organization(login: $org) {
            projectV2(number: $number) {
              id
              fields(first: $first, after: $after) {
                nodes {
                  ... on ProjectV2SingleSelectField { id name options { id name } }
                }
                pageInfo { hasNextPage endCursor }
              }
            }
          }
        }
        """
    variables = {"org": github_org, "number": project_number, "first": page_size}
    matches = []
    while True:
        data = github_graphql(github_token, query, variables)
        project = (data.get("organization") or {}).get("projectV2") or {}
        fields = project.get("fields") or {}
        matches.extend(
            field for field in fields.get("nodes", [])
            if field and field.get("name", "").endswith("Source")
        )
        page_info = fields.get("pageInfo") or {}
        if not page_info.get("hasNextPage"):
            break
        cursor = page_info.get("endCursor")
        if not cursor or cursor == variables.get("after"):
            raise RuntimeError("GitHub Projects API returned an invalid fields cursor")
        variables = {**variables, "after": cursor}

    if len(matches) != 1:
        message = (
            f"GitHub project {project_number} must have exactly one single-select "
            f"field ending with 'Source'; found {len(matches)}"
        )
        logger.error(message)
        raise RuntimeError(message)
    field = matches[0]
    options = [
        item for item in field.get("options", [])
        if item.get("name", "").endswith(source)
    ]
    if len(options) > 1:
        message = f"GitHub project {project_number} has multiple Source options ending with {source!r}"
        logger.error(message)
        raise RuntimeError(message)
    option = options[0] if options else None
    if not project.get("id") or not field.get("id") or not option or not option.get("id"):
        logger.error("GitHub project %s has no Source option %r", project_number, source)
        raise RuntimeError(f"GitHub project {project_number} has no Source option {source!r}")
    return project["id"], field["id"], option["id"]


def project_has_unfinished_issue(github_token, project_id, title):
    item_filter = os.getenv(
        "GITHUB_DUPLICATE_FILTER", '🪧-source:"🎧 Support" -status:"🎉 Done"'
    ).strip()
    if not item_filter:
        raise ValueError("GITHUB_DUPLICATE_FILTER must be non-empty")
    query = """
        query($project: ID!, $after: String, $filter: String!) {
          node(id: $project) {
            ... on ProjectV2 {
              id
              field(name: "Status") {
                ... on ProjectV2SingleSelectField { id options { id name } }
              }
              items(first: 100, after: $after, query: $filter) {
                nodes {
                  type
                  content { ... on Issue { title } }
                  fieldValueByName(name: "Status") {
                    ... on ProjectV2ItemFieldSingleSelectValue { optionId }
                  }
                }
                pageInfo { hasNextPage endCursor }
              }
            }
          }
        }
        """
    variables = {
        "project": project_id,
        "filter": item_filter,
    }
    seen_cursors = set()
    while True:
        data = github_graphql(github_token, query, variables)
        project = data.get("node")
        if not isinstance(project, dict) or project.get("id") != project_id:
            raise RuntimeError("GitHub project is unavailable")
        status_field = project.get("field")
        if (
            not isinstance(status_field, dict)
            or not status_field.get("id")
            or not isinstance(status_field.get("options"), list)
        ):
            raise RuntimeError("GitHub project Status field must have a 🎉 Done option")
        done_options = [
            option for option in status_field["options"]
            if isinstance(option, dict) and option.get("name") == "🎉 Done"
        ]
        if (
            len(done_options) != 1
            or not isinstance(done_options[0].get("id"), str)
            or not done_options[0]["id"]
        ):
            raise RuntimeError("GitHub project Status field must have exactly one valid 🎉 Done option")
        done_option_id = done_options[0]["id"]

        items = project.get("items")
        if not isinstance(items, dict) or not isinstance(items.get("nodes"), list):
            raise RuntimeError("GitHub project items are unavailable")
        for item in items["nodes"]:
            if not isinstance(item, dict) or item.get("type") not in (
                "ISSUE", "PULL_REQUEST", "DRAFT_ISSUE"
            ):
                raise RuntimeError("GitHub project contains an unreadable item")
            if item["type"] != "ISSUE":
                continue
            content = item.get("content")
            if not isinstance(content, dict) or not isinstance(content.get("title"), str):
                raise RuntimeError("GitHub project contains an unreadable issue")
            if content["title"] == title:
                status = item.get("fieldValueByName")
                if not isinstance(status, dict) or status.get("optionId") != done_option_id:
                    return True

        page_info = items.get("pageInfo")
        if not isinstance(page_info, dict) or not isinstance(page_info.get("hasNextPage"), bool):
            raise RuntimeError("GitHub project items have invalid pagination")
        if not page_info["hasNextPage"]:
            return False
        cursor = page_info.get("endCursor")
        if not isinstance(cursor, str) or not cursor or cursor in seen_cursors:
            raise RuntimeError("GitHub project items have an invalid cursor")
        seen_cursors.add(cursor)
        variables = {**variables, "after": cursor}


def add_issue_to_github_project(github_token, issue_id, project_id, field_id, option_id):
    data = github_graphql(
        github_token,
        """
        mutation($project: ID!, $issue: ID!) {
          addProjectV2ItemById(input: {projectId: $project, contentId: $issue}) {
            item { id }
          }
        }
        """,
        {"project": project_id, "issue": issue_id},
    )
    item = (data.get("addProjectV2ItemById") or {}).get("item") or {}
    if not item.get("id"):
        raise RuntimeError("GitHub Projects API did not return a project item ID")
    data = github_graphql(
        github_token,
        """
        mutation($project: ID!, $item: ID!, $field: ID!, $option: String!) {
          updateProjectV2ItemFieldValue(input: {
            projectId: $project, itemId: $item, fieldId: $field,
            value: {singleSelectOptionId: $option}
          }) { projectV2Item { id } }
        }
        """,
        {"project": project_id, "item": item["id"], "field": field_id, "option": option_id},
    )
    updated = (data.get("updateProjectV2ItemFieldValue") or {}).get("projectV2Item") or {}
    if updated.get("id") != item["id"]:
        raise RuntimeError("GitHub Projects API did not confirm the Source update")


def get_check_duplicate():
    value = os.getenv("CHECK_DUPLICATE", "true").strip().lower()
    if value not in ("true", "false"):
        raise ValueError("CHECK_DUPLICATE must be 'true' or 'false'")
    return value == "true"


def create_github_issue(
    github_org, github_token, repo, issue, project_number, source, check_duplicate=True
):
    project_id, field_id, option_id = get_github_project_source(
        github_org, github_token, project_number, source
    )
    if check_duplicate and project_has_unfinished_issue(github_token, project_id, issue["title"]):
        logger.info("Skipping GitHub issue with an unfinished project match: %s", issue["title"])
        return None
    url = f"https://api.github.com/repos/{github_org}/{repo}/issues"

    try:
        response = requests.post(
            url,
            headers=github_headers(github_token),
            json=issue,
            timeout=10,
        )
        if response.status_code != 201:
            logger.error(
                "GitHub issue creation failed. status=%s url=%s body=%s",
                response.status_code,
                url,
                response.text,
            )
            response.raise_for_status()
            raise RuntimeError(
                f"GitHub issue creation returned unexpected status: {response.status_code}"
            )
    except requests.RequestException as error:
        raise RuntimeError(f"GitHub issue creation request failed: {error}") from error

    created_issue = response.json()
    try:
        add_issue_to_github_project(
            github_token, created_issue["node_id"], project_id, field_id, option_id
        )
    except (RuntimeError, KeyError) as error:
        message = (
            f"Created GitHub issue {created_issue.get('html_url', 'unknown')} but failed to set its project Source"
        )
        logger.error("%s; manual reconciliation may be required", message)
        raise RuntimeError(message) from error
    return created_issue


def get_finding_grace_period():
    value = os.getenv("FINDING_GRACE_PERIOD", "10")
    try:
        minutes = int(value)
    except ValueError as error:
        logger.error("FINDING_GRACE_PERIOD must be a non-negative whole number of minutes")
        raise ValueError(
            "FINDING_GRACE_PERIOD must be a non-negative whole number of minutes"
        ) from error
    if minutes < 0:
        logger.error("FINDING_GRACE_PERIOD must be non-negative")
        raise ValueError("FINDING_GRACE_PERIOD must be non-negative")
    return minutes


def finding_is_within_grace_period(finding, minutes):
    timestamps = {}
    for field in ("CreatedAt", "UpdatedAt"):
        value = finding.get(field)
        try:
            if not isinstance(value, str):
                raise ValueError("Timestamp must be a string")
            timestamp = datetime.fromisoformat(value.replace("Z", "+00:00"))
            if timestamp.utcoffset() is None:
                raise ValueError("Timestamp must include a timezone")
        except ValueError as error:
            logger.error(
                "Security Hub finding %s has missing or invalid %s",
                finding.get("Id", "unknown"), field,
            )
            raise ValueError(f"Finding {field} must be a timezone-aware timestamp") from error
        timestamps[field] = timestamp

    elapsed = timestamps["UpdatedAt"] - timestamps["CreatedAt"]
    if elapsed < timedelta(0) or elapsed.total_seconds() > minutes * 60:
        logger.info(
            "Skipping Security Hub finding %s: UpdatedAt is outside the %s-minute grace period after CreatedAt",
            finding.get("Id", "unknown"), minutes,
        )
        return False
    return True


def lambda_handler(event, context):
    if not isinstance(event, dict):
        raise ValueError("Event must be an object")

    logger.info("Received AWS Security Hub event: %s", json.dumps(event))

    detail = event.get("detail")
    findings = detail.get("findings") if isinstance(detail, dict) else None
    if not isinstance(findings, list):
        raise ValueError("Event detail must contain a findings array")

    expected_severities = get_finding_severity_labels()
    grace_period = get_finding_grace_period()
    check_duplicate = get_check_duplicate()
    matching_findings = []
    for finding in findings:
        if not isinstance(finding, dict):
            raise ValueError("Each Security Hub finding must be an object")

        severity = finding.get("Severity")
        severity_label = severity.get("Label") if isinstance(severity, dict) else None
        if (
            not isinstance(severity_label, str)
            or severity_label not in expected_severities
        ):
            logger.info(
                "Skipping Security Hub finding with severity %s; expected one of %s",
                severity_label or "UNKNOWN",
                sorted(expected_severities),
            )
            continue
        if finding_is_within_grace_period(finding, grace_period):
            matching_findings.append(finding)

    if not matching_findings:
        message = "No Security Hub findings matched the configured severity labels and grace period."
        logger.info(message)
        return {"statusCode": 200, "body": json.dumps({"message": message})}

    ignored_findings = get_ignored_findings()
    issues_to_create = []
    for finding in matching_findings:
        account_id = str(finding.get("AwsAccountId", ""))
        ignored_description = ignored_findings.get(account_id)
        description = finding.get("Description")
        if not isinstance(description, str):
            description = ""
        if ignored_description and ignored_description in description:
            logger.info(
                "Skipping ignored Security Hub finding %s for account %s",
                finding.get("Id", "unknown"),
                account_id or "unknown",
            )
            continue
        issues_to_create.append(build_github_issue(finding))

    if not issues_to_create:
        message = "All matching Security Hub findings were ignored."
        logger.info(message)
        return {"statusCode": 200, "body": json.dumps({"message": message})}

    audience = os.getenv("WEB_IDENTITY_AUDIENCE")
    duration_seconds_raw = os.getenv("WEB_IDENTITY_DURATION_SECONDS", "600")
    github_org = os.getenv("GITHUB_ORG")
    identity = os.getenv("GITHUB_IDENTITY")
    repo = os.getenv("GITHUB_REPO")
    project_number_raw = os.getenv("GITHUB_PROJECT_NUMBER")
    source = os.getenv("GITHUB_ISSUE_SOURCE", "Support")
    signing_algorithm = os.getenv("WEB_IDENTITY_SIGNING_ALGORITHM", "RS256")

    for name, value in (
        ("audience", audience),
        ("github_org", github_org),
        ("identity", identity),
        ("repo", repo),
        ("github_project_number", project_number_raw),
        ("github_issue_source", source.strip()),
    ):
        if not value:
            raise ValueError(f"Missing required parameter: '{name}'")

    try:
        project_number = int(project_number_raw)
    except ValueError as error:
        raise ValueError("GITHUB_PROJECT_NUMBER must be a positive integer") from error
    if project_number <= 0:
        raise ValueError("GITHUB_PROJECT_NUMBER must be a positive integer")

    try:
        duration_seconds = int(duration_seconds_raw)
    except (TypeError, ValueError) as error:
        raise ValueError("Parameter 'duration_seconds' must be an integer") from error
    if duration_seconds < 60 or duration_seconds > 600:
        raise ValueError("Parameter 'duration_seconds' must be between 60 and 600")
    if signing_algorithm != "RS256":
        raise ValueError("Parameter 'signing_algorithm' must be RS256")

    web_identity_token, _ = get_web_identity_token(
        audience=audience,
        duration_seconds=duration_seconds,
        signing_algorithm=signing_algorithm,
    )
    github_token = get_github_token(
        audience=audience,
        github_org=github_org,
        identity=identity,
        repo=repo,
        web_identity_token=web_identity_token,
    )

    created_issues = []
    created_titles = set()
    for issue in issues_to_create:
        if check_duplicate and issue["title"] in created_titles:
            logger.info("Skipping GitHub issue with a title already created in this batch: %s", issue["title"])
            continue
        created_issue = create_github_issue(
            github_org=github_org,
            github_token=github_token,
            repo=repo,
            issue=issue,
            project_number=project_number,
            source=source,
            check_duplicate=check_duplicate,
        )
        if created_issue is not None:
            created_issues.append(created_issue)
            created_titles.add(issue["title"])
    return {
        "statusCode": 200,
        "body": json.dumps(
            {
                "message": f"Created {len(created_issues)} GitHub issue(s) in {github_org}/{repo}.",
                "issues": [
                    {
                        "issue_number": issue["number"],
                        "issue_url": issue["html_url"],
                    }
                    for issue in created_issues
                ],
            }
        ),
    }
