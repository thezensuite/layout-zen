"""Offline tests for the standalone LayoutZen GitHub release path."""
import copy
import os
from pathlib import Path
import re
import subprocess
import sys
import tempfile
import unittest
from unittest.mock import patch
import xml.etree.ElementTree as ET

sys.path.insert(0, str(Path(__file__).resolve().parents[1] / "ci"))
import apple
import delivery as d
import reuse

r = d.r


class DeliveryTests(unittest.TestCase):
    def setUp(self):
        self.sha = "a" * 40
        self.old = "b" * 40
        self.p = r.info(r.ROOT)
        self.version = self.p[r.VERSION]
        major, minor, patch_number = self.version.split(".")
        self.previous = f"v{major}.{minor}.{int(patch_number) - 1}"
        self.tag = "v" + self.version
        self.latest = dict(tag_name=self.previous, draft=False, prerelease=False, id=7,
                           target_commitish=self.old)
        self.env = dict(GITHUB_SHA=self.sha, ZEN_EXPECTED_SHA=self.sha,
                        GITHUB_EVENT_NAME="workflow_dispatch", GITHUB_REPOSITORY=r.REPO,
                        GITHUB_REPOSITORY_ID=str(d.REPO_ID), GITHUB_REF="refs/heads/main",
                        GITHUB_REF_PROTECTED="true", RUNNER_ENVIRONMENT="github-hosted",
                        GITHUB_WORKFLOW_REF=f"{r.REPO}/{d.WORKFLOW}@refs/heads/main",
                        ZEN_PREVIOUS=self.previous, ZEN_OPERATION="rehearse", ZEN_REHEARSAL="")
        self.branch = dict(protected=True, commit=dict(sha=self.sha))
        self.api = {
            "branches/main": self.branch, "releases/latest": self.latest,
            "commits/" + self.previous: dict(sha=self.old),
            "git/matching-refs/tags/" + self.tag: [], "releases?per_page=100": [self.latest]
        }
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.folder = Path(temp.name)
        for obj in (patch.dict(os.environ, self.env, clear=True),
                    patch.object(r, "git", return_value=self.sha),
                    patch.object(r, "api", side_effect=lambda x: self.api[x])):
            obj.start()
            self.addCleanup(obj.stop)

    def test_patch_and_reviewed_notes(self):
        self.assertEqual(d.metadata(self.previous), self.p)
        self.assertTrue(d.notes(self.p).startswith("Developer ID signed and notarized.\n\n"))
        self.assertEqual(d.current("rehearse")[0], self.sha)
        for wrong in ("", "v0.0.0", "v1.0.0", "v0.1", "v0.1.2-test"):
            with self.subTest(tag=wrong), self.assertRaises(ValueError):
                d.metadata(wrong)

    def test_auto_patch_uses_original_build_and_public_key(self):
        patch = d.metadata(self.tag)
        self.assertEqual(patch[r.VERSION], r.next_version(self.version, "patch"))
        self.assertEqual(int(patch[r.BUILD]), int(self.p[r.BUILD]) + 1)
        self.assertEqual(patch["SUPublicEDKey"], self.p["SUPublicEDKey"])
        self.assertIn("v" + patch[r.VERSION] + ".zip", d.notes(patch))
        self.assertEqual(self.p, r.info(r.ROOT))

    def test_gate_before_signing(self):
        apple.authorize(self.env)
        for key in ("GITHUB_REF", "GITHUB_SHA", "GITHUB_WORKFLOW_REF", "GITHUB_REPOSITORY",
                    "GITHUB_REPOSITORY_ID", "GITHUB_REF_PROTECTED", "GITHUB_EVENT_NAME",
                    "ZEN_OPERATION", "ZEN_EXPECTED_SHA"):
            with self.subTest(key=key), patch.dict(os.environ, {key: "wrong"}):
                with self.assertRaises(ValueError):
                    d.guard("rehearse")
                with self.assertRaises(ValueError):
                    apple.authorize(os.environ)
        for key in ("RUNNER_ENVIRONMENT", "GH_TOKEN", "GITHUB_TOKEN", "SPARKLE_PRIVATE_KEY"):
            with self.subTest(key=key), self.assertRaises(ValueError):
                apple.authorize({**self.env, key: "wrong"})
        with self.assertRaises(ValueError):
            apple.credentials({"APPLE_TEAM_ID": "unexpected"}, "must-not-run")

    def test_stop_on_moved_tag_branch_or_draft(self):
        for route, changed in [
            ("branches/main", dict(protected=False, commit=dict(sha=self.sha))),
            ("branches/main", dict(protected=True, commit=dict(sha=self.old))),
            ("commits/" + self.previous, dict(sha=self.sha)),
            ("releases/latest", dict(self.latest, tag_name="v9.9.9")),
            ("releases/latest", dict(self.latest, draft=True)),
            ("releases?per_page=100", [dict(self.latest, draft=True)]),
            ("git/matching-refs/tags/" + self.tag, [{"ref": self.tag}]),
        ]:
            with self.subTest(route=route), patch.dict(self.api, {route: changed}), self.assertRaises(ValueError):
                d.current("rehearse")

    def history(self, digest):
        path = "actions/runs/812"
        self.run_info = dict(event="workflow_dispatch", path=d.WORKFLOW, head_sha=self.sha, head_branch="main",
                             head_repository=dict(id=d.REPO_ID, full_name=r.REPO), conclusion="success", run_attempt=2)
        self.job = dict(name="sign", conclusion="success")
        self.asset = dict(id=81, name="verified-2-" + digest, expired=False)
        self.api[path] = self.run_info
        self.api[path + "/attempts/2/jobs?per_page=100"] = dict(jobs=[self.job])
        self.api[path + "/artifacts?per_page=100"] = dict(artifacts=[self.asset])

    def test_only_the_current_signing_attempt_is_promotable(self):
        digest = "1" * 64
        self.history(digest)
        self.assertEqual(d.signed_artifact(self.sha, "812"), (81, digest))
        for obj, changed in [
            (self.run_info, dict(event="pull_request")), (self.run_info, dict(head_branch="other")),
            (self.run_info, dict(path="other.yml")), (self.run_info, dict(head_sha=self.old)),
            (self.run_info, dict(head_repository=dict(id=0, full_name=r.REPO))),
            (self.run_info, dict(conclusion="failure")), (self.job, dict(conclusion="skipped")),
            (self.asset, dict(name="verified-1-" + digest)), (self.asset, dict(expired=True)),
            (self.asset, dict(name="verified-2-wrong")),
        ]:
            with self.subTest(changed=changed), patch.dict(obj, changed), self.assertRaises(ValueError):
                d.signed_artifact(self.sha, "812")
        self.api["actions/runs/812/artifacts?per_page=100"]["artifacts"].append(self.asset.copy())
        with self.assertRaises(ValueError):
            d.signed_artifact(self.sha, "812")
        for invalid in ("", "-1", "0", "abc"):
            with self.assertRaises(ValueError):
                d.signed_artifact(self.sha, invalid)

    def test_predecessor_architecture_is_independent_of_candidate(self):
        for version, suffix in [("0.1.3", "-arm64"), ("0.1.4", "")]:
            previous = dict(tag_name="v" + version, assets=[])
            with tempfile.TemporaryDirectory() as tmp, patch.object(d, "current", return_value=(
                    self.sha, self.p, previous)), patch.object(r, "run"), patch.object(
                    r, "digest", return_value="a" * 64), patch.object(r, "verify") as verify:
                name = f"LayoutZen-{version}{suffix}.dmg"
                for asset in [name, name + ".sha256", "appcast.xml"]:
                    previous["assets"].append(dict(name=asset, state="uploaded", digest="sha256:" + "a" * 64,
                        browser_download_url=f"{r.BASE}/releases/download/v{version}/{asset}"))
                d.prior_release(Path(tmp))
                self.assertEqual(verify.call_args.kwargs["universal"], not suffix)
                self.assertEqual(r.files(version)[0], f"LayoutZen-{version}.dmg")

    def files(self):
        name, sha, feed = r.files(self.version)
        disk = self.folder / name
        disk.write_bytes(b"sample")
        (self.folder / sha).write_text(f"{r.digest(disk)}  {name}\n")
        xml = ET.Element("rss")
        channel = ET.SubElement(xml, "channel")
        ET.SubElement(channel, r.SPARKLE + "bundleIdentifier").text = self.p["CFBundleIdentifier"]
        item = ET.SubElement(channel, "item")
        for field, value in [
            ("version", self.p[r.BUILD]), ("shortVersionString", self.version),
            ("minimumSystemVersion", self.p["LSMinimumSystemVersion"])
        ]:
            ET.SubElement(item, r.SPARKLE + field).text = value
        ET.SubElement(item, "enclosure", attrib={r.SPARKLE + "edSignature": "fixture", "length": "6",
                      "url": f"{r.BASE}/releases/download/{self.tag}/{name}"})
        ET.ElementTree(xml).write(self.folder / feed)
        return d.verify_set(self.folder, self.p)

    def test_reject_extra_files_modified_image_and_symlinks(self):
        self.files()
        extra = self.folder / "notes.txt"
        extra.touch()
        with self.assertRaises(ValueError):
            d.verify_set(self.folder, self.p)
        extra.unlink()
        disk = self.folder / r.files(self.version)[0]
        disk.write_bytes(b"edited")
        with self.assertRaises(ValueError):
            d.verify_set(self.folder, self.p)
        disk.unlink()
        disk.symlink_to(self.folder / "appcast.xml")
        with self.assertRaises(ValueError):
            d.verify_set(self.folder, self.p)

    def prepare_publication(self):
        files = self.files()
        digest = d.manifest(files)
        self.history(digest)
        os.environ.update(ZEN_OPERATION="publish", ZEN_REHEARSAL="812", SIGNED_DIGEST=digest)
        self.draft = dict(tag_name=self.tag, target_commitish=self.sha, id=8, draft=True, prerelease=False,
                          body=d.notes(self.p),
                          assets=[dict(name=n, state="uploaded", digest=h) for n, h in files.items()])
        self.final = dict(self.draft, draft=False)
        self.api["releases/8"] = copy.deepcopy(self.draft)
        self.api["commits/" + self.tag] = dict(sha=self.sha)

    def test_reject_modified_candidate_before_creating_draft(self):
        self.prepare_publication()
        os.environ["SIGNED_DIGEST"] = "f" * 64
        with patch.object(r, "gh") as create, self.assertRaises(ValueError):
            d.publish(self.folder)
        create.assert_not_called()

    def test_recheck_draft_before_publishing(self):
        self.prepare_publication()
        self.api["releases/8"]["assets"][0]["digest"] = "wrong"
        with patch.object(r, "gh"), patch.object(r, "wait_for_draft", return_value=self.draft), \
                patch.object(r, "run") as edit, self.assertRaises(ValueError):
            d.publish(self.folder)
        edit.assert_not_called()

    def test_publish_only_the_same_verified_bytes(self):
        self.prepare_publication()
        files = d.verify_set(self.folder, self.p)
        plugin = self.folder / f"{r.APP}-{self.p[r.VERSION]}-plugin-v1-arm64.dylib"
        plugin.write_bytes(b"plugin")
        digest = d.manifest({**files, plugin.name: "sha256:" + r.digest(plugin)})
        self.history(digest)
        os.environ["SIGNED_DIGEST"] = digest

        def publish(*args):
            self.assertIn("draft=false", args)
            self.assertIn(f"repos/{r.REPO}/releases/8", args)
            self.api["releases/latest"] = self.final

        with patch("builtins.print"), patch.object(r, "gh") as create, \
                patch.object(r, "wait_for_draft", return_value=self.draft), \
                patch.object(r, "run", side_effect=publish) as edit:
            d.publish(self.folder)
        create.assert_called_once()
        self.assertNotIn(plugin, create.call_args.args)
        self.assertIn("--draft", create.call_args.args)
        self.assertIn(self.sha, create.call_args.args)
        edit.assert_called_once()

    def test_automatic_plugin_uses_only_two_clean_native_macs(self):
        workflow = (r.ROOT / ".github/workflows/plugin.yml").read_text()
        self.assertIn("types: [completed]", workflow)
        self.assertIn("ref: " + d.paired.SDK, workflow)
        for name in ("build", "sign"):
            job = workflow.split(f"\n  {name}:\n")[1].split("\n\n")[0]
            self.assertIn("if: github.event_name == 'workflow_dispatch'", job)
        verify = workflow.split("\n  verify:\n")[1].split("\n  resolve:\n")[0]
        self.assertIn("runner: [macos-15, macos-15-intel]", verify)
        self.assertIn("needs.plan.outputs.paired || needs.sign.outputs.artifact", verify)
        self.assertIn("python3 -B ci/plugin.py smoke", verify)
        self.assertNotIn("secrets.", verify)
        self.assertIn("needs.verify.result == 'success'", workflow)
        self.assertIn("needs.plan.outputs.artifact || needs.plan.outputs.paired || needs.sign.outputs.artifact", workflow)

    def test_no_pr_secrets_and_pinned_actions(self):
        workflow = (r.ROOT / d.WORKFLOW).read_text()
        self.assertIn("workflow_dispatch:", workflow)
        self.assertNotIn("pull_request", workflow)
        for action in re.findall(r"uses: (.+)", workflow):
            if not action.startswith("./"):
                self.assertRegex(action, r"@[a-f0-9]{40}$")
        before, rest = workflow.split("\n  sign:\n")
        sign, publish = rest.split("\n  publish:\n")
        self.assertNotIn("secrets.", before + publish)
        self.assertNotIn("contents: write", before + sign)
        self.assertIn("environment: release", sign)
        self.assertIn("environment: release", publish)
        self.assertIn("contents: write", publish)
        self.assertIn("ci/feed.sh check", sign)
        self.assertLess(sign.index("ci/feed.sh check"), sign.index("ci/apple.py"))
        self.assertLess(sign.index("ci/apple.py"), sign.index("ci/feed.sh sign"))
        self.assertNotIn("secrets.", (r.ROOT / ".github/workflows/build.yml").read_text())


