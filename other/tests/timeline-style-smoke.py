#!/usr/bin/env python3
"""Ensure the floating timeline uses AppKit’s native thumb at every headroom."""
from pathlib import Path

source = Path("yina/PlaySlider.swift").read_text()
assert "floatingCell = NSSliderCell()" in source
assert "override func drawKnob" not in source
assert "enabled ? floatingCell : legacyCell" in source
print("PASS: floating thumb drawing and tracking are owned by NSSliderCell")
