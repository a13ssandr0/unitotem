#!/usr/bin/env python3
"""Perceptual comparison of two PNG screenshots.

Usage: vmcompare-ssim.py A.png B.png [--threshold 0.98] [--diff OUT.png]
                         [--tolerance 2] [--amplify 10] [--json]

Computes mean SSIM (Wang et al. 2004, 7x7 uniform window, valid region,
data range 255) on grayscale and on each RGB channel, the percentage of
pixels whose largest channel difference exceeds --tolerance (0-255), and
the bounding box (x0, y0, x1, y1; x1/y1 exclusive) of those pixels.
--diff saves the per-pixel absolute difference, multiplied by --amplify.
Exit code: 0 SSIM (grayscale) >= threshold, 1 below, 2 bad input
(unreadable file or different sizes).
"""
import argparse
import json
import sys

import numpy as np
from PIL import Image

WIN = 7
K1, K2, L = 0.01, 0.03, 255.0


def load_rgb(path):
    with Image.open(path) as im:
        return np.asarray(im.convert("RGB"), dtype=np.float64)


def gray(rgb):
    return rgb @ np.array([0.299, 0.587, 0.114])


def box_mean(a, w):
    """Mean over every w x w window (valid region) via an integral image."""
    c = np.zeros((a.shape[0] + 1, a.shape[1] + 1))
    np.cumsum(np.cumsum(a, axis=0), axis=1, out=c[1:, 1:])
    s = c[w:, w:] - c[:-w, w:] - c[w:, :-w] + c[:-w, :-w]
    return s / (w * w)


def ssim(a, b, win=WIN):
    """Mean SSIM of two 2-D float arrays (sample covariance, as in skimage)."""
    win = max(1, min(win, a.shape[0], a.shape[1]))
    if win % 2 == 0:
        win -= 1
    n = win * win
    cov_norm = n / (n - 1) if n > 1 else 1.0
    ux, uy = box_mean(a, win), box_mean(b, win)
    vx = cov_norm * (box_mean(a * a, win) - ux * ux)
    vy = cov_norm * (box_mean(b * b, win) - uy * uy)
    vxy = cov_norm * (box_mean(a * b, win) - ux * uy)
    c1, c2 = (K1 * L) ** 2, (K2 * L) ** 2
    s = ((2 * ux * uy + c1) * (2 * vxy + c2)) / ((ux * ux + uy * uy + c1) * (vx + vy + c2))
    return float(s.mean())


def compare(a, b, tolerance=2.0):
    """Return a metrics dict for two HxWx3 float arrays of equal shape."""
    d = np.abs(a - b).max(axis=2)
    mask = d > tolerance
    ys, xs = np.nonzero(mask)
    bbox = None
    if ys.size:
        bbox = [int(xs.min()), int(ys.min()), int(xs.max()) + 1, int(ys.max()) + 1]
    return {
        "width": int(a.shape[1]),
        "height": int(a.shape[0]),
        "ssim_gray": ssim(gray(a), gray(b)),
        "ssim_channels": {n: ssim(a[..., i], b[..., i]) for i, n in enumerate("RGB")},
        "tolerance": tolerance,
        "pixels_different_percent": float(mask.mean() * 100.0),
        "bbox": bbox,
    }, d


def diff_image(d, amplify):
    return Image.fromarray(np.clip(d * amplify, 0, 255).astype(np.uint8), "L")


def main(argv=None):
    p = argparse.ArgumentParser(description="Compare two PNG screenshots with SSIM.")
    p.add_argument("a")
    p.add_argument("b")
    p.add_argument("--threshold", type=float, default=0.98)
    p.add_argument("--diff", metavar="OUT.png")
    p.add_argument("--tolerance", type=float, default=2.0)
    p.add_argument("--amplify", type=float, default=10.0)
    p.add_argument("--json", action="store_true")
    args = p.parse_args(argv)
    try:
        a, b = load_rgb(args.a), load_rgb(args.b)
    except (OSError, ValueError) as e:
        print(f"error: {e}", file=sys.stderr)
        return 2
    if a.shape != b.shape:
        print(f"error: different sizes: {a.shape[1]}x{a.shape[0]} vs {b.shape[1]}x{b.shape[0]}",
              file=sys.stderr)
        return 2
    m, d = compare(a, b, args.tolerance)
    if args.diff:
        try:
            diff_image(d, args.amplify).save(args.diff, "PNG")
        except OSError as e:
            print(f"error: {e}", file=sys.stderr)
            return 2
    ok = m["ssim_gray"] >= args.threshold
    m["threshold"] = args.threshold
    m["pass"] = ok
    if args.json:
        print(json.dumps(m, indent=2))
    else:
        c = m["ssim_channels"]
        print(f"size {m['width']}x{m['height']}")
        print(f"ssim gray {m['ssim_gray']:.6f}  R {c['R']:.6f}  G {c['G']:.6f}  B {c['B']:.6f}")
        print(f"pixels different (> {args.tolerance:g}): {m['pixels_different_percent']:.4f}%")
        print(f"bbox {m['bbox']}")
        print(f"{'PASS' if ok else 'FAIL'} (threshold {args.threshold})")
    return 0 if ok else 1


if __name__ == "__main__":
    sys.exit(main())
