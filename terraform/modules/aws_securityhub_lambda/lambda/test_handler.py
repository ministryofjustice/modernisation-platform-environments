import copy
import importlib.util
import json
import os
from pathlib import Path
import unittest
from unittest.mock import Mock, patch

import boto3
import requests
from botocore.exceptions import ClientError


with patch.object(boto3, "client"):
    spec = importlib.util.spec_from_file_location(
        "aws_securityhub_handler", Path(__file__).with_name("handler.py")
    )
    handler = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(handler)


def issue_resources(finding):
    body = handler.build_github_issue(finding)["body"]
    return json.loads(body.split("```json\n", 1)[1].split("\n```", 1)[0])


def json_response(data, status=200):
    return Mock(status_code=status, json=Mock(return_value=data))


class HandlerTests(unittest.TestCase):
    def setUp(self):
        environment = patch.dict(
            os.environ,
            {
                "FINDING_SEVERITY_LABELS": '["CRITICAL"]',
                "VALID_SEVERITY_LABELS": '["INFORMATIONAL", "LOW", "MEDIUM", "HIGH", "CRITICAL"]',
                "RESOURCE_KEYS_TO_EXCLUDE": '["Tags", "Details"]',
                "IGNORE_FINDINGS": "{}",
                "WEB_IDENTITY_AUDIENCE": "octo-sts-example.dev",
                "WEB_IDENTITY_DURATION_SECONDS": "600",
                "WEB_IDENTITY_SIGNING_ALGORITHM": "RS256",
                "GITHUB_ORG": "org",
                "GITHUB_IDENTITY": "securityhub",
                "GITHUB_REPO": "repo",
                "GITHUB_PROJECT_NUMBER": "1",
            },
            clear=True,
        )
        environment.start()
        self.addCleanup(environment.stop)
        self.finding = {
            "Id": "finding-id",
            "CreatedAt": "2026-11-13T09:00:00Z",
            "UpdatedAt": "2026-11-13T09:00:00Z",
            "Title": "Public access is enabled",
            "Description": "A resource allows public access.",
            "AwsAccountId": "test-account",
            "Region": "eu-west-2",
            "Severity": {"Label": "CRITICAL"},
            "Types": ["Software and Configuration Checks/Industry and Regulatory Standards"],
            "Resources": [{"Type": "AwsS3Bucket", "Id": "bucket-name"}],
            "Remediation": {
                "Recommendation": {"Text": "Restrict access to the bucket."}
            },
        }
        self.event = {
            "detail-type": "Security Hub Findings - Imported",
            "detail": {"findings": [copy.deepcopy(self.finding)]},
        }

    def test_duplicate_check_configuration_defaults_to_enabled(self):
        self.assertTrue(handler.get_check_duplicate())
        for value, expected in (("true", True), ("false", False), (" TRUE ", True), ("FALSE", False)):
            with self.subTest(value=value), patch.dict(os.environ, {"CHECK_DUPLICATE": value}):
                self.assertEqual(handler.get_check_duplicate(), expected)

    @patch.object(handler, "get_web_identity_token")
    def test_invalid_duplicate_check_configuration_fails_before_authentication(self, web):
        for value in ("", " ", "yes", "no", "1", "0", "invalid"):
            with self.subTest(value=value), patch.dict(os.environ, {"CHECK_DUPLICATE": value}):
                with self.assertRaisesRegex(ValueError, "CHECK_DUPLICATE"):
                    handler.lambda_handler(self.event, None)
        web.assert_not_called()

    @patch.object(handler.requests, "post")
    @patch.object(handler, "add_issue_to_github_project")
    @patch.object(handler, "project_has_unfinished_issue", return_value=False)
    @patch.object(handler, "get_github_project_source", return_value=("project", "field", "option"))
    @patch.object(handler, "get_github_token", return_value="token")
    @patch.object(handler, "get_web_identity_token", return_value=("web-token", None))
    def test_duplicate_toggle_controls_project_checks_and_same_batch_guard(
        self, _web, _token, source, duplicate, add, post
    ):
        self.event["detail"]["findings"].append({**copy.deepcopy(self.finding), "Id": "recycled-resource"})
        for configured, expected_count in ((None, 1), ("true", 1), ("false", 2)):
            with self.subTest(configured=configured), patch.dict(os.environ):
                if configured is None:
                    os.environ.pop("CHECK_DUPLICATE", None)
                else:
                    os.environ["CHECK_DUPLICATE"] = configured
                for mock in (source, duplicate, add, post):
                    mock.reset_mock()
                post.side_effect = [
                    json_response({"node_id": "one", "number": 1, "html_url": "https://example/1"}, 201),
                    json_response({"node_id": "two", "number": 2, "html_url": "https://example/2"}, 201),
                ]

                result = handler.lambda_handler(self.event, None)

                self.assertEqual(len(json.loads(result["body"])["issues"]), expected_count)
                self.assertEqual(post.call_count, expected_count)
                self.assertEqual(source.call_count, expected_count)
                self.assertEqual(add.call_count, expected_count)
                if configured == "false":
                    duplicate.assert_not_called()
                else:
                    duplicate.assert_called_once()

    def test_grace_period_boundaries_and_timezones(self):
        for updated, expected in (
            ("2026-11-13T09:00:00Z", True),
            ("2026-11-13T09:10:00Z", True),
            ("2026-11-13T09:10:00.001Z", False),
            ("2026-11-13T08:59:59Z", False),
            ("2026-11-13T10:10:00+01:00", True),
        ):
            with self.subTest(updated=updated):
                self.finding["UpdatedAt"] = updated
                self.assertEqual(
                    handler.finding_is_within_grace_period(self.finding, 10), expected
                )

    def test_grace_period_configuration(self):
        self.assertEqual(handler.get_finding_grace_period(), 10)
        for value in ("0", "30"):
            with patch.dict(os.environ, {"FINDING_GRACE_PERIOD": value}):
                self.assertEqual(handler.get_finding_grace_period(), int(value))
        for value in ("-1", "1.5", "invalid", ""):
            with self.subTest(value=value):
                with patch.dict(os.environ, {"FINDING_GRACE_PERIOD": value}):
                    with self.assertLogs(handler.logger, level="ERROR"):
                        with self.assertRaises(ValueError):
                            handler.get_finding_grace_period()

    def test_invalid_finding_timestamps_fail_explicitly(self):
        for field in ("CreatedAt", "UpdatedAt"):
            for value in (None, "", "invalid", "2026-11-13T09:00:00", 1):
                with self.subTest(field=field, value=value):
                    finding = {**self.finding, field: value}
                    with self.assertLogs(handler.logger, level="ERROR"):
                        with self.assertRaisesRegex(ValueError, field):
                            handler.finding_is_within_grace_period(finding, 10)

    @patch.object(handler, "create_github_issue")
    @patch.object(handler, "get_web_identity_token")
    def test_old_finding_update_skips_authentication_and_issue_creation(self, web, create):
        self.event["detail"]["findings"][0]["UpdatedAt"] = "2026-11-13T09:10:01Z"
        with self.assertLogs(handler.logger, level="INFO") as logs:
            result = handler.lambda_handler(self.event, None)
        self.assertEqual(result["statusCode"], 200)
        self.assertIn("grace period", "\n".join(logs.output))
        web.assert_not_called()
        create.assert_not_called()

    @patch.object(handler, "create_github_issue", return_value={"number": 1, "html_url": "https://example/issues/1"})
    @patch.object(handler, "get_github_token", return_value="github-token")
    @patch.object(handler, "get_web_identity_token", return_value=("web-token", None))
    def test_configured_grace_period_filters_each_finding(self, _web, _token, create):
        os.environ["FINDING_GRACE_PERIOD"] = "30"
        self.event["detail"]["findings"] = [
            {**self.finding, "Id": "within-window", "UpdatedAt": "2026-11-13T09:30:00Z"},
            {**self.finding, "Id": "outside-window", "UpdatedAt": "2026-11-13T09:30:01Z"},
        ]
        original = copy.deepcopy(self.event)

        result = handler.lambda_handler(self.event, None)

        self.assertEqual(result["statusCode"], 200)
        create.assert_called_once()
        self.assertIn("within-window", create.call_args.kwargs["issue"]["body"])
        self.assertEqual(self.event, original)

    def test_issue_contains_securityhub_finding_details(self):
        issue = handler.build_github_issue(self.finding)
        self.assertEqual(
            issue["title"], "[CRITICAL] AWS SecurityHub Finding: Public access is enabled - test-account"
        )
        self.assertEqual(issue["labels"], ["support", "aws_securityhub_finding"])
        for value in (
            "## Severity\nCRITICAL",
            "## Account\ntest-account",
            "## Region\neu-west-2",
            "A resource allows public access.",
            "Software and Configuration Checks/Industry and Regulatory Standards",
            '"Type": "AwsS3Bucket"',
            "Restrict access to the bucket.",
            "finding-id",
        ):
            self.assertIn(value, issue["body"])

    @patch.object(handler, "create_github_issue", return_value={"number": 1, "html_url": "https://example/1"})
    @patch.object(handler, "get_github_token", return_value="token")
    @patch.object(handler, "get_web_identity_token", return_value=("web-token", None))
    def test_issue_source_defaults_and_can_be_configured(self, _web, _token, create):
        for configured, expected in ((None, "Support"), ("Incident", "Incident")):
            with self.subTest(configured=configured), patch.dict(os.environ):
                if configured is None:
                    os.environ.pop("GITHUB_ISSUE_SOURCE", None)
                else:
                    os.environ["GITHUB_ISSUE_SOURCE"] = configured
                handler.lambda_handler(self.event, None)
                self.assertEqual(create.call_args.kwargs["source"], expected)
                self.assertEqual(create.call_args.kwargs["project_number"], 1)

    @patch.object(handler, "github_graphql")
    def test_project_source_lookup_uses_configured_option(self, graphql):
        graphql.return_value = {"organization": {"projectV2": {
            "id": "project", "fields": {"nodes": [{"id": "field", "name": "🪧 Source", "options": [
                {"id": "support", "name": "Support"},
                {"id": "incident", "name": "Incident"},
            ]}]}
        }}}
        self.assertEqual(
            handler.get_github_project_source("org", "token", 1, "Incident"),
            ("project", "field", "incident"),
        )
        self.assertEqual(graphql.call_args.args[2], {"org": "org", "number": 1, "first": 30})
        self.assertIn("... on ProjectV2SingleSelectField", graphql.call_args.args[1])
        self.assertIn("fields(first: $first", graphql.call_args.args[1])
        for size in ("1", "50", "100"):
            with self.subTest(page_size=size), patch.dict(os.environ, {"GITHUB_PROJECT_FIELDS_PAGE_SIZE": size}):
                handler.get_github_project_source("org", "token", 1, "Incident")
                self.assertEqual(graphql.call_args.args[2]["first"], int(size))
        with self.assertLogs(handler.logger, level="ERROR"):
            with self.assertRaisesRegex(RuntimeError, "no Source option"):
                handler.get_github_project_source("org", "token", 1, "Missing")

    @patch.object(handler, "github_graphql")
    def test_source_field_matching_requires_one_match_across_all_pages(self, graphql):
        field = {"id": "field", "name": "🪧 Source", "options": [
            {"id": "option", "name": "🎧 Support"}
        ]}
        for nodes, expected_count in (([], 0), ([field, {**field, "name": "Original Source"}], 2)):
            with self.subTest(count=expected_count):
                graphql.return_value = {"organization": {"projectV2": {
                    "id": "project", "fields": {"nodes": nodes}
                }}}
                with self.assertLogs(handler.logger, level="ERROR"):
                    with self.assertRaisesRegex(RuntimeError, f"found {expected_count}"):
                        handler.get_github_project_source("org", "token", 1, "🎧 Support")

        graphql.side_effect = [
            {"organization": {"projectV2": {"id": "project", "fields": {
                "nodes": [{}, None, {"name": "Resources"}, {"name": "Source system"}, {"name": "source"}],
                "pageInfo": {"hasNextPage": True, "endCursor": "next"}
            }}}},
            {"organization": {"projectV2": {"id": "project", "fields": {
                "nodes": [field], "pageInfo": {"hasNextPage": False}
            }}}},
        ]
        self.assertEqual(
            handler.get_github_project_source("org", "token", 1, "🎧 Support"),
            ("project", "field", "option"),
        )
        self.assertEqual(graphql.call_args.args[2]["after"], "next")

    @patch.object(handler, "github_graphql")
    def test_source_option_suffix_matching(self, graphql):
        for names, expected in (
            (["Support"], "0"),
            (["🎧 Support", "support", "Support team"], "0"),
            (["Other Support"], "0"),
            (["support", "Support team"], None),
            (["Support", "🎧 Support"], None),
        ):
            with self.subTest(names=names):
                graphql.return_value = {"organization": {"projectV2": {
                    "id": "project", "fields": {"nodes": [{
                        "id": "field", "name": "Source", "options": [
                            {"id": str(index), "name": name}
                            for index, name in enumerate(names)
                        ]
                    }]}
                }}}
                if expected is None:
                    with self.assertLogs(handler.logger, level="ERROR"):
                        with self.assertRaises(RuntimeError):
                            handler.get_github_project_source("org", "token", 1, "Support")
                else:
                    self.assertEqual(
                        handler.get_github_project_source("org", "token", 1, "Support"),
                        ("project", "field", expected),
                    )

    @patch.object(handler, "github_graphql")
    def test_invalid_project_fields_page_size_is_rejected(self, graphql):
        for size in ("", "abc", "1.5", "0", "-1", "101"):
            with self.subTest(page_size=size), patch.dict(os.environ, {"GITHUB_PROJECT_FIELDS_PAGE_SIZE": size}):
                with self.assertLogs(handler.logger, level="ERROR"):
                    with self.assertRaisesRegex(ValueError, "GITHUB_PROJECT_FIELDS_PAGE_SIZE"):
                        handler.get_github_project_source("org", "token", 1, "Support")
        graphql.assert_not_called()

    @staticmethod
    def project_page(items, has_next=False, cursor=None):
        return {"node": {
            "id": "project",
            "field": {"id": "status", "options": [{"id": "done", "name": "🎉 Done"}]},
            "items": {"nodes": items, "pageInfo": {
                "hasNextPage": has_next, "endCursor": cursor,
            }},
        }}

    @staticmethod
    def project_issue(title, status):
        return {
            "type": "ISSUE", "content": {"title": title},
            "fieldValueByName": None if status is None else {
                "optionId": "done" if status == "🎉 Done" else "unfinished",
            },
        }

    @patch.object(handler, "github_graphql")
    def test_custom_duplicate_filter_is_used_on_every_page(self, graphql):
        custom_filter = '🪧-source:"🧪 Example" -status:"🎉 Done" repo:org/repo'
        graphql.side_effect = [
            self.project_page([], True, "next"),
            self.project_page([self.project_issue("title", None)]),
        ]
        with patch.dict(os.environ, {"GITHUB_DUPLICATE_FILTER": f"  {custom_filter}  "}):
            self.assertTrue(handler.project_has_unfinished_issue("token", "project", "title"))
        self.assertEqual(graphql.call_count, 2)
        self.assertEqual(graphql.call_args_list[0].args[2], {
            "project": "project", "filter": custom_filter,
        })
        self.assertEqual(graphql.call_args_list[1].args[2], {
            "project": "project", "filter": custom_filter, "after": "next",
        })
        self.assertIn("query: $filter", graphql.call_args.args[1])
        self.assertNotIn(custom_filter, graphql.call_args.args[1])

    @patch.object(handler.requests, "post")
    @patch.object(handler, "get_github_project_source", return_value=("project", "field", "option"))
    def test_blank_duplicate_filter_prevents_issue_creation(self, _source, post):
        for value in ("", " ", "\t\n"):
            with self.subTest(value=value), patch.dict(os.environ, {"GITHUB_DUPLICATE_FILTER": value}):
                with self.assertRaisesRegex(ValueError, "GITHUB_DUPLICATE_FILTER"):
                    handler.create_github_issue("org", "token", "repo", {"title": "title"}, 1, "Support")
        post.assert_not_called()

    @patch.object(handler.requests, "post")
    @patch.object(handler, "add_issue_to_github_project")
    @patch.object(handler, "get_github_project_source", return_value=("project", "field", "option"))
    def test_disabled_duplicate_check_does_not_read_filter(self, _source, add, post):
        created_issue = {"node_id": "issue", "number": 1, "html_url": "https://example/1"}
        post.return_value = json_response(created_issue, 201)
        with patch.dict(os.environ, {"GITHUB_DUPLICATE_FILTER": ""}):
            result = handler.create_github_issue(
                "org", "token", "repo", {"title": "title"}, 1, "Support", check_duplicate=False
            )
        self.assertEqual(result, created_issue)
        post.assert_called_once()
        self.assertEqual(post.call_args.args[0], "https://api.github.com/repos/org/repo/issues")
        add.assert_called_once_with("token", "issue", "project", "field", "option")

    @patch.object(handler, "github_graphql")
    def test_project_duplicate_requires_an_exact_title_and_unfinished_status(self, graphql):
        title = handler.build_github_issue(self.finding)["title"]
        cases = (
            ([], False),
            ([self.project_issue(title, "🎉 Done")], False),
            ([self.project_issue(title, "🎉 Done"), self.project_issue(title, "🎉 Done")], False),
            ([self.project_issue(title, "🎉 Done"), self.project_issue(title, "In progress")], True),
            ([self.project_issue(title, "In progress"), self.project_issue(title, "🎉 Done")], True),
            ([self.project_issue(title, None)], True),
            ([self.project_issue(title, "Done")], True),
            ([self.project_issue(title.lower(), "In progress")], False),
            ([self.project_issue(title + " ", "In progress")], False),
            ([self.project_issue(title.replace("CRITICAL", "HIGH"), "In progress")], False),
            ([self.project_issue(title.replace("test-account", "other-account"), "In progress")], False),
            ([{"type": "DRAFT_ISSUE"}, {"type": "PULL_REQUEST"}], False),
        )
        for items, expected in cases:
            with self.subTest(items=items):
                graphql.return_value = self.project_page(items)
                self.assertEqual(handler.project_has_unfinished_issue("token", "project", title), expected)
        self.assertIn('fieldValueByName(name: "Status")', graphql.call_args.args[1])
        self.assertIn("optionId", graphql.call_args.args[1])
        self.assertIn("items(first: 100, after: $after, query: $filter)", graphql.call_args.args[1])
        self.assertEqual(graphql.call_args.args[2], {
            "project": "project", "filter": '🪧-source:"🎧 Support" -status:"🎉 Done"',
        })

    @patch.object(handler.requests, "post")
    @patch.object(handler, "github_graphql")
    @patch.object(handler, "get_github_project_source", return_value=("project", "field", "option"))
    def test_unset_status_still_blocks_creation_with_unfinished_support_filter(self, _source, graphql, post):
        issue = handler.build_github_issue(self.finding)
        graphql.return_value = self.project_page([
            self.project_issue(issue["title"], None),
        ])

        result = handler.create_github_issue("org", "token", "repo", issue, 1, "Support")

        self.assertIsNone(result)
        post.assert_not_called()
        graphql.assert_called_once()
        self.assertEqual(graphql.call_args.args[2], {
            "project": "project", "filter": '🪧-source:"🎧 Support" -status:"🎉 Done"',
        })

    @patch.object(handler, "github_graphql")
    def test_only_the_resolved_done_option_id_permits_creation(self, graphql):
        for value, expected in (
            ({"optionId": "done"}, False),
            ({"optionId": "another-option", "name": "🎉 Done"}, True),
            ({"name": "🎉 Done"}, True),
            ({"optionId": None}, True),
            ({}, True),
        ):
            with self.subTest(value=value):
                item = self.project_issue("title", None)
                item["fieldValueByName"] = value
                graphql.return_value = self.project_page([item])
                self.assertEqual(handler.project_has_unfinished_issue("token", "project", "title"), expected)

    @patch.object(handler, "github_graphql")
    def test_project_duplicate_search_paginates_even_after_done_match(self, graphql):
        graphql.side_effect = [
            self.project_page([self.project_issue("title", "🎉 Done")], True, "next"),
            self.project_page([self.project_issue("title", None)]),
        ]
        self.assertTrue(handler.project_has_unfinished_issue("token", "project", "title"))
        self.assertEqual(graphql.call_count, 2)
        self.assertEqual(graphql.call_args_list[0].args[2], {
            "project": "project", "filter": '🪧-source:"🎧 Support" -status:"🎉 Done"',
        })
        self.assertEqual(graphql.call_args_list[1].args[2], {
            "project": "project", "filter": '🪧-source:"🎧 Support" -status:"🎉 Done"', "after": "next",
        })

    @patch.object(handler.requests, "post")
    @patch.object(handler, "get_github_project_source", return_value=("project", "field", "option"))
    def test_later_support_page_failure_prevents_issue_creation(self, _source, post):
        post.side_effect = [
            json_response({"data": self.project_page([
                self.project_issue("title", "🎉 Done"),
            ], True, "next")}),
            json_response({"errors": [{"message": "Project unavailable"}]}),
        ]
        with self.assertLogs(handler.logger, level="ERROR"):
            with self.assertRaisesRegex(RuntimeError, "GitHub Projects API"):
                handler.create_github_issue("org", "token", "repo", {"title": "title"}, 1, "Support")
        self.assertEqual(post.call_count, 2)
        for call in post.call_args_list:
            self.assertEqual(call.args[0], "https://api.github.com/graphql")
            self.assertEqual(call.kwargs["json"]["variables"]["filter"], '🪧-source:"🎧 Support" -status:"🎉 Done"')

    @patch.object(handler, "github_graphql")
    def test_all_project_pages_are_checked_before_permitting_creation(self, graphql):
        for final_items in ([], [self.project_issue("title", "🎉 Done")]):
            with self.subTest(final_items=final_items):
                graphql.reset_mock()
                graphql.side_effect = [
                    self.project_page([self.project_issue("title", "🎉 Done")], True, "next"),
                    self.project_page(final_items),
                ]
                self.assertFalse(handler.project_has_unfinished_issue("token", "project", "title"))
                self.assertEqual(graphql.call_count, 2)

    @patch.object(handler, "github_graphql")
    def test_project_duplicate_search_fails_closed_for_invalid_responses(self, graphql):
        valid = self.project_page([])
        cases = [
            {"node": None},
            {"node": {**valid["node"], "field": None}},
            {"node": {**valid["node"], "field": {"id": "status", "options": []}}},
            {"node": {**valid["node"], "items": None}},
            self.project_page([None]),
            self.project_page([{"type": "REDACTED"}]),
            self.project_page([{"type": "ISSUE", "content": None}]),
            self.project_page([], True, None),
            {"node": {**valid["node"], "items": {"nodes": [], "pageInfo": {}}}},
        ]
        cases.extend(
            {"node": {**valid["node"], "field": {"id": "status", "options": options}}}
            for options in (
                None, {}, [None], [{"name": "🎉 Done"}],
                [{"id": "", "name": "🎉 Done"}],
                [{"id": "done", "name": "🎉 Done"}, {"id": "other", "name": "🎉 Done"}],
            )
        )
        for response in cases:
            with self.subTest(response=response):
                graphql.return_value = response
                with self.assertRaises(RuntimeError):
                    handler.project_has_unfinished_issue("token", "project", "title")
        graphql.side_effect = [self.project_page([], True, "same"), self.project_page([], True, "same")]
        with self.assertRaisesRegex(RuntimeError, "cursor"):
            handler.project_has_unfinished_issue("token", "project", "title")

    @patch.object(handler.requests, "post")
    @patch.object(handler, "project_has_unfinished_issue", return_value=True)
    @patch.object(handler, "get_github_project_source", return_value=("project", "field", "option"))
    def test_existing_unfinished_issue_prevents_creation(self, _source, duplicate, post):
        issue = handler.build_github_issue(self.finding)
        self.assertIsNone(handler.create_github_issue("org", "token", "repo", issue, 1, "Support"))
        duplicate.assert_called_once_with("token", "project", issue["title"])
        post.assert_not_called()

    @patch.object(handler.requests, "post")
    @patch.object(handler, "project_has_unfinished_issue", side_effect=RuntimeError("Project unavailable"))
    @patch.object(handler, "get_github_project_source", return_value=("project", "field", "option"))
    def test_duplicate_lookup_failure_prevents_creation(self, _source, _duplicate, post):
        with self.assertRaisesRegex(RuntimeError, "Project unavailable"):
            handler.create_github_issue("org", "token", "repo", {"title": "title"}, 1, "Support")
        post.assert_not_called()

    @patch.object(handler.requests, "post")
    @patch.object(handler, "add_issue_to_github_project")
    @patch.object(handler, "github_graphql")
    @patch.object(handler, "get_github_project_source", return_value=("project", "field", "option"))
    @patch.object(handler, "get_github_token", return_value="token")
    @patch.object(handler, "get_web_identity_token", return_value=("web-token", None))
    def test_batch_prevents_duplicates_even_when_new_items_are_not_yet_visible(self, _web, _token, _source, graphql, add, post):
        self.event["detail"]["findings"] = [
            copy.deepcopy(self.finding),
            {**copy.deepcopy(self.finding), "Id": "recycled-resource"},
            {**copy.deepcopy(self.finding), "AwsAccountId": "other-account"},
        ]
        graphql.side_effect = [
            self.project_page([]),
            self.project_page([]),
        ]
        post.side_effect = [
            json_response({"node_id": "one", "number": 1, "html_url": "https://example/1"}, 201),
            json_response({"node_id": "two", "number": 2, "html_url": "https://example/2"}, 201),
        ]

        result = handler.lambda_handler(self.event, None)

        self.assertEqual(graphql.call_count, 2)
        self.assertEqual(post.call_count, 2)
        self.assertEqual(add.call_count, 2)
        self.assertEqual(json.loads(result["body"])["issues"], [
            {"issue_number": 1, "issue_url": "https://example/1"},
            {"issue_number": 2, "issue_url": "https://example/2"},
        ])

    @patch.object(handler, "create_github_issue", return_value={"number": 1, "html_url": "https://example/1"})
    @patch.object(handler, "get_github_token", return_value="token")
    @patch.object(handler, "get_web_identity_token", return_value=("web-token", None))
    def test_created_titles_do_not_leak_between_invocations(self, _web, _token, create):
        handler.lambda_handler(self.event, None)
        handler.lambda_handler(self.event, None)
        self.assertEqual(create.call_count, 2)

    @patch.object(handler.requests, "post")
    @patch.object(handler, "add_issue_to_github_project")
    @patch.object(handler, "github_graphql")
    @patch.object(handler, "get_github_project_source", return_value=("project", "field", "option"))
    @patch.object(handler, "get_github_token", return_value="token")
    @patch.object(handler, "get_web_identity_token", return_value=("web-token", None))
    def test_retry_after_partial_batch_failure_skips_issue_already_on_project(self, _web, _token, _source, graphql, add, post):
        title = handler.build_github_issue(self.finding)["title"]
        self.event["detail"]["findings"].append({**copy.deepcopy(self.finding), "Title": "Another finding"})
        existing = self.project_page([self.project_issue(title, None)])
        graphql.side_effect = [self.project_page([]), existing, existing, existing]
        post.side_effect = [
            json_response({"node_id": "one", "number": 1, "html_url": "https://example/1"}, 201),
            requests.ConnectionError("Offline"),
            json_response({"node_id": "two", "number": 2, "html_url": "https://example/2"}, 201),
        ]
        with self.assertRaisesRegex(RuntimeError, "GitHub issue creation request failed"):
            handler.lambda_handler(self.event, None)

        result = handler.lambda_handler(self.event, None)

        self.assertEqual(post.call_count, 3)
        self.assertEqual(add.call_count, 2)
        self.assertEqual(json.loads(result["body"])["issues"], [
            {"issue_number": 2, "issue_url": "https://example/2"},
        ])

    @patch.object(handler, "create_github_issue", return_value=None)
    @patch.object(handler, "get_github_token", return_value="token")
    @patch.object(handler, "get_web_identity_token", return_value=("web-token", None))
    def test_all_duplicate_findings_return_no_created_issues(self, _web, _token, create):
        result = handler.lambda_handler(self.event, None)
        self.assertEqual(json.loads(result["body"]), {
            "message": "Created 0 GitHub issue(s) in org/repo.", "issues": [],
        })
        create.assert_called_once()

    @patch.object(handler.requests, "post")
    @patch.object(handler, "get_github_project_source", side_effect=RuntimeError("Project unavailable"))
    def test_project_configuration_failure_does_not_create_issue(self, _get_source, post):
        with self.assertRaisesRegex(RuntimeError, "Project unavailable"):
            handler.create_github_issue("org", "token", "repo", {}, 1, "Support")
        post.assert_not_called()

    @patch.object(handler.requests, "post")
    def test_graphql_errors_and_invalid_responses_fail_explicitly(self, post):
        for response in (
            json_response({"errors": [{"message": "Forbidden"}]}),
            json_response({"data": None}),
            Mock(status_code=200, json=Mock(side_effect=ValueError("Invalid JSON"))),
        ):
            with self.subTest(response=response):
                post.return_value = response
                with self.assertLogs(handler.logger, level="ERROR"):
                    with self.assertRaises(RuntimeError):
                        handler.github_graphql("token", "query", {})
        post.side_effect = requests.Timeout("Timeout")
        with self.assertLogs(handler.logger, level="ERROR"):
            with self.assertRaisesRegex(RuntimeError, "request failed"):
                handler.github_graphql("token", "query", {})

    @patch.object(handler, "github_graphql")
    def test_project_mutations_require_confirmed_item_and_update(self, graphql):
        for responses in (
            [{"addProjectV2ItemById": {"item": None}}],
            [{"addProjectV2ItemById": {"item": {"id": "item"}}},
             {"updateProjectV2ItemFieldValue": {"projectV2Item": None}}],
        ):
            with self.subTest(responses=responses):
                graphql.side_effect = responses
                with self.assertRaises(RuntimeError):
                    handler.add_issue_to_github_project("token", "issue", "project", "field", "option")

    @patch.object(handler, "add_issue_to_github_project", side_effect=RuntimeError("Forbidden"))
    @patch.object(handler, "project_has_unfinished_issue", return_value=False)
    @patch.object(handler, "get_github_project_source", return_value=("project", "field", "option"))
    @patch.object(handler.requests, "post")
    def test_project_failure_identifies_the_already_created_issue(self, post, _get_source, _duplicate, _add_item):
        post.return_value = json_response({
            "node_id": "issue", "number": 42, "html_url": "https://example/42"
        }, status=201)
        with self.assertLogs(handler.logger, level="ERROR"):
            with self.assertRaisesRegex(RuntimeError, "https://example/42"):
                handler.create_github_issue("org", "token", "repo", {"title": "title"}, 1, "Support")

    def test_resources_exclude_tags_and_details_without_mutating_finding(self):
        self.finding["Resources"] = [
            {
                "Type": "AwsLambdaFunction",
                "Id": "function-arn",
                "Partition": "aws",
                "Region": "eu-west-2",
                "Provider": "AWS",
                "Owner": {"Account": {"Id": "test-account"}},
                "Tags": {"application": "example"},
                "Details": {"AwsLambdaFunction": {"Runtime": "PYTHON_3_13"}},
            },
            {"Type": "AwsS3Bucket", "Id": "bucket-name"},
        ]
        original = copy.deepcopy(self.finding)

        self.assertEqual(
            issue_resources(self.finding),
            [
                {
                    key: value
                    for key, value in resource.items()
                    if key not in {"Tags", "Details"}
                }
                for resource in original["Resources"]
            ],
        )
        self.assertEqual(self.finding, original)

    def test_resource_exclusions_use_configured_keys(self):
        with patch.dict(os.environ, {"RESOURCE_KEYS_TO_EXCLUDE": '["Id"]'}):
            resources = issue_resources(self.finding)
        self.assertEqual(resources, [{"Type": "AwsS3Bucket"}])

    def test_empty_resource_exclusions_preserve_all_resource_keys(self):
        with patch.dict(os.environ, {"RESOURCE_KEYS_TO_EXCLUDE": "[]"}):
            resources = issue_resources(self.finding)
        self.assertEqual(resources, self.finding["Resources"])

    def test_invalid_resource_exclusions_are_logged_and_rejected(self):
        for value in ("not-json", "null", "{}", '[""]', '[" "]', "[1]"):
            with self.subTest(value=value):
                with patch.dict(os.environ, {"RESOURCE_KEYS_TO_EXCLUDE": value}):
                    with self.assertLogs(handler.logger, level="ERROR"):
                        with self.assertRaisesRegex(ValueError, "RESOURCE_KEYS_TO_EXCLUDE"):
                            handler.build_github_issue(self.finding)

    def test_allowed_severity_labels_are_loaded_from_environment(self):
        with patch.dict(os.environ, {"VALID_SEVERITY_LABELS": '["HIGH"]'}):
            with self.assertLogs(handler.logger, level="ERROR"):
                with self.assertRaisesRegex(ValueError, "VALID_SEVERITY_LABELS"):
                    handler.get_finding_severity_labels()
            os.environ["FINDING_SEVERITY_LABELS"] = '["HIGH"]'
            self.assertEqual(handler.get_finding_severity_labels(), {"HIGH"})

    def test_invalid_allowed_severities_are_logged_and_rejected(self):
        for value in ("not-json", "null", "{}", "[]", '[""]', "[1]"):
            with self.subTest(value=value):
                with patch.dict(os.environ, {"VALID_SEVERITY_LABELS": value}):
                    with self.assertLogs(handler.logger, level="ERROR"):
                        with self.assertRaisesRegex(ValueError, "VALID_SEVERITY_LABELS"):
                            handler.get_finding_severity_labels()

    def test_resource_exclusions_default_to_tags_and_details(self):
        os.environ.pop("RESOURCE_KEYS_TO_EXCLUDE")
        self.finding["Resources"][0].update({"Tags": {}, "Details": {}})
        self.assertEqual(
            issue_resources(self.finding), [{"Type": "AwsS3Bucket", "Id": "bucket-name"}]
        )

    def test_finding_arns_display_only_the_final_identifier(self):
        cases = {
            "arn:aws:inspector2:eu-west-2:test-account:finding/example-id": "example-id",
            "arn:aws:securityhub:eu-west-2:test-account:subscription/standard/control/example-id": "example-id",
            "arn:aws:example:eu-west-2:test-account:finding:example-id": "example-id",
            "plain-finding-id": "plain-finding-id",
            "custom/finding-id": "custom/finding-id",
        }
        for finding_id, expected in cases.items():
            with self.subTest(finding_id=finding_id):
                self.finding["Id"] = finding_id
                body = handler.build_github_issue(self.finding)["body"]
                self.assertEqual(body.split("## Finding ID\n", 1)[1], expected)
                self.assertEqual(self.finding["Id"], finding_id)

    @patch.object(handler, "create_github_issue")
    @patch.object(handler, "get_github_token", return_value="github-token")
    @patch.object(handler, "get_web_identity_token", return_value=("web-token", None))
    def test_creates_one_issue_per_matching_finding(
        self, get_web_token, get_github_token, create_issue
    ):
        self.event["detail"]["findings"].append(
            {
                **copy.deepcopy(self.finding),
                "Id": "another-finding",
                "Title": "High severity finding",
                "Severity": {"Label": "HIGH"},
            }
        )
        self.event["detail"]["findings"].append(
            {
                **copy.deepcopy(self.finding),
                "Id": "low-finding",
                "Severity": {"Label": "LOW"},
            }
        )
        os.environ["FINDING_SEVERITY_LABELS"] = '["CRITICAL", "HIGH"]'
        create_issue.side_effect = [
            {"number": 41, "html_url": "https://example/issues/41"},
            {"number": 42, "html_url": "https://example/issues/42"},
        ]

        result = handler.lambda_handler(self.event, None)

        self.assertEqual(result["statusCode"], 200)
        self.assertEqual(
            json.loads(result["body"])["issues"],
            [
                {"issue_number": 41, "issue_url": "https://example/issues/41"},
                {"issue_number": 42, "issue_url": "https://example/issues/42"},
            ],
        )
        self.assertEqual(create_issue.call_count, 2)
        get_web_token.assert_called_once_with(
            audience="octo-sts-example.dev",
            duration_seconds=600,
            signing_algorithm="RS256",
        )
        get_github_token.assert_called_once_with(
            audience="octo-sts-example.dev",
            github_org="org",
            identity="securityhub",
            repo="repo",
            web_identity_token="web-token",
        )
        self.assertEqual(
            [call.kwargs["issue"]["title"] for call in create_issue.call_args_list],
            [
                "[CRITICAL] AWS SecurityHub Finding: Public access is enabled - test-account",
                "[HIGH] AWS SecurityHub Finding: High severity finding - test-account",
            ],
        )

    @patch.object(handler, "create_github_issue")
    @patch.object(handler, "get_github_token")
    @patch.object(handler, "get_web_identity_token")
    def test_severity_mismatch_logs_and_exits_without_authentication(
        self, get_web_token, get_github_token, create_issue
    ):
        self.event["detail"]["findings"][0]["Severity"]["Label"] = "HIGH"

        with self.assertLogs(handler.logger, level="INFO") as logs:
            result = handler.lambda_handler(self.event, None)

        self.assertEqual(result["statusCode"], 200)
        self.assertIn(
            "No Security Hub findings matched", json.loads(result["body"])["message"]
        )
        self.assertIn("severity HIGH", "\n".join(logs.output))
        get_web_token.assert_not_called()
        get_github_token.assert_not_called()
        create_issue.assert_not_called()

    @patch.object(handler, "create_github_issue")
    @patch.object(handler, "get_github_token")
    @patch.object(handler, "get_web_identity_token")
    def test_unknown_or_missing_severity_is_skipped(
        self, get_web_token, get_github_token, create_issue
    ):
        for label in ("LOW", None):
            with self.subTest(label=label):
                finding = copy.deepcopy(self.finding)
                if label is None:
                    finding["Severity"] = {}
                else:
                    finding["Severity"]["Label"] = label
                self.event["detail"]["findings"] = [finding]
                result = handler.lambda_handler(self.event, None)
                self.assertEqual(result["statusCode"], 200)
        get_web_token.assert_not_called()
        get_github_token.assert_not_called()
        create_issue.assert_not_called()

    def test_empty_findings_are_a_graceful_no_op(self):
        self.event["detail"]["findings"] = []

        result = handler.lambda_handler(self.event, None)

        self.assertEqual(result["statusCode"], 200)
        self.assertIn(
            "No Security Hub findings matched", json.loads(result["body"])["message"]
        )

    @patch.object(handler.requests, "post")
    @patch.object(handler, "add_issue_to_github_project")
    @patch.object(handler, "project_has_unfinished_issue", return_value=False)
    @patch.object(handler, "get_github_project_source", return_value=("project", "field", "option"))
    def test_create_issue_uses_exchanged_github_token(self, get_source, _duplicate, add_item, post):
        post.return_value = json_response(
            {"number": 42, "html_url": "https://example/42", "node_id": "issue"},
            status=201,
        )

        result = handler.create_github_issue(
            "org", "github-token", "repo", handler.build_github_issue(self.finding), 1, "Support"
        )

        self.assertEqual(result["number"], 42)
        get_source.assert_called_once_with("org", "github-token", 1, "Support")
        add_item.assert_called_once_with("github-token", "issue", "project", "field", "option")
        self.assertEqual(
            post.call_args.kwargs["headers"]["Authorization"],
            "Bearer " + "github-token",
        )
        self.assertEqual(
            post.call_args.args[0], "https://api.github.com/repos/org/repo/issues"
        )
        self.assertEqual(
            post.call_args.kwargs["json"], handler.build_github_issue(self.finding)
        )
        self.assertEqual(post.call_args.kwargs["timeout"], 10)
        self.assertEqual(
            post.call_args.kwargs["headers"]["Accept"], "application/vnd.github+json"
        )
        self.assertEqual(
            post.call_args.kwargs["headers"]["X-GitHub-Api-Version"], "2022-11-28"
        )

    def test_invalid_severity_configuration_fails_explicitly(self):
        for value in ("not-json", "[]", '["URGENT"]', '["CRITICAL", 1]'):
            with self.subTest(value=value):
                os.environ["FINDING_SEVERITY_LABELS"] = value
                with self.assertLogs(handler.logger, level="ERROR"):
                    with self.assertRaisesRegex(ValueError, "FINDING_SEVERITY_LABELS"):
                        handler.lambda_handler(self.event, None)

    def test_severity_configuration_defaults_to_critical(self):
        os.environ.pop("FINDING_SEVERITY_LABELS")

        self.assertEqual(handler.get_finding_severity_labels(), {"CRITICAL"})

    def test_matching_ignored_finding_does_not_create_issue(self):
        os.environ["IGNORE_FINDINGS"] = json.dumps(
            {"test-account": "A resource allows public access"}
        )
        with patch.object(handler, "get_web_identity_token") as get_web_token:
            with self.assertLogs(handler.logger, level="INFO") as logs:
                result = handler.lambda_handler(self.event, None)

        self.assertEqual(result["statusCode"], 200)
        self.assertIn(
            "All matching Security Hub findings were ignored",
            json.loads(result["body"])["message"],
        )
        self.assertIn("Skipping ignored Security Hub finding", "\n".join(logs.output))
        get_web_token.assert_not_called()

    @patch.object(handler.requests, "post")
    @patch.object(handler, "project_has_unfinished_issue", return_value=False)
    @patch.object(handler, "get_github_project_source", return_value=("project", "field", "option"))
    def test_github_issue_api_errors_are_reported(self, _get_source, _duplicate, post):
        post.return_value = Mock(status_code=403, text="Forbidden")
        post.return_value.raise_for_status.side_effect = requests.HTTPError("Forbidden")

        with self.assertRaisesRegex(RuntimeError, "GitHub issue creation request failed"):
            handler.create_github_issue(
                "org", "github-token", "repo", handler.build_github_issue(self.finding), 1, "Support"
            )

    @patch.object(handler, "sts")
    def test_web_identity_request_and_response(self, sts):
        sts.get_web_identity_token.return_value = {
            "WebIdentityToken": "web-token",
            "Expiration": "expiry",
        }
        self.assertEqual(
            handler.get_web_identity_token("octo-sts-example.dev", 600, "RS256"),
            ("web-token", "expiry"),
        )
        sts.get_web_identity_token.assert_called_once_with(
            Audience=["octo-sts-example.dev"], DurationSeconds=600, SigningAlgorithm="RS256"
        )

    @patch.object(handler, "sts")
    def test_web_identity_errors_are_logged_and_preserve_cause(self, sts):
        for details, expected in (
            ({"Code": "AccessDenied", "Message": "Denied"}, "AccessDenied"),
            ({}, "ClientError"),
        ):
            with self.subTest(details=details):
                error = ClientError({"Error": details}, "GetWebIdentityToken")
                sts.get_web_identity_token.side_effect = error
                with self.assertLogs(handler.logger, level="ERROR"):
                    with self.assertRaisesRegex(RuntimeError, expected) as raised:
                        handler.get_web_identity_token("octo-sts-example.dev", 600, "RS256")
                self.assertIs(raised.exception.__cause__, error)

    @patch.object(handler.requests, "get")
    def test_token_exchange_encodes_scope_and_identity(self, get):
        get.return_value = json_response({"token": "github-token"})
        self.assertEqual(
            handler.get_github_token(
                "octo-sts-example.dev", "org", "alerts & issues", "repo name", "web-token"
            ),
            "github-token",
        )
        get.assert_called_once_with(
            "https://octo-sts-example.dev/sts/exchange"
            "?scope=org/repo%20name&identity=alerts%20%26%20issues",
            headers={"Authorization": "Bearer " + "web-token"},
            timeout=10,
        )

    @patch.object(handler.requests, "get")
    def test_token_exchange_http_errors_are_logged_and_preserve_cause(self, get):
        for status in (401, 403, 429, 500):
            with self.subTest(status=status):
                error = requests.HTTPError("Exchange failed")
                get.return_value = Mock(status_code=status, text="Exchange failed")
                get.return_value.raise_for_status.side_effect = error
                with self.assertLogs(handler.logger, level="ERROR"):
                    with self.assertRaisesRegex(RuntimeError, "STS exchange") as raised:
                        handler.get_github_token(
                            "octo-sts-example.dev", "org", "identity", "repo", "web-token"
                        )
                self.assertIs(raised.exception.__cause__, error)

    @patch.object(handler.requests, "get")
    def test_token_exchange_network_errors_preserve_cause(self, get):
        for error in (requests.Timeout("Timeout"), requests.ConnectionError("Offline")):
            with self.subTest(error=type(error).__name__):
                get.side_effect = error
                with self.assertRaisesRegex(RuntimeError, "STS exchange") as raised:
                    handler.get_github_token(
                        "octo-sts-example.dev", "org", "identity", "repo", "web-token"
                    )
                self.assertIs(raised.exception.__cause__, error)

    @patch.object(handler.requests, "get")
    def test_token_exchange_rejects_invalid_json_and_token_shapes(self, get):
        payloads = (
            None, [], "text", 1, True, {}, {"token": None}, {"token": ""},
            {"token": " \t"}, {"token": 1}, {"token": []}, {"token": {}},
        )
        for payload in payloads:
            with self.subTest(payload=payload):
                get.return_value = json_response(payload)
                with self.assertLogs(handler.logger, level="ERROR"):
                    with self.assertRaisesRegex(RuntimeError, "valid token"):
                        handler.get_github_token(
                            "octo-sts-example.dev", "org", "identity", "repo", "web-token"
                        )
        error = ValueError("Invalid JSON")
        get.return_value.json.side_effect = error
        with self.assertLogs(handler.logger, level="ERROR"):
            with self.assertRaisesRegex(RuntimeError, "valid JSON") as raised:
                handler.get_github_token(
                    "octo-sts-example.dev", "org", "identity", "repo", "web-token"
                )
        self.assertIs(raised.exception.__cause__, error)

    @patch.object(handler.requests, "post")
    @patch.object(handler, "project_has_unfinished_issue", return_value=False)
    @patch.object(handler, "get_github_project_source", return_value=("project", "field", "option"))
    def test_issue_creation_network_errors_preserve_cause(self, _get_source, _duplicate, post):
        for error in (requests.Timeout("Timeout"), requests.ConnectionError("Offline")):
            with self.subTest(error=type(error).__name__):
                post.side_effect = error
                with self.assertRaisesRegex(RuntimeError, "request failed") as raised:
                    handler.create_github_issue("org", "github-token", "repo", {"title": "title"}, 1, "Support")
                self.assertIs(raised.exception.__cause__, error)

    @patch.object(handler.requests, "post")
    @patch.object(handler, "project_has_unfinished_issue", return_value=False)
    @patch.object(handler, "get_github_project_source", return_value=("project", "field", "option"))
    def test_issue_creation_rejects_unexpected_success_status(self, _get_source, _duplicate, post):
        for status in (200, 202, 204):
            with self.subTest(status=status):
                post.return_value = Mock(status_code=status, text="Unexpected response")
                with self.assertLogs(handler.logger, level="ERROR"):
                    with self.assertRaisesRegex(RuntimeError, f"unexpected status: {status}"):
                        handler.create_github_issue("org", "github-token", "repo", {"title": "title"}, 1, "Support")

    def test_string_sets_deduplicate_without_changing_case(self):
        with patch.dict(os.environ, {"RESOURCE_KEYS_TO_EXCLUDE": '["Tags", "Tags", "tags"]'}):
            self.assertEqual(
                handler.get_string_set("RESOURCE_KEYS_TO_EXCLUDE", "[]"),
                {"Tags", "tags"},
            )

    def test_severity_defaults_apply_when_both_variables_are_absent(self):
        os.environ.pop("VALID_SEVERITY_LABELS")
        os.environ.pop("FINDING_SEVERITY_LABELS")
        self.assertEqual(handler.get_finding_severity_labels(), {"CRITICAL"})

    def test_ignore_configuration_defaults_and_preserves_substrings(self):
        os.environ.pop("IGNORE_FINDINGS")
        self.assertEqual(handler.get_ignored_findings(), {})
        os.environ["IGNORE_FINDINGS"] = '{"test-account": "public access"}'
        self.assertEqual(
            handler.get_ignored_findings(), {"test-account": "public access"}
        )

    def test_invalid_ignore_configuration_is_logged_and_rejected(self):
        values = ["", "not-json", "null", "[]", "true", '{"": "text"}', '{" ": "text"}']
        values.extend(
            json.dumps({"test-account": value})
            for value in (None, "", " ", 1, True, [], {})
        )
        for value in values:
            with self.subTest(value=value):
                with patch.dict(os.environ, {"IGNORE_FINDINGS": value}):
                    with self.assertLogs(handler.logger, level="ERROR"):
                        with self.assertRaisesRegex(ValueError, "IGNORE_FINDINGS"):
                            handler.get_ignored_findings()

    def test_minimal_issue_uses_defaults_and_omits_optional_sections(self):
        issue = handler.build_github_issue({})
        self.assertEqual(
            issue["title"], "[UNKNOWN] AWS SecurityHub Finding: Untitled Security Hub finding - unknown account"
        )
        self.assertEqual(
            issue["body"], "## Severity\nUNKNOWN\n\n## Account\nunknown account"
        )
        self.assertEqual(set(issue), {"title", "body", "labels"})

    def test_empty_optional_fields_and_null_remediation_are_omitted(self):
        for remediation in (None, {}, {"Recommendation": None}, {"Recommendation": {}}):
            with self.subTest(remediation=remediation):
                finding = {
                    "Title": "",
                    "Severity": None,
                    "Region": None,
                    "Description": "",
                    "Types": [],
                    "Resources": [],
                    "Id": "",
                    "Remediation": remediation,
                }
                self.assertEqual(
                    handler.build_github_issue(finding)["body"],
                    "## Severity\nUNKNOWN\n\n## Account\nunknown account",
                )

    def test_exclusions_apply_only_to_top_level_resource_keys(self):
        self.finding["Resources"][0]["Owner"] = {"Tags": {"preserved": "value"}}
        self.finding["Resources"][0]["Tags"] = {"removed": "value"}
        resources = issue_resources(self.finding)
        self.assertNotIn("Tags", resources[0])
        self.assertEqual(resources[0]["Owner"], {"Tags": {"preserved": "value"}})

    @patch.object(handler, "create_github_issue")
    @patch.object(handler, "get_github_token")
    @patch.object(handler, "get_web_identity_token")
    def test_malformed_events_fail_before_external_calls(self, web, token, create):
        for event in (
            None, "text", [], {}, {"detail": None}, {"detail": []},
            {"detail": {}}, {"detail": {"findings": None}},
            {"detail": {"findings": {}}}, {"detail": {"findings": "text"}},
            {"detail": {"findings": [None]}},
            {"detail": {"findings": [self.finding, []]}},
        ):
            with self.subTest(event=event):
                with self.assertRaises(ValueError):
                    handler.lambda_handler(event, None)
        web.assert_not_called()
        token.assert_not_called()
        create.assert_not_called()

    @patch.object(handler, "get_web_identity_token")
    def test_malformed_severity_values_are_logged_and_skipped(self, web):
        for severity in (None, [], "CRITICAL", {}, {"Label": []}, {"Label": 1}):
            with self.subTest(severity=severity):
                self.event["detail"]["findings"][0]["Severity"] = severity
                with self.assertLogs(handler.logger, level="INFO") as logs:
                    result = handler.lambda_handler(self.event, None)
                self.assertEqual(result["statusCode"], 200)
                self.assertIn("Skipping Security Hub finding", "\n".join(logs.output))
        web.assert_not_called()

    @patch.object(handler, "create_github_issue")
    @patch.object(handler, "get_github_token")
    @patch.object(handler, "get_web_identity_token")
    def test_invalid_runtime_configuration_stops_before_external_calls(
        self, web, token, create
    ):
        cases = [
            ("WEB_IDENTITY_DURATION_SECONDS", "text", "must be an integer"),
            ("WEB_IDENTITY_DURATION_SECONDS", "59", "between 60 and 600"),
            ("WEB_IDENTITY_DURATION_SECONDS", "601", "between 60 and 600"),
            ("WEB_IDENTITY_SIGNING_ALGORITHM", "ES384", "must be RS256"),
            ("GITHUB_PROJECT_NUMBER", "abc", "positive integer"),
            ("GITHUB_PROJECT_NUMBER", "0", "positive integer"),
            ("GITHUB_ISSUE_SOURCE", " ", "Missing required parameter"),
        ]
        cases.extend(
            (name, "", "Missing required parameter")
            for name in ("WEB_IDENTITY_AUDIENCE", "GITHUB_ORG", "GITHUB_IDENTITY", "GITHUB_REPO", "GITHUB_PROJECT_NUMBER")
        )
        for name, value, message in cases:
            with self.subTest(name=name, value=value):
                with patch.dict(os.environ, {name: value}):
                    with self.assertRaisesRegex(ValueError, message):
                        handler.lambda_handler(self.event, None)
        web.assert_not_called()
        token.assert_not_called()
        create.assert_not_called()

    @patch.object(
        handler, "create_github_issue",
        return_value={"number": 42, "html_url": "https://example/42"},
    )
    @patch.object(handler, "get_github_token", return_value="github-token")
    @patch.object(handler, "get_web_identity_token", return_value=("web-token", None))
    def test_duration_boundaries_and_defaults(self, web, _token, _create):
        for duration in ("60", "600", None):
            with self.subTest(duration=duration):
                web.reset_mock()
                with patch.dict(os.environ):
                    if duration is None:
                        os.environ.pop("WEB_IDENTITY_DURATION_SECONDS")
                        os.environ.pop("WEB_IDENTITY_SIGNING_ALGORITHM")
                    else:
                        os.environ["WEB_IDENTITY_DURATION_SECONDS"] = duration
                    handler.lambda_handler(self.event, None)
                self.assertEqual(
                    web.call_args.kwargs["duration_seconds"],
                    600 if duration is None else int(duration),
                )
                self.assertEqual(web.call_args.kwargs["signing_algorithm"], "RS256")

    @patch.object(
        handler, "create_github_issue",
        return_value={"number": 42, "html_url": "https://example/42"},
    )
    @patch.object(handler, "get_github_token", return_value="github-token")
    @patch.object(handler, "get_web_identity_token", return_value=("web-token", None))
    def test_ignore_matching_is_case_sensitive_and_requires_description(
        self, _web, _token, create
    ):
        os.environ["IGNORE_FINDINGS"] = '{"test-account": "PUBLIC ACCESS"}'
        for description in ("A resource allows public access.", None, "", []):
            with self.subTest(description=description):
                create.reset_mock()
                self.event["detail"]["findings"][0]["Description"] = description
                handler.lambda_handler(self.event, None)
                create.assert_called_once()

    @patch.object(
        handler, "create_github_issue",
        return_value={"number": 42, "html_url": "https://example/42"},
    )
    @patch.object(handler, "get_github_token", return_value="github-token")
    @patch.object(handler, "get_web_identity_token", return_value=("web-token", None))
    def test_mixed_ignored_and_matching_batch_preserves_input(self, _web, _token, create):
        os.environ["IGNORE_FINDINGS"] = '{"test-account": "public access"}'
        self.event["detail"]["findings"].append(
            {**copy.deepcopy(self.finding), "Description": "Different description"}
        )
        original = copy.deepcopy(self.event)
        result = handler.lambda_handler(self.event, None)
        create.assert_called_once()
        self.assertIn("Different description", create.call_args.kwargs["issue"]["body"])
        self.assertEqual(len(json.loads(result["body"])["issues"]), 1)
        self.assertEqual(self.event, original)

    @patch.object(handler, "create_github_issue")
    @patch.object(handler, "get_github_token")
    @patch.object(handler, "get_web_identity_token")
    def test_authentication_failures_stop_downstream_calls(self, web, token, create):
        error = RuntimeError("Authentication failed")
        web.side_effect = error
        with self.assertRaises(RuntimeError) as raised:
            handler.lambda_handler(self.event, None)
        self.assertIs(raised.exception, error)
        token.assert_not_called()
        create.assert_not_called()

        web.side_effect = None
        web.return_value = ("web-token", None)
        token.side_effect = error
        with self.assertRaises(RuntimeError) as raised:
            handler.lambda_handler(self.event, None)
        self.assertIs(raised.exception, error)
        create.assert_not_called()

    @patch.object(handler, "create_github_issue")
    @patch.object(handler, "get_github_token", return_value="github-token")
    @patch.object(handler, "get_web_identity_token", return_value=("web-token", None))
    def test_partial_batch_failure_propagates_and_stops_remaining_issues(
        self, _web, _token, create
    ):
        self.event["detail"]["findings"] = [
            {**copy.deepcopy(self.finding), "Title": f"Finding {index}"}
            for index in range(3)
        ]
        error = RuntimeError("GitHub unavailable")
        create.side_effect = [
            {"number": 42, "html_url": "https://example/42"},
            error,
        ]
        with self.assertRaises(RuntimeError) as raised:
            handler.lambda_handler(self.event, None)
        self.assertIs(raised.exception, error)
        self.assertEqual(create.call_count, 2)

    @patch.object(handler.requests, "post")
    @patch.object(handler.requests, "get")
    @patch.object(handler, "sts")
    def test_complete_handler_flow_with_mocked_aws_and_http(self, sts, get, post):
        sts.get_web_identity_token.return_value = {
            "WebIdentityToken": "web-token", "Expiration": "expiry"
        }
        get.return_value = json_response({"token": "github-token"})
        post.side_effect = [
            json_response({"data": {"organization": {
                "projectV2": {"id": "project", "fields": {"nodes": [{
                    "id": "field", "name": "Source", "options": [{"id": "option", "name": "🎧 Support"}]
                }]}}
            }}}),
            json_response({"data": self.project_page([])}),
            json_response({
                "number": 42, "html_url": "https://example/42", "node_id": "issue"
            }, status=201),
            json_response({"data": {
                "addProjectV2ItemById": {"item": {"id": "item"}}
            }}),
            json_response({"data": {
                "updateProjectV2ItemFieldValue": {"projectV2Item": {"id": "item"}}
            }}),
        ]
        original = copy.deepcopy(self.event)

        result = handler.lambda_handler(self.event, None)

        self.assertEqual(result["statusCode"], 200)
        self.assertEqual(
            json.loads(result["body"]),
            {
                "message": "Created 1 GitHub issue(s) in org/repo.",
                "issues": [{"issue_number": 42, "issue_url": "https://example/42"}],
            },
        )
        sts.get_web_identity_token.assert_called_once()
        get.assert_called_once()
        self.assertEqual(post.call_count, 5)
        self.assertEqual(
            get.call_args.kwargs["headers"]["Authorization"], "Bearer " + "web-token"
        )
        self.assertEqual(
            post.call_args_list[1].kwargs["headers"]["Authorization"], "Bearer " + "github-token"
        )
        self.assertEqual(
            post.call_args_list[0].kwargs["headers"],
            post.call_args_list[1].kwargs["headers"],
        )
        self.assertEqual(
            post.call_args_list[2].kwargs["json"],
            handler.build_github_issue(self.finding),
        )
        self.assertEqual(post.call_args_list[0].kwargs["json"]["variables"], {"org": "org", "number": 1, "first": 30})
        self.assertEqual(post.call_args_list[1].kwargs["json"]["variables"], {
            "project": "project", "filter": '🪧-source:"🎧 Support" -status:"🎉 Done"',
        })
        self.assertEqual(post.call_args_list[3].kwargs["json"]["variables"], {"project": "project", "issue": "issue"})
        self.assertEqual(post.call_args_list[4].kwargs["json"]["variables"], {
            "project": "project", "item": "item", "field": "field", "option": "option"
        })
        self.assertEqual(self.event, original)

    @patch.object(handler, "create_github_issue")
    @patch.object(handler, "get_github_token")
    @patch.object(handler, "get_web_identity_token")
    def test_invalid_filter_configuration_stops_before_authentication(
        self, web, token, create
    ):
        for name in ("IGNORE_FINDINGS", "RESOURCE_KEYS_TO_EXCLUDE"):
            with self.subTest(name=name):
                with patch.dict(os.environ, {name: "invalid-json"}):
                    with self.assertLogs(handler.logger, level="ERROR"):
                        with self.assertRaisesRegex(ValueError, name):
                            handler.lambda_handler(self.event, None)
        web.assert_not_called()
        token.assert_not_called()
        create.assert_not_called()

    @patch.object(handler, "create_github_issue")
    @patch.object(handler, "get_github_token", return_value="github-token")
    @patch.object(handler, "get_web_identity_token", return_value=("web-token", None))
    def test_each_configured_severity_can_create_an_issue(self, _web, _token, create):
        create.return_value = {"number": 42, "html_url": "https://example/42"}
        for severity in ("INFORMATIONAL", "LOW", "MEDIUM", "HIGH", "CRITICAL"):
            with self.subTest(severity=severity):
                create.reset_mock()
                os.environ["FINDING_SEVERITY_LABELS"] = json.dumps([severity])
                self.event["detail"]["findings"][0]["Severity"]["Label"] = severity
                handler.lambda_handler(self.event, None)
                create.assert_called_once()
                self.assertTrue(
                    create.call_args.kwargs["issue"]["title"].startswith(
                        f"[{severity}] AWS SecurityHub Finding: "
                    )
                )


if __name__ == "__main__":
    unittest.main()
