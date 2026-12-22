"""Prepare a versioned LayoutZen build, then promote only that verified rehearsal."""
import hashlib
import json
import os
import plistlib
from pathlib import Path
import re
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
sys.path.insert(0, str(ROOT))
import release as r
import paired

check = r.require
WORKFLOW = ".github/workflows/release.yml"
REPO_ID = 1500855103


def metadata(previous):
    p = r.info(ROOT)
    check(previous.startswith("v"), "Expected a stable tag")
    version = r.next_version(previous[1:], "patch")
    line, patch = version.rsplit(".", 1)
    baseline, initial = p[r.VERSION].rsplit(".", 1)
    check(line == baseline and int(patch) >= int(initial), "Review a new release line or rollback")
    check(p[r.BUILD].isdigit() and int(p[r.BUILD]) > 1, "Expected an increasing build number")
    p[r.BUILD] = str(int(p[r.BUILD]) + int(patch) - int(initial))
    p[r.VERSION] = version
    return p


def notes(p):
    version = p[r.VERSION]
    path = ROOT / "ci" / "notes" / (version + ".md")
    if path.is_file():
        body = path.read_text().strip()
    else:
        body = (f"LayoutZen {version} for Apple silicon and Intel on macOS 14 or later.\n\n"
                f"[Source archive]({r.BASE}/archive/refs/tags/v{version}.zip) · "
                f"[Build instructions]({r.BASE}/blob/v{version}/README.md#build-and-test) · "
                f"[License]({r.BASE}/blob/v{version}/LICENSE)")
    for target in (f"archive/refs/tags/v{version}.zip", f"blob/v{version}/README.md#build-and-test",
                   f"blob/v{version}/LICENSE"):
        check(f"]({r.BASE}/{target})" in body, "Missing versioned source link")
    return "Developer ID signed and notarized.\n\n" + body


def guard(mode):
    e = os.environ
    sha = e["GITHUB_SHA"]
    check(mode in ("rehearse", "publish") and e["ZEN_OPERATION"] == mode, "Wrong operation")
    check(e["GITHUB_REPOSITORY"] == r.REPO and e["GITHUB_REPOSITORY_ID"] == str(REPO_ID)
          and e["GITHUB_EVENT_NAME"] == "workflow_dispatch" and e["GITHUB_REF_PROTECTED"] == "true"
          and e["GITHUB_WORKFLOW_REF"] == f"{r.REPO}/{WORKFLOW}@refs/heads/main"
          and e["GITHUB_REF"] == "refs/heads/main", "Use the manual workflow on protected upstream main")
    check(re.fullmatch("[a-f0-9]{40}", sha) and e["ZEN_EXPECTED_SHA"] == sha
          and r.git("rev-parse", "HEAD") == sha, "Wrong checkout")
    branch = r.api("branches/main")
    check(branch["protected"] and branch["commit"]["sha"] == sha, "Protected main changed")
    return sha


def current(mode):
    sha = guard(mode)
    previous = os.environ["ZEN_PREVIOUS"]
    p = metadata(previous)
    notes(p)
    last = r.api("releases/latest")
    check(last["tag_name"] == previous and not last["draft"] and not last["prerelease"]
          and sha != last["target_commitish"] == r.api("commits/" + previous)["sha"],
          "Previous stable release or target changed")
    tag = "v" + p[r.VERSION]
    check(not r.api("git/matching-refs/tags/" + tag), "Conflicting tag")
    check(not any(x["draft"] or x["tag_name"] == tag for x in r.api("releases?per_page=100")),
          "Inspect existing draft or release before retrying")
    return sha, p, last


def prior_release(tmp):
    # Recheck the public, signed predecessor before any credential-bearing step.
    _, p, last = current("rehearse")
    version = last["tag_name"][1:]
    prior = tmp / "previous"
    prior.mkdir()
    # Only the predecessor may use the old name and CPU requirement.
    universal = tuple(map(int, version.split("."))) > (0, 1, 3)
    dmg, checksum, feed = r.files(version, universal=universal)
    for name in (dmg, checksum, feed):
        url = f"{r.BASE}/releases/download/v{version}/{name}"
        asset, = (a for a in last["assets"] if a["name"] == name)
        check(asset["state"] == "uploaded" and asset["browser_download_url"] == url, "Unexpected prior asset")
        path = prior / name
        r.run("curl", "-fsSL", "--proto", "=https", "--proto-redir", "=https", "--retry", "3",
              "--max-time", "150", "-o", path, url)
        check(asset["digest"] == "sha256:" + r.digest(path), "Prior asset changed")
    r.run(tmp / "verify", ROOT / "Info.plist", prior / feed, prior / dmg)
    r.verify(prior, {**p, r.VERSION: version, r.BUILD: str(int(p[r.BUILD]) - 1)}, universal=universal)


