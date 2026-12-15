#!/usr/bin/env python3
"""Reject captures dominated by a flat background/fog color."""
from collections import Counter
from pathlib import Path
import sys
from PIL import Image

path = Path(sys.argv[1] if len(sys.argv) > 1 else "artifacts/main-scene.png")
image = Image.open(path).convert("RGB")
if image.width <= image.height or not 1.70 <= image.width / image.height <= 1.80:
    raise SystemExit(f"FAIL: expected landscape 16:9 capture, got {image.size}")
# Quantize each channel into 16 levels; nearby shades of the same flat fog/background
# count together rather than evading the test through tiny color variations.
pixels = image.resize((640, 360)).getdata()
bins = Counter(tuple(channel // 16 for channel in pixel) for pixel in pixels)
color_bin, count = bins.most_common(1)[0]
ratio = count / (640 * 360)
print(f"Dominant quantized background bin={color_bin}, coverage={ratio:.1%}")
if ratio > 0.60:
    raise SystemExit(f"FAIL: {ratio:.1%} of capture is one flat background/fog color (limit 60%)")
print(f"PASS: flat background/fog coverage {ratio:.1%} <= 60%; terrain must occupy the majority of the view.")
