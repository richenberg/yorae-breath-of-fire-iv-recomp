r"""Extract every texture of the US disc for upscaling.

    python tools/assets/extract_textures.py <US track 1 .bin> <out dir>

Reads tools/file_table.tsv, opens each EMI container (docs/disc-files.md) and
writes <out>/disco/<FOLDER>/<FILE>/eNN_x<X>_{4,8,16}bpp.png for every
texture block (entry type 3), plus cluts.png when the file has colour tables,
and <out>/disco/LEIAME.txt. The depth of a texture is not stored with it, so
all three decodings are written. The files come from the player's own disc:
they stay out of git.
"""
import os
import struct
import sys

from PIL import Image

SECTOR = 2352
DATA_OFF = 24
CLUT_KIND = 0x80036400
TABLE = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..", "file_table.tsv")

LEIAME = """\
Texturas do disco de Breath of Fire IV, extraidas para ampliacao (upscale).

Estrutura
  disco/<PASTA>/<ARQUIVO>/   uma pasta por arquivo do disco (ex.: WORLD/AREAE030).
  eNN                        numero da entrada (bloco de textura) dentro do arquivo.
  x<X>                       coluna de VRAM (em halfwords de 16 bits) onde o bloco
                             e carregado no jogo.
  cluts.png                  paletas (CLUTs) do arquivo: cada linha e uma paleta de
                             256 cores (quadrados de 4x4 px), para recolorir.

Tres versoes por bloco
  eNN_x<X>_4bpp.png   lido como 4 bits por pixel (16 cores)
  eNN_x<X>_8bpp.png   lido como 8 bits por pixel (256 cores)
  eNN_x<X>_16bpp.png  lido como cor direta de 15 bits
Apenas UMA delas e a "certa" para cada textura; as outras parecem ruido.
Em geral 4bpp serve para sprites e 8bpp para cenarios (fundos).

Cores
  Quando o arquivo tem paleta, usamos a primeira (CLUT 0); sem paleta, tons de
  cinza. Em ambos os casos as cores sao um palpite: o jogo escolhe a paleta
  certa por textura, e isso nao fica gravado junto do bloco.

Cores reais
  O despejador dentro do jogo (Painel -> "Gravar texturas", grava em
  upscale/texturas/) captura as texturas com as cores verdadeiras, do jeito que
  sao desenhadas.
"""


