#!/usr/bin/env python3
"""Exercise the production timeline cell, native thumb, loop handles and AppKit tracking."""
import os
from pathlib import Path
import subprocess
import tempfile

root = Path(__file__).resolve().parents[2]
sources = ["PlaySlider", "PlaySliderCell", "PlaySliderLoopKnob", "PlaybackControlStyle",
           "AccessibilityPreferences", "OSCExtendedDynamicRange"]
with tempfile.TemporaryDirectory(prefix="yina-timeline-") as tmp:
    binary = Path(tmp) / "timeline"
    cache = os.environ.get("SWIFT_MODULE_CACHE_PATH", str(Path(tmp) / "modules"))
    subprocess.run(["xcrun", "swiftc", "-module-cache-path", cache,
                    *(str(root / "yina" / (name + ".swift")) for name in sources),
                    str(root / "other/tests/timeline-style-smoke.swift"), "-o", str(binary)], check=True)
    subprocess.run([str(binary)], check=True, timeout=15)
