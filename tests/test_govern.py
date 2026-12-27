"""Unit tests for scripts/govern.py with mocked gh CLI responses."""

from __future__ import annotations

import importlib.util
import json
import tempfile
import unittest
from pathlib import Path
from unittest import mock

GOVERN_PATH = Path(__file__).resolve().parent.parent / "scripts" / "govern.py"
SPEC = importlib.util.spec_from_file_location("govern", GOVERN_PATH)
assert SPEC and SPEC.loader
govern = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(govern)


class GovernTests(unittest.TestCase):
    def test_workflow_counts_and_ai_tools(self) -> None:
        with mock.patch.object(
            govern,
            "gh_json",
            return_value={
                "workflows": [
                    {"state": "active"},
                    {"state": "active"},
                    {"state": "disabled_manually"},
                ]
            },
        ):
            self.assertEqual(govern.workflow_counts("kleinbem/sample"), (2, 1))

        with mock.patch.object(
            govern,
            "gh_json",
            return_value=[{"name": ".claude"}, {"name": ".gemini"}, {"name": "README.md"}],
        ):
            self.assertEqual(govern.ai_tools("kleinbem/sample"), ["Claude", "Gemini"])

    def test_community_score(self) -> None:
        def fake_gh(*args: str, quiet_404: bool = False) -> str:
            _ = quiet_404
            path = args[1]
            return "{}" if path.endswith(("SECURITY.md", "CODEOWNERS")) else ""

        with mock.patch.object(govern, "gh", side_effect=fake_gh):
            self.assertEqual(govern.community_score("kleinbem/sample"), 50)

    def test_stale_branch_count_skips_default_branches(self) -> None:
        branches = [
            {"name": "main", "commit": {"sha": "111"}},
            {"name": "old-feat", "commit": {"sha": "222"}},
            {"name": "fresh-feat", "commit": {"sha": "333"}},
        ]

        def fake_gh(*args: str, quiet_404: bool = False) -> str:
            _ = quiet_404
            if "commits/222" in args[1]:
                return "2020-01-01T00:00:00Z"
            return "2099-01-01T00:00:00Z"

        with (
            mock.patch.object(govern, "gh_json", return_value=branches),
            mock.patch.object(govern, "gh", side_effect=fake_gh),
        ):
            self.assertEqual(govern.stale_branch_count("kleinbem/sample"), 1)

    def test_report_writes_dashboard_and_json(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            fake_repos = [
                {
                    "name": "demo",
                    "nameWithOwner": "kleinbem/demo",
                    "visibility": "PUBLIC",
                    "description": "Demo repo",
                }
            ]
            graphql_resp = {
                "data": {
                    "repository": {
                        "refs": {"totalCount": 2},
                        "issues": {"totalCount": 1},
                    }
                }
            }
            with (
                mock.patch.object(govern, "ROOT", root),
                mock.patch.object(govern, "repos", return_value=fake_repos),
                mock.patch.object(govern, "gh_json", return_value=graphql_resp),
                mock.patch.object(govern, "workflow_counts", return_value=(3, 0)),
                mock.patch.object(govern, "stale_branch_count", return_value=0),
                mock.patch.object(govern, "community_score", return_value=75),
                mock.patch.object(govern, "ai_tools", return_value=["Claude"]),
            ):
                govern.report()

            report_data = json.loads((root / "governance-report.json").read_text(encoding="utf-8"))
            self.assertEqual(len(report_data["repos"]), 1)
            self.assertEqual(report_data["repos"][0]["repo"], "kleinbem/demo")
            dashboard = (root / "DASHBOARD.md").read_text(encoding="utf-8")
            self.assertIn("| kleinbem/demo | public | 2 | 1 | 0 | 3/0 | 75% | Claude |", dashboard)

    def test_traffic_keeps_same_named_repos_apart(self) -> None:
        repos = [
            {"name": "demo", "nameWithOwner": "kleinbem/demo"},
            {"name": "demo", "nameWithOwner": "kleinbem-dev/demo"},
        ]
        with tempfile.TemporaryDirectory() as tmp, mock.patch.object(
            govern, "ROOT", Path(tmp)
        ), mock.patch.object(govern, "repos", return_value=repos), mock.patch.object(
            govern, "gh_json", return_value={"count": 3, "uniques": 1}
        ):
            govern.traffic()
            (written,) = (Path(tmp) / "traffic_data").glob("*.json")
            self.assertEqual(
                sorted(json.loads(written.read_text())), ["kleinbem-dev/demo", "kleinbem/demo"]
            )


if __name__ == "__main__":
    unittest.main()
