#!/usr/bin/env python3
# SPDX-FileCopyrightText: 2026 Axion Co.
# SPDX-License-Identifier: GPL-3.0-or-later
"""Test of xlin-boot-entry against a directory standing in for the firmware variables and an image file as the disk.

Needs sfdisk and lsblk. Changes no firmware setting. The entry's bytes are decoded here independently of the tool.
That a real firmware accepts the entry is tested by base/scripts/boot-usb.py (QEMU + OVMF).
"""
import json
import os
import struct
import subprocess
import sys
import tempfile
import uuid

here = os.path.dirname(os.path.realpath(__file__))
tool = os.path.join(here, "xlin-boot-entry")
GLOBAL = "8be4df61-93ca-11d2-aa0d-00e098032b8c"
ESP = "C12A7328-F81F-11D2-BA4B-00A0C93EC93B"
fails = 0


def check(what, ok):
    global fails
    if not ok:
        fails += 1
    print("XLINOS-BOOTENTRY: %s %s" % ("PASS" if ok else "FAIL", what))


def option(label, guid=None):
    """Another system's load option: with an HD node for GUID, or only an end node."""
    path = b""
    if guid:
        path = struct.pack("<BBHIQQ16sBB", 4, 1, 42, 1, 2048, 1000, uuid.UUID(guid).bytes_le, 2, 2)
    path += struct.pack("<BBH", 0x7F, 0xFF, 4)
    return struct.pack("<IH", 1, len(path)) + (label + "\0").encode("utf-16-le") + path


with tempfile.TemporaryDirectory() as work:
    disk = os.path.join(work, "disk.img")
    with open(disk, "wb") as f:
        f.truncate(3 * 1024**3)
    esp_guid = str(uuid.uuid4())
    subprocess.run(["sfdisk", "--quiet", disk], check=True, text=True,
                   input=f"label: gpt\nsize=512MiB, type={ESP}, uuid={esp_guid}\ntype=linux\n")
    part = json.loads(subprocess.run(["sfdisk", "--json", disk], check=True, text=True,
                                     capture_output=True).stdout)["partitiontable"]["partitions"][0]
    store = os.path.join(work, "efivars")
    os.mkdir(store)

    def var(name):
        return os.path.join(store, f"{name}-{GLOBAL}")

    def put(name, value):
        with open(var(name), "wb") as f:
            f.write(struct.pack("<I", 7) + value)

    def get(name):
        with open(var(name), "rb") as f:
            return f.read()

    def order():
        data = get("BootOrder")[4:]
        return list(struct.unpack("<%dH" % (len(data) // 2), data))

    def add():
        return subprocess.run([tool, "--disk", disk, "--efivars", store], text=True, capture_output=True)

    r = add()
    check("an empty variable store is reported as not UEFI (exit 3)", r.returncode == 3 and not os.listdir(store))

    put("Boot0000", option("UiApp"))
    put("Boot0001", option("Windows Boot Manager", str(uuid.uuid4())))
    put("Boot0002", option("XlinOS", str(uuid.uuid4())))  # an older install, partition gone
    put("Boot0004", b"\x01")  # damaged
    put("BootOrder", struct.pack("<4H", 1, 2, 0, 4))
    keep = {n: get(n) for n in ("Boot0000", "Boot0001", "Boot0004")}

    r = add()
    check("adding the entry succeeds", r.returncode == 0)
    check("the old XlinOS entry of a vanished partition is gone, its number reused", "removing" in r.stdout
          and os.path.exists(var("Boot0002")))
    check("XlinOS is first, the others keep their order", order() == [2, 1, 0, 4])
    check("other entries are byte for byte unchanged", all(get(n) == v for n, v in keep.items()))

    data = get("Boot0002")
    attributes, active, path_len = struct.unpack_from("<IIH", data)
    check("variable attributes are NV+BS+RT and the entry is active", attributes == 7 and active == 1)
    label = "XlinOS\0".encode("utf-16-le")
    check("the description is XlinOS", data[10:10 + len(label)] == label)
    path = data[10 + len(label):]
    check("the path length field matches", path_len == len(path))
    kind, sub, length, number, start, size, signature, mbr, sigtype = struct.unpack_from("<BBHIQQ16sBB", path)
    check("HD node: partition 1 of this disk, by its GPT GUID",
          (kind, sub, length, number, mbr, sigtype) == (4, 1, 42, 1, 2, 2)
          and (start, size) == (part["start"], part["size"]) and str(uuid.UUID(bytes_le=signature)) == esp_guid)
    loader = "\\EFI\\XlinOS\\grubx64.efi\0".encode("utf-16-le")
    check("file node and end node",
          path[42:] == struct.pack("<BBH", 4, 4, 4 + len(loader)) + loader + struct.pack("<BBH", 0x7F, 0xFF, 4))

    before = sorted(os.listdir(store)), get("Boot0002")
    r = add()
    check("a second run adds no duplicate",
          r.returncode == 0 and (sorted(os.listdir(store)), get("Boot0002")) == before and order() == [2, 1, 0, 4])

    r = subprocess.run([tool, "--disk", disk], text=True, capture_output=True)
    check("without --efivars an image file is refused, so no real firmware is touched", r.returncode == 2)

print("XLINOS-BOOTENTRY: DONE failures=%d" % fails)
sys.exit(1 if fails else 0)
