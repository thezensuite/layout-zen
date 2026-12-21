# Publish a LayoutZen patch

Product changes on protected main request a patch rehearsal automatically.
The dispatcher cannot publish. Inspect the separate signing run and record
its ID. Documentation, test and workflow changes alone do not trigger signing.
For manual recovery, check existing runs and Apple submissions first. Use
the explicit **publish** operation only after approving the verified bytes
for the current main commit. Never rerun signing to repair a website delay.

Use **Actions → LayoutZen release** on protected `main`. A rehearsal builds and notarizes a candidate. Publication uses the exact bytes from that rehearsal. A merge by itself cannot publish a release.

## Prepare a release PR

1. Keep the tracked version and build as the baseline. The staging checkout computes the next patch and build from the stable tag. Review a new major or minor baseline separately. Keep the bundle identifier, public key, signed feed requirements and feed URL unchanged.
2. Optionally add `ci/notes/X.Y.Z.md` with user-facing changes, installation help and links to the tagged source ZIP, README build instructions and license. The workflow adds the distribution statement after verification.
3. Run `python3 -B Tests/test_release.py` and `python3 -B Tests/test_delivery.py`. Merge after the three macOS jobs succeed. Record the full merged commit SHA and the previous tag.

The `release` environment must be restricted to the `main` branch. Use the Apple identity already enrolled for LayoutZen and the **existing** LayoutZen Sparkle export in `SPARKLE_PRIVATE_KEY`. Store it as exported, without an extra encoding step. Do not generate a replacement. The signing job uses a fresh GitHub-hosted Mac, a temporary keychain and separate Apple and Sparkle steps. The PR and packaging jobs have no signing credentials.

## Rehearse

For manual recovery, choose **Run workflow** and set the branch to `main`. Select `rehearse`, enter the exact reviewed `expected_sha` and the `previous` stable tag including its `v` prefix, and leave `rehearsal` empty.

Check the plan and all three macOS jobs. A separate signing job verifies the prior appcast, disk image, checksum and predecessor build, then checks the configured Sparkle key against that appcast. It signs the nested frameworks, app and DMG, submits both distributions to Apple, staples both tickets, checks the app inside the image and signs the final update. No tag or draft is created.

Keep the successful workflow run ID. The artifact named `verified-…` contains only the DMG, its SHA-256 sidecar and `appcast.xml`. Artifacts expire after seven days.

## Publish and verify

1. Confirm the same commit is still at the head of protected `main`, and that the public release has not changed. Run **LayoutZen release** with `publish`, the same SHA and previous tag, and the successful rehearsal run ID.
2. Check the [latest release](https://github.com/thezensuite/layout-zen/releases/latest). Confirm the tag targets the reviewed commit. Download the public DMG and checksum, verify the signatures and Gatekeeper assessments, and test **Settings → System → Check Now** on the previous release.
3. Verify that the plugin job requested **Zen Suite plugin** after publication. Only dispatch it manually if the handoff failed and no asset or submission is pending. The existing plugin workflow checks the public release and skips any asset already present. Verify **Notify Plugin Registry** and the installed version in Zen Suite. A release created with the workflow token does not start the legacy release listener. See [GitHub workflow triggers](https://docs.github.com/en/actions/how-tos/write-workflows/choose-when-workflows-run/trigger-a-workflow).

Only publication needs repository write access. It checks the signing run, attempt and artifact, uploads a draft and compares every GitHub asset digest and the release notes before making it public.

If the previous key check fails, verify the original signing account. Do not change the public key or relax automatic update verification. For a failed Apple submission, inspect the submission status before retrying. If a draft or tag exists, inspect it before any further write. Run a new rehearsal if the artifact expired or the source, build or predecessor changed.

Run `plugin.yml` with `operation=rehearse` and the successful standalone
`standalone_run` on the same protected main commit to sign and test the
universal module without publication. The reserved `0.0.0` test build never
attaches to a release. Manual recovery for a public release requires
`operation=attach` after checking the existing release and plugin runs.
