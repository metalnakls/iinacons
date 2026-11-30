#!/usr/bin/env python3
"""Compile the production controls and exercise them offscreen."""
import os
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[2]
sources = ["PlayerState", "PlaybackTransport", "OSCExtendedDynamicRange",
           "PlaybackControlStyle", "PlaybackButton", "PlaybackSliderThumb", "FloatingOSCTransport", "AccessibilityPreferences", "OSCButton"]

with tempfile.TemporaryDirectory(prefix="yina-playback-controls-") as directory:
    scratch = Path(directory)
    binary = scratch / "controls"
    cache = os.environ.get("SWIFT_MODULE_CACHE_PATH", str(scratch / "modules"))
    subprocess.run(["xcrun", "swiftc", "-module-cache-path", cache,
                    *(str(root / "yina" / f"{name}.swift") for name in sources),
                    str(root / "other/tests/osc-button-color-smoke.swift"), "-o", str(binary)], check=True)
    subprocess.run([str(binary)], check=True, timeout=20)
