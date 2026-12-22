r"""Extract a translation from a translated disc (a fan patch applied to the US
disc) into an editable table, pairing every game string with its translation.

    python -I tools/translation/extract.py <US track 1 .bin> <translated .bin> <out.tsv> [lang]

Neither disc is changed. The table holds text from the discs, so it stays out
of git (translations/ is ignored); each player builds it from their own discs.

Columns: key (FNV-1a 32 of the US bytes, hex), where (file:entry:index;
the index is the message id's low 12 bits),
en, translation. Text is UTF-8; game control codes and bytes with no letter
are written {xx} (hex). The translated disc's own codes for accented letters
(the PT-BR patch redraws [ \ ] _ ` { | } ~ < > as accents) are decoded with
the language's table below.
"""
import os
import struct
import sys

SECTOR = 2352
TEXT_BANKS = {0x80010000, 0x80017000, 0x801EB000}

# The PT-BR patch (nhojunior v1.1a): font cells redrawn as accented letters.
ACCENTS = {
    "pt-br": {0x5B: "ã", 0x5C: "â", 0x5D: "á", 0x5F: "ê", 0x60: "é", 0x7B: "ç",
              0x7C: "ó", 0x7D: "í", 0x7E: "ú", 0x3C: "ô", 0x3E: "õ"},
}


class Disc:
    def __init__(self, path, table):
        self.f = open(path, "rb")
        self.files = []
        for line in open(table):
            p = line.split()
            if len(p) >= 3 and p[1].isdigit():
                self.files.append((int(p[1]), p[2]))
        self.files.sort()

    def read(self, i):
        lba = self.files[i][0]
        n = self.files[i + 1][0] - lba if i + 1 < len(self.files) else 64
        out = bytearray()
        for k in range(min(n, 8192)):
            self.f.seek((lba + k) * SECTOR + 24)
            out += self.f.read(2048)
        return bytes(out)


def entries(d):
    count = struct.unpack_from("<I", d, 0)[0]
    if count > 64:
        return []
    out, at = [], 0x800
    for e in range(count):
        size, load, info, kind = struct.unpack_from("<IIIH", d, 0x10 + e * 16)
        out.append((load, d[at:at + size]))
        at += (size + 0x7FF) & ~0x7FF
    return out


def strings(bank):
    """A bank's strings: u16 offsets from its start, each string running to
    the next offset (strings may hold 00 as an operand)."""
    if len(bank) < 4:
        return []
    first = struct.unpack_from("<H", bank, 0)[0]
    n = first // 2
    if n == 0 or first > len(bank):
        return []
    offs = [struct.unpack_from("<H", bank, k * 2)[0] for k in range(n)]
    if any(o < first or o > len(bank) for o in offs):
        return []
    ends = sorted(set(offs + [len(bank)]))
    out = []
    for o in offs:
        e = ends[ends.index(o) + 1] if o in ends else len(bank)
        out.append(bank[o:e])
    return out


def inline_tails(raw, table, depth=0):
    """A string with its tail (19 lo hi: go on with message lo | hi << 8 of
    the same bank, docs/battle.md) written out, so the string stands alone:
    the translated bank's entries are not the ones loaded with the game."""
    out = bytearray()
    i = 0
    while i < len(raw):
        c = raw[i]
        if c == 0:
            break
        if c == 0x19 and depth < 4 and i + 2 < len(raw):
            entry = (raw[i + 1] | raw[i + 2] << 8) & 0xFFF
            if entry < len(table):
                out += inline_tails(table[entry], table, depth + 1)
                break
        # A code's operand bytes go with it: they may be 00 (17 C 00, the
        # speaker), which is not the string's end.
        n = 1 + CODE_OPERANDS.get(c, 0)
        out += raw[i:i + n]
        i += n
    return bytes(out)


# Operand bytes after a control code, as the US strings use them (a 00 is
# only ever seen right after these): 17 the speaker (object, mode), 09 its
# two, 04 a name, 05 a colour, 07 a number, 0c 14 15 1c their one byte.
CODE_OPERANDS = {0x17: 2, 0x09: 2, 0x04: 1, 0x05: 1, 0x07: 1, 0x0C: 1, 0x14: 1, 0x15: 1, 0x1C: 1}


def fnv(b):
    h = 0x811C9DC5
    for c in b:
        h = ((h ^ c) * 0x01000193) & 0xFFFFFFFF
    return h


def text(b, accents):
    out = []
    for c in b.rstrip(b"\0"):
        if c in accents:
            out.append(accents[c])
        elif 0x20 <= c < 0x7F and c not in (0x7B, 0x7D, 0x5C, 0x09):
            out.append(chr(c))
        else:
            out.append("{%02x}" % c)
    return "".join(out)


