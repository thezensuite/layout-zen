"""Exercise the release path without using a real key, display or GitHub account."""

import hashlib
import base64
import json
from pathlib import Path
import plistlib
import sys
import tempfile
import unittest
from unittest.mock import patch
import xml.etree.ElementTree as ET

sys.path.insert(0, str(Path(__file__).resolve().parents[1]))
import release as r


class ReleaseTests(unittest.TestCase):
    def setUp(self):
        silence = patch("builtins.print")
        silence.start()
        self.addCleanup(silence.stop)
        tmp = tempfile.TemporaryDirectory()
        self.addCleanup(tmp.cleanup)
        self.root = Path(tmp.name)
        for name in r.METADATA:
            (self.root / name).write_bytes((r.ROOT / name).read_bytes())
        info = self.root / "Info.plist"
        meta = plistlib.loads(info.read_bytes())
        meta["SUPublicEDKey"] = base64.b64encode(bytes(range(32))).decode()
        info.write_bytes(plistlib.dumps(meta))
        (self.root / "ZenApp.json").write_text(json.dumps({"symbol": "focus", "capabilities": ["updates"]}))
        if meta[r.VERSION] == "0.0.0":
            r.bump(self.root, "0.1.0")
        self.original = r.info(self.root)
        self.version = r.next_version(self.original[r.VERSION], "patch")
        self.tag = "v" + self.version
        self.out = self.root / "dist/releases/candidate"
        self.out.mkdir(parents=True)

    def test_update_identity(self):
        spec = json.loads((r.ROOT / "ZenApp.json").read_text())
        live = r.info(r.ROOT)
        self.assertIn("updates", spec["capabilities"])
        self.assertEqual(live["CFBundleIdentifier"], "com.thezensuite.LayoutZen")
        self.assertNotEqual(live["SUPublicEDKey"], self.original["SUPublicEDKey"])
        self.assertEqual(spec["repository"], r.REPO)
        self.assertEqual(spec["bundleID"], self.original["CFBundleIdentifier"])
        self.assertEqual(self.original["SUFeedURL"], r.BASE + "/releases/latest/download/appcast.xml")
        self.assertIn(r.BASE + "/releases/download/v$version", (r.ROOT / "sign-release.sh").read_text())

    def test_reject_disabled_updates_and_weakened_verification(self):
        plist = self.root / "Info.plist"
        for field, bad in [
            ("CFBundleIdentifier", "com.example.Other"), ("SUEnableAutomaticChecks", False),
            ("SUAutomaticallyUpdate", False), ("SUScheduledCheckInterval", 0),
            ("SUEnableSystemProfiling", True), ("SURequireSignedFeed", False),
            ("SURequireFeedBundleIdentifier", False), ("SUVerifyUpdateBeforeExtraction", False),
        ]:
            with self.subTest(field=field), self.assertRaises(ValueError):
                plist.write_bytes(plistlib.dumps({**self.original, field: bad}))
                r.info(self.root)

    def test_stable_versions_only(self):
        for request, expected in [("patch", "1.9.10"), ("minor", "1.10.0"),
                                  ("major", "2.0.0"), ("3.4.5", "3.4.5")]:
            self.assertEqual(r.next_version("1.9.9", request), expected)
        for invalid in ("", "v1.2.3", "1.9.9", "1.9.8", "2.0.0-rc", "2.01.0", "2.0.0/"):
            with self.subTest(request=invalid), self.assertRaises(ValueError):
                r.next_version("1.9.9", invalid)

    def test_metadata_and_links(self):
        original = self.original.copy()
        updated = r.bump(self.root, self.version)
        self.assertEqual(int(updated[r.BUILD]), int(original[r.BUILD]) + 1)
        self.assertEqual(updated[r.VERSION], self.version)
        self.assertEqual({k for k in updated if original[k] != updated[k]}, {r.BUILD, r.VERSION})
        self.assertEqual(plistlib.loads((self.root / "Info.plist").read_bytes()), updated)
        readme = (self.root / "README.md").read_text()
        for f in r.files(self.version)[:2]:
            self.assertIn(f"{r.BASE}/releases/download/{self.tag}/{f})", readme)
        self.assertNotIn(r.files(original[r.VERSION])[0], readme)

    def test_broken_download_link_leaves_both_files_unchanged(self):
        doc = self.root / "README.md"
        doc.write_text("Missing downloads")
        with self.assertRaises(ValueError):
            r.bump(self.root, self.version)
        self.assertEqual(r.info(self.root), self.original)
        self.assertEqual(doc.read_text(), "Missing downloads")

    def test_rehearsal_never_publishes(self):
        with patch.object(r, "ROOT", self.root), patch.object(r, "clean_head", return_value="abc"), patch.object(r, "run"), \
                patch.object(r, "build", return_value=self.out), patch.object(r, "publish") as publish, \
                patch.object(r, "bump") as bump, patch.object(r, "api") as api, \
                patch.object(sys, "argv", ["release.py", "patch"]):
            r.main()
            publish.assert_not_called()
            bump.assert_not_called()
            api.assert_not_called()

    def test_reject_unsafe_publication(self):
        with patch.object(r, "git", return_value="main"), self.assertRaises(ValueError):
            r.check_remote()
        with patch.object(r, "git", side_effect=["feature", "https://github.com/example/fork"]), \
                self.assertRaises(ValueError):
            r.check_remote()
        with patch.object(r, "git", return_value=" M README.md"), self.assertRaises(ValueError):
            r.clean_head()
        with patch.object(sys, "argv", ["release.py", "patch", "--publish"]), self.assertRaises(ValueError):
            r.main()

    def candidate(self):
        p = r.bump(self.root, self.version)
        dmg, checksum, xml = r.files(self.version)
        (self.out / dmg).write_bytes(b"test")
        (self.out / checksum).write_text(f"{hashlib.sha256(b'test').hexdigest()}  {dmg}\n")
        rss = ET.Element("rss")
        channel = ET.SubElement(rss, "channel")
        ET.SubElement(channel, r.SPARKLE + "bundleIdentifier").text = p["CFBundleIdentifier"]
        item = ET.SubElement(channel, "item")
        for field, key in [("version", r.BUILD), ("shortVersionString", r.VERSION),
                           ("minimumSystemVersion", "LSMinimumSystemVersion")]:
            ET.SubElement(item, r.SPARKLE + field).text = p[key]
        if not r.UNIVERSAL:
            ET.SubElement(item, r.SPARKLE + "hardwareRequirements").text = "arm64"
        ET.SubElement(item, "enclosure", {
            "url": f"{r.BASE}/releases/download/{self.tag}/{dmg}",
            "length": "4", r.SPARKLE + "edSignature": "fixture",
        })
        ET.ElementTree(rss).write(self.out / xml)
        (self.out / "notes.md").write_text("Test release\n")
        return dict(repository=r.REPO, version=self.version, branch="feature",
                    previous="v" + self.original[r.VERSION], commit="abc",
                    hashes={file.name: r.digest(file) for file in self.out.iterdir()})

    def test_reject_changed_dmg_and_wrong_feed(self):
        self.candidate()
        p = r.info(self.root)
        r.verify(self.out, p)
        dmg, _, feed = r.files(self.version)
        xml = (self.out / feed).read_text()
        for bad in (xml.replace(r.BASE, "https://example.org"), xml.replace('length="4"', 'length="8"'),
                    xml.replace("edSignature", "wrong"), xml.replace("shortVersionString", "invalid")):
            (self.out / feed).write_text(bad)
            with self.assertRaises(ValueError):
                r.verify(self.out, p)
        (self.out / feed).write_text(xml)
        (self.out / dmg).write_bytes(b"changed")
        with self.assertRaisesRegex(ValueError, "Checksum"):
            r.verify(self.out, p)

    @patch.object(r, "verify_distribution")
    def test_retry_partial_draft_and_publish_only_after_verification(self, verify):
        state = self.candidate()
        names = r.files(self.version)
        draft = dict(id=1, target_commitish="abc", draft=True, prerelease=False,
                     tag_name=self.tag, assets=[{"name": names[0], "state": "uploaded"}], body="Test release")
        previous = dict(tag_name=state["previous"])
        history = []

        def fake_api(path):
            if path == "releases/latest":
                return previous if draft["draft"] else draft
            self.assertTrue(path.startswith("releases?"))
            return [draft]

        def fake_gh(action, tag, *args):
            self.assertEqual(tag, self.tag)
            history.append(action)
            if action == "upload":
                self.assertEqual([f.name for f in args], list(names[1:]))
                draft["assets"].extend(dict(name=f.name, state="uploaded") for f in args)
            elif action == "edit":
                draft["draft"] = False
            else:
                self.fail(f"Unexpected gh command {action}")

        def fake_git(*args):
            return "" if args[-1].startswith("refs/tags/") and draft["draft"] else "abc"

        def fake_run(*args):
            history.append(args[-1].split("/")[-1])

        with patch.object(r, "ROOT", self.root), patch.object(r, "clean_head", return_value="abc"), \
                patch.object(r, "check_remote", return_value="feature"), patch.object(r, "git", fake_git), \
                patch.object(r, "run", fake_run), patch.object(r, "api", fake_api), \
                patch.object(r, "gh", fake_gh), patch.object(r, "wait_for_build"), \
                patch.object(r, "check_assets") as check:
            check.side_effect = ValueError("Incomplete download")
            with self.assertRaisesRegex(ValueError, "Incomplete"):
                r.publish(self.out, state)
            self.assertEqual(history, ["feature", "upload"])
            check.side_effect = lambda *args, public: history.append("public" if public else "draft")
            r.publish(self.out, state)
            self.assertEqual(history[-5:], ["feature", "draft", "main", "edit", "public"])
            history.clear()
            r.publish(self.out, state)
            self.assertEqual(history, ["public"])
            self.assertEqual(verify.call_count, 3)

    @patch.object(r, "verify_distribution")
    def test_wrong_release_target_and_modified_candidate_cannot_publish(self, verify):
        state = self.candidate()
        with patch.object(r, "ROOT", self.root), patch.object(r, "clean_head", return_value="abc"), \
                patch.object(r, "check_remote", return_value="feature"), patch.object(r, "gh") as gh, \
                patch.object(r, "release_for", return_value=dict(target_commitish="other")):
            with self.assertRaisesRegex(ValueError, "another target"):
                r.publish(self.out, state)
            (self.out / "notes.md").write_text("Altered release notes")
            with self.assertRaisesRegex(ValueError, "Changed notes"):
                r.publish(self.out, state)
            gh.assert_not_called()
            verify.assert_called_once()

    def test_reject_unverified_release_before_network_writes(self):
        state = self.candidate()
        with patch.object(r, "ROOT", self.root), patch.object(r, "clean_head", return_value="abc"), \
                patch.object(r, "check_remote", return_value="feature"), patch.object(r, "gh") as gh, \
                patch.object(r, "run") as run, patch.object(r, "api") as api, \
                patch.object(r, "verify_distribution", side_effect=ValueError("Invalid signature")):
            with self.assertRaisesRegex(ValueError, "Invalid signature"):
                r.publish(self.out, state)
            gh.assert_not_called()
            run.assert_not_called()
            api.assert_not_called()

    def test_delayed_draft_and_asset_visibility(self):
        draft = dict(id=11, target_commitish="abc", draft=True, prerelease=False, assets=[])
        ready = dict(draft, assets=[dict(name="appcast.xml", state="uploaded")])
        with patch.object(r, "release_for", side_effect=[None, None, draft, draft, ready]), \
                patch.object(r.time, "sleep") as sleep, patch.object(r, "gh") as gh:
            self.assertEqual(r.wait_for_draft(self.tag, "abc"), draft)
            self.assertEqual(r.wait_for_draft(self.tag, "abc", 11, ["appcast.xml"]), ready)
            self.assertEqual(sleep.call_count, 3)
            gh.assert_not_called()

    def test_missing_draft_times_out_and_wrong_draft_fails_immediately(self):
        with patch.object(r, "release_for", return_value=None) as fetch, \
                patch.object(r.time, "sleep"), patch.object(r, "gh") as gh:
            with self.assertRaises(TimeoutError):
                r.wait_for_draft(self.tag, "abc")
            fetch.reset_mock()
            fetch.return_value = dict(id=2, draft=True, prerelease=False, target_commitish="abc")
            with self.assertRaisesRegex(ValueError, "identity"):
                r.wait_for_draft(self.tag, "abc", 1)
            fetch.assert_called_once()
            gh.assert_not_called()

    def test_publishing_waits_only_for_the_previous_release(self):
        old = dict(tag_name="v0.0.1")
        new = dict(tag_name=self.tag, target_commitish="abc", draft=False, prerelease=False)
        other = dict(new, tag_name="v9.9.9")
        with patch.object(r, "api", side_effect=[old, new, other]), \
                patch.object(r.time, "sleep") as sleep:
            r.wait_for_latest(old["tag_name"], self.tag, "abc")
            with self.assertRaisesRegex(ValueError, "Wrong latest"):
                r.wait_for_latest(old["tag_name"], self.tag, "abc")
            sleep.assert_called_once()

    @patch.object(r, "verify_distribution")
    def test_fresh_draft_is_created_once_despite_a_stale_list(self, verify):
        state = self.candidate()
        draft = dict(id=8, draft=True, prerelease=False, target_commitish="abc",
                     tag_name=self.tag, body="Test release", assets=[])
        ready = dict(draft, assets=[dict(name=f, state="uploaded") for f in r.files(self.version)])
        current = dict(ready, draft=False)
        previous = dict(tag_name=state["previous"])
        with patch.object(r, "ROOT", self.root), patch.object(r, "clean_head", return_value="abc"), \
                patch.object(r, "check_remote", return_value="feature"), patch.object(r, "run"), \
                patch.object(r, "git", side_effect=["", "abc", "abc"]), patch.object(r.time, "sleep"), \
                patch.object(r, "release_for", side_effect=[None, None, draft, draft, ready]), \
                patch.object(r, "api", side_effect=[previous, previous, previous, current]), \
                patch.object(r, "gh") as gh, patch.object(r, "wait_for_build"), \
                patch.object(r, "check_assets") as assets:
            r.publish(self.out, state)
            self.assertEqual([call.args[0] for call in gh.call_args_list], ["create", "upload", "edit"])
            self.assertEqual([call.kwargs["public"] for call in assets.call_args_list], [False, True])
            self.assertTrue((self.out / "draft-created").is_file())

    def test_empty_repository_allows_initial_release_and_only_once(self):
        preview = dict(draft=False, prerelease=True)
        stable = dict(draft=False, prerelease=False)
        with patch.object(r, "api", side_effect=[[], [dict(draft=True)], [preview], [preview, stable]]):
            self.assertTrue(r.matches_previous("v0.0.0"))
            self.assertTrue(r.matches_previous("v0.0.0"))
            self.assertTrue(r.matches_previous("v0.0.0"))
            self.assertFalse(r.matches_previous("v0.0.0"))

    def test_missing_public_key_blocks_release(self):
        p = self.root / "Info.plist"
        meta = plistlib.loads(p.read_bytes())
        meta["SUPublicEDKey"] = ""
        p.write_bytes(plistlib.dumps(meta))
        with self.assertRaises(ValueError):
            r.info(self.root)

    def test_wait_for_same_repository_pr_or_manual_build(self):
        run = dict(head_sha="abc", head_branch="feature", status="completed", event="pull_request",
                   conclusion="success", html_url="test", head_repository=dict(full_name=r.REPO))
        unrelated = [dict(run, head_sha="old"), dict(run, head_repository=dict(full_name="other/fork")),
                     dict(run, head_branch="other"), dict(run, event="push")]
        with patch.object(r, "api", side_effect=[dict(workflow_runs=unrelated), dict(workflow_runs=[run]),
                                                dict(workflow_runs=[dict(run, event="workflow_dispatch")]),
                                                dict(workflow_runs=[dict(run, conclusion="failure")])]) as api, \
                patch.object(r.time, "sleep") as sleep:
            r.wait_for_build("abc", "feature")
            sleep.assert_called_once()
            api.assert_called_with("actions/workflows/build.yml/runs?head_sha=abc")
            r.wait_for_build("abc", "feature")
            with self.assertRaisesRegex(ValueError, "Build failed"):
                r.wait_for_build("abc", "feature")


if __name__ == "__main__":
    unittest.main()
