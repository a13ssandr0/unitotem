#!/usr/bin/env python3
"""Host-side test of unitotem-update's Raspberry backend. No Raspberry, no root, no loop devices:
a fake FAT-like directory stands in for /boot/firmware, a synthetic GPT image (FAT + ext4 built with
mtools/mke2fs and dd'd into place) feeds `unitotem-release build-ab --arch arm64`, and fake-github.py
serves the result. What it does NOT prove: that the Pi firmware honours os_prefix / tryboot.txt.

  python3 tools/release/test_rpi_backend.py
"""
import importlib.machinery, importlib.util, json, os, subprocess, sys, tempfile, threading, time

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.abspath(os.path.join(HERE, "..", ".."))
ok = fail = 0


def check(name, cond, extra=""):
    global ok, fail
    if cond: ok += 1; print("PASS:", name)
    else: fail += 1; print("FAIL:", name, extra)


def sh(*cmd, **kw):
    return subprocess.run(cmd, check=True, capture_output=True, text=True, **kw)


loader = importlib.machinery.SourceFileLoader("uu", os.path.join(ROOT, "unitotem/files/unitotem-update"))
spec = importlib.util.spec_from_loader("uu", loader); uu = importlib.util.module_from_spec(spec); loader.exec_module(uu)

with tempfile.TemporaryDirectory() as td:
    bf = os.path.join(td, "firmware"); os.makedirs(bf + "/slota")
    open(bf + "/config.txt", "w").write("arm_64bit=1\n[all]\nos_prefix=slota/\nkernel=kernel8.img\ninitramfs initramfs8 followkernel\n[pi4]\narm_boost=1\n")
    for f in ("kernel8.img", "initramfs8"): open(f"{bf}/slota/{f}", "w").write("x" * 100)
    open(bf + "/slota/cmdline.txt", "w").write("console=tty1 root=LABEL=ROOT_A rootfstype=ext4 rootwait ro quiet unitotem.slot=a\n")
    dt = os.path.join(td, "dt"); os.makedirs(dt)
    state = os.path.join(td, "state"); run = os.path.join(td, "run"); os.makedirs(run)
    cmdline = os.path.join(td, "cmdline"); open(cmdline, "w").write("root=LABEL=ROOT_A unitotem.slot=a\n")
    reboots = os.path.join(td, "reboots")
    conf = dict(uu.CONF_DEFAULTS, UPDATE_BACKEND="rpi", UPDATE_BOOTFS=bf, UPDATE_DT_BOOTLOADER=dt, UPDATE_STATE_DIR=state,
                UPDATE_RUN_DIR=run, UPDATE_CMDLINE=cmdline, UPDATE_DATA=os.path.join(td, "data"),
                UPDATE_REBOOT_CMD=f"echo trial=$UNITOTEM_REBOOT_TRIAL >> {reboots}", UPDATE_HEALTH_URL="")

    uu.slot_check = lambda *a: None      # no real block device here
    check("rpi backend recognised", uu.need_backend(conf) == "rpi")
    check("default slot read from os_prefix", uu.be_default_slot(conf) == "a")

    # board without the EEPROM bootloader -> unsupported
    try: uu.need_backend(dict(conf, UPDATE_DT_BOOTLOADER=os.path.join(td, "nope"))); check("board without tryboot refused", False)
    except uu.Fail as e: check("board without tryboot refused", e.code == "backend-unsupported")

    # apply without reboot is refused on Raspberry
    st = {"a": {"version": "1", "valid": True, "confirmed": True}, "b": {"version": "2", "valid": True, "prepared": True}}
    uu.write_state(conf, "slots.json", st)
    class A: reboot = False; json = True
    try: uu.cmd_apply(A, conf); check("apply without --reboot refused", False)
    except uu.Fail as e: check("apply without --reboot refused", e.code == "needs-reboot")
    check("... and leaves no tryboot.txt", not os.path.exists(bf + "/tryboot.txt"))

    class B: reboot = True; json = True
    rc, out = uu.cmd_apply(B, conf)
    tb = open(bf + "/tryboot.txt").read()
    check("apply writes tryboot.txt with os_prefix=slotb/", "os_prefix=slotb/" in tb and "os_prefix=slota/" not in tb)
    check("tryboot.txt keeps the rest of the config", "[pi4]\narm_boost=1" in tb and "initramfs initramfs8 followkernel" in tb)
    check("config.txt (default) untouched during the trial", "os_prefix=slota/" in open(bf + "/config.txt").read())
    time.sleep(0.3)
    check("trial reboot requested (tryboot)", "trial=1" in (open(reboots).read() if os.path.exists(reboots) else ""))

    # now "booted into b": confirm promotes
    open(cmdline, "w").write("root=LABEL=ROOT_B unitotem.slot=b\n")
    out = uu.confirm_now(conf)
    check("confirm: config.txt points to slotb", "os_prefix=slotb/" in open(bf + "/config.txt").read())
    check("confirm: tryboot.txt removed", not os.path.exists(bf + "/tryboot.txt"))
    check("confirm: default read = b", uu.be_default_slot(conf) == "b")

    # rollback
    class R: reboot = True; json = True
    rc, out = uu.cmd_rollback(R, conf)
    check("rollback: config.txt goes back to slota", "os_prefix=slota/" in open(bf + "/config.txt").read())
    time.sleep(0.3)
    check("rollback: plain reboot (not tryboot)", open(reboots).read().strip().splitlines()[-1] == "trial=0")

    # first deploy: config.txt is still the FALLBACK's, tryboot.txt is the only full description of slot A
    open(bf + "/config.txt", "w").write("arm_64bit=1\nenable_uart=1\nkernel=recovery8.img\ninitramfs recovery-initrd.img followkernel\n")
    open(bf + "/tryboot.txt", "w").write("[all]\narm_64bit=1\nenable_uart=1\nos_prefix=slota/\nkernel=kernel8.img\ninitramfs initramfs8 followkernel\n")
    uu.be_set_default(conf, "a")
    cfg = open(bf + "/config.txt").read()
    check("first-deploy promotion: config.txt becomes the slot's full config", "kernel=kernel8.img" in cfg and "os_prefix=slota/" in cfg and "recovery8.img" not in cfg, cfg)
    check("first-deploy promotion: tryboot.txt removed", not os.path.exists(bf + "/tryboot.txt"))

    # whitelist import is repeatable: a change made between fetch and apply must reach the new slot
    data = conf["UPDATE_DATA"]; os.makedirs(data + "/upper/etc.a/unitotem"); os.makedirs(data + "/upper/etc.b")
    open(data + "/upper/etc.a/unitotem/update.conf", "w").write("v1\n")
    open(data + "/upper/etc.a/hostname", "w").write("kiosk\n")
    pl = os.path.join(td, "pl"); open(pl, "w").write("# c\nhostname\nunitotem*\nunitotem*/**\n")
    n1 = uu.import_whitelist(conf, "b", "a", pl)
    open(data + "/upper/etc.a/unitotem/update.conf", "w").write("v2\n")
    uu.import_whitelist(conf, "b", "a", pl)
    check("whitelist: first import", n1 >= 2 and open(data + "/upper/etc.b/hostname").read() == "kiosk\n")
    check("whitelist: re-import overwrites (change between fetch and apply)", open(data + "/upper/etc.b/unitotem/update.conf").read() == "v2\n")

    # a copy of an image-owned file that moved to /usr/share is never carried into the new slot (the image's own file is used)
    open(data + "/upper/etc.a/unitotem/config-extra.txt", "w").write("[pi4]\nhdmi_enable_4kp60=0\n")
    uu.import_whitelist(conf, "b", "a", pl)
    check("whitelist: legacy image-owned config-extra.txt is not imported", not os.path.exists(data + "/upper/etc.b/unitotem/config-extra.txt"))
    check("whitelist: the other unitotem files are still imported", open(data + "/upper/etc.b/unitotem/update.conf").read() == "v2\n")

    # ---- release builder (arm64) + bootfiles install, via the fake server ----
    MIB = 1 << 20
    fat = os.path.join(td, "fat.img"); sh("mkfs.fat", "-C", "-F32", "-n", "FIRMWARE", fat, "65536")
    src = os.path.join(td, "slotsrc"); os.makedirs(src + "/overlays")
    for f, c in (("kernel8.img", "K" * 5000), ("initramfs8", "I" * 7000), ("bcm2711-rpi-4-b.dtb", "D" * 300), ("overlays/vc4.dtbo", "O" * 80),
                 ("cmdline.txt", "console=tty1 root=LABEL=ROOT_A unitotem.slot=a\n")):
        open(os.path.join(src, f), "w").write(c)
    sh("mmd", "-i", fat, "::slota"); sh("mcopy", "-s", "-i", fat, src + "/.", "::slota/") if False else None
    for f in ("kernel8.img", "initramfs8", "bcm2711-rpi-4-b.dtb", "cmdline.txt"): sh("mcopy", "-i", fat, os.path.join(src, f), "::slota/")
    sh("mmd", "-i", fat, "::slota/overlays"); sh("mcopy", "-i", fat, src + "/overlays/vc4.dtbo", "::slota/overlays/")
    rootdir = os.path.join(td, "rootdir"); os.makedirs(rootdir + "/usr/share/unitotem"); open(rootdir + "/usr/share/unitotem/release-version", "w").write("2026.12\n")
    # Build image layout: ROOT_A shrunk to its minimum, partition = filesystem + 16 MiB (as the build leaves it).
    def arm_image(name, shrink):
        ext = os.path.join(td, name + "-ext.img"); sh("truncate", "-s", "64M", ext)
        sh("mke2fs", "-q", "-t", "ext4", "-L", "ROOT_A", "-d", rootdir, ext)
        if shrink:
            sh("e2fsck", "-fn", ext); sh("resize2fs", "-M", ext)
        p2 = (int(next(l for l in sh("tune2fs", "-l", ext).stdout.splitlines() if l.startswith("Block count")).split(":")[1]) * 4096
              + MIB - 1) // MIB + (16 if shrink else 0)
        img = os.path.join(td, name + ".img")
        sh("truncate", "-s", str(2048 * 512 + 64 * MIB + p2 * MIB + 4 * MIB), img)
        sh("sgdisk", "-Z", img); sh("sgdisk", "-n", "1:2048:+64M", "-t", "1:0700", "-c", "1:FIRMWARE", img)
        sh("sgdisk", "-n", f"2:0:+{p2}M", "-t", "2:8300", "-c", "2:ROOT_A", img)
        for p, f in ((1, fat), (2, ext)):
            info = sh("sgdisk", "-i", str(p), img).stdout
            first = int(next(l for l in info.splitlines() if l.startswith("First sector")).split(":")[1].split()[0])
            sh("dd", f"if={f}", f"of={img}", "bs=512", f"seek={first}", "conv=notrunc,sparse", "status=none")
        return img, p2 * MIB

    img, _ = arm_image("arm-shrunk", shrink=True)
    full_img, full_bytes = arm_image("arm-full", shrink=False)

    keys = os.path.join(td, "keys"); rel = os.path.join(td, "rel")
    R_ = os.path.join(HERE, "unitotem-release")
    sh(R_, "keygen", "--dir", keys, "--name", "root"); sh(R_, "keygen", "--dir", keys, "--name", "release")
    sh(R_, "sign-keys", "--root-key", keys + "/root.key", "--pub", keys + "/release.pub", "--seq", "1", "--out", td + "/keys.json")
    sh(R_, "build-ab", "--image", img, "--version", "2026.12", "--arch", "arm64", "--release-key", keys + "/release.key",
       "--keys-json", td + "/keys.json", "--out", rel)
    man = json.load(open(rel + "/v2026.12/manifest.json"))
    check("arm64 release has root and bootfiles", sorted(p["role"] for p in man["parts"]) == ["bootfiles", "root"])
    # The shrunk ROOT_A is grown to the 5 GiB slot: the root payload restores to a full-size filesystem.
    pc_raw = os.path.join(td, "root-restore.img"); pc = os.path.join(td, "root-restore.pc")
    with open(pc, "wb") as f: subprocess.run(["xz", "-dc", rel + "/v2026.12/root.ext4.pc.xz"], stdout=f, check=True)
    sh("truncate", "-s", str(5 * 1024 ** 3), pc_raw)
    sh("partclone.restore", "-C", "-q", "-L", "/dev/null", "-s", pc, "-O", pc_raw)
    blocks = int(next(l for l in sh("tune2fs", "-l", pc_raw).stdout.splitlines() if l.startswith("Block count")).split(":")[1])
    check("arm64 root payload restores to a 5 GiB filesystem", blocks * 4096 == 5 * 1024 ** 3, str(blocks))
    check("arm64 root payload: release-version intact", sh("debugfs", "-R", "cat /usr/share/unitotem/release-version", pc_raw).stdout.strip() == "2026.12")
    # Full-size ROOT_A (no shrink, no grow): the same release path with --slot-bytes equal to the partition.
    relf = os.path.join(td, "rel-full")
    sh(R_, "build-ab", "--image", full_img, "--version", "2026.12", "--arch", "arm64", "--slot-bytes", str(full_bytes),
       "--release-key", keys + "/release.key", "--keys-json", td + "/keys.json", "--out", relf)
    check("arm64 full-size ROOT_A: release built without grow", sorted(os.listdir(relf + "/v2026.12")) == sorted(os.listdir(rel + "/v2026.12")))

    port = 18099
    srv = subprocess.Popen([sys.executable, os.path.join(HERE, "fake-github.py"), "--root", rel, "--bind", "127.0.0.1", "--port", str(port)],
                           stderr=subprocess.DEVNULL)
    try:
        time.sleep(1)
        base = f"http://127.0.0.1:{port}/o/r/releases/latest/download/"
        uu.rpi_install_bootfiles(conf, "a", "b", man, base)
        check("bootfiles installed in slotb/", all(os.path.isfile(f"{bf}/slotb/{f}") for f in ("kernel8.img", "initramfs8", "bcm2711-rpi-4-b.dtb", "overlays/vc4.dtbo")))
        cl = open(bf + "/slotb/cmdline.txt").read()
        check("slotb cmdline.txt points to ROOT_B and slot=b", "root=LABEL=ROOT_B" in cl and "unitotem.slot=b" in cl and "ROOT_A" not in cl, cl)
        check("no temporary directory left behind", not any(n.endswith((".new", ".old")) for n in os.listdir(bf)))
        # corrupted asset is refused and leaves nothing behind
        bad = dict(man, parts=[dict(p, sha256="0" * 64) if p["role"] == "bootfiles" else p for p in man["parts"]])
        try: uu.rpi_install_bootfiles(conf, "a", "b", bad, base); check("corrupted asset refused", False)
        except uu.Fail as e: check("corrupted asset refused", e.code == "bad-checksum")
        check("... without touching the existing slotb", os.path.isfile(bf + "/slotb/kernel8.img") and not os.path.exists(bf + "/slotb.new"))
    finally:
        srv.terminate()

print(f"\n{ok} passed, {fail} failed")
sys.exit(1 if fail else 0)
