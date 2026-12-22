"""Make the web copies of the screenshots the project page uses.

Reads the PNGs tools/assets/site_shots.py leaves in docs/capturas/site/ and
writes site/shots/<slug>.webp: at most 1920 pixels wide (Lanczos, never
enlarged), WebP quality 82. A copy newer than its PNG is skipped. The scout/
folder and files starting with a dot are ignored.

    python tools/assets/site_pack.py [--only hd2d-on,water-on] [--redo]
"""
import argparse
import os
import sys

from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
SRC = os.path.join(ROOT, "docs", "capturas", "site")
OUT = os.path.join(ROOT, "site", "shots")

MAX_WIDTH = 1920
QUALITY = 82


def sources():
    """slug -> PNG, the top folder only."""
    if not os.path.isdir(SRC):
        return {}
    found = {}
    for name in sorted(os.listdir(SRC)):
        slug, ext = os.path.splitext(name)
        path = os.path.join(SRC, name)
        if name.startswith(".") or ext.lower() != ".png" or not os.path.isfile(path):
            continue
        found[slug] = path
    return found


def pack(src, dst):
    with Image.open(src) as img:
        img = img.convert("RGB")
        if img.width > MAX_WIDTH:
            height = round(img.height * MAX_WIDTH / img.width)
            img = img.resize((MAX_WIDTH, height), Image.LANCZOS)
        # Written aside first, so a broken run leaves no half file that looks
        # up to date.
        part = dst + ".part"
        img.save(part, "WEBP", quality=QUALITY, method=6)
    os.replace(part, dst)


def main():
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("--only", help="slugs to pack, separated by commas")
    ap.add_argument("--redo", action="store_true",
                    help="pack again even if the copy is up to date")
    args = ap.parse_args()

    found = sources()
    if args.only:
        wanted = [s.strip() for s in args.only.split(",") if s.strip()]
        for s in wanted:
            if s not in found:
                print("no picture for %s" % s)
        found = {s: found[s] for s in wanted if s in found}
    if not found:
        print("nothing to do: no PNG in %s" % SRC)
        return 0

    os.makedirs(OUT, exist_ok=True)
    total = made = skipped = failed = 0
    for slug, src in found.items():
        dst = os.path.join(OUT, slug + ".webp")
        if (not args.redo and os.path.exists(dst)
                and os.path.getmtime(dst) >= os.path.getmtime(src)):
            skipped += 1
            continue
        try:
            pack(src, dst)
        except (OSError, SyntaxError) as e:  # a PNG still being written
            print("%-20s failed: %s" % (slug, e))
            failed += 1
            continue
        size = os.path.getsize(dst)
        total += size
        made += 1
        print("%-20s %7.1f KB" % (slug, size / 1024))
    print("%d packed (%.1f KB), %d up to date, %d failed"
          % (made, total / 1024, skipped, failed))
    return 1 if failed else 0


if __name__ == "__main__":
    sys.exit(main())
