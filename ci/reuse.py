"""Reuse successful PR checks only for the same Git tree on protected main."""
import os
import re
import subprocess
import sys

import delivery as d

r = d.r
RUNNERS = {"macos-15", "macos-26", "xcode-27"}
if r.UNIVERSAL:
    RUNNERS.update({"macos-15-intel", "macos-26-intel"})


def verified_run(sha, tree):
    prs = [p for p in r.api(f"commits/{sha}/pulls")
           if p["merged_at"] and p["merge_commit_sha"] == sha and p["base"]["ref"] == "main"
           and p["head"]["repo"]["full_name"] == r.REPO]
    if len(prs) != 1:
        return None
    pr = prs[0]
    head = pr["head"]["sha"]
    runs = r.api(f"actions/workflows/build.yml/runs?event=pull_request&head_sha={head}&per_page=1")
    if not runs["workflow_runs"]:
        return None
    run = runs["workflow_runs"][0]
    if not (run["event"] == "pull_request" and run["head_sha"] == head
            and run["head_repository"]["full_name"] == r.REPO
            and run["status"] == "completed" and run["conclusion"] == "success"
            and run["head_commit"]["tree_id"] == tree):
        return None

    # The PR head and the checkout tested by Actions (a synthetic merge) can differ.
    # Read only artifact metadata. No PR files enter a release runner.
    artifacts = r.api(f"actions/runs/{run['id']}/artifacts?per_page=100")["artifacts"]
    pattern = re.compile(rf"settings-(.+)-pr{pr['number']}-{tree}-[1-9][0-9]*")
    tested = {m[1] for item in artifacts if not item["expired"]
              if (m := pattern.fullmatch(item["name"]))}
    return run["id"] if RUNNERS <= tested else None


def main():
    try:
        sha = d.guard("rehearse")
        run = verified_run(sha, r.git("rev-parse", "HEAD^{tree}"))
    except (subprocess.CalledProcessError, ValueError, KeyError, TypeError) as exc:
        print(f"PR evidence unavailable ({type(exc).__name__}). Running all checks.", file=sys.stderr)
        return
    if run:
        print(f"Same Git tree passed all platforms in PR run {run}.")
        with open(os.environ["GITHUB_OUTPUT"], "a") as out:
            print("verified=true", file=out)
    else:
        print("No matching PR evidence. Running all checks.")


if __name__ == "__main__":
    main()
