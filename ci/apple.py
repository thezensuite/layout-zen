"""Pass approved Apple credentials only to the signing step. No dotenv files or shell evaluation."""
import base64
import json
import os
from pathlib import Path
import re
import subprocess
import sys

FIELDS = ("APPLE_P12_BASE64", "APPLE_P12_PASSWORD", "APPLE_TEAM_ID",
          "ASC_KEY_BASE64", "ASC_KEY_ID", "ASC_ISSUER_ID")
KEY = "ZEN_APPLE_RELEASE_KEY_V1"
BOX = "ZEN_APPLE_ENVELOPE_V1"


def credentials(env, tool):
    if any(env.get(k) for k in FIELDS):
        raise ValueError("Use the enrolled Apple identity only")
    values = json.loads(subprocess.check_output([tool], env=env, stderr=subprocess.DEVNULL))
    if (set(values) != set(FIELDS) or any(not isinstance(v, str) or not v or
            any(c in v for c in "\r\n\0") for v in values.values()) or
            values["APPLE_TEAM_ID"] != "QV4XXX873U" or
            not re.fullmatch("[A-Z0-9]{10}", values["ASC_KEY_ID"]) or
            not re.fullmatch("[a-f0-9]{8}(?:-[a-f0-9]{4}){3}-[a-f0-9]{12}", values["ASC_ISSUER_ID"])):
        raise ValueError("Invalid Apple fields")
    for field in ("APPLE_P12_BASE64", "ASC_KEY_BASE64"):
        base64.b64decode(values[field], validate=True)
    return values


def authorize(env):
    expected = {
        "GITHUB_REPOSITORY": "thezensuite/layout-zen",
        "GITHUB_REPOSITORY_ID": "1500855103",
        "GITHUB_REF": "refs/heads/main",
        "GITHUB_REF_PROTECTED": "true",
        "GITHUB_EVENT_NAME": "workflow_dispatch",
        "GITHUB_WORKFLOW_REF": "thezensuite/layout-zen/.github/workflows/release.yml@refs/heads/main",
        "RUNNER_ENVIRONMENT": "github-hosted",
        "ZEN_OPERATION": "rehearse",
    }
    if (any(env.get(k) != v for k, v in expected.items()) or
            not re.fullmatch("[a-f0-9]{40}", env.get("GITHUB_SHA", "")) or
            env["GITHUB_SHA"] != env.get("ZEN_EXPECTED_SHA") or
            any(env.get(k) for k in ("SPARKLE_PRIVATE_KEY", "GH_TOKEN", "GITHUB_TOKEN"))):
        raise ValueError("Untrusted signing context")


def main():
    env = dict(os.environ)
    authorize(env)
    values = credentials(env, Path(env["RUNNER_TEMP"]) / "open-apple")
    env.pop(KEY, None)
    env.pop(BOX, None)
    for value in values.values():
        print("::add-mask::" + value.replace("%", "%25"), flush=True)
    env.update(values)
    os.execve("ci/sign.sh", ["ci/sign.sh"], env)


if __name__ == "__main__":
    try:
        main()
    except Exception:
        sys.exit("The Apple signing identity was unavailable or invalid. Check release enrollment.")
