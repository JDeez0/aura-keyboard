#!/usr/bin/env python3
"""Print a vertical colour profile of a keyboard screenshot, in points.

Why this exists
---------------
gh#261 ("the top edge of the keyboard is sometimes lower") cannot be settled
from a build this repository can currently produce: no Mac VM, and the
on-device diagnostics are compiled out. What CAN settle it is a screenshot
pair — one appearance where the top edge is low, one where it is normal — if
the pixels are read the way the earlier KNOWN-12 measurements were read
(`PIL.Image.getpixel` at 3x, run-length bands).

This tool does exactly that and nothing else. It samples one column (default:
the centre), folds consecutive identical-ish rows into bands, and reports each
band in points with its colour and its distance from the bottom of the screen.
Read three numbers off the output:

  * the y where the keyboard's background starts   -> the painted top edge;
  * the y of the lowest key row                     -> whether the KEYS moved;
  * the height of any flat band above the keys       -> the system slab, or
    the suggestion strip.

Decision procedure (see docs/fixes/height-diagnosis.md):

  top edge lower, keys in the same place, strip absent/cut
      -> band removed. Either `isCollapsed` (by design in no-assist fields)
         or a container shortfall of <= 21.7 pt. The two are separated by
         whether suggestion TEXT is cut in half, not by geometry alone.
  top edge lower, keys ALSO lower by about the same amount
      -> the system dock row (globe/dictation strip) was present in the other
         appearance. Nothing of Aura's: `hasDictationKey` varies by host.
  top edge lower and the top key row is clipped
      -> container shortfall > 21.7 pt. No internal fix can paint keys that do
         not fit; it is a host sizing failure.
  a flat warm-grey slab above the keys, taller than usual
      -> container surplus exposed above the view (the 2026-08-06 pathology).

Usage:
    python3 tools/screenshot_profile.py IMG [--column-fraction 0.5]
                                        [--scale 3] [--min-band-pt 3]
"""

import argparse
import sys

try:
    from PIL import Image
except ImportError:  # pragma: no cover - environment, not logic
    sys.exit("Pillow is required: python3 -m pip install pillow")


def infer_scale(width: int) -> int:
    """3 for an iPhone screenshot, 1 otherwise. 1179/393 = 2586/862 = 3."""
    for scale in (3, 2):
        if width % scale == 0 and 300 <= width / scale <= 520:
            return scale
    return 1


def bands(pixels, column: int, height: int, tolerance: int) -> list[tuple[int, int, tuple]]:
    """Fold the column into runs whose colour is within `tolerance` of its start."""
    runs: list[list] = []
    base = pixels[column, 0]
    start = 0
    for y in range(1, height):
        colour = pixels[column, y]
        if max(abs(colour[i] - base[i]) for i in range(3)) > tolerance:
            runs.append([start, y - 1, base])
            base = colour
            start = y
    runs.append([start, height - 1, base])
    return [(a, b, c) for a, b, c in runs]


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__,
                                     formatter_class=argparse.RawDescriptionHelpFormatter)
    parser.add_argument("image")
    parser.add_argument("--column-fraction", type=float, default=0.5,
                        help="where to sample, 0 = left edge, 1 = right (default 0.5)")
    parser.add_argument("--scale", type=int, default=0,
                        help="image pixels per point (default: inferred)")
    parser.add_argument("--min-band-pt", type=float, default=3.0,
                        help="hide bands shorter than this many points")
    parser.add_argument("--tolerance", type=int, default=2,
                        help="colour distance that still counts as the same band")
    args = parser.parse_args()

    image = Image.open(args.image).convert("RGB")
    width, height = image.size
    scale = args.scale or infer_scale(width)
    column = max(0, min(width - 1, round(width * args.column_fraction)))

    print(f"{args.image}")
    print(f"  {width}x{height}px  scale={scale}  {width / scale:.1f}x{height / scale:.1f}pt  "
          f"column={column} ({args.column_fraction:.2f})")
    print()
    print(f"  {'from-bottom':>11} {'y-range (pt)':>19} {'height':>7}  colour")
    for a, b, colour in bands(image.load(), column, height, args.tolerance):
        height_pt = (b + 1 - a) / scale
        if height_pt < args.min_band_pt:
            continue
        print(f"  {(height - 1 - b) / scale:11.1f} "
              f"{a / scale:8.1f}..{(b + 1) / scale:8.1f} {height_pt:7.1f}  {colour}")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
