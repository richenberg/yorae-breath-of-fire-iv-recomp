#!/usr/bin/env python3
"""Monta o trailer de comparacao do Yorae Project com ffmpeg.

Usa as capturas pareadas de docs/capturas/site (1920x1080) e a marca de
site/assets/img. Cada trecho vira um mp4 com os mesmos parametros e no fim
tudo entra no demuxer concat sem recodificar, entao o mp4 pronto sai sem
editor nenhum.

Alem do mp4, a montagem escreve a pasta `trechos/` com cada pedaco numerado
e `trailer.xml`, uma linha do tempo em FCP7 XML que o Premiere, o DaVinci
Resolve e o CapCut abrem com os cortes ja no lugar: dai em diante a edicao e
no editor, sem passar por aqui.

O visual e de proposito seco: uma fonte so, texto branco sobre preto e nunca
por cima do jogo (os rotulos moram numa faixa abaixo da imagem).

    python tools/trailer/make_trailer.py
    python tools/trailer/make_trailer.py --lang pt --audio musica.mp3
    python tools/trailer/make_trailer.py --quick        # previa rapida
"""

from __future__ import annotations

import argparse
import shutil
import subprocess
import sys
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(HERE))
import clips  # noqa: E402
SHOTS = ROOT / "docs" / "capturas" / "site"
BRAND = ROOT / "site" / "assets" / "img"
FONTS = ROOT / "port" / "assets" / "fonts"
MY_FONTS = HERE / "fonts"

# Duas fontes, cada uma no que faz bem. A de display e a Playfair Display,
# a mesma que titula o site (site.css, --display): uma serifada de traco
# fino e contraste alto, que num cartao preto a tela cheia fica bonita de um
# jeito que a Inter nao fica. A Inter continua nos rotulos pequenos sobre o
# jogo, onde legibilidade vale mais que elegancia.
FONT_TITLE = MY_FONTS / "PlayfairDisplay-SemiBold.ttf"
FONT_QUOTE = MY_FONTS / "PlayfairDisplay-Medium.ttf"
FONT_BODY = FONTS / "Inter-SemiBold.ttf"

WHITE = "0xffffff"
DIM = "0xb6bcc4"

W, H = 1920, 1080
# A faixa dos rotulos. Antes era preta e ficava **abaixo** da imagem, que
# por isso perdia 116px de altura. A pedido do usuario ela virou translucida
# e mora por cima do jogo: a imagem usa o quadro inteiro e o texto continua
# legivel, porque a faixa escurece o que passa atras dela.
STRIP = 112
BAND = 0.45
PIC_H = H

TEXT = {
    "en": {
        "beat1": "In 2000, Breath of Fire IV shipped on the PlayStation.",
        "beat2": "It never left it.",
        "tagline": "Statically recompiled. Native on your PC.",
        "s1_a": "PLAYSTATION",
        "s1_b": "YORAE PROJECT",
        "s1_t": "Native code, real widescreen",
        "off": "OFF",
        "on": "ON",
        "hd2d": "HD-2D: tilt-shift, glow, lit sprites",
        "water": "Water reflections",
        "rays": "Volumetric light rays",
        "torches": "Torch light and shadows",
        "crt": "CRT filter",
        "text": "The original bitmap font, redrawn in TrueType",
        "feat_title": "AND MORE",
        "feats": [
            "Widescreen and ultrawide, any resolution",
            "Brazilian Portuguese translation, in a crisp font",
            "Options panel in game, keyboard, mouse or pad",
            "The GOG soundtrack, if you own it",
            "CAS sharpening, anti-aliasing, pixel-art scaler",
        ],
        "end_sub": "Breath of Fire IV, native on your PC",
        "end_url": "github.com/richenberg/yorae-breath-of-fire-iv-recomp",
        "end_note": "Free and open source. Bring your own disc.",
    },
    "pt": {
        "beat1": "Em 2000, Breath of Fire IV saiu no PlayStation.",
        "beat2": "E ficou preso nele.",
        "tagline": "Recompilado estaticamente. Nativo no seu PC.",
        "s1_a": "PLAYSTATION",
        "s1_b": "YORAE PROJECT",
        "s1_t": "C\u00f3digo nativo, widescreen de verdade",
        "off": "SEM",
        "on": "COM",
        "hd2d": "HD-2D: tilt-shift, brilho, sprites iluminados",
        "water": "Reflexo na \u00e1gua",
        "rays": "Raios de luz volum\u00e9tricos",
        "torches": "Luz e sombra das tochas",
        "crt": "Filtro CRT",
        "text": "A fonte em bitmap do original, redesenhada em TrueType",
        "feat_title": "E MAIS",
        "feats": [
            "Widescreen e ultrawide, em qualquer resolu\u00e7\u00e3o",
            "Tradu\u00e7\u00e3o para portugu\u00eas, em fonte n\u00edtida",
            "Painel de op\u00e7\u00f5es no jogo, teclado, mouse ou controle",
            "Trilha sonora da vers\u00e3o GOG, se voc\u00ea tiver",
            "Nitidez CAS, anti-aliasing, escalador de pixel art",
        ],
        "end_sub": "Breath of Fire IV, nativo no seu PC",
        "end_url": "github.com/richenberg/yorae-breath-of-fire-iv-recomp",
        "end_note": "Livre e de c\u00f3digo aberto. Use o seu pr\u00f3prio disco.",
    },
}

# nome do trecho, imagem "antes", imagem "depois", chave do titulo, rotulos
# A unica comparacao que continua sendo de foto parada: a fonte da caixa de
# fala. O texto nao se mexe, entao filma-lo nao mostraria nada que a foto
# nao mostre, e lado a lado a diferenca de desenho se le melhor parada.
COMPARISONS = [
    ("text", "ttf-off.png", "ttf-on.png", "text", "off", "on"),
]

