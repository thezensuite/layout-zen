#!/bin/bash
# This isolated step uses Sparkle's stdin interface. Do not pass keys as arguments.
set -euo pipefail
umask 077
[[ "$GITHUB_REPOSITORY_ID" == 1500855103 && "$GITHUB_REPOSITORY" == thezensuite/layout-zen ]]
[[ "$RUNNER_ENVIRONMENT" == github-hosted && "$GITHUB_REF_PROTECTED" == true ]]
[[ "$GITHUB_WORKFLOW_REF" == thezensuite/layout-zen/.github/workflows/release.yml@refs/heads/main ]]
[[ "$GITHUB_EVENT_NAME" == workflow_dispatch && "$ZEN_OPERATION" == rehearse ]]
[[ "$GITHUB_SHA" == "$ZEN_EXPECTED_SHA" && "$GITHUB_REF" == refs/heads/main ]]
: "${SPARKLE_PRIVATE_KEY:?Register the existing LayoutZen key in the release environment}"
key=$SPARKLE_PRIVATE_KEY
unset SPARKLE_PRIVATE_KEY
tools="$RUNNER_TEMP/sparkle/bin"
case "${1:-}" in
    check)
        # Check the last signed feed before submitting anything to Apple.
        if ! printf '%s\n' "$key" | "$tools/sign_update" --verify --ed-key-file - \
            "$RUNNER_TEMP/previous/appcast.xml" >/dev/null 2>&1; then
            echo "The configured Sparkle key did not verify the last LayoutZen feed." >&2
            exit 1
        fi
        ;;
    sign)
        out="$RUNNER_TEMP/final"
        version=$(plutil -extract CFBundleShortVersionString raw "$RUNNER_TEMP/image/LayoutZen.app/Contents/Info.plist")
        name="LayoutZen-$version-arm64.dmg"
        url="https://github.com/thezensuite/layout-zen/releases/download/v$version/"
        if ! printf '%s\n' "$key" | "$tools/generate_appcast" --ed-key-file - \
            --download-url-prefix "$url" "$out" >/dev/null 2>&1; then
            echo "Sparkle could not produce the signed update feed." >&2
            exit 1
        fi
        unset key
        (cd "$out" && shasum -a 256 "$name" > "$name.sha256")
        "$RUNNER_TEMP/verify" Info.plist "$out/appcast.xml" "$out/$name"
        ;;
    *) exit 2 ;;
esac