class ReuseTests(unittest.TestCase):
    def setUp(self):
        self.sha, self.tree = "1" * 40, "2" * 40
        self.pr = dict(number=42, merged_at="today", merge_commit_sha=self.sha, base={"ref": "main"},
                       head={"repo": {"full_name": r.REPO}, "sha": "3" * 40})
        self.run_info = dict(id=37, event="pull_request", head_sha=self.pr["head"]["sha"],
                             head_repository=self.pr["head"]["repo"].copy(),
                             status="completed", conclusion="success", head_commit={"tree_id": self.tree})
        self.artifacts = [dict(name=f"settings-{label}-pr42-{self.tree}-{i+1}", expired=False)
                          for i, label in enumerate(sorted(reuse.RUNNERS))]

    def result(self):
        replies = [[self.pr], {"workflow_runs": [self.run_info]}, {"artifacts": self.artifacts}]
        with patch.object(r, "api", side_effect=replies):
            return reuse.verified_run(self.sha, self.tree)

    def test_reuse_only_the_merged_pull_request(self):
        self.assertEqual(self.result(), 37)
        for key, value in (("merged_at", None), ("merge_commit_sha", "0" * 40),
                           ("base", {"ref": "feature"}), ("head", {"repo": {"full_name": "fork/app"}})):
            with self.subTest(key=key), patch.dict(self.pr, {key: value}):
                self.assertIsNone(self.result())
        for key, value in (("event", "push"), ("status", "in_progress"), ("conclusion", "failure"),
                           ("head_sha", "0" * 40), ("head_commit", {"tree_id": "0" * 40}),
                           ("head_repository", {"full_name": "fork/app"})):
            with self.subTest(key=key), patch.dict(self.run_info, {key: value}):
                self.assertIsNone(self.result())

    def test_complete_platform_coverage_for_the_tested_tree(self):
        for item in self.artifacts:
            for field in ({"expired": True}, {"name": item["name"].replace("pr42", "pr41")},
                          {"name": item["name"].replace(self.tree, "0" * 40)}):
                with patch.dict(item, field):
                    self.assertIsNone(self.result())
        self.artifacts.pop()
        self.assertIsNone(self.result())

    def test_unavailable_or_incomplete_evidence_runs_all_checks(self):
        with tempfile.TemporaryDirectory() as directory:
            output = Path(directory) / "output"
            output.touch()
            with patch.dict(os.environ, GITHUB_OUTPUT=str(output)), \
                    patch.object(d, "guard", return_value=self.sha), patch.object(r, "git", return_value=self.tree), \
                    patch.object(r, "api", side_effect=[[], [{}], subprocess.CalledProcessError(1, "gh")]):
                for _ in range(3):
                    reuse.main()
                self.assertEqual(output.read_text(), "")
                with patch.object(reuse, "verified_run", return_value=37):
                    reuse.main()
                self.assertEqual(output.read_text(), "verified=true\n")

    def test_signing_after_skipped_matrix_still_requires_a_successful_build(self):
        release = (r.ROOT / d.WORKFLOW).read_text()
        sign = release.split("\n  sign:\n")[1].split("\n  publish:\n")[0]
        self.assertIn("needs: prepare", sign)
        condition = sign.split("if: >-")[1].split("environment:")[0].strip()
        self.assertEqual(condition, "!cancelled() && inputs.operation == 'rehearse' && needs.prepare.result == 'success'")
        self.assertIn("needs.prepare.outputs.artifact", sign)
        self.assertIn("needs.prepare.outputs.digest", sign)

    def test_reuse_is_limited_to_successful_rehearsal_plans(self):
        build = (r.ROOT / ".github/workflows/build.yml").read_text()
        release = (r.ROOT / d.WORKFLOW).read_text()
        self.assertEqual(set(re.findall(r"runner: ([\w-]+), major:", build)), reuse.RUNNERS)
        self.assertIn("steps.source.outputs.tree", build)
        self.assertIn("needs.reuse.outputs.verified != 'true'", release)
        self.assertIn("needs.reuse.result == 'success' && needs.reuse.outputs.verified == 'true'", release)
        self.assertIn("needs.plan.result == 'success'", release)


if __name__ == "__main__":
    unittest.main()
