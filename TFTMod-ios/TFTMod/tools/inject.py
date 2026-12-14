#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""
inject.py - nhét dylib vào file IPA (chỉ dùng Python 3, không cần cài gì thêm)

Việc nó làm:
  1. Mở IPA ra
  2. Thêm lệnh nạp LC_LOAD_DYLIB vào binary chính (arm64)
  3. Chép TFTMod.dylib vào .app
  4. Xoá các dylib rác có sẵn (mặc định xoá TFTModIOS.dylib)
  5. Ghi thêm cvar UE vào uecommandline.txt (tuỳ chọn)
  6. Ký lại thì để Esign làm - script không ký

Cách dùng:
  python3 inject.py <file.ipa> <TFTMod.dylib>
  python3 inject.py game.ipa TFTMod.dylib -o game-mod.ipa
  python3 inject.py game.ipa TFTMod.dylib --no-cvars
"""

import argparse
import os
import plistlib
import shutil
import struct
import sys
import tempfile
import zipfile

MH_MAGIC_64 = 0xFEEDFACF
FAT_MAGIC = 0xCAFEBABE
FAT_MAGIC_64 = 0xCAFEBABF
LC_SEGMENT_64 = 0x19
LC_LOAD_DYLIB = 0xC
LC_LOAD_WEAK_DYLIB = 0x8000001F
CPU_TYPE_ARM64 = 0x0100000C

DEFAULT_CVARS = "t.MaxFPS=120,r.MobileHDR=1"


class Fail(Exception):
    pass


def log(msg):
    print("  " + msg, flush=True)


# ------------------------------------------------------------------ mach-o

def read_slice(data, want_cpu=CPU_TYPE_ARM64):
    """Trả về (base, cputype) của slice cần sửa."""
    magic = struct.unpack_from(">I", data, 0)[0]
    if magic in (FAT_MAGIC, FAT_MAGIC_64):
        n = struct.unpack_from(">I", data, 4)[0]
        off = 8
        picked = None
        for _ in range(n):
            if magic == FAT_MAGIC:
                cputype, cpusub, offset, size, align = struct.unpack_from(">iiIII", data, off)
                off += 20
            else:
                cputype, cpusub, offset, size, align, res = struct.unpack_from(">iiQQII", data, off)
                off += 32
            if cputype == want_cpu:
                picked = (offset, cputype)
        if picked is None:
            raise Fail("Không tìm thấy kiến trúc arm64 trong binary (app lạ?).")
        return picked
    little = struct.unpack_from("<I", data, 0)[0]
    if little == MH_MAGIC_64:
        cputype = struct.unpack_from("<i", data, 4)[0]
        return (0, cputype)
    raise Fail("Binary chính không phải Mach-O 64-bit.")


def parse_cmds(data, base):
    magic = struct.unpack_from("<I", data, base)[0]
    if magic != MH_MAGIC_64:
        raise Fail("Slice không phải Mach-O 64-bit little-endian.")
    cputype, cpusub, filetype, ncmds, sizeofcmds = struct.unpack_from("<iiIII", data, base + 4)
    hdr = base + 32
    cmds = []
    off = hdr
    for _ in range(ncmds):
        cmd, cmdsize = struct.unpack_from("<II", data, off)
        if cmdsize < 8 or off + cmdsize > hdr + sizeofcmds:
            raise Fail("Load command bị hỏng, dừng lại cho an toàn.")
        name = None
        if cmd in (LC_LOAD_DYLIB, LC_LOAD_WEAK_DYLIB):
            noff = struct.unpack_from("<I", data, off + 8)[0]
            raw = data[off + noff: off + cmdsize]
            name = raw.split(b"\x00")[0].decode("utf-8", "replace")
        cmds.append({"off": off, "cmd": cmd, "size": cmdsize, "name": name,
                     "bytes": bytes(data[off: off + cmdsize])})
        off += cmdsize
    return {"base": base, "hdr": hdr, "ncmds": ncmds,
            "sizeofcmds": sizeofcmds, "cmds": cmds}


def header_space_limit(data, info):
    """byte đầu tiên của section __TEXT (mốc không được ghi đè)."""
    limit = None
    for c in info["cmds"]:
        if c["cmd"] != LC_SEGMENT_64:
            continue
        seg = c["bytes"]
        if len(seg) < 72:
            continue
        segname = seg[8:24].split(b"\x00")[0].decode("ascii", "replace")
        if segname != "__TEXT":
            continue
        nsects = struct.unpack_from("<I", seg, 64)[0]
        for i in range(nsects):
            so = 72 + i * 80
            if len(seg) < so + 80:
                break
            sec_off = struct.unpack_from("<I", seg, so + 48)[0]
            sec_size = struct.unpack_from("<Q", seg, so + 40)[0]
            if sec_off > 0 and sec_size > 0:
                limit = sec_off if limit is None else min(limit, sec_off)
    return limit


def make_dylib_cmd(load_path):
    name = load_path.encode("utf-8") + b"\x00"
    size = (24 + len(name) + 7) & ~7
    body = struct.pack("<IIIIII", LC_LOAD_DYLIB, size, 24, 2, 0x10000, 0x10000)
    body += name + b"\x00" * (size - 24 - len(name))
    return body


def patch_binary(binary_path, load_path, remove_names):
    data = bytearray(open(binary_path, "rb").read())
    base, cputype = read_slice(data)
    info = parse_cmds(data, base)

    limit = header_space_limit(data, info)
    if limit is None:
        raise Fail("Không đọc được vùng header của __TEXT.")

    kept = []
    removed = []
    already = False
    for c in info["cmds"]:
        if c["name"]:
            if remove_names and os.path.basename(c["name"]) in remove_names:
                removed.append(c["name"])
                continue
            if c["name"] == load_path or os.path.basename(c["name"]) == os.path.basename(load_path):
                already = True
        kept.append(c["bytes"])

    newcmd = b"" if already else make_dylib_cmd(load_path)
    blob = b"".join(kept) + newcmd
    hdr = info["hdr"]
    if hdr + len(blob) > limit:
        raise Fail("Không đủ chỗ trong header để thêm lệnh nạp (%d > %d byte)."
                   % (len(blob), limit - hdr))

    # ghi lại load commands
    struct.pack_into("<II", data, base + 16, len(kept) + (0 if already else 1), len(blob))
    data[hdr: hdr + len(blob)] = blob
    # dọn phần đệm còn lại của vùng header
    for i in range(hdr + len(blob), limit):
        data[i] = 0

    open(binary_path, "wb").write(data)
    return {"already": already, "removed": removed, "load": load_path}


def verify(binary_path, load_path):
    data = open(binary_path, "rb").read()
    base, _ = read_slice(data)
    info = parse_cmds(data, base)
    names = [c["name"] for c in info["cmds"] if c["name"]]
    ok = any(n == load_path or (n and os.path.basename(n) == os.path.basename(load_path))
             for n in names)
    return ok, info["ncmds"], names


# ------------------------------------------------------------------ ipa

def extract(ipa, dst):
    with zipfile.ZipFile(ipa) as z:
        z.extractall(dst)


def find_app(root):
    payload = os.path.join(root, "Payload")
    if not os.path.isdir(payload):
        raise Fail("IPA không có thư mục Payload/.")
    for name in os.listdir(payload):
        if name.endswith(".app"):
            return os.path.join(payload, name)
    raise Fail("Không thấy .app trong Payload/.")


def patch_ue_cmdline(app_dir, cvars):
    p = os.path.join(app_dir, "uecommandline.txt")
    old = ""
    if os.path.exists(p):
        old = open(p, "r", encoding="utf-8", errors="replace").read().strip()
    if "-ExecCmds=" in old:
        log("uecommandline.txt đã có ExecCmds, giữ nguyên.")
        return
    new = (old + " " if old else "") + '-ExecCmds="%s"' % cvars
    open(p, "w", encoding="utf-8").write(new)
    log("uecommandline.txt -> " + new)


def zip_dir(src, out, exe_name):
    with zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED, compresslevel=6) as z:
        for root, dirs, files in os.walk(src):
            dirs.sort()
            for f in sorted(files):
                full = os.path.join(root, f)
                arc = os.path.relpath(full, src).replace(os.sep, "/")
                if os.path.islink(full):
                    continue
                mode = 0o644
                if f == exe_name or f.endswith(".dylib") or ("." not in f and "Frameworks" in arc):
                    mode = 0o755
                zi = zipfile.ZipInfo(arc, date_time=(2026, 1, 1, 0, 0, 0))
                zi.compress_type = zipfile.ZIP_DEFLATED
                zi.external_attr = (0o100000 | mode) << 16
                with open(full, "rb") as fh, z.open(zi, "w") as w:
                    shutil.copyfileobj(fh, w, 1024 * 1024)


def main():
    ap = argparse.ArgumentParser(description="Nhét dylib vào IPA để cài bằng Esign")
    ap.add_argument("ipa")
    ap.add_argument("dylib")
    ap.add_argument("-o", "--out", default=None)
    ap.add_argument("--load-path", default="@executable_path/TFTMod.dylib")
    ap.add_argument("--cvars", default=DEFAULT_CVARS)
    ap.add_argument("--no-cvars", action="store_true")
    ap.add_argument("--keep-junk", action="store_true", help="giữ lại TFTModIOS.dylib cũ")
    args = ap.parse_args()

    if not os.path.isfile(args.ipa):
        raise Fail("Không thấy file IPA: " + args.ipa)
    if not os.path.isfile(args.dylib):
        raise Fail("Không thấy file dylib: " + args.dylib)

    out = args.out or (os.path.splitext(args.ipa)[0] + "-mod.ipa")
    tmp = tempfile.mkdtemp(prefix="zkinject-")
    try:
        print("[1/5] Mở IPA ...", flush=True)
        extract(args.ipa, tmp)
        app = find_app(tmp)
        info = plistlib.load(open(os.path.join(app, "Info.plist"), "rb"))
        exe_name = info.get("CFBundleExecutable")
        if not exe_name:
            raise Fail("Info.plist không có CFBundleExecutable.")
        log("app: %s" % os.path.basename(app))
        log("bundle: %s" % info.get("CFBundleIdentifier"))
        log("binary: %s" % exe_name)

        print("[2/5] Chép dylib + sửa binary ...", flush=True)
        dst_dylib = os.path.join(app, os.path.basename(args.load_path))
        shutil.copyfile(args.dylib, dst_dylib)
        log("dylib -> %s (%.0f KB)" % (os.path.basename(dst_dylib),
                                       os.path.getsize(dst_dylib) / 1024.0))

        remove = set() if args.keep_junk else {"TFTModIOS.dylib"}
        if remove:
            for n in list(remove):
                p = os.path.join(app, n)
                if os.path.exists(p):
                    os.remove(p)
                    log("đã xoá dylib rác: " + n)

        res = patch_binary(os.path.join(app, exe_name), args.load_path, remove)
        if res["already"]:
            log("binary đã có lệnh nạp, không thêm nữa.")
        if res["removed"]:
            log("đã bỏ lệnh nạp cũ: " + ", ".join(res["removed"]))

        ok, ncmds, names = verify(os.path.join(app, exe_name), args.load_path)
        if not ok:
            raise Fail("Kiểm tra lại thất bại: không thấy lệnh nạp trong binary.")
        log("verify OK - %d load command, đã có %s" % (ncmds, args.load_path))

        if not args.no_cvars and args.cvars:
            print("[3/5] Thêm cvar UE ...", flush=True)
            patch_ue_cmdline(app, args.cvars)
        else:
            print("[3/5] Bỏ qua cvar.", flush=True)

        print("[4/5] Dọn chữ ký cũ ...", flush=True)
        sig = os.path.join(app, "_CodeSignature")
        if os.path.isdir(sig):
            shutil.rmtree(sig)
            log("đã xoá _CodeSignature (Esign sẽ ký lại)")

        print("[5/5] Đóng gói IPA ...", flush=True)
        zip_dir(tmp, out, exe_name)
        log("xong: %s (%.1f MB)" % (out, os.path.getsize(out) / 1048576.0))
        print("\nXONG. Giờ mở Esign -> ký file này -> cài lên máy.", flush=True)
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


if __name__ == "__main__":
    try:
        main()
    except Fail as e:
        print("\nLỖI: %s" % e, flush=True)
        sys.exit(1)
