"""Exercise the test fork's merge policy without a network or GitHub token."""
from pathlib import Path
import os
import subprocess
import tempfile
import unittest

import yaml


ROOT = Path(__file__).resolve().parents[1]


class SyncRetrineTests(unittest.TestCase):
    def setUp(self):
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.repo = Path(tmp.name)
        self.output = self.repo / ".git" / "outputs"
        self.git("init", "-b", "main")
        self.git("config", "user.name", "Test")
        self.git("config", "user.email", "test@example.invalid")
        self.git("config", "core.autocrlf", "false")
        self.write("README.md", "base")
        self.write("player", "base")
        self.write(".github/workflows/build-ipa.yml", "manual")
        self.commit()
        self.git("branch", "upstream")
        for path in ("README.md", "docs/spotifix.svg", ".github/workflows/build-ipa.yml",
                     "scripts/protect-ipa.py", "scripts/archive-requirements.txt", "scripts/test_workflows.py",
                     "scripts/sync-retrine.sh", "scripts/test_sync_retrine.py", "player"):
            self.write(path, "Spotifix")
        self.original = self.commit()
        self.git("switch", "upstream")

    def git(self, *args):
        return subprocess.check_output(["git", *args], cwd=self.repo, text=True, stderr=subprocess.PIPE).strip()

    def write(self, path, value):
        target = self.repo / path
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes((value + "\n").encode())

    def commit(self):
        self.git("add", ".")
        self.git("commit", "-m", "fixture")
        return self.git("rev-parse", "HEAD")

    def sync(self):
        self.git("switch", "main")
        self.git("fetch", ".", "upstream")
        self.output.write_bytes(b"")
        return subprocess.run(["bash", (ROOT / "scripts/sync-retrine.sh").as_posix()], cwd=self.repo,
                              env={**os.environ, "GITHUB_OUTPUT": self.output.as_posix()},
                              text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT)

    def test_merge_keeps_fork_files_and_second_run_skips_build(self):
        self.write("README.md", "Retrine")
        self.write(".github/workflows/build-ipa.yml", "changed")
        self.write(".github/workflows/other.yml", "new")
        self.write("upstream-feature", "new")
        upstream = self.commit()
        result = self.sync()
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertEqual(self.git("show", "-s", "--format=%P"), f"{self.original} {upstream}")
        self.assertEqual(self.git("diff", "--name-only", self.original), "upstream-feature")
        self.assertEqual(self.output.read_text().strip(), "sha=" + self.git("rev-parse", "HEAD"))
        result = self.sync()
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertEqual(self.output.read_text(), "")

    def test_app_conflict_does_not_publish(self):
        self.write("player", "Retrine")
        self.commit()
        result = self.sync()
        self.assertNotEqual(result.returncode, 0)
        self.assertIn("player", result.stdout)
        self.assertEqual(self.git("rev-parse", "HEAD"), self.original)
        self.assertEqual(self.git("status", "--porcelain"), "")
        self.assertEqual(self.output.read_text(), "")

    def test_schedule_and_build_are_scoped_to_test_fork(self):
        workflow = yaml.safe_load((ROOT / ".github/workflows/sync-retrine.yml").read_text(encoding="utf-8"))
        self.assertEqual(set(workflow[True]), {"schedule", "workflow_dispatch"})
        job = workflow["jobs"]["sync"]
        self.assertIn("github.repository_id == '1505971848'", job["if"])
        self.assertIn("vars.SPOTIFIX_AUTO_BUILD == 'true'", job["if"])
        publish = job["steps"][-1]
        self.assertEqual(publish["if"], "steps.merge.outputs.sha != ''")
        self.assertIn('gh workflow run build-ipa.yml --ref main -f sha="$MERGE_SHA"', publish["run"])


if __name__ == "__main__":
    unittest.main()