def inspect(app, p):
    check(not app.is_symlink() and r.info(app / "Contents") == p, "Unexpected app or metadata")
    slices = r.run("lipo", "-archs", app / "Contents/MacOS/LayoutZen", capture=True)
    check(set(slices.split()) == {"arm64", "x86_64"}, "Expected a universal executable")
    r.run("codesign", "--verify", "--deep", "--strict", "--all-architectures", app)


def prepare(tmp):
    p = metadata(os.environ["ZEN_PREVIOUS"])
    info = ROOT / "Info.plist"
    original = info.read_bytes()
    try:
        info.write_bytes(plistlib.dumps(p, sort_keys=False))
        r.run("./build.sh", "dev")
        app = ROOT / "dist/LayoutZen.app"
        inspect(app, p)
        r.verify_payload(ROOT / "dist" / r.files(p[r.VERSION])[0], p, notarized=False, src=ROOT)
    finally:
        info.write_bytes(original)
    r.run("git", "diff", "--exit-code")
    out = tmp / "unsigned"
    out.mkdir()
    r.run("ditto", "-c", "-k", "--keepParent", app, out / "candidate.zip")


def validate_image(tmp, dmg, p):
    r.run("hdiutil", "verify", "-quiet", dmg)
    r.run("./notarize.sh", "verify-image", dmg)
    with tempfile.TemporaryDirectory() as mount:
        r.run("hdiutil", "attach", "-quiet", "-nobrowse", "-noautoopen", "-readonly", "-mountpoint", mount, dmg)
        try:
            app = Path(mount) / "LayoutZen.app"
            inspect(app, p)
            r.run("./notarize.sh", "verify-app", app)
            original = tmp / "image/LayoutZen.app"
            for path in ("Contents/MacOS/LayoutZen", "Contents/Resources/ZenKit-LICENSE.txt",
                         "Contents/Resources/Sparkle-LICENSE.txt", "Contents/Resources/LICENSE.txt",
                         "Contents/Resources/NOTICE.txt"):
                check(r.digest(app / path) == r.digest(original / path), f"Unexpected {path}")
        finally:
            r.run("hdiutil", "detach", "-quiet", mount)


def verify_set(folder, p):
    names = set(r.files(p[r.VERSION]))
    check({x.name for x in folder.iterdir()} == names, "Unexpected or missing asset")
    check(all(x.is_file() and not x.is_symlink() for x in folder.iterdir()), "Invalid asset")
    r.verify(folder, p)
    return {name: "sha256:" + r.digest(folder / name) for name in names}


def manifest(files):
    return hashlib.sha256(json.dumps(files, sort_keys=True).encode()).hexdigest()


def signed_artifact(sha, run_id):
    check(re.fullmatch("[1-9][0-9]*", run_id), "Supply the successful rehearsal run ID")
    path = f"actions/runs/{run_id}"
    run = r.api(path)
    check(run["event"] == "workflow_dispatch" and run["path"] == WORKFLOW
          and run["head_sha"] == sha and run["head_branch"] == "main"
          and run["head_repository"]["id"] == REPO_ID and run["head_repository"]["full_name"] == r.REPO
          and run["conclusion"] == "success", "Rehearsal must be a successful run on this exact main commit")
    attempt = run["run_attempt"]
    jobs = r.api(f"{path}/attempts/{attempt}/jobs?per_page=100")["jobs"]
    check(any(j["name"] == "sign" and j["conclusion"] == "success" for j in jobs), "Missing signing job")
    prefix = f"verified-{attempt}-"
    assets = r.api(path + "/artifacts?per_page=100")["artifacts"]
    matches = [a for a in assets if a["name"].startswith(prefix) and not a["expired"]]
    check(len(matches) == 1, "Expected one unexpired signed artifact for that attempt")
    asset = matches[0]
    digest = asset["name"][len(prefix):]
    check(re.fullmatch("[a-f0-9]{64}", digest), "Invalid manifest digest")
    return int(asset["id"]), digest


