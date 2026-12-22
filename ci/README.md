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
3. Run `python3 -B Tests/test_release.py` and `python3 -B Tests/test_delivery.py`. Merge after the five macOS jobs succeed. Record the full merged commit SHA and the previous tag.

The `release` environment must be restricted to the `main` branch. Use the Apple identity already enrolled for LayoutZen and the **existing** LayoutZen Sparkle export in `SPARKLE_PRIVATE_KEY`. Store it as exported, without an extra encoding step. Do not generate a replacement. The signing job uses a fresh GitHub-hosted Mac, a temporary keychain and separate Apple and Sparkle steps. The PR and packaging jobs have no signing credentials.

## Rehearse

For manual recovery, choose **Run workflow** and set the branch to `main`. Select `rehearse`, enter the exact reviewed `expected_sha` and the `previous` stable tag including its `v` prefix, and leave `rehearsal` empty.

Check the plan and the five PR checks or their full rerun. A separate signing job verifies the prior appcast, disk image, checksum and predecessor build, then checks the configured Sparkle key against that appcast. It signs the nested frameworks, app and DMG, submits both distributions to Apple, staples both tickets, checks the app inside the image and signs the final update. No tag or draft is created.

Keep the successful workflow run ID. The artifact named `verified-…` contains the DMG, its SHA-256 sidecar, `appcast.xml` and the optional signed plugin. Artifacts expire after seven days.

## Publish and verify

1. Confirm the same commit is still at the head of protected `main`, and that the public release has not changed. Run **LayoutZen release** with `publish`, the same SHA and previous tag, and the successful rehearsal run ID.
2. Check the [latest release](https://github.com/thezensuite/layout-zen/releases/latest). Confirm the tag targets the reviewed commit. Download the public DMG and checksum, verify the signatures and Gatekeeper assessments, and test **Settings → System → Check Now** on the previous release.
3. Check the independent **Zen Suite plugin** and **Notify Plugin Registry** runs. Plugin failure does not change the standalone result.

Only publication needs repository write access. It checks the signing run, attempt and artifact, uploads a draft and compares every GitHub asset digest and the release notes before making it public.

If the previous key check fails, verify the original signing account. Do not change the public key or relax automatic update verification. For a failed Apple submission, inspect the submission status before retrying. If a draft or tag exists, inspect it before any further write. Run a new rehearsal if the artifact expired or the source, build or predecessor changed.

## Four-Mac utility delivery

The normal path reuses all five PR checks only for a matching Git tree on
protected main. Missing or stale evidence triggers the full test matrix.
These checks are separate from the four delivery jobs.

1. One Mac builds the app and API 1 plugin concurrently in separate directories
   from the same commit and planned version. It fetches the pinned public SDK
   without credentials. One candidate archive carries both files.
2. A fresh Mac verifies the archive, removes the module from the disk image
   input and opens the release keychain once. Apple submissions can overlap.
   Only the standalone update step receives Sparkle credentials. The verified
   manifest covers the app files and any accepted module. App promotion checks
   the entire manifest but uploads only the original standalone files.
3. After rehearsal, a read-only Linux job checks the manifest and stages the
   signed module by artifact ID. Two independent Macs load those exact bytes
   with a clean host, one on Apple silicon and one on Intel. Neither receives
   release credentials. The app can be promoted while these checks run.

Plugin build or notarization failure leaves an app-only candidate. An invalid
archive or changed manifest stops promotion. The shared jobs wait for both
tasks, so a slow submission can delay a rehearsal. A runner failure affects
both tasks on that runner. Repeated rehearsals of the same SHA skip automatic
plugin submission. Inspect the original run before recovery.

Plugin runs queue in one group. If the plugin finishes first, the
publication event selects its artifact by commit, version, producer run,
attempt, artifact ID and SHA-256. If publication finishes first, the
producer checks the live tag again after both load checks. In either order
the pinned SDK rechecks the stable release and bytes before upload. The
registry receives a notification only after a successful attachment.

If either workflow fails, inspect the app, plugin jobs, Apple submissions
and release assets before recovery. Never rerun signing to retry an upload.
On protected main, dispatch `plugin.yml` with `operation=attach` to reuse
verified bytes or explicitly backfill the latest stable release when no
usable artifact remains. Check for a pending producer first. An existing
asset is never replaced. Candidates expire after seven days.

For a separate nonpublishing test, use `operation=rehearse` and a successful
`standalone_run` on this protected commit. The reserved version `0.0.0` is
excluded from publication.

Keep `ci/paired.py`, `ci/sign-plugin.sh` and `ci/plugin_parallel.py` identical
to `paired.py`, `sign-plugin.sh` and `parallel.py` in Zen Suite's
`Tools/Plugins/`. Update the SDK revision in both workflows and in
`ci/paired.py` together.
