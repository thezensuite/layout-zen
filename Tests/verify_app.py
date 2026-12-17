"""Check the pinned package policy and the importable feature boundary."""

import json
from pathlib import Path
import sys

sys.path.insert(0, str(Path(".build/checkouts/zen-kit").resolve()))
from Tools import verify_app

app = json.loads(Path("ZenApp.json").read_text())
module = app["module"]
library = f'.library(name: "{module}", targets: ["{module}"])'
if library not in Path("Package.swift").read_text():
    raise SystemExit("Expose the declared feature as a library product.")
if f"import {module}\n" not in Path("Sources/Launcher/main.swift").read_text():
    raise SystemExit("Use the same library from the standalone launcher.")
verify_app.main()