def read_sectors(f, lba, nbytes):
    """Read nbytes of user data starting at logical sector lba."""
    out = bytearray()
    n = (nbytes + 2047) // 2048
    f.seek(lba * SECTOR)
    raw = f.read(n * SECTOR)
    for i in range(len(raw) // SECTOR):
        out += raw[i * SECTOR + DATA_OFF:i * SECTOR + DATA_OFF + 2048]
    return bytes(out[:nbytes])


def parse_emi(f, lba):
    """Return the entries (offset, size, kind, info, type), or None when the
    file is not an EMI."""
    head = read_sectors(f, lba, 0x800)
    if len(head) < 0x800 or head[8:16] != b"MATH_TBL":
        return None
    count = struct.unpack_from("<I", head, 0)[0]
    if count == 0 or count > 127:
        return None
    entries = []
    off = 0x800
    for i in range(count):
        size, kind, info, typ = struct.unpack_from("<IIIH", head, 0x10 + i * 16)
        entries.append((off, size, kind, info, typ))
        off += (size + 2047) & ~2047
    return entries


def color(c):
    """15-bit PS1 colour -> RGBA; 0x0000 is transparent."""
    r, g, b = c & 31, (c >> 5) & 31, (c >> 10) & 31
    r, g, b = (r << 3) | (r >> 2), (g << 3) | (g >> 2), (b << 3) | (b >> 2)
    return (r, g, b, 0 if c == 0 else 255)


def layout(data, kind):
    """Assemble 32x32-halfword tiles into rows of halfwords.
    Returns (width in halfwords, height, list of row bytearrays)."""
    ntiles = len(data) // 2048
    across = (kind >> 8) & 0xFF
    if across == 0:
        across = ntiles
    bands = (ntiles + across - 1) // across
    w, h = across * 32, bands * 32
    rows = [bytearray(w * 2) for _ in range(h)]
    for t in range(ntiles):
        tx, ty = (t % across) * 32, (t // across) * 32
        tile = data[t * 2048:(t + 1) * 2048]
        for r in range(32):
            rows[ty + r][tx * 2:(tx + 32) * 2] = tile[r * 64:(r + 1) * 64]
    return w, h, rows


def make_image(w, h, rows, bpp, pal):
    """Decode rows of halfwords at the given depth. pal: list of RGBA or None."""
    if bpp == 16:
        img = Image.new("RGBA", (w, h))
        px = []
        for row in rows:
            px += [color(c) for c in struct.unpack("<%dH" % w, row)]
        img.putdata(px)
        return img
    if bpp == 4:
        iw = w * 4
        palette = [pal[i] if pal else (i * 17, i * 17, i * 17, 255) for i in range(16)]
        px = []
        for row in rows:
            for b in row:
                px.append(palette[b & 15])
                px.append(palette[b >> 4])
    else:
        iw = w * 2
        palette = [pal[i] if pal else (i, i, i, 255) for i in range(256)]
        px = [palette[b] for row in rows for b in row]
    img = Image.new("RGBA", (iw, h))
    img.putdata(px)
    return img


def write_cluts(data, path):
    n = len(data) // 512
    img = Image.new("RGBA", (256 * 4, n * 4))
    px = []
    for k in range(n):
        cols = [color(c) for c in struct.unpack_from("<256H", data, k * 512)]
        for _ in range(4):
            for c in cols:
                px += [c] * 4
    img.putdata(px)
    img.save(path)


def process(f, lba, path, outdir, stats):
    entries = parse_emi(f, lba)
    if entries is None:
        return
    stats["emi"] += 1
    cluts = [e for e in entries if e[2] == CLUT_KIND and e[1] >= 512]
    textures = [(i, e) for i, e in enumerate(entries)
                if e[4] == 3 and e[2] != CLUT_KIND and e[1] >= 2048]
    if not textures and not cluts:
        return
    top = os.path.dirname(path)
    if top.startswith("BIN/") or top == "BIN":
        top = top[4:]
    name = os.path.splitext(os.path.basename(path))[0]
    d = os.path.join(outdir, *top.split("/"), name)
    os.makedirs(d, exist_ok=True)

    def save(img, fn):
        p = os.path.join(d, fn)
        img.save(p)
        stats["png"] += 1
        stats["bytes"] += os.path.getsize(p)

    pal = None
    if cluts:
        cdata = b"".join(read_sectors(f, lba + off // 2048, size) for off, size, *_ in cluts)
        pal = [color(c) for c in struct.unpack_from("<256H", cdata, 0)]
        p = os.path.join(d, "cluts.png")
        write_cluts(cdata, p)
        stats["png"] += 1
        stats["bytes"] += os.path.getsize(p)
    for i, (off, size, kind, info, typ) in textures:
        data = read_sectors(f, lba + off // 2048, size)
        w, h, rows = layout(data, kind)
        x = ((kind >> 24) & 0xFF) * 32
        stats["tex"] += 1
        base = "e%02d_x%d" % (i, x)
        save(make_image(w, h, rows, 4, pal[:16] if pal else None), base + "_4bpp.png")
        save(make_image(w, h, rows, 8, pal), base + "_8bpp.png")
        save(make_image(w, h, rows, 16, None), base + "_16bpp.png")


def main():
    disc, out = sys.argv[1:3]
    outdir = os.path.join(out, "disco")
    os.makedirs(outdir, exist_ok=True)
    with open(os.path.join(outdir, "LEIAME.txt"), "w", encoding="utf-8") as o:
        o.write(LEIAME)
    stats = {"files": 0, "emi": 0, "tex": 0, "png": 0, "bytes": 0, "err": 0}
    with open(TABLE) as t, open(disc, "rb") as f:
        for line in t:
            parts = line.rstrip("\n").split("\t")
            if len(parts) < 3:
                continue
            stats["files"] += 1
            try:
                process(f, int(parts[1]), parts[2], outdir, stats)
            except Exception as e:
                stats["err"] += 1
                print("ERRO", parts[2], repr(e))
    print("arquivos: %(files)d  EMI: %(emi)d  blocos de textura: %(tex)d  PNGs: %(png)d  "
          "%(mb).1f MB  erros: %(err)d" % dict(stats, mb=stats["bytes"] / 1048576))


if __name__ == "__main__":
    main()
