from datetime import datetime, timedelta, timezone
import json
import os
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory
import unittest
from unittest.mock import patch
from zipfile import ZipFile

import yaml


GITHUB = Path(__file__).resolve().parents[1] / ".github"
WORKFLOWS = GITHUB / "workflows"


class IPABuildTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.workflow = yaml.safe_load((WORKFLOWS / "build-ipa.yml").read_text(encoding="utf-8"))
        cls.jobs = cls.workflow["jobs"]
        cls.steps = cls.jobs["build"]["steps"]

    def test_opted_in_main_build_queues_mac_and_watchdog_together(self):
        self.assertEqual(set(self.workflow[True]), {"workflow_dispatch", "push"})
        self.assertEqual(self.workflow[True]["push"]["branches"], ["main"])
        self.assertEqual(set(self.jobs), {"build", "runner-watchdog"})
        for job in self.jobs.values():
            self.assertNotIn("needs", job)
            self.assertIn("vars.SPOTIFIX_AUTO_BUILD == 'true'", job["if"])
        self.assertIn("macos-latest", self.jobs["build"]["runs-on"])
        self.assertIn("(inputs.runner_hops || 0) < 5", self.jobs["runner-watchdog"]["if"])
        self.assertEqual(sum("scripts/download-ipa.py" in s.get("run", "") for s in self.steps), 1)
        validate = next(i for i, s in enumerate(self.steps) if s.get("id") == "spotify")
        setup = next(i for i, s in enumerate(self.steps) if s.get("uses") == "./.github/actions/setup-theos")
        self.assertLess(validate, setup)

    def test_standalone_player_checks_run_before_the_download(self):
        download = next(i for i, step in enumerate(self.steps) if "scripts/download-ipa.py" in step.get("run", ""))
        for name in ("Player styles", "Player lyric line", "Settings search", "Appearance rows"):
            position, = [i for i, step in enumerate(self.steps) if f'"{name}"' in step.get("run", "")]
            self.assertLess(position, download)
            self.assertIn("vars.SPOTIFIX_AUTO_BUILD == 'true'", self.steps[position]["if"])

    def test_missing_input_still_checks_code_and_stops_packaging(self):
        source = next(s for s in self.steps if s.get("id") == "source")
        self.assertNotIn("continue-on-error", source)
        setup = next(s for s in self.steps if s.get("id") == "theos")
        self.assertIn("steps.source.outcome == 'failure'", setup["if"])
        standalone = next(s for s in self.steps if "gmake -C tweak" in s.get("run", ""))
        self.assertIn("steps.source.outcome == 'failure'", standalone["if"])
        self.assertIn("steps.theos.outcome == 'success'", standalone["if"])
        for name in ("Build IPA", "Protect test build", "Upload protected download"):
            step = next(s for s in self.steps if s.get("name") == name)
            self.assertNotRegex(step.get("if", ""), r"(?:always|failure|cancelled)\(")

    def test_all_packages_use_the_same_settings_across_runner_changes(self):
        workflow = (WORKFLOWS / "build-ipa.yml").read_text(encoding="utf-8")
        self.assertNotIn("SG_PERSONAL", workflow)
        self.assertNotIn("wireguard", workflow.lower())
        self.assertNotIn("actions/setup-go@", workflow)
        build = next(s for s in self.steps if s.get("name") == "Build IPA")
        self.assertIn("github.event_name == 'push' || inputs.enable_pixie", build["env"]["PIXIE"])
        self.assertTrue(any("verify_package(archive, app)" in s.get("run", "") for s in self.steps))

    def test_manual_upload_and_retry_package_only_spotifix(self):
        action = GITHUB / "actions/publish-ipa/action.yml"
        steps = yaml.safe_load(action.read_text(encoding="utf-8"))["runs"]["steps"]
        prepare = steps[0]
        self.assertNotIn("if", prepare)
        self.assertEqual(prepare["env"]["REMOVE_PLUGINS"], "${{ inputs.remove_plugins }}")
        upload, retry = [s for s in steps if s.get("uses", "").startswith("actions/upload-artifact@")]
        for step in (upload, retry):
            self.assertEqual(step["with"]["name"], "Spotifix.ipa")
            self.assertEqual(step["with"]["path"], "out/Spotifix.ipa")
            self.assertEqual(step["with"]["if-no-files-found"], "error")
        filebin = next(s for s in steps if "BIN" in s.get("env", {}))
        self.assertEqual(filebin["env"]["BIN"], "spotifix-${{ github.run_id }}")
        self.assertIn("@out/Spotifix.ipa", filebin["run"])
        self.assertIn("https://filebin.net/$BIN/Spotifix.ipa", filebin["run"])

        script = 'python3() { "$PYTHON" "$@"; }\n' + prepare["run"]
        for remove, extensions, count in [(False, True, 1), (True, False, 1), (True, True, 1),
                                          (False, False, 0), (False, False, 2)]:
            with self.subTest(remove=remove, extensions=extensions, count=count), TemporaryDirectory() as tmp:
                out = Path(tmp) / "out"
                out.mkdir()
                for index in range(count):
                    source = out / f"Spotifix-1.2.{index}-pixie-spotify-9.2.10.ipa"
                    with ZipFile(source, "w") as ipa:
                        ipa.writestr("Payload/Spotify.app/Info.plist", b"test")
                        if extensions:
                            ipa.writestr("Payload/Spotify.app/PlugIns/Widget.appex/Info.plist", b"test")
                    original = source.read_bytes()
                env = dict(os.environ, PYTHON=Path(sys.executable).as_posix(), REMOVE_PLUGINS=str(remove).lower())
                result = subprocess.run(["bash", "-ec", script], cwd=tmp, capture_output=True, env=env)
                target = Path(tmp) / upload["with"]["path"]
                if count != 1 or (remove and extensions):
                    self.assertNotEqual(result.returncode, 0)
                    self.assertFalse(target.exists())
                else:
                    self.assertEqual(result.returncode, 0, result.stderr)
                    self.assertEqual(list(out.glob("*.ipa")), [target])
                    self.assertEqual(target.read_bytes(), original)

    def test_test_build_never_publishes_a_raw_ipa(self):
        upload, = [s for s in self.steps if s.get("uses", "").startswith("actions/upload-artifact@")]
        self.assertEqual(upload["with"]["path"], "out/Spotifix.zip")
        self.assertIs(upload["with"]["archive"], False)
        self.assertEqual(upload["with"]["if-no-files-found"], "error")
        protect = next(s for s in self.steps if "scripts/protect-ipa.py" in s.get("run", ""))
        self.assertLess(self.steps.index(protect), self.steps.index(upload))
        self.assertEqual(protect["if"], upload["if"])
        self.assertNotIn("continue-on-error", protect)
        self.assertNotIn("continue-on-error", upload)
        manual = next(s for s in self.steps if s.get("uses") == "./.github/actions/publish-ipa")
        self.assertIn("github.event_name == 'workflow_dispatch'", manual["if"])
        self.assertIn("vars.SPOTIFIX_AUTO_BUILD != 'true'", manual["if"])
        self.assertIn("inputs.ipa_url != ''", manual["if"])
        self.assertNotIn("secrets.", str(self.jobs["runner-watchdog"]))

    def test_clover_reuse_requires_matching_sources_and_tools(self):
        restore = next(s for s in self.steps if s.get("id") == "clover")
        save = next(s for s in self.steps if s.get("uses", "").startswith("actions/cache/save@"))
        self.assertNotIn("restore-keys", restore["with"])
        for component in ("runner.arch", "steps.sdk.outputs.toolchain", "hashFiles('vendor/clover-wgsl/**')"):
            self.assertIn(component, restore["with"]["key"])
        self.assertEqual(restore["with"]["path"], "vendor/clover-wgsl/build/ios/libclover_wgsl.a")
        self.assertEqual(save["with"]["path"], restore["with"]["path"])
        self.assertIn("steps.clover.outputs.cache-primary-key", save["with"]["key"])
        compile_step = next(s for s in self.steps if "vendor/clover-wgsl/build-ios.sh" in s.get("run", ""))
        self.assertIn("steps.archive.outputs.ready != 'true'", compile_step["if"])
        build = next(s for s in self.steps if s.get("name") == "Build IPA")
        self.assertLess(self.steps.index(compile_step), self.steps.index(save))
        self.assertLess(self.steps.index(save), self.steps.index(build))
        self.assertEqual(build["env"]["SG_CLOVER_PREBUILT"], "1")

    def test_missing_empty_or_invalid_archive_falls_back_to_build(self):
        check = next(s for s in self.steps if s.get("id") == "archive")
        self.assertIn("steps.clover.outputs.cache-hit == 'true'", check["if"])
        for contents in (None, b"", b"broken", b"ok"):
            with self.subTest(contents=contents), TemporaryDirectory() as tmp:
                library = Path(tmp) / "vendor/clover-wgsl/build/ios/libclover_wgsl.a"
                library.parent.mkdir(parents=True)
                if contents is not None:
                    library.write_bytes(contents)
                script = 'xcrun() { [[ "$1 $2" == "ar -t" && "$(cat "$3")" == ok ]] && echo member.o; }\n'
                subprocess.run(["bash", "-ec", script + check["run"]], cwd=tmp, check=True,
                               capture_output=True, env=dict(os.environ, GITHUB_OUTPUT="output", RUNNER_TEMP="."))
                output = Path(tmp) / "output"
                self.assertEqual(output.read_text().strip() if output.exists() else "",
                                 "ready=true" if contents == b"ok" else "")


class WorkflowTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.release = yaml.safe_load((WORKFLOWS / "release.yml").read_text(encoding="utf-8"))
        cls.jobs = cls.release["jobs"]
        cls.watch = cls.jobs["runner-watchdog"]["steps"][0]

    def test_pull_request_diff_and_fallback_cover_weekly_checks(self):
        workflow = yaml.safe_load((WORKFLOWS / "harness.yml").read_text())
        step = next(step for step in workflow["jobs"]["plan"]["steps"] if step.get("id") == "plan")
        for success in (True, False):
            with self.subTest(success=success), TemporaryDirectory() as tmp:
                script = 'git() { ' + ("return 0" if success else "return 1") + '; }\npython3() { echo "$*"; }\n'
                result = subprocess.run(["bash", "-ec", script + step["run"]], capture_output=True, text=True,
                                        env={"GITHUB_OUTPUT": "output", "BASE_REF": "main", "SHA": "head", "TMPDIR": tmp})
                self.assertEqual(result.returncode, 0, result.stderr)
                if success:
                    self.assertRegex(result.stdout, r"^scripts/harness-plan.py plan --changed-from \S+ --github-output output\n$")
                else:
                    self.assertEqual(result.stdout.strip(), "scripts/harness-plan.py plan --all --tier weekly --github-output output")

    def test_release_runner_selection(self):
        inputs = self.release[True]["workflow_dispatch"]["inputs"]  # PyYAML reads "on" as True.
        self.assertEqual(inputs["runner"]["type"], "choice")
        self.assertEqual(inputs["runner"]["options"], ["macos-latest", "macos-26-intel"])
        self.assertEqual(inputs["runner"]["default"], "macos-latest")
        self.assertEqual(inputs["runner_hops"]["type"], "number")
        self.assertEqual(inputs["runner_hops"]["default"], 0)
        for runner in (self.jobs["prebuilt-kit"]["runs-on"], self.watch["env"]["CURRENT_RUNNER"]):
            self.assertRegex(runner, r"inputs\.runner\s*\|\|\s*'macos-latest'")

    def test_release_kit_can_resolve_actions_from_pre_clover_tags(self):
        steps = self.jobs["prebuilt-kit"]["steps"]
        available = {"./.github/actions/setup-theos"}
        for step in steps:
            action = step.get("uses", "")
            if action.startswith("./"):
                self.assertIn(action, available, "local actions resolve before step conditions")
            if "rustup" in step.get("run", "") or "CLOVER_CARGO_HOME" in step.get("with", {}).get("path", ""):
                self.assertEqual(step.get("if"), "hashFiles('vendor/clover-wgsl/Cargo.lock') != ''")

    def test_release_limits_write_access_by_job(self):
        self.assertEqual(self.release["permissions"], {})
        self.assertEqual(self.jobs["certify-release"]["permissions"], {})
        self.assertEqual(self.jobs["runner-watchdog"]["permissions"], {"actions": "write"})
        self.assertEqual(self.jobs["prebuilt-kit"]["permissions"], {"contents": "read"})
        self.assertEqual(self.jobs["attach-kit"]["permissions"], {"contents": "write"})
        self.assertEqual(self.jobs["release-please"]["permissions"], {"contents": "write", "pull-requests": "write"})

    def test_certification_dispatches_only_a_new_public_release_sha(self):
        job = self.jobs["certify-release"]
        self.assertEqual(job["needs"], "release-please")
        self.assertIn("github.repository == 'oneulddu/Retrine' && !inputs.kit_tag && needs.release-please.outputs.tag",
                      job["if"])
        outputs = self.jobs["release-please"]["outputs"]
        self.assertIn("steps.release.outputs.release_created == 'true' && steps.release.outputs.tag_name", outputs["tag"])
        self.assertEqual(outputs["sha"], "${{ steps.release.outputs.sha }}")
        step, = job["steps"]
        self.assertEqual(step["env"], {"GH_TOKEN": "${{ secrets.RETRINE_CI_DISPATCH_TOKEN }}",
                                       "SHA": "${{ needs.release-please.outputs.sha }}"})
        sha = "0123456789abcdef" * 2 + "01234567"
        for token, commit, status, expected in [
            ("", sha, 0, "::warning::"),
            ("set", "", 1, "::error::"),
            ("set", sha, 0, "workflow run check.yml --repo oneulddu/Retrine-CI --ref main -f sha=" + sha),
        ]:
            with self.subTest(commit=commit, status=status):
                result = subprocess.run(["bash", "-ec", 'gh() { echo "$*"; }\n' + step["run"]],
                                        env={"GH_TOKEN": token, "SHA": commit}, capture_output=True, text=True)
                self.assertEqual(result.returncode, status, result.stderr)
                self.assertTrue(result.stdout.strip().startswith(expected), result.stdout)
                self.assertEqual(len(result.stdout.splitlines()), 1)

    def test_release_kit_hops_do_not_queue_behind_release_please(self):
        concurrency = self.release["concurrency"]
        self.assertIs(concurrency["cancel-in-progress"], False)
        self.assertRegex(concurrency["group"], r"inputs\.kit_tag\s*&&.*github\.run_id.*\|\|\s*'release-main'")

    def test_release_serializes_successful_uploads_by_resolved_tag(self):
        attach = self.jobs["attach-kit"]
        self.assertCountEqual(attach["needs"], ["release-please", "prebuilt-kit"])
        self.assertRegex(attach["if"], r"needs\.prebuilt-kit\.result\s*==\s*'success'")
        self.assertIs(attach["concurrency"]["cancel-in-progress"], False)
        group = attach["concurrency"]["group"]
        self.assertRegex(group, r"needs\.release-please\.outputs\.tag\s*\|\|\s*inputs\.kit_tag")
        self.assertNotIn("github.run_id", group)

    def test_release_watchdog_only_watches_eligible_kits_before_last_hop(self):
        watchdog = self.jobs["runner-watchdog"]
        self.assertEqual(watchdog["needs"], "release-please")
        self.assertEqual(watchdog["runs-on"], "ubuntu-latest")
        self.assertIn("!cancelled()", watchdog["if"])
        self.assertRegex(watchdog["if"], r"github\.repository\s*==\s*'oneulddu/Retrine'")
        self.assertRegex(watchdog["if"], r"inputs\.runner_hops\s*<\s*5\b")
        for tag in (watchdog["if"], self.watch["env"]["TAG"]):
            self.assertRegex(tag, r"needs\.release-please\.outputs\.tag\s*\|\|\s*inputs\.kit_tag")
        self.assertRegex(self.watch["env"]["HOPS"], r"inputs\.runner_hops\s*\|\|\s*0\b")

    def run_watchdog(self, runner, hops, status):
        env = dict(self.watch["env"], CURRENT_RUNNER=runner, HOPS=hops, TAG="v1.0.2-beta.4",
                   GITHUB_REF_NAME="main", GITHUB_RUN_ID="101", GH_REPO="owner/repo")
        created = datetime(2026, 1, 1, tzinfo=timezone.utc)
        elapsed = 0
        dispatches = []

        class Clock(datetime):
            @classmethod
            def now(cls, tz):
                return (created + timedelta(seconds=elapsed)).astimezone(tz)

        def advance(seconds):
            nonlocal elapsed
            self.assertGreater(seconds, 0)
            elapsed += seconds
            self.assertLessEqual(elapsed, 60)

        def api(command, **kwargs):
            if command[2] == "repos/owner/repo/actions/runs/101/jobs":
                return json.dumps({"jobs": [{"name": "prebuilt-kit", "status": status(elapsed, bool(dispatches)),
                                             "created_at": created.isoformat()}]})
            self.assertEqual(command[2], "repos/owner/repo/actions/workflows/release.yml/dispatches")
            dispatches.append((elapsed, json.loads(kwargs["input"])))
            return '{"workflow_run_id": 102}'

        with patch.dict(os.environ, env), patch("subprocess.check_output", api), \
                patch("subprocess.run") as run, patch("builtins.print"), \
                patch("datetime.datetime", Clock), patch("time.sleep", advance), \
                patch("time.monotonic", lambda: elapsed):
            try:
                exec(self.watch["run"], {})
            except SystemExit as exit:
                if exit.code != 0:
                    raise
        return elapsed, dispatches, [call.args[0] for call in run.call_args_list]

    def test_release_watchdog_leaves_a_build_started_before_deadline_alone(self):
        elapsed, dispatches, cancellations = self.run_watchdog(
            "macos-latest", "0", lambda seconds, dispatched: "in_progress" if seconds >= 20 else "queued")
        self.assertGreaterEqual(elapsed, 20)
        self.assertLess(elapsed, 60)
        self.assertEqual(dispatches, [])
        self.assertEqual(cancellations, [])

    def test_release_watchdog_rejects_fractional_hops_before_polling(self):
        with self.assertRaisesRegex(SystemExit, "runner_hops"):
            self.run_watchdog("macos-latest", "1.5", lambda *_: self.fail("polled before validating hops"))

    def test_release_watchdog_keeps_the_run_that_acquired_a_runner(self):
        for runner, hops, alternate, next_hops, status, cancel in (
            ("macos-latest", "0.0", "macos-26-intel", "1", "queued", "101"),
            ("macos-26-intel", "3", "macos-latest", "4", "in_progress", "102"),
        ):
            with self.subTest(runner=runner):
                _, dispatches, cancellations = self.run_watchdog(
                    runner, hops, lambda seconds, dispatched: status if dispatched else "queued")
                self.assertEqual(dispatches, [(60, {
                    "ref": "main", "return_run_details": True,
                    "inputs": {"kit_tag": "v1.0.2-beta.4", "runner": alternate, "runner_hops": next_hops},
                })])
                self.assertEqual(cancellations, [["gh", "run", "cancel", cancel]])

    def test_build_and_release_pin_external_actions(self):
        for name in ("build-ipa.yml", "release.yml"):
            with self.subTest(workflow=name):
                workflow = yaml.safe_load((WORKFLOWS / name).read_text(encoding="utf-8"))
                self.assertTrue(workflow["jobs"])
                for job_id, job in workflow["jobs"].items():
                    for action in [job, *job.get("steps", [])]:
                        uses = action.get("uses")
                        if uses and not uses.startswith("./"):
                            self.assertRegex(uses, r"^[^@]+@[0-9a-f]{40}$", job_id)

    def test_local_actions_pin_external_actions(self):
        for path in sorted(GITHUB.glob("actions/*/action.yml")):
            with self.subTest(action=path.parent.name):
                for step in yaml.safe_load(path.read_text(encoding="utf-8"))["runs"]["steps"]:
                    uses = step.get("uses")
                    if uses and not uses.startswith("./"):
                        self.assertRegex(uses, r"^[^@]+@[0-9a-f]{40}$")
