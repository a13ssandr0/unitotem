#!/usr/bin/env python3
"""Noise floor of a rendering stack: compare same-named PNGs in two directories.

Usage: vmcompare-noise.py DIR_A DIR_B [--tolerance 2]

Run the SAME stack twice, put the screenshots in two directories with equal
file names, and read the minimum SSIM (grayscale) to choose a threshold for
vmcompare-ssim.py. Prints name, SSIM and % pixels different per file, then
the minimum SSIM. Files missing in one directory or of different size are
listed as skipped. Exit code 0 if at least one pair was compared, else 2.
"""
import argparse
import importlib.util
import os
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
_spec = importlib.util.spec_from_file_location("vmcompare_ssim", os.path.join(HERE, "vmcompare-ssim.py"))
lib = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(lib)


def main(argv=None):
    p = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    p.add_argument("dir_a")
    p.add_argument("dir_b")
    p.add_argument("--tolerance", type=float, default=2.0)
    args = p.parse_args(argv)
    try:
        na = {f for f in os.listdir(args.dir_a) if f.lower().endswith(".png")}
        nb = {f for f in os.listdir(args.dir_b) if f.lower().endswith(".png")}
    except OSError as e:
        print(f"error: {e}", file=sys.stderr)
        return 2
    rows = []
    for name in sorted(na | nb):
        if name not in na or name not in nb:
            print(f"skipped {name}: present in one directory only", file=sys.stderr)
            continue
        try:
            a = lib.load_rgb(os.path.join(args.dir_a, name))
            b = lib.load_rgb(os.path.join(args.dir_b, name))
        except (OSError, ValueError) as e:
            print(f"skipped {name}: {e}", file=sys.stderr)
            continue
        if a.shape != b.shape:
            print(f"skipped {name}: different sizes", file=sys.stderr)
            continue
        m, _ = lib.compare(a, b, args.tolerance)
        rows.append((name, m["ssim_gray"], m["pixels_different_percent"]))
    if not rows:
        print("error: no comparable files", file=sys.stderr)
        return 2
    w = max(len(r[0]) for r in rows + [("name",)])
    print(f"{'name':<{w}}  {'SSIM':>9}  {'% diff':>8}")
    for n, s, pc in rows:
        print(f"{n:<{w}}  {s:9.6f}  {pc:8.4f}")
    print(f"minimum SSIM: {min(r[1] for r in rows):.6f}")
    return 0


if __name__ == "__main__":
    sys.exit(main())