# As cenas jogadas de tools/trailer/clips: as de dois lados viram a mesma
# varredura das fotos, so que com o jogo andando, e as de tres lados entram
# prontas, ja montadas em colunas por clips.py.
CENAS = ["cidade", "batalha", "caverna", "agua", "raios", "floresta",
         "deserto", "crt"]

# A montagem do fim. Era uma sequencia de fotos com zoom lento; a pedido do
# usuario sao os videos de tools/trailer/clips/tour_*, com o mesmo zoom
# lento por cima. Se um deles faltar, a foto do mesmo lugar entra no lugar.
MONTAGE = [
    ("tour_vila", "scenery-temple.png"),
    ("tour_mercado", "scenery-market.png"),
    ("tour_deserto", "desert.png"),
    ("tour_praia", "scenery-beach.png"),
    ("tour_muralha", "scenery-wall.png"),
    ("tour_cidade", "scenery-town.png"),
]


def esc(path: Path | str) -> str:
    """Caminho do Windows dentro de um filtergraph: barras normais, dois pontos escapado."""
    return str(path).replace("\\", "/").replace(":", r"\:")


class Build:
    def __init__(self, args: argparse.Namespace) -> None:
        self.args = args
        self.fps = args.fps
        self.work = Path(args.work).resolve()
        self.txtdir = self.work / "txt"
        self.parts: list[Path] = []
        self.n = 0
        self.T = TEXT[args.lang]
        # A abertura gravada do boot ja entrou? Muda so o tempo da entrada
        # do trecho seguinte, que deixa de ser a primeira imagem do video.
        self.booted = False
        self.work.mkdir(parents=True, exist_ok=True)
        self.txtdir.mkdir(parents=True, exist_ok=True)

    # ---------------------------------------------------------------- helpers
    def tf(self, name: str, text: str) -> str:
        """Grava o texto em UTF-8 e devolve o caminho escapado para textfile=."""
        p = self.txtdir / f"{name}.txt"
        p.write_text(text, encoding="utf-8")
        return esc(p)

    def dt(
        self,
        name: str,
        text: str,
        *,
        font: Path = FONT_BODY,
        size: int = 44,
        color: str = WHITE,
        x: str = "(w-text_w)/2",
        y: str = "(h-text_h)/2",
        alpha: str | None = None,
        extra: str = "",
    ) -> str:
        bits = [
            f"drawtext=fontfile='{esc(font)}'",
            f"textfile='{self.tf(name, text)}'",
            f"fontsize={size}",
            f"fontcolor={color}",
            f"x={x}",
            f"y={y}",
            "borderw=0",
        ]
        if alpha:
            bits.append(f"alpha='{alpha.strip(chr(39))}'")
        if extra:
            bits.append(extra)
        return ":".join(bits)

    def enc(self) -> list[str]:
        if self.args.quick:
            return ["-c:v", "libx264", "-preset", "veryfast", "-crf", "26"]
        return ["-c:v", "libx264", "-preset", "slow", "-crf", "16"]

    def run(self, name: str, inputs: list[str], graph: str, seconds: float,
            frames: int | None = None, som: Path | None = None,
            som_at: float = 0.0) -> Path:
        """Um pedaco do trailer.

        `som` e o wav gravado junto da cena, e `som_at` o segundo dele em
        que o pedaco comeca. Sem ele o pedaco sai mudo (um cartao de texto
        nao tem som), e o mudo e uma faixa de silencio para todos os
        pedacos terem audio e a juncao nao perder a faixa pelo caminho.
        """
        self.n += 1
        out = self.work / f"{self.n:02d}_{name}.mp4"
        gfile = self.work / f"{self.n:02d}_{name}.filter"

        som_idx = None
        if som is not None and Path(som).exists():
            som_idx = self._audio_index(inputs)
            inputs = inputs + ["-ss", f"{som_at:.3f}", "-i", str(som)]
            # Corta no tamanho do pedaco, completa com silencio se o wav
            # acabar antes, e entra e sai em fade junto com a imagem.
            fade = min(0.3, seconds / 4)
            graph = graph + (
                f";[{som_idx}:a]aresample=48000,aformat="
                f"channel_layouts=stereo,apad,atrim=0:{seconds:.3f},"
                f"asetpts=N/SR/TB,"
                f"afade=t=in:st=0:d={fade:.2f},"
                f"afade=t=out:st={max(0.0, seconds - fade):.2f}:d={fade:.2f}"
                f"[aout]")
        gfile.write_text(graph, encoding="utf-8")

        cmd = ["ffmpeg", "-y", "-hide_banner", "-loglevel", "error"]
        cmd += inputs
        cmd += ["-f", "lavfi", "-t", f"{seconds:.3f}",
                "-i", "anullsrc=channel_layout=stereo:sample_rate=48000"]
        # ffmpeg 7+ le o filtergraph de um arquivo com "-/filter_complex"
        cmd += ["-/filter_complex", str(gfile)]
        cmd += ["-map", "[v]"]
        cmd += ["-map", "[aout]"] if som_idx is not None else [
            "-map", f"{self._audio_index(inputs)}:a"]
        cmd += self.enc()
        cmd += ["-pix_fmt", "yuv420p", "-r", str(self.fps),
                "-g", str(self.fps * 2), "-sc_threshold", "0",
                "-c:a", "aac", "-b:a", "128k", "-ar", "48000", "-ac", "2",
                "-video_track_timescale", "90000"]
        if frames:
            cmd += ["-frames:v", str(frames)]
        else:
            cmd += ["-t", f"{seconds:.3f}"]
        cmd.append(str(out))

        if self.args.dry_run:
            print(" ".join(cmd))
            return out
        print(f"  [{self.n:02d}] {name} ({seconds:.1f}s)")
        res = subprocess.run(cmd, capture_output=True, text=True)
        if res.returncode != 0:
            print(res.stderr.strip()[-3000:], file=sys.stderr)
            raise SystemExit(f"ffmpeg falhou em {name}")
        self.parts.append(out)
        return out

    @staticmethod
    def _audio_index(inputs: list[str]) -> int:
        return sum(1 for i, a in enumerate(inputs) if a == "-i")

    # ----------------------------------------------------------------- pecas
    def ken_burns(self, seconds: float, zoom: float = 0.10,
                  dark: float = 1.0, blur: float = 0.0,
                  vinheta: bool = False) -> str:
        """Fonte de um still com zoom lento e estavel, ja em 1920x1080."""
        frames = int(round(seconds * self.fps))
        chain = [
            "scale=3840:-2:flags=lanczos",
            "crop=3840:2160",
        ]
        if blur:
            chain.append(f"gblur=sigma={blur}")
        chain.append(
            f"zoompan=z='1.0+{zoom / frames:.6f}*on'"
            f":x='iw/2-(iw/zoom/2)':y='ih/2-(ih/zoom/2)'"
            f":d={frames}:s={W}x{H}:fps={self.fps}"
        )
        if dark != 1.0:
            chain.append(f"eq=brightness={-(1 - dark) * 0.5:.3f}:contrast={0.85 + dark * 0.15:.3f}")
        if vinheta:
            chain.append("vignette=PI/4.2")
        chain.append("setsar=1")
        return ",".join(chain)

    def still(self, height: int = H) -> str:
        return (f"scale={W}:{height}:force_original_aspect_ratio=increase:flags=lanczos,"
                f"crop={W}:{height},fps={self.fps},setsar=1")

    def black(self, seconds: float) -> str:
        """Fundo preto do tamanho do quadro: todo cartao de texto mora nele."""
        return (f"color=c=black:s={W}x{H}:r={self.fps}:d={seconds:.3f},"
                f"format=yuv420p,setsar=1")

    # A abertura gravada do jogo rodando. O quadro 0 do mp4 de
    # clips/abertura e o present 614: a cinematica corre em 4:3 ate o
    # quadro 912, onde a tela estoura em branco, o port abre as laterais
    # entre o 945 e o 976 (os 30 vblanks de `edges_open`) e dali em diante
    # o titulo esta em 16:9. O trecho escolhido pega o ultimo plano da
    # cinematica, a abertura inteira e um segundo de titulo parado.
    BOOT_FROM = 745
    BOOT_TO = 1075

    def boot(self) -> None:
        """O trailer comeca pela abertura do jogo, 4:3 virando 16:9.

        Nao ha efeito nenhum aqui: as laterais sao abertas pelo compositor
        do port, meio segundo depois do video, e o que se ve e a gravacao
        do boot (`clips.py abertura`), com o som dela.
        """
        if self.args.abertura == "campo":
            return
        src = clips.CLIPS / "abertura" / "abertura.mp4"
        if not src.exists():
            print("  (sem a abertura gravada: clips.py abertura)")
            return
        have = probe_frames(src)
        first, last = self.BOOT_FROM, min(self.BOOT_TO, have)
        if last - first < 120:
            print("  (abertura gravada curta demais, pulada)")
            return
        frames = last - first
        secs = frames / self.fps
        graph = (f"[0:v]trim=start_frame={first}:end_frame={last},"
                 f"setpts=N/{self.fps}/TB,scale={W}:{H},setsar=1,"
                 f"fps={self.fps},"
                 f"fade=t=in:st=0:d=0.8:color=black,"
                 f"fade=t=out:st={secs - 0.5:.2f}:d=0.5:color=black[v]")
        # O wav da abertura comeca no mesmo quadro do mp4 (os dois saem da
        # deixa), entao o recorte do som parte de onde o video foi cortado.
        self.run("abertura_jogo", ["-i", str(src)], graph, secs,
                 frames=frames,
                 som=clips.CLIPS / "abertura" / "som.wav",
                 som_at=first / self.fps)
        self.booted = True

    # A abertura das laterais, de 4:3 para 16:9: quando comeca e quanto dura.
    # Meio segundo e o que o port leva (`edges_open`, 30 vblanks), e a
    # retirada e linear pelo mesmo motivo.
    OPEN_AT = 2.6
    OPEN_DUR = 0.6

    def opening(self) -> None:
        """O trailer abre com o jogo em 4:3 e as laterais abrindo para 16:9.

        No jogo quem abre as laterais e o compositor do port (`edges_open`),
        mas so meio segundo depois de um video: no meio do campo nao ha
        video nenhum. Nao faz falta. A passada e gravada em 16:9 e o que o
        4:3 mostraria e o miolo deste mesmo quadro, entao duas tarjas pretas
        tapam as laterais e saem deslizando no tempo certo. O resultado e o
        mesmo que a troca de proporcao daria, e nao ha dois videos para
        alinhar.

        Sem a passada gravada, a cinematica de boot serve de reserva: nela a
        abertura e a de verdade, feita pelo port.
        """
        src = clips.CLIPS / "abertura_campo" / "abertura_campo.mp4"
        # As tarjas aqui imitam a abertura das laterais. Se a gravacao do
        # boot ja a mostrou de verdade, uma linha antes, repeti-la na praia
        # faz o trailer abrir duas vezes e parece defeito: a passada entra
        # como gameplay, ja em 16:9. Com --abertura ambas as duas ficam.
        bars = not self.booted or self.args.abertura == "ambas"
        if not src.exists():
            if self.booted:
                return
            src = clips.CLIPS / "abertura" / "abertura.mp4"
            bars = False
        if not src.exists():
            print("  (sem abertura gravada: clips.py show abertura_campo)")
            return
        frames = self.cap(probe_frames(src))
        if frames < 120:
            print("  (abertura curta demais, pulada)")
            return
        secs = frames / self.fps
        graph = self.fit("0:v", "a")
        last = "a"
        if bars:
            # A tarja de cada lado tem a largura da barra do 4:3 e desliza
            # para fora do quadro: a borda de dentro dela vai de 240 a 0, que
            # e a abertura. `clip` segura o valor antes e depois da hora.
            edge = (W - round(H * 4 / 3)) // 2
            k = f"clip((t-{self.OPEN_AT})/{self.OPEN_DUR},0,1)"
            graph += (f"color=c=black:s={edge}x{H}:r={self.fps}[bl];"
                      f"color=c=black:s={edge}x{H}:r={self.fps}[br];"
                      f"[a][bl]overlay=x='-{edge}*{k}':y=0[b1];"
                      f"[b1][br]overlay=x='{W - edge}+{edge}*{k}':y=0[b2];")
            last = "b2"
        # Entrando depois da abertura do jogo, esta ja nao e a primeira
        # imagem do trailer: a subida do preto encurta, senao o comeco
        # fica quase dois segundos no escuro entre um trecho e outro.
        up = 0.5 if self.booted else 1.2
        graph += (f"[{last}]fps={self.fps},"
                  f"fade=t=in:st=0:d={up}:color=black,"
                  f"fade=t=out:st={secs - 0.8:.2f}:d=0.8:color=black[v]")
        self.run("abertura", ["-i", str(src)], graph, secs, frames=frames)

    def intro(self) -> None:
        T = self.T
        # beat 1 e 2: uma linha de texto no escuro, sem imagem por baixo
        for i, (key, secs) in enumerate([("beat1", 3.6), ("beat2", 2.8)],
                                        start=1):
            graph = (
                f"{self.black(secs)},"
                + self.dt(
                    f"beat{i}", T[key], font=FONT_QUOTE, size=58, color=WHITE,
                    alpha=f"'if(lt(t,1.0),(t-0.3)/0.7,"
                          f"if(gt(t,{secs - 0.9}),({secs - 0.2}-t)/0.7,1))'",
                )
                + "[v]"
            )
            self.run(f"intro{i}", [], graph, secs,
                     frames=int(round(secs * self.fps)))

        # cartao do logo
        secs = 4.4
        frames = int(round(secs * self.fps))
        graph = (
            f"{self.black(secs)}[bg];"
            f"[0:v]fps={self.fps},scale=820:-1:flags=lanczos,format=rgba,"
            f"fade=t=in:st=0.3:d=1.0:alpha=1,"
            f"fade=t=out:st={secs - 0.7:.2f}:d=0.7:alpha=1[wm];"
            f"[bg][wm]overlay=(W-w)/2:(H-h)/2-60:format=auto,"
            + self.dt(
                "tagline", self.T["tagline"], font=FONT_TITLE, size=42, color=WHITE,
                y="h*0.68",
                alpha=f"'if(lt(t,1.6),(t-1.0)/0.6,if(gt(t,{secs - 0.9}),({secs - 0.2}-t)/0.7,1))'",
            )
            + "[v]"
        )
        self.run("logo", ["-loop", "1", "-t", f"{secs}",
                          "-i", str(BRAND / "wordmark.webp")], graph, secs,
                 frames=frames)

    # A faixa translucida e os rotulos que moram nela. A imagem fica
    # inteira por tras: ganhar os 116px de altura que a faixa preta comia
    # importa mais do que o pedaco de cenario que a faixa cobre.
    def band(self, src: str, name: str, caption: str, lab_a: str,
             lab_b: str) -> str:
        y = H - STRIP
        lab_y = y + (STRIP - 30) // 2 - 2
        out = (f"color=c=black@{BAND}:s={W}x{STRIP}:r={self.fps},"
               f"format=rgba[band_{name}];"
               f"[{src}][band_{name}]overlay=0:{y}:format=auto,")
        out += self.dt(f"{name}_t", caption, font=FONT_BODY, size=33,
                       color=WHITE, x="(w-text_w)/2", y=f"{lab_y}")
        if lab_a:
            out += "," + self.dt(f"{name}_a", lab_a, font=FONT_BODY, size=27,
                                 color=DIM, x="72", y=f"{lab_y + 3}")
        if lab_b:
            out += "," + self.dt(f"{name}_b", lab_b, font=FONT_BODY, size=27,
                                 color=DIM, x="w-text_w-72", y=f"{lab_y + 3}")
        return out

    def comparison(self, name: str, before: str, after: str,
                   title_key: str, lab_a: str, lab_b: str) -> None:
        hold_a, wipe, hold_b = 1.4, 2.1, 1.9
        secs = hold_a + wipe + hold_b
        T = self.T
        # o corte do wiperight anda de 0 a W entre hold_a e hold_a+wipe
        line = f"{W}-{W}*(t-{hold_a})/{wipe}"
        win = f"between(t,{hold_a},{hold_a + wipe})"

        graph = (
            f"[0:v]{self.still(H)},format=yuv420p,settb=AVTB[a];"
            f"[1:v]{self.still(H)},format=yuv420p,settb=AVTB[b];"
            f"[a][b]xfade=transition=wipeleft:offset={hold_a}:duration={wipe}[x];"
            # faixa clara que acompanha o corte (overlay aceita t nas coordenadas)
            f"color=c=white@0.10:s=64x{H}:r={self.fps},format=rgba[glow];"
            f"color=c=white@0.92:s=4x{H}:r={self.fps},format=rgba[edge];"
            f"[x][glow]overlay=x='{line}-32':y=0:enable='{win}'[x1];"
            f"[x1][edge]overlay=x='{line}-2':y=0:enable='{win}'[x2];"
            + self.band("x2", name, T[title_key], T[lab_a], T[lab_b])
            + f",fade=t=in:st=0:d=0.35:color=black"
            + f",fade=t=out:st={secs - 0.35:.2f}:d=0.35:color=black[v]"
        )
        self.run(f"cmp_{name}", ["-loop", "1", "-t", f"{secs}", "-i", str(SHOTS / before),
                                 "-loop", "1", "-t", f"{secs}", "-i", str(SHOTS / after)],
                 graph, secs)

    # ------------------------------------------------------- cenas jogadas
    def scenes(self) -> None:
        """As cenas jogadas, em vez das comparacoes de foto parada."""
        for name in CENAS:
            c = clips.BY_NAME.get(name)
            if c is None:
                continue
            folder = clips.CLIPS / name
            if len(c["sides"]) >= 3:
                col = folder / ("%s_colunas.mp4" % name)
                if col.exists():
                    self.ready(name, col)
                else:
                    print("  (sem %s, pulando)" % col.name)
                continue
            a = folder / ("%s.mkv" % c["sides"][0]["key"])
            b = folder / ("%s.mkv" % c["sides"][1]["key"])
            if a.exists() and b.exists():
                self.scene_wipe(name, c, a, b)
            else:
                print("  (sem os videos de %s, pulando)" % name)

    def pick_start(self, src: Path, want: int) -> int:
        """O primeiro quadro de um trecho limpo de `want` quadros.

        Numa batalha a camera abre e gira quando uma magia roda, e no 16:9
        ou 21:9 a largura a mais mostra a borda do palco construido: um
        canto preto no alto e o chao partido em claro e escuro. Nao e
        defeito do port (o mesmo quadro no bruto sem efeito nenhum tem a
        mesma divisao), mas no trailer fica feio.

        Em vez de um deslocamento fixo, que a proxima gravacao nao
        respeitaria (a magia cai onde a sorte da batalha mandar), o
        montador mede: decodifica a cena pequena e cinza, le em cada quadro
        quanto do canto de cima a direita esta quase preto, toma a mediana
        como o normal da cena e procura o primeiro trecho longo o bastante
        em que nenhum quadro passa dela por uma margem. Sem trecho assim,
        devolve 0 e a cena entra do comeco como antes.
        """
        w, h = 192, 108
        try:
            raw = subprocess.run(
                ["ffmpeg", "-v", "error", "-i", str(src), "-vf",
                 f"scale={w}:{h}", "-pix_fmt", "gray", "-f", "rawvideo", "-"],
                capture_output=True).stdout
        except OSError:
            return 0
        n = len(raw) // (w * h)
        if n < want:
            return 0
        dark = []
        corner = w // 3 * 2
        rows = h // 3
        for i in range(n):
            f = raw[i * w * h:(i + 1) * w * h]
            lit = 0
            for y in range(rows):
                row = f[y * w + corner:(y + 1) * w]
                lit += sum(1 for c in row if c < 12)
            dark.append(lit / float(rows * (w - corner)))
        base = sorted(dark)[n // 2]
        limit = base + 0.05
        # Meio segundo depois do ultimo quadro ruim: no quadro seguinte a
        # borda ja saiu de vista, mas a camera ainda esta voltando, e a cena
        # abriria no meio do movimento.
        settle = self.fps // 2
        run_from = settle
        for i in range(n):
            if dark[i] > limit:
                run_from = i + 1 + settle
            elif i >= run_from and i - run_from + 1 >= want:
                return run_from
        return 0

    def cap(self, frames: int) -> int:
        """O teto de quadros de uma cena no trailer montado.

        As cenas sao gravadas com o dobro do tempo, a pedido do usuario, para
        haver material na edicao. O trailer montado nao quer dobrar de
        tamanho junto: ele usa o comeco de cada cena ate este teto, e a
        passada inteira fica no arquivo gravado e na pasta `bruto/` dos
        trechos.
        """
        teto = int(round(self.args.cena_max * self.fps))
        return min(frames, teto) if teto > 0 else frames

    def ready(self, name: str, src: Path) -> None:
        """Um video ja montado, so reencodado nos parametros do trailer."""
        frames = self.cap(probe_frames(src))
        if frames <= 0:
            return
        secs = frames / self.fps
        graph = (f"[0:v]scale={W}:{H},setsar=1,fps={self.fps},"
                 f"fade=t=in:st=0:d=0.3:color=black,"
                 f"fade=t=out:st={secs - 0.3:.2f}:d=0.3:color=black[v]")
        self.run(f"cena_{name}", ["-i", str(src)], graph, secs, frames=frames,
                 som=clips.CLIPS / name / "som.wav")

    @staticmethod
    def fit(stream: str, out: str) -> str:
        """Enche o quadro sem deformar o que vem com outra proporcao.

        O lado PlayStation e gravado em 4:3. Esticado para 16:9 ele ficava
        gordo e mole, que foi o que o usuario viu no comeco do trailer:
        agora entra na altura inteira, com a largura que lhe cabe, e o
        resto do quadro fica preto dos dois lados.
        """
        return (f"[{stream}]scale={W}:{H}:force_original_aspect_ratio="
                f"decrease:flags=lanczos,pad={W}:{H}:(ow-iw)/2:(oh-ih)/2:"
                f"black,setsar=1,format=yuv420p,settb=AVTB[{out}];")

    @staticmethod
    def take(stream: str, out: str, start: int, fps: int) -> str:
        """O fluxo a partir do quadro `start` (tudo dele, se start e 0)."""
        if start <= 0:
            return f"[{stream}]null[{out}];"
        return f"[{stream}]trim=start_frame={start},setpts=N/{fps}/TB[{out}];"

    def scene_wipe(self, name: str, c: dict, a: Path, b: Path) -> None:
        """A varredura entre os dois lados, com o jogo andando dos dois."""
        have = min(probe_frames(a), probe_frames(b))
        start = 0
        if c.get("skip_offstage") and not self.args.sem_corte:
            start = self.pick_start(a, self.cap(have))
            if start:
                print("  (%s: comecando no quadro %d, fora do giro da camera)"
                      % (name, start))
        frames = self.cap(have - start)
        if frames <= 0:
            return
        secs = frames / self.fps
        wipe = min(1.8, secs / 3)
        at = (secs - wipe) / 2
        line = f"{W}-{W}*(t-{at})/{wipe}"
        win = f"between(t,{at},{at + wipe})"
        lang = self.args.lang
        # O xfade comeca o segundo video do quadro zero na hora da varredura,
        # em vez de continuar do mesmo instante: o lado novo voltava metade
        # da cena no tempo, e era isso que se via de desencontro entre os
        # dois lados. Entao o segundo entra ja cortado na hora da emenda, e
        # dali em diante os dois correm no mesmo quadro.
        skip = int(round(at * self.fps))
        graph = (
            self.take("0:v", "a1", start, self.fps)
            + self.take("1:v", "b1", start, self.fps)
            + self.fit("a1", "a") + self.fit("b1", "b0")
            + f"[b0]trim=start_frame={skip},setpts=N/{self.fps}/TB[b];"
            + f"[a][b]xfade=transition=wipeleft:offset={at:.3f}:duration={wipe:.3f}[x];"
            f"color=c=white@0.10:s=64x{H}:r={self.fps},format=rgba[glow];"
            f"color=c=white@0.92:s=4x{H}:r={self.fps},format=rgba[edge];"
            f"[x][glow]overlay=x='{line}-32':y=0:enable='{win}'[x1];"
            f"[x1][edge]overlay=x='{line}-2':y=0:enable='{win}'[x2];"
            + self.band("x2", f"cena_{name}", clips.say(c["caption"], lang),
                        clips.say(c["sides"][0]["label"], lang),
                        clips.say(c["sides"][1]["label"], lang))
            + ",fade=t=in:st=0:d=0.3:color=black"
            + f",fade=t=out:st={secs - 0.3:.2f}:d=0.3:color=black[v]"
        )
        # O som e o da passada mais enfeitada, que e a unica gravada com
        # audio: nos dois lados a jogada e a mesma, entao ele serve aos
        # dois lados da varredura.
        self.run(f"cena_{name}", ["-i", str(a), "-i", str(b)], graph, secs,
                 frames=frames, som=clips.CLIPS / name / "som.wav",
                 som_at=start / self.fps)

    def montage(self) -> None:
        """O fim: cada lugar por um instante, com um zoom lento por cima.

        O zoom era o unico movimento quando isto eram fotos. Agora o jogo
        anda por baixo dele, que foi o que o usuario pediu: a foto so entra
        se o video daquele lugar nao tiver sido gravado.
        """
        secs = 1.75
        frames = int(round(secs * self.fps))
        for i, (clip_name, img) in enumerate(MONTAGE, start=1):
            vid = clips.CLIPS / clip_name / ("%s.mp4" % clip_name)
            if vid.exists() and probe_frames(vid) >= frames:
                # zoompan tambem serve a video: um quadro por vez, com o
                # zoom andando com `on`, o numero do quadro na saida.
                graph = (
                    f"[0:v]fps={self.fps},scale={W * 2}:-2:flags=lanczos,"
                    f"zoompan=z='1.0+{0.07 / frames:.6f}*on'"
                    f":x='iw/2-(iw/zoom/2)':y='ih/2-(ih/zoom/2)'"
                    f":d=1:s={W}x{H}:fps={self.fps},setsar=1,"
                    f"fade=t=in:st=0:d=0.28:color=black,"
                    f"fade=t=out:st={secs - 0.28:.2f}:d=0.28:color=black[v]"
                )
                self.run(f"mont{i}", ["-i", str(vid)], graph, secs,
                         frames=frames,
                         som=clips.CLIPS / clip_name / "som.wav")
                continue
            graph = (
                f"[0:v]{self.ken_burns(secs, zoom=0.05, dark=1.0)},"
                f"fade=t=in:st=0:d=0.28:color=black,"
                f"fade=t=out:st={secs - 0.28:.2f}:d=0.28:color=black[v]"
            )
            self.run(f"mont{i}", ["-i", str(SHOTS / img)], graph, secs,
                     frames=frames)

    def features(self) -> None:
        T = self.T
        secs = 6.4
        frames = int(round(secs * self.fps))
        chain = [self.black(secs)]
        # O bloco todo centrado e no meio da altura: encostado no canto de
        # cima a esquerda, como estava, sobrava meio quadro vazio embaixo.
        n = len(T["feats"])
        step = 92
        top = (H - (n - 1) * step) // 2 + 20
        chain.append(self.dt("feat_title", T["feat_title"], font=FONT_TITLE,
                             size=54, color=DIM, x="(w-text_w)/2",
                             y=f"{top - 150}",
                             alpha="'min(1,max(0,(t-0.3)/0.6))'"))
        for i, feat in enumerate(T["feats"]):
            st = 0.9 + i * 0.52
            chain.append(self.dt(
                f"feat{i}", feat, font=FONT_BODY, size=37, color=WHITE,
                x="(w-text_w)/2", y=f"{top + i * step}",
                alpha=f"'min(1,max(0,(t-{st:.2f})/0.5))'",
            ))
        graph = (",".join(chain)
                 + ",fade=t=in:st=0:d=0.4:color=black"
                 + f",fade=t=out:st={secs - 0.6:.2f}:d=0.6:color=black[v]")
        self.run("features", [], graph, secs, frames=frames)

    def endcard(self) -> None:
        T = self.T
        secs = 6.0
        graph = (
            f"color=c=black:s={W}x{H}:r={self.fps},format=rgba[bg];"
            f"[0:v]scale=200:-1:flags=lanczos,format=rgba,"
            f"fade=t=in:st=0.2:d=1.0:alpha=1[em];"
            f"[1:v]scale=760:-1:flags=lanczos,format=rgba,"
            f"fade=t=in:st=0.6:d=1.2:alpha=1[wm];"
            f"[bg][em]overlay=(W-w)/2:H*0.07:format=auto[b1];"
            f"[b1][wm]overlay=(W-w)/2:H*0.30:format=auto,format=yuv420p,"
            + self.dt("end_sub", T["end_sub"], font=FONT_TITLE, size=44, color=WHITE,
                      y="h*0.74", alpha="'min(1,max(0,(t-1.5)/0.7))'")
            + ","
            + self.dt("end_url", T["end_url"], font=FONT_BODY, size=36, color=WHITE,
                      y="h*0.815", alpha="'min(1,max(0,(t-2.1)/0.7))'")
            + ","
            + self.dt("end_note", T["end_note"], font=FONT_BODY, size=28, color=DIM,
                      y="h*0.885", alpha="'min(1,max(0,(t-2.7)/0.7))'")
            + ",fade=t=in:st=0:d=0.4:color=black"
            + f",fade=t=out:st={secs - 1.2:.2f}:d=1.2:color=black[v]"
        )
        self.run("end", ["-loop", "1", "-t", f"{secs}", "-i", str(BRAND / "emblem.png"),
                         "-loop", "1", "-t", f"{secs}", "-i", str(BRAND / "wordmark.webp")],
                 graph, secs)

    # ------------------------------------------------------- para o editor
    def export_edit(self, folder: Path) -> Path:
        """Os trechos numerados e a linha do tempo, para abrir num editor."""
        folder.mkdir(parents=True, exist_ok=True)
        # A montagem anterior pode ter deixado trechos nesta pasta com
        # outra numeracao (um trecho a mais na frente desloca todo o
        # resto). Sem limpar, as duas montagens se misturam e nao da para
        # saber qual arquivo e de qual. So os trechos numerados saem: a
        # pasta bruto/ e qualquer coisa que o usuario tenha posto aqui
        # ficam onde estao.
        keep = {part.name for part in self.parts}
        for old_part in folder.glob("[0-9][0-9]_*.mp4"):
            if old_part.name not in keep:
                old_part.unlink()
        files = []
        for part in self.parts:
            dst = folder / part.name
            shutil.copyfile(part, dst)
            files.append((dst, probe_frames(dst)))
        self.export_raw(folder / "bruto")
        xml = folder / "trailer.xml"
        xml.write_text(fcp7_xml(files, self.fps, "Yorae Project"),
                       encoding="utf-8")
        return xml

    @staticmethod
    def export_raw(folder: Path) -> None:
        """As passadas inteiras, como foram gravadas, junto dos trechos.

        O trailer montado usa so o comeco de cada cena (`cap`). Quem for
        editar quer a passada toda, e procurar dentro de
        tools/trailer/clips/ pasta por pasta e chato: aqui elas saem todas
        juntas, com o nome da cena na frente.
        """
        folder.mkdir(parents=True, exist_ok=True)
        todo = []
        for c in clips.CLIP_LIST:
            d = clips.CLIPS / c["name"]
            for sd in c["sides"]:
                todo.append((d / ("%s.mkv" % sd["key"]),
                             "%s_%s.mkv" % (c["name"], sd["key"])))
            todo.append((d / ("%s_colunas.mp4" % c["name"]),
                         "%s_colunas.mp4" % c["name"]))
            todo.append((d / "som.wav", "%s.wav" % c["name"]))
        for sh in clips.SHOW_LIST:
            d = clips.CLIPS / sh["name"]
            todo.append((d / ("%s.mp4" % sh["name"]), "%s.mp4" % sh["name"]))
        d = clips.CLIPS / "abertura"
        todo.append((d / "abertura.mp4", "abertura.mp4"))
        todo.append((d / "som.wav", "abertura.wav"))
        n = 0
        for src, name in todo:
            if src.exists():
                shutil.copyfile(src, folder / name)
                n += 1
        print(f"  bruto: {n} passadas inteiras em {folder.name}/")

    # ------------------------------------------------------------------ junta
    def concat(self, out: Path) -> None:
        listfile = self.work / "parts.txt"
        listfile.write_text(
            "".join(f"file '{p.as_posix()}'\n" for p in self.parts), encoding="utf-8")
        tmp = self.work / "joined.mp4"
        cmd = ["ffmpeg", "-y", "-hide_banner", "-loglevel", "error",
               "-f", "concat", "-safe", "0", "-i", str(listfile),
               "-c", "copy", "-movflags", "+faststart", str(tmp)]
        subprocess.run(cmd, check=True)

        if self.args.audio:
            music = Path(self.args.audio).resolve()
            dur = float(subprocess.run(
                ["ffprobe", "-v", "error", "-show_entries", "format=duration",
                 "-of", "csv=p=0", str(tmp)],
                capture_output=True, text=True, check=True).stdout.strip())
            cmd = ["ffmpeg", "-y", "-hide_banner", "-loglevel", "error",
                   "-i", str(tmp), "-i", str(music),
                   "-filter_complex",
                   f"[1:a]afade=t=in:st=0:d=2,afade=t=out:st={dur - 3:.2f}:d=3,"
                   f"atrim=0:{dur:.3f},asetpts=N/SR/TB[a]",
                   "-map", "0:v", "-map", "[a]", "-c:v", "copy",
                   "-c:a", "aac", "-b:a", "192k", "-shortest",
                   "-movflags", "+faststart", str(out)]
            subprocess.run(cmd, check=True)
        else:
            shutil.copyfile(tmp, out)


def probe_frames(path: Path) -> int:
    r = subprocess.run(
        ["ffprobe", "-v", "error", "-select_streams", "v:0", "-count_frames",
         "-show_entries", "stream=nb_read_frames", "-of", "csv=p=0", str(path)],
        capture_output=True, text=True)
    try:
        return int(r.stdout.strip())
    except ValueError:
        return 0


def path_url(p: Path) -> str:
    """O caminho como o FCP7 XML quer: file://localhost/D:/pasta/arquivo.mp4."""
    return "file://localhost/" + str(p.resolve()).replace("\\", "/")


def xml_text(s: str) -> str:
    return (s.replace("&", "&amp;").replace("<", "&lt;").replace(">", "&gt;"))


def fcp7_xml(files: list[tuple[Path, int]], fps: int, name: str) -> str:
    """Uma linha do tempo em FCP7 XML com os trechos em ordem, sem buracos.

    E o formato que o Premiere, o DaVinci Resolve e o CapCut leem para
    montar a sequencia com os cortes ja postos; os arquivos ficam ao lado,
    entao mover a pasta inteira nao quebra os caminhos.
    """
    rate = f"<rate><timebase>{fps}</timebase><ntsc>FALSE</ntsc></rate>"
    chars = (f"<samplecharacteristics>{rate}"
             f"<width>{W}</width><height>{H}</height>"
             "<pixelaspectratio>square</pixelaspectratio>"
             "</samplecharacteristics>")
    items, at = [], 0
    for i, (f, frames) in enumerate(files, start=1):
        if frames <= 0:
            continue
        nm = xml_text(f.name)
        items.append(
            f"""          <clipitem id="clipitem-{i}">
            <name>{nm}</name>
            <duration>{frames}</duration>
            {rate}
            <start>{at}</start>
            <end>{at + frames}</end>
            <in>0</in>
            <out>{frames}</out>
            <file id="file-{i}">
              <name>{nm}</name>
              <pathurl>{xml_text(path_url(f))}</pathurl>
              {rate}
              <duration>{frames}</duration>
              <media><video>{chars}</video></media>
            </file>
          </clipitem>""")
        at += frames
    return f"""<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE xmeml>
<xmeml version="4">
  <sequence id="sequence-1">
    <name>{xml_text(name)}</name>
    <duration>{at}</duration>
    {rate}
    <media>
      <video>
        <format>{chars}</format>
        <track>
{chr(10).join(items)}
        </track>
      </video>
    </media>
  </sequence>
</xmeml>
"""


def main() -> int:
    ap = argparse.ArgumentParser(description="Monta o trailer de comparacao do Yorae Project.")
    ap.add_argument("--lang", choices=["en", "pt"], default="en")
    ap.add_argument("--out", default=str(ROOT.parent / "yorae-trailer.mp4"))
    ap.add_argument("--work", default=str(ROOT / "tools" / "trailer" / "_build"))
    ap.add_argument("--audio", help="trilha para colar por cima (mp3, ogg, wav)")
    ap.add_argument("--fps", type=int, default=60)
    ap.add_argument("--cena-max", type=float, default=8.0,
                    dest="cena_max",
                    help="segundos de cada cena no trailer montado (0 = tudo)")
    ap.add_argument("--abertura", choices=["jogo", "campo", "ambas"],
                    default="jogo",
                    help="como o trailer abre: jogo = a gravacao do boot, "
                         "com a cinematica em 4:3 e o titulo abrindo para "
                         "16:9; campo = so a passada da praia, com tarjas "
                         "que imitam a abertura; ambas = as duas")
    ap.add_argument("--sem-corte", action="store_true", dest="sem_corte",
                    help="usar o comeco de cada cena mesmo quando a camera "
                         "abre e mostra a borda do palco (ver pick_start)")
    ap.add_argument("--quick", action="store_true", help="previa rapida, qualidade menor")
    ap.add_argument("--dry-run", action="store_true", help="so imprime os comandos")
    ap.add_argument("--no-edit", action="store_true",
                    help="nao escrever a pasta de trechos nem o trailer.xml")
    args = ap.parse_args()

    if shutil.which("ffmpeg") is None:
        print("ffmpeg nao encontrado no PATH.", file=sys.stderr)
        return 1
    faltando = [p for p in (FONT_BODY,) if not p.exists()]
    if faltando:
        print("fontes ausentes: " + ", ".join(str(p) for p in faltando), file=sys.stderr)
        return 1

    b = Build(args)
    print("montando trechos...")
    b.boot()
    b.opening()
    b.intro()
    b.scenes()
    for cmp_args in COMPARISONS:
        b.comparison(*cmp_args)
    b.montage()
    b.features()
    b.endcard()

    if args.dry_run:
        return 0

    out = Path(args.out).resolve()
    out.parent.mkdir(parents=True, exist_ok=True)
    print("juntando...")
    b.concat(out)
    print(f"pronto: {out}")
    if not args.no_edit:
        folder = out.with_name(out.stem + "_trechos")
        xml = b.export_edit(folder)
        print(f"para editar: {folder}")
        print(f"  abra {xml.name} no Premiere, no Resolve ou no CapCut")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
