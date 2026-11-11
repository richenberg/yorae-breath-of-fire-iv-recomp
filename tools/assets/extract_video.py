r"""Extract the game's video (the opening movie, XA/ZBOF4.STR) for upscaling.

    python -I tools/assets/extract_video.py <US track 1 .bin> <out dir>

Writes <out>/video/ZBOF4.str (the raw sectors), ZBOF4.mp4 (ffmpeg decodes the
PS1 STR format) and frames/ZBOF4_00001.png ... (each frame, 320x240, for an
upscaler). Needs ffmpeg on the PATH. The files come from the player's own
disc: they stay out of git.
"""
import os
import subprocess
import sys

SECTOR = 2352
MOVIE_LBA = 259934   # docs/disc-files.md: XA/ZBOF4.STR
MOVIE_SECTORS = 13807


def main():
    disc, out = sys.argv[1:3]
    vdir = os.path.join(out, "video")
    fdir = os.path.join(vdir, "frames")
    os.makedirs(fdir, exist_ok=True)
    raw = os.path.join(vdir, "ZBOF4.str")
    with open(disc, "rb") as f, open(raw, "wb") as o:
        f.seek(MOVIE_LBA * SECTOR)
        o.write(f.read(MOVIE_SECTORS * SECTOR))
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "psxstr", "-i", raw,
                    "-c:v", "libx264", "-crf", "12", "-c:a", "aac", os.path.join(vdir, "ZBOF4.mp4")], check=True)
    subprocess.run(["ffmpeg", "-v", "error", "-y", "-f", "psxstr", "-i", raw,
                    os.path.join(fdir, "ZBOF4_%05d.png")], check=True)
    print("video ->", vdir, "(%d frames)" % len(os.listdir(fdir)))


if __name__ == "__main__":
    main()
