"""Static safety tests for the authenticated GitHub release-branch helper."""
from __future__ import annotations

import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
SCRIPT = (ROOT / "tool/publish_release_branch.ps1").read_text(encoding="utf-8")


class ReleasePublishScriptTests(unittest.TestCase):
    def test_requires_explicit_repository_and_expected_base_branch(self) -> None:
        self.assertIn("[Parameter(Mandatory = $true)]", SCRIPT)
        self.assertIn('[string]$BaseBranch = "Amitar"', SCRIPT)
        self.assertIn("$currentBranch -ne $BaseBranch", SCRIPT)
        self.assertIn("The Git working tree must be clean", SCRIPT)

    def test_creates_backup_and_update_branches_without_force_push(self) -> None:
        self.assertIn('"backup/$BaseBranch-before-1.0.0-$timestamp"', SCRIPT)
        self.assertIn('git -C $ResolvedRepoRoot switch --create $UpdateBranch', SCRIPT)
        self.assertIn('"push", "-u", "origin", $UpdateBranch', SCRIPT)
        self.assertNotIn("--force", SCRIPT)
        self.assertNotIn("push -f", SCRIPT)

    def test_runs_pub_resolution_format_analyze_tests_and_strict_contracts_before_publish(self) -> None:
        order = [
            'Invoke-Checked -FilePath $python -Arguments @("tool/run_sdk.py", "flutter", "pub", "get")',
            'Invoke-Checked -FilePath $python -Arguments @("tool/run_sdk.py", "dart", "format", "lib", "test")',
            'Invoke-Checked -FilePath $python -Arguments @("tool/run_sdk.py", "flutter", "analyze", "--fatal-infos")',
            'Invoke-Checked -FilePath $python -Arguments @("tool/run_sdk.py", "flutter", "test", "--reporter", "expanded")',
            'Invoke-Checked -FilePath $python -Arguments @("tool/validate_source_contracts.py", "--require-resolved-editors")',
            'Invoke-Checked -FilePath "git" -Arguments @("commit"',
            'Invoke-Checked -FilePath "git" -Arguments @("push"',
        ]
        positions = [SCRIPT.index(value) for value in order]
        self.assertEqual(positions, sorted(positions))

    def test_publish_is_opt_in_and_pull_request_waits_for_ci(self) -> None:
        self.assertIn("[switch]$Publish", SCRIPT)
        self.assertIn("if (-not $Publish)", SCRIPT)
        self.assertIn("Do not rerun this script on this branch", SCRIPT)
        self.assertIn("Please wait for the complete CI build matrix before merging.", SCRIPT)
        self.assertIn('"pr", "create"', SCRIPT)


if __name__ == "__main__":
    unittest.main()
