r"""Restore the scenes the US release censored, from the "Breath of Fire IV
Uncensored" patcher (Navarchos, Lazarus_DS, FlamePurge; GPLv2), into this
checkout's own disc image, so the port recompiles and plays the uncensored
game.

    python tools/uncensor.py "<patcher folder>" [--jp "<Japanese Track 1 .bin>"]

Run from the top of the checkout after setup (disc/ extracted). The patcher
itself is not shipped with this project: the player supplies it. What this
does, as the patcher does it, but on the image in place:

- applies its xdelta patches (the patcher's xdelta3.exe) to GAME.EMI, AREAM027.EMI, AREAM031.EMI and AREAD157.EMI; its Identify
  patches are left out (the port restores Identify itself);
- copies the textures the patcher's transfer0 copies (AREAD013 into AREAM027);
- writes each file back into "Breath of Fire IV (Track 1).bin" (the original
  kept as "... (Track 1).bin.orig"): in its own sectors when its size is
  unchanged, else at the end of the track with the executable's file table
  (FILE_TABLE) pointed there; and into disc/;
- marks disc/.uncensored with the new executable's SHA-1 (setup accepts it)
  and removes overlays/ so setup extracts them again.

With --jp, the third scene too (Emperor Soniel's death, AREAD145.EMI), as
the patcher's transfer1 builds it from the Japanese release (SLPS-02728):
the US file's sections, the Japanese portraits and two pieces of the
scene's script, the patcher's byte and pointer fixes, then its xdelta; and
GAME2's pointer in GAME.EMI to the script's moved part.

Then run setup (or the installer) again to recompile.
"""
import hashlib
import os
import shutil
import subprocess
import sys

SECTOR = 2352
DATA = 24  # user data offset in a Mode 2 Form 1 sector
TRACK1 = "Breath of Fire IV (Track 1).bin"
TABLE = "tools/file_table.tsv"
FILE_TABLE_OFF = 0x80172C10 - 0x800F8800 + 0x800  # in SLUS_013.24 (loaded at 0x800f8800)

# The patcher's executable patches (SLUS_013.24*.xdelta) only move the file
# table's entries for its own rebuilt image (every file after a grown one a
# sector later): an image patched in place keeps the files where they are,
# so the executable takes only the moved files' new places.
PATCHES = [  # (xdelta, file under disc/)
    ("GAME.EMI.xdelta", "BIN/SYSTEM/GAME.EMI"),
    ("AREAM027.EMI.xdelta", "BIN/WORLD/AREAM027.EMI"),
    ("AREAM031.EMI.xdelta", "BIN/WORLD/AREAM031.EMI"),
    ("AREAD157.EMI.xdelta", "BIN/WORLD/AREAD157.EMI"),
]


def file_lbas():
    lbas = {}
    for line in open(TABLE, encoding="utf-8"):
        f = line.rstrip("\n").split("\t")
        if len(f) >= 3:
            lbas[f[2]] = (int(f[0], 16), int(f[1]))
    return lbas


def transfer0(src, dst):
    """transfer0.c: three runs of 16 x 20 bytes, every 64, AREAD013 -> AREAM027."""
    SB, TB = 0xA4000, 0xBB000
    s = open(src, "rb").read()
    t = bytearray(open(dst, "rb").read())
    for sbase, tbase in ((SB + 0x2C, TB + 0x1C14), (SB + 0x2C + 16 * 64, TB + 0x2814), (SB + 0x102C, None)):
        if tbase is None:
            tbase = TB + 0x2814 + 16 * 64
        for i in range(16):
            t[tbase + i * 64:tbase + i * 64 + 20] = s[sbase + i * 64:sbase + i * 64 + 20]
    open(dst, "wb").write(t)


