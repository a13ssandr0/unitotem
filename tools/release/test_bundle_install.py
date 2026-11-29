#!/usr/bin/env python3
"""Host-side test of `unitotem-update install-bundle`: the bundle members are read like the release assets of an
online fetch. Throwaway keys, a synthetic release (one xz root part) and a stand-in block device (a regular file);
the slot tools (partclone, e2fsck, tune2fs, mount) are replaced, everything else (signatures, manifest checks,
tar member rules, not-newer, arch, upload directory, file removal) is the real code. No real path is touched.

  python3 tools/release/test_bundle_install.py
"""
import argparse, hashlib, importlib.machinery, importlib.util, io, json, os, shutil, subprocess, sys, tarfile, tempfile, time

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
REL = os.path.join(HERE, "unitotem-release")
ok = fail = 0


def check(name, cond, extra=""):
    global ok, fail
    if cond: ok += 1; print("PASS:", name)
    else: fail += 1; print("FAIL:", name, extra)


loader = importlib.machinery.SourceFileLoader("uu", os.path.join(ROOT, "unitotem/files/unitotem-update"))
spec = importlib.util.spec_from_loader("uu", loader); uu = importlib.util.module_from_spec(spec); loader.exec_module(uu)
real_subprocess = uu.subprocess


def sh(*cmd):
    return subprocess.run(cmd, check=True, capture_output=True, text=True)