def main():
    us_bin, tr_bin, out_path = sys.argv[1:4]
    lang = sys.argv[4] if len(sys.argv) > 4 else "pt-br"
    accents = ACCENTS.get(lang, {})
    here = os.path.dirname(os.path.abspath(__file__))
    table = os.path.join(here, "..", "file_table.tsv")
    us, tr = Disc(us_bin, table), Disc(tr_bin, table)
    rows, seen = [], set()
    for i, (lba, name) in enumerate(us.files):
        if not name.endswith(".EMI"):
            continue
        a, b = us.read(i), tr.read(i)
        if a == b:
            continue
        for e, ((la, da), (lb, db)) in enumerate(zip(entries(a), entries(b))):
            if la not in TEXT_BANKS or da == db:
                continue
            tb = strings(db)
            for k, (sa, sb) in enumerate(zip(strings(da), tb)):
                key = fnv(sa)
                sb = inline_tails(sb, tb)
                # The same English may be translated differently by place: a
                # row per (text, index in its bank), the index being the
                # message id's low 12 bits the game asks with.
                if sa == sb or (key, k) in seen:
                    continue
                seen.add((key, k))
                rows.append("%08x\t%s:%d:%d\t%s\t%s" % (key, name.split("/")[-1], e, k, text(sa, {}), text(sb, accents)))
    os.makedirs(os.path.dirname(os.path.abspath(out_path)), exist_ok=True)
    base = os.path.splitext(out_path)[0]
    # Item, weapon, armour, accessory and skill names: INIT.EMI's entry at
    # 0x80021800, a block with its own offset tables, the same size in both
    # discs, swapped whole (<lang>.names: u32 load address, then the bytes).
    init = next(i for i, (_, n) in enumerate(us.files) if n.endswith("SYSTEM/INIT.EMI"))
    us_names = [d for la, d in entries(us.read(init)) if la == 0x80021800]
    tr_names = [d for la, d in entries(tr.read(init)) if la == 0x80021800]
    if us_names and tr_names and len(us_names[0]) == len(tr_names[0]):
        with open(base + ".names", "wb") as f:
            f.write(struct.pack("<I", 0x80021800) + tr_names[0])
        print("names block -> %s.names" % base)
    # Enemy names: the BWORLD records (0x108 bytes from entry offset 0xa0, the
    # 8-byte name at +0); drawn translated, never changed in the battle (the
    # port keys enemy moods by the US names).
    enemies = {}
    for i, (lba, name) in enumerate(us.files):
        if "/BWORLD/" not in name:
            continue
        a, b = us.read(i), tr.read(i)
        for (la, da), (lb, db) in zip(entries(a), entries(b)):
            if la != 0x801F5800 or da == db:
                continue
            at = 0xA0
            while at + 0x108 <= min(len(da), len(db)):
                na, nb = da[at:at + 8].split(b"\x00")[0], db[at:at + 8].split(b"\x00")[0]
                if na and nb and na != nb and all(0x20 <= c < 0x7F for c in na):
                    enemies.setdefault(na, nb)
                at += 0x108
    with open(base + ".enemies.tsv", "w", encoding="utf-8", newline="\n") as f:
        f.write("en\t%s\n" % lang)
        for na, nb in sorted(enemies.items()):
            f.write("%s\t%s\n" % (text(na, {}), text(nb, accents)))
    print("%d enemy names -> %s.enemies.tsv" % (len(enemies), base))
    # The translated disc's font page (INIT.EMI, the VRAM block at x 960),
    # with its accented cells, beside the table: the port draws with it until
    # its own font has every letter.
    init = next(i for i, (_, n) in enumerate(tr.files) if n.endswith("SYSTEM/INIT.EMI"))
    d = tr.read(init)
    count = struct.unpack_from("<I", d, 0)[0]
    at = 0x800
    for e in range(count):
        size, load, info, kind = struct.unpack_from("<IIIH", d, 0x10 + e * 16)
        if kind == 3 and load >> 24 == 0x1E:
            font = os.path.splitext(out_path)[0] + ".font"
            with open(font, "wb") as f:
                f.write(struct.pack("<I", load) + d[at:at + size])
            print("font page -> %s" % font)
        at += (size + 0x7FF) & ~0x7FF
    with open(out_path, "w", encoding="utf-8", newline="\n") as f:
        f.write("key\twhere\ten\t%s\n" % lang)
        f.write("\n".join(rows) + "\n")
    print("%d strings -> %s" % (len(rows), out_path))


if __name__ == "__main__":
    main()