def iso_file(image, path):
    """A file's bytes from a Mode 2 disc image, by its ISO 9660 path."""
    with open(image, "rb") as img:
        def read(lba, n):
            out = bytearray()
            for k in range((n + 2047) // 2048):
                img.seek((lba + k) * SECTOR + DATA)
                out += img.read(2048)
            return bytes(out[:n])

        pvd = read(16, 2048)
        lba = int.from_bytes(pvd[156 + 2:156 + 6], "little")
        size = int.from_bytes(pvd[156 + 10:156 + 14], "little")
        parts = path.upper().split("/")
        for depth, part in enumerate(parts):
            d = read(lba, size)
            i = 0
            found = False
            while i < len(d):
                n = d[i]
                if n == 0:
                    i = (i // 2048 + 1) * 2048
                    continue
                name = d[i + 33:i + 33 + d[i + 32]].decode("ascii", "replace").split(";")[0]
                if name == part:
                    lba = int.from_bytes(d[i + 2:i + 6], "little")
                    size = int.from_bytes(d[i + 10:i + 14], "little")
                    found = True
                    break
                i += n
            if not found:
                sys.exit("%s: %s not found" % (image, path))
        return read(lba, size)


def transfer1(us, jp):
    """transfer1.c: the third scene's AREAD145.EMI from the US and JP files."""
    JP_PORTRAIT, JP_INSERT0, JP_INSERT1, EN_JUMP = 0xD7800, 0xDFDDC, 0xDFE70, 0xD5800
    t = bytearray(us[:2048])
    addr = 0x800
    for i in range(11):
        size = int.from_bytes(us[0x10 + i * 16:0x14 + i * 16], "little")
        if size % 2048:
            size += 2048 - size % 2048
        t += us[addr:addr + size]
        addr += size
    t += jp[JP_PORTRAIT:JP_PORTRAIT + 28672]
    o = EN_JUMP
    for n in (2048, 3564):
        t += us[o:o + n]
        o += n
    t += jp[JP_INSERT0:JP_INSERT0 + 4]
    t += us[o:o + 144]
    o += 144
    t += jp[JP_INSERT1:JP_INSERT1 + 196]
    t += us[o:o + 6332]
    t[0xC0:0xC2] = b"\x00\x70"
    t[0xE0:0xE2] = b"\x4c\x22"
    fixes = {
        0xD1: [0xD6778, 0xD682C, 0xD6908, 0xD6A48, 0xD6BF4, 0xD6CE4, 0xD6DBC, 0xD6E80],
        0x8F: [0xD6D04], 0x8A: [0xD6D18], 0x5B: [0xD6DD4], 0x28: [0xD6DE8],
        0x12: [0xD6DEC, 0xD6E88, 0xD6EC8, 0xD6F28], 0xB8: [0xD6E8D],
        0x46: [0xD6E95, 0xD6EA9, 0xD6F3D], 0xA9: [0xD6ECD, 0xD6F35], 0x72: [0xD6F2D, 0xD6F41],
    }
    for value, offs in fixes.items():
        for off in offs:
            t[0x2000 + off] = value

    def bump(at):
        v = int.from_bytes(t[at:at + 4], "little") + 200
        t[at:at + 4] = v.to_bytes(4, "little")

    for off in (0xD6FA4, 0xD6FA8, 0xD6FB0, 0xD6FD8, 0xD6FFC, 0xD7030, 0xD7068, 0xD7E8C):
        bump(0x2000 + off)
    for off, n in ((0xD70C4, 12), (0xD7B10, 31), (0xD7E18, 23), (0xD820C, 13)):
        for j in range(n):
            at = 0x2000 + off + j * 4
            if int.from_bytes(t[at:at + 4], "little") > 0x801F1680:
                bump(at)
    return bytes(t)


def bcd(n):
    return ((n // 10) << 4) | (n % 10)


def write_sectors(img, lba, data, template):
    """data into sectors from lba (user data only), headers from template."""
    for k in range(0, len(data), 2048):
        chunk = data[k:k + 2048].ljust(2048, b"\0")
        sec = bytearray(template)
        a = lba + k // 2048 + 150
        sec[12:15] = bytes([bcd(a // 4500), bcd(a // 75 % 60), bcd(a % 75)])
        sec[DATA:DATA + 2048] = chunk
        img.seek((lba + k // 2048) * SECTOR)
        img.write(sec)


def main():
    args = sys.argv[1:]
    jp = None
    if "--jp" in args:
        k = args.index("--jp")
        jp = args[k + 1]
        del args[k:k + 2]
    if not args:
        sys.exit(__doc__)
    res = os.path.join(args[0], "resources")
    xd = os.path.join(res, "xdelta3.exe")
    if not os.path.exists(xd):
        sys.exit("not the patcher's folder (resources/xdelta3.exe missing)")
    if not os.path.exists("disc/SLUS_013.24"):
        sys.exit("run setup first (disc/ missing)")
    if os.path.exists("disc/.uncensored"):
        sys.exit("already uncensored (disc/.uncensored)")
    lbas = file_lbas()
    orig = TRACK1 + ".orig"
    if not os.path.exists(orig):
        shutil.copyfile(TRACK1, orig)
    tmp = "disc_uncensor_tmp"
    os.makedirs(tmp, exist_ok=True)
    out = {}
    for patch, path in PATCHES:
        dst = os.path.join(tmp, os.path.basename(path))
        subprocess.run([xd, "-d", "-f", "-s", os.path.join("disc", path), os.path.join(res, patch), dst], check=True)
        out[path] = dst
        print("patched", path)
    transfer0("disc/BIN/WORLD/AREAD013.EMI", out["BIN/WORLD/AREAM027.EMI"])
    print("transfer0: AREAD013 -> AREAM027")
    if jp:
        jp_file = iso_file(jp, "BIN/WORLD/AREAD145.EMI")
        built = os.path.join(tmp, "AREAD145tmp.EMI")
        open(built, "wb").write(transfer1(open("disc/BIN/WORLD/AREAD145.EMI", "rb").read(), jp_file))
        dst = os.path.join(tmp, "AREAD145.EMI")
        subprocess.run([xd, "-d", "-f", "-s", built, os.path.join(res, "AREAD145.EMI.xdelta"), dst], check=True)
        out["BIN/WORLD/AREAD145.EMI"] = dst
        print("third scene: AREAD145 from the Japanese release")
        # GAME2: GAME.EMI's pointer into the scene's script, 200 bytes on.
        game = out["BIN/SYSTEM/GAME.EMI"]
        game2 = os.path.join(tmp, "GAME2.EMI")
        subprocess.run([xd, "-d", "-f", "-s", game, os.path.join(res, "GAME2.EMI.xdelta"), game2], check=True)
        out["BIN/SYSTEM/GAME.EMI"] = game2
        print("third scene: GAME.EMI pointer")

    with open(TRACK1, "r+b") as img:
        img.seek(16 * SECTOR)
        template = img.read(SECTOR)  # a Form 1 data sector to copy headers from
        img.seek(0, 2)
        end = img.tell() // SECTOR
        slus = bytearray(open("disc/SLUS_013.24", "rb").read())
        moved = []
        for path, src in out.items():
            new = open(src, "rb").read()
            old_size = os.path.getsize(os.path.join("disc", path))
            index, lba = lbas[path]
            if (len(new) + 2047) // 2048 <= (old_size + 2047) // 2048:
                write_sectors(img, lba, new, template)
            else:
                at = FILE_TABLE_OFF + index * 4
                if int.from_bytes(slus[at:at + 4], "little") != lba:
                    sys.exit("the executable's file table does not hold %s at %d: not touching the image" % (path, lba))
                write_sectors(img, end, new, template)
                slus[at:at + 4] = end.to_bytes(4, "little")
                moved.append((path, lba, end))
                end += (len(new) + 2047) // 2048
        # The executable, found in the ISO directory (it is not in the game's
        # own table).
        write_sectors(img, slus_lba(img), bytes(slus), template)
    open("disc/SLUS_013.24", "wb").write(slus)
    for path, src in out.items():
        shutil.copyfile(src, os.path.join("disc", path))
    shutil.rmtree(tmp)
    for p, a, b in moved:
        print("moved", p, "from LBA", a, "to", b)
    sha = hashlib.sha1(bytes(slus)).hexdigest()
    open("disc/.uncensored", "w").write(sha + "\n")
    if os.path.isdir("overlays"):
        shutil.rmtree("overlays")
    print("uncensored; executable", sha, "- now run setup again to recompile")


def slus_lba(img):
    """The executable's LBA from the ISO 9660 root directory."""
    img.seek(16 * SECTOR + DATA)
    pvd = img.read(2048)
    root_lba = int.from_bytes(pvd[156 + 2:156 + 6], "little")
    root_len = int.from_bytes(pvd[156 + 10:156 + 14], "little")
    for s in range((root_len + 2047) // 2048):
        img.seek((root_lba + s) * SECTOR + DATA)
        d = img.read(2048)
        i = 0
        while i < len(d) and d[i]:
            n = d[i]
            name = d[i + 33:i + 33 + d[i + 32]].decode("ascii", "replace")
            if name.startswith("SLUS_013.24"):
                return int.from_bytes(d[i + 2:i + 6], "little")
            i += n
    sys.exit("SLUS_013.24 not found in the image's root directory")


if __name__ == "__main__":
    main()
