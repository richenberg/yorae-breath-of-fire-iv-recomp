r"""Give every name of a picture its upscaled copy.

    python tools/assets/copy_upscaled.py [folder]

The texture collection keeps one copy of each picture: the same art the game
loads under other names (elsewhere in VRAM, another CLUT's copy) is listed in
port/upscale/texturas/_copias.txt instead. After upscaling, run this on the
folder the loader reads (default port/upscale/carregar/): for each name in the
list whose original is there (in any subfolder), a copy under that name is
made beside it, so the game finds the upscale wherever it loads the art.
"""
import os
import shutil
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
LIST = os.path.join(ROOT, "port", "upscale", "texturas", "_copias.txt")


def main():
    folder = sys.argv[1] if len(sys.argv) > 1 else os.path.join(ROOT, "port", "upscale", "carregar")
    if not os.path.exists(LIST):
        sys.exit("no list: %s" % LIST)
    where = {}
    for root, _, names in os.walk(folder):
        for n in names:
            where.setdefault(n, os.path.join(root, n))
    made = missing = 0
    for line in open(LIST, encoding="utf-8"):
        f = line.rstrip("\n").split("\t")
        if len(f) != 2:
            continue
        alias, orig = f
        if orig not in where:
            missing += 1
            continue
        dst = os.path.join(os.path.dirname(where[orig]), alias)
        if not os.path.exists(dst):
            shutil.copyfile(where[orig], dst)
            made += 1
    print("%d copies made in %s (%d originals not upscaled yet)" % (made, folder, missing))


if __name__ == "__main__":
    main()
