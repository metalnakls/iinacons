#!/usr/bin/env python3
"""Check SwiftUI transport sizing and floating OSC placement in native windows."""
from pathlib import Path
import subprocess
import sys

root = Path(__file__).resolve().parents[2]
for check in ("transport-controls-smoke.py", "osc-geometry-smoke.py"):
    subprocess.run([sys.executable, str(root / "other/tests" / check)], cwd=root, check=True)
