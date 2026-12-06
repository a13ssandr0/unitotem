#!/usr/bin/env python3
"""Tests for vmcompare-ssim.py and vmcompare-noise.py. Run: python3 vmcompare-test.py"""
import contextlib
import importlib.util
import io
import json
import os
import tempfile
import time

import numpy as np
from PIL import Image, ImageDraw

HERE = os.path.dirname(os.path.abspath(__file__))


def load(name):
    spec = importlib.util.spec_from_file_location(name.replace("-", "_"), os.path.join(HERE, name + ".py"))
    m = importlib.util.module_from_spec(spec)
    spec.loader.exec_module(m)
    return m


ssim_mod = load("vmcompare-ssim")
noise_mod = load("vmcompare-noise")


def text_like(w=200, h=120, shift=0):
    im = Image.new("RGB", (w, h), (255, 255, 255))
    d = ImageDraw.Draw(im)
    for row in range(5, h - 10, 12):
        for x in range(10, w - 20, 6):
            if (x * 7 + row * 3) % 5:
                d.rectangle([x + shift, row, x + shift + 2, row + 7], fill=(0, 0, 0))
    return im


def run(argv):
    out, err = io.StringIO(), io.StringIO()
    with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
        rc = ssim_mod.main(argv)
    return rc, out.getvalue(), err.getvalue()


def naive_ssim(a, b, win=7):
    n = win * win
    cn = n / (n - 1)
    c1, c2 = (0.01 * 255) ** 2, (0.03 * 255) ** 2
    vals = []
    for y in range(a.shape[0] - win + 1):
        for x in range(a.shape[1] - win + 1):
            p, q = a[y:y + win, x:x + win].ravel(), b[y:y + win, x:x + win].ravel()
            mp, mq = p.mean(), q.mean()
            vp = ((p - mp) ** 2).sum() / (n - 1)
            vq = ((q - mq) ** 2).sum() / (n - 1)
            cv = ((p - mp) * (q - mq)).sum() / (n - 1)
            vals.append((2 * mp * mq + c1) * (2 * cv + c2) / ((mp * mp + mq * mq + c1) * (vp + vq + c2)))
    return float(np.mean(vals))


def main():
    tmp = tempfile.mkdtemp(prefix="vmcompare-test-")
    P = lambda n: os.path.join(tmp, n)
    base = text_like()
    base.save(P("a.png"))
    base.save(P("same.png"))

    # identical
    rc, out, _ = run([P("a.png"), P("same.png"), "--json"])
    m = json.loads(out)
    assert rc == 0 and abs(m["ssim_gray"] - 1.0) < 1e-12 and m["bbox"] is None, m
    assert m["pixels_different_percent"] == 0.0

    # 1-pixel shift
    text_like(shift=1).save(P("shift.png"))
    rc, out, _ = run([P("a.png"), P("shift.png"), "--threshold", "0.99", "--json"])
    m = json.loads(out)
    assert rc == 1 and m["ssim_gray"] < 0.99, m

    # brightness +2/255
    arr = np.asarray(base, dtype=np.int16)
    Image.fromarray(np.clip(arr + 2, 0, 255).astype(np.uint8)).save(P("bright.png"))
    rc, out, _ = run([P("a.png"), P("bright.png"), "--threshold", "0.99", "--json"])
    m = json.loads(out)
    assert rc == 0 and m["ssim_gray"] > 0.99, m

    # different sizes
    Image.new("RGB", (100, 100)).save(P("small.png"))
    rc, _, err = run([P("a.png"), P("small.png")])
    assert rc == 2 and "different sizes" in err
    rc, _, _ = run([P("a.png"), P("missing.png")])
    assert rc == 2

    # changed rectangle: diff map and bbox
    ch = base.copy()
    ImageDraw.Draw(ch).rectangle([40, 30, 69, 49], fill=(200, 0, 0))  # x 40..69, y 30..49
    ch.save(P("rect.png"))
    rc, out, _ = run([P("a.png"), P("rect.png"), "--diff", P("diff.png"), "--json", "--tolerance", "2"])
    m = json.loads(out)
    # text pixels inside the rectangle already red-ish? white/black both differ from (200,0,0)
    assert m["bbox"] == [40, 30, 70, 50], m["bbox"]
    assert abs(m["pixels_different_percent"] - 30 * 20 / (200 * 120) * 100) < 1e-9
    d = np.asarray(Image.open(P("diff.png")))
    assert d.shape == (120, 200)
    assert d[:30].max() == 0 and d[:, :40].max() == 0 and d[50:].max() == 0 and d[:, 70:].max() == 0
    assert d[30:50, 40:70].min() > 0
    assert m["ssim_gray"] < 1.0

    # numpy SSIM equals naive implementation
    rng = np.random.default_rng(1)
    a = rng.uniform(0, 255, (24, 31))
    b = np.clip(a + rng.normal(0, 20, a.shape), 0, 255)
    assert abs(ssim_mod.ssim(a, b) - naive_ssim(a, b)) < 1e-9

    # noise tool
    da, db = P("da"), P("db")
    os.mkdir(da)
    os.mkdir(db)
    base.save(os.path.join(da, "x.png"))
    base.save(os.path.join(db, "x.png"))
    base.save(os.path.join(da, "y.png"))
    text_like(shift=1).save(os.path.join(db, "y.png"))
    out = io.StringIO()
    with contextlib.redirect_stdout(out):
        rc = noise_mod.main([da, db])
    assert rc == 0 and "minimum SSIM" in out.getvalue() and "x.png" in out.getvalue()

    # speed, 1920x1080
    rng = np.random.default_rng(2)
    big = rng.integers(0, 256, (1080, 1920, 3), dtype=np.uint8)
    big2 = big.copy()
    big2[100:200, 100:300] ^= 0x40
    Image.fromarray(big).save(P("big1.png"))
    Image.fromarray(big2).save(P("big2.png"))
    t = time.time()
    run([P("big1.png"), P("big2.png"), "--diff", P("bigdiff.png")])
    dt = time.time() - t
    print(f"1920x1080 compare incl. PNG load and diff save: {dt:.2f} s")
    assert dt < 3.0

    for f in os.listdir(tmp):
        fp = os.path.join(tmp, f)
        if os.path.isdir(fp):
            for g in os.listdir(fp):
                os.remove(os.path.join(fp, g))
            os.rmdir(fp)
        else:
            os.remove(fp)
    os.rmdir(tmp)
    print("all tests passed")


if __name__ == "__main__":
    main()