with tempfile.TemporaryDirectory() as td:
    tempfile.tempdir = td
    P = lambda *p: os.path.join(td, *p)
    for d in ("keys", "state", "run", "up", "src", "etc", "other"):
        os.makedirs(P(d))
    sh(REL, "keygen", "--dir", P("keys"), "--name", "root"); sh(REL, "keygen", "--dir", P("keys"), "--name", "release")
    sh(REL, "keygen", "--dir", P("keys"), "--name", "rogue")
    sh(REL, "sign-keys", "--root-key", P("keys/root.key"), "--pub", P("keys/release.pub"), "--seq", "1", "--out", P("src/keys.json"))
    os.makedirs(P("kd")); open(P("kd/root.pub"), "w").write(open(P("keys/root.pub")).read())
    open(P("cmdline"), "w").write("root=LABEL=ROOT_A unitotem.slot=a\n")
    open(P("curver"), "w").write("2026.11\n")
    dev = P("slotdev"); open(dev, "wb").close()

    payload = os.urandom(300000)
    root_xz = subprocess.run(["xz", "-c"], input=payload, capture_output=True, check=True).stdout

    def signed(path, key):
        sh("openssl", "pkeyutl", "-sign", "-inkey", key, "-rawin", "-in", path, "-out", path + ".sig")

    def make_release(version="2026.12", arch="amd64", part=root_xz, key=None):
        r = P("rel-" + version + arch + ("-rogue" if key else "")); os.makedirs(r, exist_ok=True)
        open(r + "/root.ext4.pc.xz", "wb").write(part)
        man = {"schema": 1, "version": version, "channel": "stable", "arch": arch, "layout": 2, "min_updater": 1,
               "built": "2026-11-29T10:00:00Z",
               "parts": [{"file": "root.ext4.pc.xz", "role": "root", "size": len(root_xz), "sha256": hashlib.sha256(root_xz).hexdigest()}]}
        open(r + "/manifest.json", "w").write(json.dumps(man, indent=1, sort_keys=True))
        signed(r + "/manifest.json", key or P("keys/release.key"))
        for n in ("keys.json", "keys.json.sig"):
            open(f"{r}/{n}", "wb").write(open(P("src", n), "rb").read())
        return r

    def bundle(name, rel, order=None, extra=(), tamper=None, drop=None):
        """Write a bundle tar into the upload dir; `extra` = (name, bytes) members, `tamper` = {member: bytes}."""
        path = P("up", name)
        members = order or ["manifest.json", "manifest.json.sig", "keys.json", "keys.json.sig", "root.ext4.pc.xz"]
        with tarfile.open(path, "w") as tf:
            for m in members:
                if m == drop: continue
                data = (tamper or {}).get(m) or open(os.path.join(rel, m), "rb").read()
                ti = tarfile.TarInfo(m); ti.size = len(data); ti.mtime = 1
                tf.addfile(ti, io.BytesIO(data))
            for n, data in extra:
                ti = tarfile.TarInfo(n); ti.size = len(data); tf.addfile(ti, io.BytesIO(data))
        return path

    conf = dict(uu.CONF_DEFAULTS, UPDATE_STATE_DIR=P("state"), UPDATE_RUN_DIR=P("run"), UPDATE_KEYS_DIR=P("kd"),
                UPDATE_UPLOAD_DIR=P("up"), UPDATE_CMDLINE=P("cmdline"), UPDATE_VERSION_FILE=P("curver"), UPDATE_ARCH="amd64",
                UPDATE_BACKEND="grub", UPDATE_DATA=P("etc"), UPDATE_HEALTH_URL="")

    # stand-ins for the slot tools; the written bytes land in a regular file
    log = []
    class Shim:
        def __getattr__(self, n): return getattr(real_subprocess, n)
        def run(self, cmd, *a, **k):
            if cmd[0] == "umount":                      # the stand-in mount left plain files in the directory
                shutil.rmtree(cmd[1]); os.makedirs(cmd[1])
            if cmd[0] in ("findmnt", "umount", "sync"):
                return real_subprocess.CompletedProcess(cmd, 1 if cmd[0] == "findmnt" else 0, b"", b"")
            return real_subprocess.run(cmd, *a, **k)
        def Popen(self, cmd, *a, **k):
            if cmd[0] == "partclone.restore":
                return real_subprocess.Popen(["dd", "of=" + cmd[cmd.index("-o") + 1], "status=none"], *a, **k)
            return real_subprocess.Popen(cmd, *a, **k)
    def run_out(*cmd, check=True):
        log.append(cmd[0])
        if cmd[0] == "mount":
            os.makedirs(cmd[-1] + "/usr/share/unitotem"); os.makedirs(cmd[-1] + "/usr/lib/systemd")
            open(cmd[-1] + "/usr/share/unitotem/release-version", "w").write(state["ver"] + "\n")
            open(cmd[-1] + "/usr/lib/systemd/systemd", "w").write("x")
        return ""
    class Iof:
        def __init__(self, *a): pass
        def apply(self): pass
        def restore(self): pass
    state = {"ver": "2026.12"}
    uu.subprocess = Shim(); uu.run_out = run_out; uu.slot_dev = lambda s: dev; uu.io_friendly = Iof
    uu.prepare_overlays = lambda *a: 0; uu.backend = lambda c: "grub"

    def install(path, force=False, c=conf):
        a = argparse.Namespace(file=path, foreground=True, force=force)
        try:
            rc, out = uu.cmd_install_bundle(a, c)
            return rc, out
        except uu.Fail as e:
            return e.rc, {"error_code": e.code}

    def reset():
        open(dev, "wb").close(); log.clear()
        for n in ("slots.json", "last-result.json", "pending.json"):
            try: os.unlink(P("state", n))
            except OSError: pass

    rel = make_release()
    # --- good bundle
    reset(); b = bundle("good.update", rel)
    rc, out = install(b)
    check("good bundle: fetched into the other slot", rc == 0 and out.get("fetched") and out["slot"] == "b" and out["version"] == "2026.12", (rc, out))
    check("good bundle: the payload reached the slot device", open(dev, "rb").read() == payload)
    check("good bundle: slot B recorded valid", uu.read_state(conf, "slots.json")["b"].get("valid") is True)
    check("good bundle: last-result ok", uu.read_state(conf, "last-result.json")["result"] == "ok")
    check("good bundle: file removed afterwards", not os.path.exists(b))

    def refused(name, code, mk, force=False, c=conf, **kw):
        reset(); path = mk()
        rc, out = install(path, force, c)
        check(f"{name}: refused with {code}", out.get("error_code") == code and rc != 0, (rc, out))
        if code in ("bad-checksum", "write-failed"):   # the write began: the slot must not be left marked valid
            check(f"{name}: slot B not valid", not uu.read_state(conf, "slots.json")["b"].get("valid"))
        else:
            check(f"{name}: slot device untouched", os.path.getsize(dev) == 0, os.path.getsize(dev))
        check(f"{name}: file removed afterwards", not os.path.lexists(path))

    other_xz = subprocess.run(["xz", "-c"], input=os.urandom(1000), capture_output=True, check=True).stdout
    refused("replaced part (valid xz, other content)", "bad-checksum", lambda: bundle("t1.update", rel, tamper={"root.ext4.pc.xz": other_xz}))
    refused("corrupted part (flipped byte)", "write-failed", lambda: bundle("t1b.update", rel, tamper={"root.ext4.pc.xz": root_xz[:-1] + bytes([root_xz[-1] ^ 1])}))
    refused("tampered manifest", "bad-manifest-signature", lambda: bundle("t2.update", rel, tamper={"manifest.json": open(rel + "/manifest.json", "rb").read().replace(b"2026.12", b"2027.01")}))
    rogue = make_release("2026.12", key=P("keys/rogue.key"))
    refused("manifest signed by an unauthorised key", "bad-manifest-signature", lambda: bundle("t2b.update", rogue))
    refused("missing member", "bad-bundle", lambda: bundle("t3.update", rel, drop="root.ext4.pc.xz"))
    refused("extra member", "bad-bundle", lambda: bundle("t4.update", rel, extra=[("extra.bin", b"x")]))
    refused("path traversal member", "bad-bundle", lambda: bundle("t5.update", rel, extra=[("../evil", b"x")]))
    refused("subdirectory member", "bad-bundle", lambda: bundle("t5b.update", rel, extra=[("d/evil", b"x")]))
    def notatar():
        p = P("up", "t6.update"); open(p, "wb").write(b"not a tar" * 100); return p
    refused("not a tar", "bad-bundle", notatar)
    def gz():
        p = P("up", "t6b.update"); bundle("t6c.update", rel)
        subprocess.run(["gzip", "-c", P("up", "t6c.update")], stdout=open(p, "wb")); os.unlink(P("up", "t6c.update")); return p
    refused("compressed tar", "bad-bundle", gz)
    def link():
        real = P("other", "real.update"); bundle("real.update", rel); os.rename(P("up", "real.update"), real)
        p = P("up", "link.update"); os.symlink(real, p); return p
    reset(); lp = link(); rc, out = install(lp)
    check("symlink FILE: refused with bundle-path", out.get("error_code") == "bundle-path", (rc, out))
    check("symlink FILE: link removed, target kept", not os.path.lexists(lp) and os.path.exists(P("other", "real.update")))
    reset(); outside = P("other", "out.update"); bundle("o.update", rel); os.rename(P("up", "o.update"), outside)
    rc, out = install(outside)
    check("FILE outside the upload dir: refused with bundle-path", out.get("error_code") == "bundle-path", (rc, out))
    check("FILE outside the upload dir: left alone", os.path.exists(outside))
    rc, out = install(P("up", "..", "other", "out.update"))
    check("path with .. : refused with bundle-path", out.get("error_code") == "bundle-path" and os.path.exists(outside), (rc, out))
    rc, out = install(P("up", "missing.update"))
    check("missing FILE: bundle-path", out.get("error_code") == "bundle-path", (rc, out))

    # --- not newer / force / arch
    open(P("curver"), "w").write("2026.12\n")
    refused("not newer", "not-newer", lambda: bundle("n1.update", rel))
    reset(); b = bundle("n2.update", rel); rc, out = install(b, force=True)
    check("not newer with --force: installed", rc == 0 and out.get("fetched"), (rc, out))
    check("not newer with --force: file removed", not os.path.exists(b))
    open(P("curver"), "w").write("2026.11\n")
    rel_arm = make_release("2026.12", arch="arm64")
    refused("wrong arch", "arch-mismatch", lambda: bundle("a1.update", rel_arm))

    # --- stale uploads are removed at the start of a run
    old = P("up", "stale.update"); open(old, "wb").write(b"x"); os.utime(old, (time.time() - 3 * 86400,) * 2)
    fresh = P("up", "fresh.keep"); open(fresh, "wb").write(b"x")
    reset(); install(bundle("s.update", rel))
    check("stale upload (older than a day) removed", not os.path.exists(old))
    check("fresh upload left alone", os.path.exists(fresh)); os.unlink(fresh)

    # --- upload dir created 0700 when missing; status exposes it
    c2 = dict(conf, UPDATE_UPLOAD_DIR=P("newup", "upload"))
    os.makedirs(P("newup"))
    install(P("newup", "upload", "x.update"), c=c2)
    check("upload dir created 0700", os.path.isdir(P("newup", "upload")) and (os.stat(P("newup", "upload")).st_mode & 0o777) == 0o700)
    rc, st = uu.cmd_status(argparse.Namespace(), conf)
    check("status carries upload_dir", st.get("upload_dir") == conf["UPDATE_UPLOAD_DIR"])

    # --- detached variant: unit name and reply (systemd-run recorded, not run)
    started = []
    uu.run_out = lambda *c, check=True: started.append(c) or ""
    uu.op_running = lambda c: None
    b = bundle("d.update", rel)
    rc, out = uu.cmd_install_bundle(argparse.Namespace(file=b, foreground=False, force=True), conf)
    check("detached: started reply", rc == 0 and out == {"started": True, "unit": "unitotem-update-install-bundle"}, out)
    check("detached: unit runs the foreground variant with --force and `--` before the file", started and started[0][0] == "systemd-run"
          and "--foreground" in started[0] and "--force" in started[0] and started[0][-2:] == ("--", b), started)
    uu.op_running = lambda c: 123
    try: uu.cmd_install_bundle(argparse.Namespace(file=b, foreground=False, force=False), conf); code = None
    except uu.Fail as e: code = e.code
    check("detached while busy: busy, file removed", code == "busy" and not os.path.exists(b), code)

print(f"\n{ok} passed, {fail} failed")
sys.exit(1 if fail else 0)
