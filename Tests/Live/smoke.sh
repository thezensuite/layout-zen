#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/../.."
exec dist/LayoutZen.app/Contents/MacOS/LayoutZen --smoke
