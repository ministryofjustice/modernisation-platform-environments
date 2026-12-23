# AWS Security Hub Lambda Module

## Overview

This module forwards AWS Security Hub findings with configured severity labels
(default: `CRITICAL`) to a GitHub repository as issues. Each matching finding
can create an issue unless an unfinished issue with the same title is already on
the project. The EventBridge rule does not filter by workflow status.
Findings from configured source accounts are accepted through EventBridge, and
ignored finding descriptions can be configured through SSM.

Issues are added to the organisation project identified by
`github_project_number`, and its single-select `Source` field is set to
`github_issue_source` (default: `Support`). The configured option must exist.
The trust policy lives in the target repository and must be updated separately,
and the app must have access to the project and its issues.

## Duplicate checking

Duplicate checking is enabled by default through `check_duplicate`, passed to
the Lambda as `CHECK_DUPLICATE`. Before creating an issue, the Lambda checks the
Project for an exact title match, including severity and account ID. Any matching
issue whose Project `Status` is not `🎉 Done`, including one with no status,
prevents creation. If no unfinished match exists, a new issue can be created.
The Project must have a single-select `Status` field with a `🎉 Done` option.
The Lambda also prevents repeated titles within the same batch and fails rather
than creating an issue if the duplicate lookup cannot be completed. Set
`check_duplicate = false` to disable both duplicate checks; other finding filters
and adding issues to the Project remain unchanged.

The search is controlled by `github_duplicate_filter`, passed as
`GITHUB_DUPLICATE_FILTER`, and defaults to
`🪧-source:"🎧 Support" -status:"🎉 Done"`. This checks non-archived Support issues
that are not Done, across all result pages, without depending on a saved view.
Issues with a missing or different Source are excluded. You can override the
filter, but keep it aligned with `github_issue_source` and ensure it includes
issues with no status. Blank filters are rejected. Before deployment, confirm
against the live Project that the filter includes status-less Support issues
and excludes Done issues; unit tests use mocked responses.

## Finding grace period

The Lambda accepts findings only when `UpdatedAt` is between `CreatedAt` and
`finding_grace_period` minutes afterwards (inclusive). Set it on the `aws_securityhub_lambda`
module to change the window. Missing or invalid timestamps fail explicitly.

## Running Tests

Set up local requirements in a virtualenv

```bash
python3 -m venv .venv
source .venv/bin/activate
python3 -m pip install boto3 -r lambda/requirements.txt
```

Then run the tests

`python3 -m unittest discover -s lambda -p test_handler.py -v`