def promotion():
    sha, p, _ = current("publish")
    asset_id, digest = signed_artifact(sha, os.environ["ZEN_REHEARSAL"])
    output("artifact", asset_id)
    output("digest", digest)
    print(f"Checking signed LayoutZen {p[r.VERSION]} build {p[r.BUILD]} from {sha}")


def verify_release(release, tag, sha, expected, body, draft):
    check(release["draft"] is draft and not release["prerelease"] and release["tag_name"] == tag
          and release["target_commitish"] == sha, "Wrong release or target")
    check(release["body"].replace("\r\n", "\n").strip() == body, "Release notes changed")
    check(len(release["assets"]) == len(expected) and
          {x["name"]: x["digest"] for x in release["assets"] if x["state"] == "uploaded"} == expected,
          "GitHub asset verification failed")


def publish(folder):
    sha, p, previous = current("publish")
    tag = "v" + p[r.VERSION]
    plugin = paired.separate(folder, r.APP, p[r.VERSION])
    files = verify_set(folder, p)
    _, digest = signed_artifact(sha, os.environ["ZEN_REHEARSAL"])
    check(manifest({**files, **plugin}) == digest == os.environ["SIGNED_DIGEST"], "Signed artifacts changed")
    body = notes(p)
    r.gh("create", tag, "--draft", "--target", sha, "--title", f"LayoutZen {p[r.VERSION]}",
         "--notes", body, *(folder / name for name in sorted(files)))
    draft = r.wait_for_draft(tag, sha, assets=files)
    verify_release(draft, tag, sha, files, body, True)
    guard("publish")
    check(r.api("releases/latest")["id"] == previous["id"], "Previous release changed during upload")
    check(not r.api("git/matching-refs/tags/" + tag), "Conflicting tag appeared")
    verify_release(r.api(f"releases/{draft['id']}"), tag, sha, files, body, True)
    r.run("gh", "api", "--method", "PATCH", f"repos/{r.REPO}/releases/{draft['id']}",
          "-F", "draft=false", "-f", "make_latest=true", "--silent")
    r.wait_for_latest(previous["tag_name"], tag, sha)
    check(r.api(f"commits/{tag}")["sha"] == sha, "Published tag mismatch")
    final = r.api("releases/latest")
    check(final["id"] == draft["id"], "Unexpected latest release")
    verify_release(final, tag, sha, files, body, False)
    print(f"Verified {r.BASE}/releases/tag/{tag}")


def output(key, value):
    with open(os.environ["GITHUB_OUTPUT"], "a") as stream:
        print(f"{key}={value}", file=stream)


def main(action):
    tmp = Path(os.environ["RUNNER_TEMP"])
    p = metadata(os.environ["ZEN_PREVIOUS"])
    dmg, _, _ = r.files(p[r.VERSION])
    if action == "plan":
        mode = os.environ["ZEN_OPERATION"]
        source = os.environ.get("ZEN_REHEARSAL", "")
        check((mode == "rehearse" and not source) or
              (mode == "publish" and re.fullmatch("[1-9][0-9]*", source)), "Invalid rehearsal reference")
        sha, _, _ = current(mode)
        print(f"LayoutZen {p[r.VERSION]} ({p[r.BUILD]}) from {sha}")
    elif action == "prepare":
        paired.prepare(tmp, r.APP, p[r.VERSION], lambda: prepare(tmp))
        output("digest", r.digest(tmp / "unsigned/candidate.zip"))
    elif action == "inspect":
        inspect(tmp / "image/LayoutZen.app", p)
        paired.isolate(tmp, r.APP, p[r.VERSION])
    elif action == "before-sign":
        prior_release(tmp)
        paired.before_sign(tmp, r.api)
    elif action == "filename":
        print(dmg)
    elif action == "validate":
        validate_image(tmp, tmp / "final" / dmg, p)
    elif action == "digest":
        output("digest", manifest(paired.include(tmp, r.APP, p[r.VERSION], verify_set(tmp / "final", p))))
    elif action == "promotion":
        promotion()
    elif action == "publish":
        publish(tmp / "final")
    else:
        raise ValueError("Unknown action")


if __name__ == "__main__":
    main(sys.argv[1])
