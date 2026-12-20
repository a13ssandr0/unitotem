#!/usr/bin/env python3
"""Splits a raw disk image read from stdin (or --file) into one sparse file per partition, without root.

  image-slice.py OUTDIR --size RAW_BYTES [--file IMAGE]

OUTDIR gets p<N> (partition N, N = its slot in the GPT or its MBR entry, sparse) and table.img (sparse, RAW_BYTES long, with the first
and the last MiB of the image: what sfdisk needs to read the table, GPT backup included). The whole stream is read to its end, so a
damaged compressed image is detected. Exit 0 ok, 1 unusable image, 2 write error (a full tmpfs). Used by image-lib.sh.
"""
import argparse
import errno
import os
import struct
import sys

CHUNK = 4 * 1024 * 1024
EDGE = 1024 * 1024
BLOCK = 64 * 1024
SECTOR = 512


def read_full(stream, n):
    parts = []
    while n > 0:
        b = stream.read(n)
        if not b:
            break
        parts.append(b)
        n -= len(b)
    return b"".join(parts)


def parse_table(head):
    """[(number, start_byte, size_byte)] from the primary GPT, else from the MBR entries."""
    if head[SECTOR:SECTOR + 8] == b"EFI PART":
        lba, count, esize = struct.unpack_from("<QII", head, SECTOR + 72)
        if esize < 128 or esize > 4096 or count > 1024 or lba * SECTOR + count * esize > len(head):
            raise ValueError("GPT entries outside the first MiB")
        out = []
        for i in range(count):
            e = head[lba * SECTOR + i * esize: lba * SECTOR + (i + 1) * esize]
            if e[:16] == b"\0" * 16:
                continue
            first, last = struct.unpack_from("<QQ", e, 32)
            if last < first:
                raise ValueError("GPT entry %d ends before it starts" % (i + 1))
            out.append((i + 1, first * SECTOR, (last - first + 1) * SECTOR))
        return out
    if head[510:512] != b"\x55\xaa":
        raise ValueError("no partition table")
    out = []
    for i in range(4):
        e = head[446 + 16 * i: 462 + 16 * i]
        if e[4] == 0:
            continue
        if e[4] in (0x05, 0x0F, 0x85):
            raise ValueError("extended partitions are not supported")
        start, sectors = struct.unpack_from("<II", e, 8)
        out.append((i + 1, start * SECTOR, sectors * SECTOR))
    return out


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("outdir")
    ap.add_argument("--size", type=int, required=True)
    ap.add_argument("--file")
    a = ap.parse_args()
    stream = open(a.file, "rb") if a.file else sys.stdin.buffer
    raw = a.size
    head = read_full(stream, EDGE)
    if len(head) < EDGE:
        print("image shorter than 1 MiB", file=sys.stderr)
        return 1
    try:
        parts = parse_table(head)
    except ValueError as e:
        print("image: %s" % e, file=sys.stderr)
        return 1
    parts.sort(key=lambda p: p[1])
    for i, (n, s, z) in enumerate(parts):
        if s + z > raw or (i and s < parts[i - 1][1] + parts[i - 1][2]):
            print("image: partition %d is outside the image or overlaps another" % n, file=sys.stderr)
            return 1
    fds = {}
    try:
        for n, s, z in parts:
            fd = os.open(os.path.join(a.outdir, "p%d" % n), os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
            os.ftruncate(fd, z)
            fds[n] = fd
        table = os.open(os.path.join(a.outdir, "table.img"), os.O_WRONLY | os.O_CREAT | os.O_TRUNC, 0o600)
        os.ftruncate(table, raw)
        os.pwrite(table, head, 0)
        pos = 0
        tail = b""
        chunk = head
        while chunk:
            end = pos + len(chunk)
            for n, s, z in parts:
                lo, hi = max(pos, s), min(end, s + z)
                for b in range(lo, hi, BLOCK):
                    blk = chunk[b - pos: min(b + BLOCK, hi) - pos]
                    if blk.strip(b"\0"):
                        os.pwrite(fds[n], blk, b - s)
            tail = (tail + chunk)[-EDGE:]
            pos = end
            chunk = read_full(stream, CHUNK)
        if pos != raw:
            print("image: %d bytes read, %d expected" % (pos, raw), file=sys.stderr)
            return 1
        os.pwrite(table, tail, raw - len(tail))
        os.close(table)
    except OSError as e:
        print("write error: %s" % os.strerror(e.errno or errno.EIO), file=sys.stderr)
        return 2
    finally:
        for fd in fds.values():
            os.close(fd)
    return 0


if __name__ == "__main__":
    sys.exit(main())
