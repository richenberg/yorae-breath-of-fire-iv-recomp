"""Make a page to tag the maps left out of port/assets/map_tags.tsv.

Lists every map photographed by map_survey.py (docs/capturas/mapas/<id>.jpg)
that the table does not name and whose picture is not mostly black, with
a box for each tag. The page builds the table's lines as they are ticked,
to copy into map_tags.tsv. Writes docs/capturas/mapas/escolher.html (open
it in a browser; it reads the pictures beside it).

    python tools/assets/map_tags_picker.py
"""
import glob
import html
import os
import sys

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import map_survey as ms  # noqa: E402

TAGS = ["sky", "desert", "cave", "interior", "night"]
NAMES = {"sky": "céu aberto", "desert": "deserto", "cave": "caverna", "interior": "interior", "night": "noite"}


def main():
    table = os.path.join(ms.ct.PORT, "assets", "map_tags.tsv")
    named = set()
    with open(table, encoding="utf-8") as f:
        for line in f:
            if line.strip() and not line.startswith("#"):
                named.add(line.split("\t")[0].strip().lower())
    maps = []
    for p in sorted(glob.glob(os.path.join(ms.OUT, "*.jpg"))):
        m = os.path.basename(p)[:4].lower()
        if m in named or ms.lit(p) < 0.35:
            continue
        maps.append(m)
    cards = []
    for m in maps:
        boxes = "".join(
            '<label><input type="checkbox" data-map="%s" value="%s"> %s</label>' % (m, t, NAMES[t]) for t in TAGS)
        cards.append('<figure><img src="%s.jpg" loading="lazy" alt="mapa %s"><figcaption><b>%s</b>%s</figcaption></figure>'
                     % (m, m, m, boxes))
    page = """<!doctype html>
<html lang="pt-BR"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width, initial-scale=1">
<title>Marcas dos mapas</title>
<style>
:root { --bg: #f6f5f2; --fg: #1d1d1b; --card: #fff; --line: #dedbd3; --accent: #b4561b; }
@media (prefers-color-scheme: dark) { :root { --bg: #171716; --fg: #ecebe6; --card: #22221f; --line: #3a3934; --accent: #e8925a; } }
body { margin: 0; padding: 16px; background: var(--bg); color: var(--fg); font: 15px/1.4 system-ui, sans-serif; }
h1 { font-size: 20px; margin: 0 0 4px; }
p { margin: 0 0 16px; max-width: 70ch; }
.grid { display: grid; grid-template-columns: repeat(auto-fill, minmax(300px, 1fr)); gap: 14px; }
figure { margin: 0; background: var(--card); border: 1px solid var(--line); border-radius: 8px; overflow: hidden; }
figure.done { border-color: var(--accent); }
img { width: 100%%; display: block; aspect-ratio: 16 / 9; object-fit: cover; }
figcaption { padding: 8px 10px; display: flex; flex-wrap: wrap; gap: 4px 12px; align-items: center; }
figcaption b { font-family: ui-monospace, monospace; margin-right: 4px; }
label { white-space: nowrap; cursor: pointer; }
.out { position: sticky; bottom: 0; margin-top: 16px; background: var(--card); border: 1px solid var(--line); border-radius: 8px; padding: 10px; }
textarea { width: 100%%; box-sizing: border-box; height: 110px; font: 13px ui-monospace, monospace; background: var(--bg); color: var(--fg); border: 1px solid var(--line); }
button { margin-top: 6px; padding: 6px 14px; border-radius: 6px; border: 1px solid var(--accent); background: var(--accent); color: #fff; font: inherit; cursor: pointer; }
</style></head><body>
<h1>Marcas dos mapas ambíguos (%d)</h1>
<p>Marque o que cada mapa é. Sem nenhuma marca, os efeitos ficam desligados nele. As linhas para colar no fim de <code>port/assets/map_tags.tsv</code> aparecem embaixo.</p>
<div class="grid">%s</div>
<div class="out"><textarea id="out" readonly placeholder="nenhuma marca ainda"></textarea><button id="copy">Copiar linhas</button></div>
<script>
const out = document.getElementById("out");
function build() {
  const by = {};
  document.querySelectorAll("input[data-map]").forEach(b => {
    if (b.checked) (by[b.dataset.map] = by[b.dataset.map] || []).push(b.value);
  });
  document.querySelectorAll("figure").forEach(f => {
    const m = f.querySelector("input").dataset.map;
    f.classList.toggle("done", !!by[m]);
  });
  out.value = Object.keys(by).sort().map(m => m + "\\t" + by[m].join(",")).join("\\n");
  try { localStorage.setItem("map_tags_picker", JSON.stringify(by)); } catch (e) {}
}
try {
  const saved = JSON.parse(localStorage.getItem("map_tags_picker") || "{}");
  document.querySelectorAll("input[data-map]").forEach(b => { b.checked = (saved[b.dataset.map] || []).includes(b.value); });
} catch (e) {}
document.addEventListener("change", build);
document.getElementById("copy").onclick = () => { out.select(); navigator.clipboard && navigator.clipboard.writeText(out.value); };
build();
</script></body></html>
""" % (len(maps), "\n".join(cards))
    path = os.path.join(ms.OUT, "escolher.html")
    with open(path, "w", encoding="utf-8") as f:
        f.write(page)
    print("%d maps in %s" % (len(maps), path))


if __name__ == "__main__":
    main()
