#!/usr/bin/env python3
"""Grava cenas jogadas e as repete com e sem efeitos, para o trailer.

A ideia: voce joga a cena uma vez, o port anota cada botao e cada arrasto de
camera em `input.rec` (BOF4_DEBUG_DIR), e depois a mesma sessao e repetida
duas vezes (BOF4_REPLAY), uma com os efeitos desligados e outra com tudo
ligado. Com BOF4_CAPTURE_LOCKED cada present vira exatamente um quadro, entao
os dois videos saem do mesmo tamanho, quadro a quadro, por mais que um tenha
rodado mais rapido que o outro. E so isso que deixa a varredura do trailer
passar de um lado para o outro sem nada desencontrar.

    python tools/trailer/clips.py list
    python tools/trailer/clips.py record cidade     # voce joga
    python tools/trailer/clips.py replay cidade     # gera off.mkv e on.mkv
    python tools/trailer/clips.py replay --all

Cada cena mora em tools/trailer/clips/<nome>/, com a sessao, as copias dos
cartoes de memoria usados e os dois videos. A pasta inteira e ignorada pelo
git.

Os dois lados sao alinhados pela deixa do piloto (autoplay.odin): o save e
carregado pelo mesmo roteiro na gravacao e na repeticao, e so quando o campo
aparece o comando `record` abre o registro (presents contados dali) ou
`replay` solta a sessao gravada. Assim nao importa que o carregamento custe
mais presents de um lado que do outro, o que antes jogava as entradas do
jogador em cima da tela de carregamento e deixava a cena de fora.
"""

from __future__ import annotations

import argparse
import json
import os
import re
import shutil
import subprocess
import sys
import time
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(ROOT / "tools" / "assets"))

import collect_textures as ct  # noqa: E402
import site_shots as ss  # noqa: E402

EXE = Path(ct.EXE)
PORT = Path(ct.PORT)
CLIPS = HERE / "clips"

def preset_ini(file_name: str) -> str:
    """As opcoes de uma predefinicao do port, como linhas de INI.

    A predefinicao e a fonte: `port/presets/*.ini` e o que o jogador escolhe
    no Painel, entao o trailer mostra o que ele vai ver, e mudar a
    predefinicao muda o video sem mexer aqui.
    """
    out = []
    for line in (PORT / "presets" / file_name).read_text(
            encoding="utf-8").splitlines():
        line = line.strip()
        if not line or line.startswith("#") or line.startswith("["):
            continue
        if line.split("=")[0].strip() in ("name", "name_en"):
            continue
        out.append(line)
    return "\n".join(out) + "\n"


# O lado "depois" de toda comparacao: a predefinicao HD-2D suave, que e o
# meio-termo do Painel. A HD-2D cheia deixava os efeitos fortes demais no
# video, e por isso e so a terceira coluna da comparacao de tres lados.
#
# As duas vem do arquivo, nao de ss.HD2D: a constante do site_shots passou a
# guardar o visual suave (as capturas do site usam ele), entao lê-la aqui
# deixava as duas colunas iguais.
SOFT = preset_ini("02 HD-2D suave.ini") + "color_grade = true\n"
FULL = preset_ini("01 HD-2D.ini") + "anti_alias = true\ncolor_grade = true\n"

# A aparencia do PlayStation: 4:3, sem widescreen, sem filtro de textura.
PS1_WINDOW = dict(aspect="4:3", size="1440x1080", detail=1,
                  widescreen="false", window="smooth_textures = false\n")
WIDE = dict(aspect="16:9", size="1920x1080", detail=6,
            widescreen="true", window="")


def t(en, pt):
    """Um texto nas duas linguas. O trailer sai em ingles por padrao."""
    return dict(en=en, pt=pt)


def say(text, lang="en"):
    """O texto na lingua pedida, aceitando tambem uma string solta."""
    if isinstance(text, dict):
        return text.get(lang) or text.get("en") or next(iter(text.values()))
    return text


# Os botoes que tem contrario: `twice` troca cada um pelo seu para fazer a
# volta do caminho.
MIRROR = {"up": "down", "down": "up", "left": "right", "right": "left",
          "l1": "r1", "r1": "l1"}


def mirror(moves: str) -> str:
    """O mesmo trajeto ao contrario: cada direcao pela sua oposta."""
    out = []
    for line in moves.splitlines():
        w = line.split()
        if len(w) >= 2 and w[0] == "press" and w[1] in MIRROR:
            w[1] = MIRROR[w[1]]
            line = " ".join(w)
        out.append(line)
    return "".join(l + "\n" for l in out)


def twice(moves: str) -> str:
    """A cena de ida e de volta: o dobro de material para editar depois.

    O usuario pediu o dobro de tempo em cada clipe. Repetir o trajeto tal e
    qual levaria o lider mais para longe a cada volta, e o chao bom de cada
    mapa e curto (no mercado ha um vazio branco a poucos passos). Entao a
    segunda metade e a primeira com as direcoes trocadas: o mesmo chao ja
    aprovado, visto de outro angulo, com os efeitos em outra fase e os NPCs
    em outro lugar. Numa cena que so aperta botao (a luta) a troca nao muda
    nada e a volta vira mais uma rodada, que e o que ela precisa.
    """
    return moves + mirror(moves)


def side(key, label, ini="", window=None):
    """Um lado da cena: a mesma passada com outras opcoes.

    `key` nomeia os arquivos da pasta (`off.mkv`), `label` e o que aparece
    embaixo da coluna no trecho de tres colunas (um `t(en, pt)`).
    """
    return dict(key=key, label=label, ini=ini, window=window or WIDE)


def clip(name, map_id, caption, sides=None, setup="", moves="", crop=0.5,
         skip_offstage=False):
    """Uma cena: onde comeca, o que a compara\u00e7\u00e3o mostra, e os lados.

    Com dois lados sai a compara\u00e7\u00e3o de sempre; com tres sai tambem o
    trecho de tres colunas (`columns`).

    `moves` e o que o piloto joga depois da deixa: sem ele a gravacao fica
    esperando o jogador. Com ele a cena e reproduzivel, entao regravar uma
    cena que ficou ruim e so mexer nestas linhas e rodar `record` de novo.

    O trajeto sai daqui dobrado (`twice`): cada cena e jogada de ida e de
    volta, que e o dobro de material para a edicao.

    `crop` e onde fica a fatia das tres colunas, de 0 (esquerda) a 1
    (direita). Meio a meio nem sempre pega o que interessa: na caverna a
    fogueira fica a direita.

    `skip_offstage` manda o montador procurar um trecho em que a camera
    nao abre alem do palco construido (make_trailer pick_start).
    """
    return dict(name=name, map_id=map_id, caption=caption, setup=setup,
                moves=twice(moves), crop=crop,
                skip_offstage=skip_offstage,
                sides=sides or [side("off", t("No effects", "Sem efeitos")),
                                side("on", t("With the pass", "Com o passe"),
                                     FULL)])


# Os extras de cada cena, o terceiro degrau das tres colunas. Eles sobem
# acima do que uma predefinicao poe, de proposito: numa coluna de 634px ao
# lado da HD-2D, um extra discreto nao se ve, e a coluna vira repeticao.
BATTLE_MAP = 0x080C
CAVE_EXTRA = ("point_lights = 1\ntorch_shadows = 0.9\nlight_sprites = 0.7\n"
              "lighting = 0.7\nsprite_relief = 0.7\ncontact_shadows = 0.6\n"
              "scene_glow = 0.6\nbloom_effects = true\nglow_rays = 0.6\n")
WATER_EXTRA = ("water_reflections = 1\ncontact_shadows = 0.6\n"
               "scene_glow = 0.55\nbloom_effects = true\nglow_rays = 0.4\n"
               "dust_motes = 0.5\n")
# Os raios do ceu so aparecem num mapa de ceu aberto com algo alto barrando
# o sol (painel.md): a 0,25 da foto antiga nao se via nada.
RAY_EXTRA = ("god_rays = 1\nsun_occlusion = 1\ncloud_shadows = 0.7\n"
             "canopy_shadows = 0.8\ndust_motes = 0.7\nscene_glow = 0.5\n"
             "bloom_effects = true\n")
CRT_ON = ("scanlines = 0.8\ncrt_mask = 0.8\ncrt_selective = false\n"
          "color_grade = true\ncontrast = 1.1\n")
CRT_OFF = "color_grade = true\ncontrast = 1.1\n"
# O que a terceira coluna empilha por cima dos extras do cenario, a pedido
# do usuario: o filtro CRT e a turma da nitidez. Numa coluna de 634px a
# fatia sai do video sem reescalar nada, entao a mascara do CRT e a borda
# que o escalador redesenha aparecem de verdade, o que num quadro inteiro
# de 1080p encolhido nao aconteceria.
STACK = ("pixel_art = all\nanti_alias = true\nsharpen = 0.7\n") + CRT_ON

CLIP_LIST = [
    clip("cidade", ss.MARKET,
         t("The market as the PlayStation drew it, and as the port draws it",
           "O mercado como o PlayStation desenhava, e como o port desenha"),
         [side("off", t("PLAYSTATION", "PLAYSTATION"), window=PS1_WINDOW),
          side("on", t("YORAE PROJECT", "YORAE PROJECT"), SOFT)],
         # O trajeto antigo saia do pedaco construido e o lado 4:3, que ve
         # menos de cada vez, terminava num chao branco e vazio. Aqui o
         # lider so anda entre as barracas, com o enquadramento parado.
         # Sem girar a camera de proposito: o mercado e o unico mapa onde
         # o r1 gira (medido em 24/12), e a poucos graus de rotacao o mapa
         # acaba num vazio branco em que o lado 4:3 cai inteiro.
         moves=("wait 45\npress up 55\nwait 30\npress left 45\n"
                "wait 30\npress down 50\nwait 30\npress right 40\n"
                "wait 45\n")),
    # 080c, o mesmo mapa da foto de batalha do site: tem encontro aleatorio,
    # que um mapa de cidade (o cais, o mercado) nao tem, e sem ele o `fight`
    # do piloto anda para sempre.
    clip("batalha", BATTLE_MAP,
         t("A fight, with and without the HD-2D pass",
           "Uma luta, com e sem o passe HD-2D"),
         [side("off", t("No effects", "Sem efeitos")),
          side("on", t("HD-2D", "HD-2D"),
               SOFT + "glow_rays = 0.3\nscene_glow = 0.45\n")],
         # A luta comeca antes da deixa, igual dos dois lados: o registro
         # guarda so o que foi jogado dentro dela. O wait deixa a transicao
         # azul da entrada passar, senao a cena abre nela em vez da luta.
         setup="fight start\nwait 420\n",
         # A camera abre e gira quando uma magia roda, e a largura a mais
         # mostra a borda do palco construido (canto preto em cima, chao
         # partido em claro e escuro). Nao e defeito do port: o mesmo
         # quadro no bruto sem efeito nenhum tem a mesma divisao. O
         # montador procura um trecho sem isso (make_trailer pick_start).
         skip_offstage=True,
         # Uma luta longa: a varredura do trailer cai no meio dela, e com
         # cinco segundos a emenda caia em cima de um golpe pela metade.
         moves=("wait 60\npress cross 6\nwait 110\npress cross 6\n"
                "wait 110\npress cross 6\nwait 120\npress cross 6\n"
                "wait 120\npress cross 6\nwait 120\npress cross 6\n"
                "wait 140\n")),
    clip("caverna", ss.CAVE,
         t("Cave: fire light and shadow, then CRT and the scaler on top",
           "Caverna: luz e sombra do fogo, e por cima o CRT e o escalador"),
         [side("off", t("No effects", "Sem efeitos")),
          side("hd2d", t("HD-2D", "HD-2D"), SOFT),
          side("extra", t("Everything on", "Tudo ligado"),
               SOFT + CAVE_EXTRA + STACK)],
         # A fogueira do mapa fica a direita do tile escolhido: o caminho
         # antigo (up, r1, down) andava para o escuro e as tres colunas
         # ficavam iguais. Aqui o lider vai ate o fogo e fica nele.
         moves=("wait 45\npress right 70\nwait 20\npress down 45\n"
                "wait 25\npress r1 40\nwait 25\npress right 45\n"
                "wait 30\npress l1 35\nwait 50\n"),
         crop=0.40),
    clip("agua", ss.DOCK,
         t("Water reflections, then CRT and the scaler on top",
           "Reflexo na agua, e por cima o CRT e o escalador"),
         [side("off", t("No effects", "Sem efeitos")),
          side("hd2d", t("HD-2D", "HD-2D"), SOFT),
          side("extra", t("Everything on", "Tudo ligado"),
               SOFT + WATER_EXTRA + STACK)],
         moves=("wait 45\npress down 80\nwait 20\npress r1 45\n"
                "wait 25\npress left 70\nwait 25\npress l1 40\nwait 50\n"),
         crop=0.34),
    # O par dos raios: o mapa da cachoeira tem ceu aberto e paredao alto, que
    # e o que o efeito precisa para desenhar o feixe.
    clip("raios", ss.WATERFALL,
         t("Sunlight coming down through the gap",
           "A luz do sol descendo pelo vao"),
         [side("off", t("No effects", "Sem efeitos")),
          side("on", t("Sky light rays", "Raios de luz do ceu"),
               SOFT + RAY_EXTRA)],
         moves=("wait 45\npress r1 70\nwait 30\npress up 60\n"
                "wait 25\npress l1 60\nwait 60\n")),
    # O CRT no mesmo lugar da foto do site (a cidade do deserto), agora com
    # a cena andando: a mascara so se le em movimento.
    clip("crt", ss.TOWN,
         t("The CRT filter: scanlines and aperture mask",
           "O filtro CRT: scanlines e mascara"),
         [side("off", t("No filter", "Sem filtro"), CRT_OFF),
          side("on", t("CRT filter", "Filtro CRT"), CRT_ON)],
         # A primeira gravacao parou atras de um portao, com o lider do
         # tamanho de uma unha: aqui ele desce para a praca aberta, que e
         # onde a mascara do CRT se le. Os `press r1`/`l1` daqui nao giram
         # nada (a cidade do deserto e de camera fixa, medido em 24/12):
         # valem como pausa no meio do trajeto, e e so para isso que ficam.
         moves=("wait 40\npress r1 60\nwait 25\npress down 90\n"
                "wait 25\npress l1 55\nwait 25\npress left 60\nwait 45\n")),
    # Os tres efeitos discretos que faltavam, a pedido do usuario. Todos
    # pedem video: parados nao se veem.
    clip("deserto", ss.DUNES,
         t("Heat haze: the air shimmers over the sand",
           "Tremor de calor: o ar ondula sobre a areia"),
         [side("off", t("No effects", "Sem efeitos")),
          side("on", t("Heat haze", "Tremor de calor"),
               SOFT + "heat_haze = 0.8\ndust_motes = 0.6\n")],
         moves=("wait 40\npress up 80\nwait 25\npress r1 55\n"
                "wait 30\npress right 70\nwait 50\n")),
    clip("floresta", ss.FOREST,
         t("Cloud and canopy shadows drifting over the ground",
           "Sombra de nuvem e de copa andando pelo chao"),
         [side("off", t("No effects", "Sem efeitos")),
          side("on", t("Drifting shadows", "Sombras que andam"),
               SOFT + "cloud_shadows = 0.9\ncanopy_shadows = 0.9\n"
                      "falling_leaves = 0.6\nsun_occlusion = 1\n")],
         moves=("wait 40\npress up 90\nwait 25\npress r1 50\n"
                "wait 30\npress left 70\nwait 50\n")),
]
BY_NAME = {c["name"]: c for c in CLIP_LIST}

# As cenas de uma passada so, para a montagem do fim: nada de comparar, so o
# jogo andando com tudo ligado. Antes eram fotos com zoom lento, e o usuario
# pediu video. Uma passada por lugar, sem replay: o piloto joga e a captura
# guarda o que ele jogou.
SHOW_INI = SOFT + "bloom_effects = true\nanti_alias = true\nsharpen = 0.5\n"
SHOW_WALK = ("wait 40\npress up 70\nwait 20\npress r1 45\nwait 30\n"
             "press right 55\nwait 45\n")
SHOW_TURN = ("wait 40\npress r1 80\nwait 25\npress up 55\nwait 45\n")
# Camera parada, ninguem andando (pedido do usuario, 23/12: "trechos so
# girando a camera, sem andar"). Girar nao da: medido em 24/12 mapa a mapa,
# `r1` so vira a vista no mercado (100c), e la a poucos graus ja comeca o
# vazio branco onde o mapa acaba. Cais, caverna, cachoeira, porto, cidade,
# muralha, vila, praia, dunas, floresta e templo tem camera fixa: o botao
# nao faz nada. Entao a passada que falta no bruto e esta, a vista parada
# com a cena viva por conta propria: NPCs andando, agua correndo, fogo,
# particulas e as sombras que passam. Todas as outras passadas tem o
# personagem andando e a camera atras dele.
SHOW_STILL = "wait 640\n"

# A passada com que o trailer abre: o jogo correndo num mapa de horizonte
# largo, que e onde a largura a mais se ve. A abertura das laterais de 4:3
# para 16:9 e feita por cima dela na montagem (make_trailer.opening): no jogo
# quem abre as laterais e o compositor, mas so meio segundo depois de um
# video, e no meio do campo nao ha video nenhum. O que o 4:3 mostra e o
# miolo deste mesmo quadro, entao tapar as laterais e ir destapando da o
# mesmo que a troca faria.
SHOW_OPEN = ("wait 60\npress right 90\nwait 35\npress r1 50\n"
             "wait 30\npress up 70\nwait 60\n")

SHOW_LIST = [
    dict(name="abertura_campo", map_id=ss.BEACH, moves=twice(SHOW_OPEN)),
    # O templo saiu da montagem: naquele mapa o sprite do lider sai preto
    # (um dos problemas conhecidos do README, luz nos sprites), e uma
    # silhueta preta no meio do trailer so chama atencao para o defeito.
    dict(name="tour_vila", map_id=ss.VILLAGE, moves=twice(SHOW_TURN)),
    dict(name="tour_mercado", map_id=ss.MARKET, moves=twice(SHOW_WALK)),
    dict(name="tour_deserto", map_id=ss.DUNES, moves=twice(SHOW_WALK)),
    dict(name="tour_praia", map_id=ss.BEACH, moves=twice(SHOW_WALK)),
    dict(name="tour_muralha", map_id=ss.WALL, moves=twice(SHOW_TURN)),
    dict(name="tour_cidade", map_id=ss.TOWN, moves=twice(SHOW_WALK)),
    # So giro de camera. Nao entram na montagem (a lista TOUR do
    # make_trailer e fixa): saem em bruto/, que e para onde o usuario pediu.
    # Camera parada. Nao entram na montagem (a lista TOUR do make_trailer e
    # fixa): saem em bruto/, que e para onde o usuario pediu. Sem `twice`:
    # nao ha trajeto para desfazer, so tempo de tela.
    dict(name="parado_cais", map_id=ss.DOCK, moves=SHOW_STILL),
    dict(name="parado_caverna", map_id=ss.CAVE, moves=SHOW_STILL),
    dict(name="parado_cachoeira", map_id=ss.WATERFALL, moves=SHOW_STILL),
    dict(name="parado_porto", map_id=ss.HARBOUR, moves=SHOW_STILL),
]
SHOW_BY_NAME = {s["name"]: s for s in SHOW_LIST}


def sides_of(c: dict) -> list:
    return c["sides"]


def side_by_key(c: dict, key: str) -> dict:
    for s in c["sides"]:
        if s["key"] == key:
            return s
    raise KeyError(key)


# O piloto carrega o save e para: daqui em diante quem joga e voce. `pulse
# manual` desliga o confirm automatico, que senao ficaria brigando com o seu
# controle, e `record` abre o registro das entradas aqui, com os presents
# contados deste ponto. O wait longo so mantem o script vivo ate voce fechar
# a janela.
PLAY_HEAD = ct.LOAD_SAVE + "until field\n"
PLAY_TAIL = """pulse manual
record
wait 9000000
"""
# Quando a cena traz `moves`, quem joga e o piloto e a sessao termina
# sozinha: o `quit` fecha a janela e o registro para ali.
PLAY_AUTO = """pulse manual
record
{moves}quit
"""

# A repeticao faz o mesmo caminho ate o campo e so entao solta a sessao
# (`replay`). Enquanto ela corre o resto do script espera; acabada, um wait
# curto e um quit fecham a janela, o que finaliza o video da captura.
REPLAY_TAIL = """pulse manual
replay
wait 30
quit
"""


def script_for(c: dict, tail: str) -> str:
    """O roteiro do piloto ate a deixa, igual na gravacao e na repeticao.

    O `setup` da cena (uma luta, por exemplo) roda antes da deixa nos dois
    lados, entao o registro so guarda o que foi jogado depois dela.
    """
    return (PLAY_HEAD + c.get("setup", "") + tail).format(
        timeout=9000000, moves=c.get("moves", ""))


def warp_for(map_id: int) -> str:
    """O warp da cena, com o tile onde ficar.

    O warp sozinho larga o lider na posicao do save, que na maioria dos mapas
    cai fora do pedaco construido: a tela fica preta com o lider sozinho no
    meio. O site_shots ja mantem, por mapa, o tile de onde o lugar aparece
    (PICKED e tiles.tsv); aqui o mesmo tile serve a cena.
    """
    key = "%04x" % map_id
    tile = ss.tiles_read().get(key)
    if tile is None:
        return key
    return "%s:%d,%d" % (key, tile[0], tile[1])


# O ini base vem do site_shots, que fotografa: la o som nao importa e o
# bloco [audio] desliga a musica. Aqui importa, e o usuario pediu tudo
# gravado com som. A pasta da trilha em alta qualidade sai do bof4.ini do
# jogador, que e quem sabe onde ela esta; sem ela, fica a do disco.
def music_lines() -> str:
    pc, folder = "true", ""
    ini = PORT / "bof4.ini"
    if ini.exists():
        sect = ""
        for line in ini.read_text(encoding="utf-8",
                                  errors="replace").splitlines():
            t = line.strip()
            if t.startswith("["):
                sect = t.strip("[]").lower()
                continue
            if sect != "audio" or "=" not in t or t.startswith("#"):
                continue
            k, v = (x.strip() for x in t.split("=", 1))
            if k == "pc_music":
                pc = v
            elif k == "pc_dir":
                folder = v
    out = "pc_music = %s\n" % pc
    if folder:
        out += "pc_dir = %s\n" % folder
    return out + "music_volume = 1\n"


def ini_for(c: str, win: dict, language="pt") -> str:
    text = ss.BASE.format(aspect=win["aspect"], size=win["size"],
                          detail=win["detail"], language=language,
                          widescreen=win["widescreen"],
                          effects=ss.EFFECTS_OFF + c,
                          window=win["window"], text="")
    return text.replace("pc_music = false\nmusic_volume = 0\n",
                        music_lines())


def base_env(folder: Path, cfg: Path) -> dict:
    env = dict(os.environ)
    env.update({
        "BOF4_CONFIG": str(cfg),
        "BOF4_MCD": str(folder / "c1.mcd"),
        "BOF4_MCD2": str(folder / "c2.mcd"),
    })
    return env


def copy_saves(folder: Path) -> None:
    for slot in (1, 2):
        src = PORT / ("bof4_slot%d.mcd" % slot)
        dst = folder / ("c%d.mcd" % slot)
        if src.exists() and not dst.exists():
            shutil.copy(src, dst)


def last_present(rec: Path) -> int:
    """O present da ultima entrada da sessao: quantos quadros ela vale."""
    high = 0
    with rec.open(encoding="utf-8", errors="replace") as f:
        for line in f:
            m = re.match(r"\s*\S+\s+(\d+)", line)
            if m:
                high = max(high, int(m.group(1)))
    return high


def first_input_after(rec: Path, after: int) -> int:
    """O primeiro botao ou analogico da sessao depois do present `after`.

    Ate o campo aparecer quem aperta e o piloto, carregando o save; dai em
    diante e o jogador. A cena do trailer comeca nesse primeiro toque dele.
    """
    first = 0
    with rec.open(encoding="utf-8", errors="replace") as f:
        for line in f:
            m = re.match(r"\s*([IS])\s+(\d+)", line)
            if m and int(m.group(2)) > after:
                at = int(m.group(2))
                first = at if first == 0 else min(first, at)
    return first


# O piloto anuncia no log o present da deixa, e e esse o marco que alinha as
# passadas. O numero em si muda de uma para a outra: o carregamento do save
# nao custa os mesmos presents numa corrida solta (FAST) e numa no ritmo do
# console, e na gravacao o piloto ainda responde sozinho a caixa "Sim/Nao"
# que na repeticao espera o botao gravado. O que nao muda e o intervalo entre
# a deixa e cada toque do jogador, porque o registro e escrito e lido contado
# dali. Por isso a cena e cortada de cada lado pela deixa *daquela* passada,
# e nao por um present fixo.
CUE_AT = re.compile(r"autoplay: (?:record|replay) from present (\d+)")

# Quadros de respiro antes do primeiro toque do jogador (meio segundo).
LEAD_IN = 30


def cue_present(log: Path, default=0) -> int:
    """O present em que o piloto abriu o registro ou soltou a sessao."""
    if not log.exists():
        return default
    found = [int(m.group(1))
             for m in CUE_AT.finditer(log.read_text(encoding="utf-8",
                                                    errors="replace"))]
    return found[0] if found else default


# ------------------------------------------------------------------ gravar
def record(name: str, language: str) -> int:
    c = BY_NAME[name]
    folder = CLIPS / name
    rec = folder / "input.rec"
    if rec.exists():
        print("ja existe uma sessao em %s" % rec)
        print("apague o arquivo para gravar de novo.")
        return 1
    folder.mkdir(parents=True, exist_ok=True)
    copy_saves(folder)

    # Voce joga com o ultimo lado, o mais enfeitado: e o que o trailer
    # mostra por cima.
    rich = c["sides"][-1]
    cfg = folder / "play.ini"
    cfg.write_text(ini_for(rich["ini"], rich["window"], language),
                   encoding="utf-8")
    auto = c.get("moves") and PLAY_AUTO or PLAY_TAIL
    (folder / "auto.txt").write_text(script_for(c, auto), encoding="utf-8")

    env = base_env(folder, cfg)
    env.update({
        "BOF4_WARP": warp_for(c["map_id"]),
        "BOF4_AUTO": str(folder / "auto.txt"),
        "BOF4_DEBUG_DIR": str(folder),
    })

    print("cena: %s" % say(c["caption"], language))
    print()
    if c.get("moves"):
        print("  O piloto joga a cena sozinho e fecha a janela no fim.")
        print("  O trajeto esta em `moves`, na definicao da cena: mexer nele")
        print("  e rodar `record` de novo da outra cena, reproduzivel.")
    else:
        print("  O port abre no mapa da cena, com os efeitos ligados.")
        print("  O piloto carrega o save sozinho: espere a tela do campo.")
        print("  Dai jogue a cena que voce quer no trailer, uns 8 a 12 s,")
        print("  e feche a janela. Movimento calmo rende mais que correria.")
    print()
    t0 = time.time()
    log = folder / "record.log"
    # O log vai para um arquivo de verdade, nao para um cano: o ffmpeg da
    # captura herda a saida do port, e um cano herdado so fecha quando ele
    # fecha, o que trava quem estiver lendo.
    with log.open("w", encoding="utf-8", errors="replace") as f:
        subprocess.run([str(EXE)], cwd=str(PORT), env=env, stdout=f, stderr=f)
    if not rec.exists():
        print("nada gravado: o port nao escreveu input.rec")
        return 1
    cue = cue_present(log)
    if cue == 0:
        print("o piloto nao abriu o registro: sem a linha `record` em %s"
              % log)
        return 1
    # Os presents do registro sao contados da deixa, entao o ultimo deles e o
    # tamanho da sessao e o primeiro toque ja e a distancia ate ele.
    presents = last_present(rec)
    # A cena comeca no primeiro toque do jogador, menos um respiro: o quadro
    # parado antes do movimento nao diz nada ao trailer.
    first = first_input_after(rec, 0)
    lead = max(0, (first or LEAD_IN) - LEAD_IN)
    frames = max(1, presents - lead)
    meta = dict(name=name, map_id=c["map_id"], language=language,
                presents=presents, cue=cue, lead=lead, frames=frames,
                seconds=round(frames / 60.0, 1),
                wall=round(time.time() - t0, 1))
    (folder / "clip.json").write_text(json.dumps(meta, indent=2),
                                      encoding="utf-8")
    print("gravado: %s, deixa no present %d, cena a partir do quadro %d "
          "da sessao (%.1f s)" % (rec, cue, lead, meta["seconds"]))
    print("agora: python tools/trailer/clips.py replay %s" % name)
    return 0


# ----------------------------------------------------------------- repetir
def one_pass(name: str, key: str, timeout_s: float) -> Path | None:
    c = BY_NAME[name]
    sd = side_by_key(c, key)
    folder = CLIPS / name
    meta = json.loads((folder / "clip.json").read_text(encoding="utf-8"))
    out = folder / ("%s.mkv" % key)
    if out.exists():
        out.unlink()

    raw = folder / ("%s_bruto.mkv" % key)
    if raw.exists():
        raw.unlink()

    cfg = folder / ("%s.ini" % key)
    cfg.write_text(ini_for(sd["ini"], sd["window"],
                           meta.get("language", "pt")), encoding="utf-8")

    # O mesmo roteiro da gravacao ate o campo, e ali a deixa que solta a
    # sessao. O replay nao termina sozinho: quando o registro acaba o port
    # segue rodando parado, e o piloto so volta a andar depois do ultimo
    # present dele (autoplay.odin: auto_pad espera replay_end), entao um
    # `wait` curto e um `quit` fecham a janela logo em seguida, o que fecha o
    # cano do ffmpeg e finaliza o video.
    stop = folder / ("%s_auto.txt" % key)
    stop.write_text(script_for(c, REPLAY_TAIL), encoding="utf-8")

    # A captura comeca na deixa (core.capture_cue): antes dela a janela ainda
    # muda de tamanho, abrindo de 4:3 para 16:9, e o ffmpeg so aceita um
    # tamanho. O bruto guarda da deixa ao fim da passada e o corte tira dele
    # a cena.
    env = base_env(folder, cfg)
    env.update({
        "BOF4_WARP": warp_for(c["map_id"]),
        "BOF4_AUTO": str(stop),
        "BOF4_DEBUG_DIR": "",
        "BOF4_REPLAY": str(folder / "input.rec"),
        "BOF4_CAPTURE": str(raw),
        "BOF4_CAPTURE_FROM": "cue",
        "BOF4_CAPTURE_LOCKED": "1",
        "BOF4_FAST": "1",
        "SDL_AUDIODRIVER": "dummy",
    })
    # O som sai da passada mais enfeitada, uma vez so.
    audio = key == c["sides"][-1]["key"]
    if audio:
        env["BOF4_AUDIO_DUMP"] = str(folder / "som_bruto.wav")

    print("  repetindo: %s..." % say(sd["label"]))
    log = folder / ("%s.log" % key)
    try:
        with log.open("w", encoding="utf-8", errors="replace") as f:
            subprocess.run([str(EXE)], cwd=str(PORT), env=env,
                           stdout=f, stderr=f, timeout=timeout_s)
    except subprocess.TimeoutExpired:
        # Matroska sobrevive a um processo morto: o video ate aqui presta.
        pass
    if not raw.exists() or raw.stat().st_size == 0:
        print("  falhou: %s nao saiu" % raw.name)
        return None

    # Com a captura travada, um present e um quadro, e a captura comeca na
    # deixa: o quadro 0 do bruto e o present seguinte a ela. A cena comeca o
    # mesmo tanto depois da deixa que teve na gravacao, e dura os mesmos
    # quadros dos dois lados.
    cue = cue_present(log)
    if cue == 0:
        print("  falhou: a deixa do replay nao aparece no log de %s" % key)
        return None
    lead = int(meta.get("lead", 0))
    frames = int(meta.get("frames", 1))
    if not cut(raw, out, max(0, lead - 1), frames):
        return None
    if audio and (folder / "som_bruto.wav").exists():
        # O som e gravado desde o inicio da passada, nao desde a deixa.
        cut_audio(folder / "som_bruto.wav", folder / "som.wav",
                  (cue + lead) / 60.0, frames / 60.0)
        (folder / "som_bruto.wav").unlink()
    raw.unlink()
    return out


def cut(src: Path, dst: Path, start: int, frames: int) -> bool:
    """Os `frames` quadros a partir do quadro `start` (contado do zero)."""
    cmd = ["ffmpeg", "-y", "-hide_banner", "-loglevel", "error",
           "-i", str(src),
           "-vf", "select='gte(n\\,%d)',setpts=N/FRAME_RATE/TB" % start,
           "-frames:v", str(frames), "-an",
           "-c:v", "libx264", "-preset", "veryfast", "-crf", "16",
           "-pix_fmt", "yuv420p", "-r", "60", str(dst)]
    r = subprocess.run(cmd, capture_output=True, text=True)
    if r.returncode != 0 or not dst.exists():
        print("  falhou o corte de %s: %s" % (src.name, r.stderr.strip()[-400:]))
        return False
    return True


def cut_audio(src: Path, dst: Path, start: float, seconds: float) -> None:
    subprocess.run(["ffmpeg", "-y", "-hide_banner", "-loglevel", "error",
                    "-ss", "%.4f" % start, "-t", "%.4f" % seconds,
                    "-i", str(src), str(dst)], capture_output=True, text=True)


# --------------------------------------------------------------- 3 colunas
# A mesma cena correndo em tres fatias verticais, cada uma com seu rotulo
# numa faixa embaixo. A faixa e translucida e mora **sobre** a imagem, a
# pedido do usuario: assim a coluna usa os 1080 inteiros e a fatia sai do
# video sem reescalar nada, pixel por pixel.
COL_W, COL_H = 634, 1080  # 3 colunas e 2 vaos de 9 enchem 1920
COL_GAP, STRIP = 9, 104   # a faixa dos rotulos, por cima da imagem
BAND = 0.45               # o quanto a faixa escurece o que esta atras
FONT = ROOT / "port" / "assets" / "fonts" / "Inter-SemiBold.ttf"


def esc(path) -> str:
    """Caminho do Windows dentro de um filtergraph."""
    return str(path).replace("\\", "/").replace(":", r"\:")


def columns(name: str, lang: str = "en") -> int:
    """Monta <name>_colunas.mp4 com os tres primeiros lados da cena."""
    c = BY_NAME[name]
    folder = CLIPS / name
    sides = c["sides"][:3]
    if len(sides) < 3:
        print("a cena %s nao tem tres lados" % name)
        return 1
    parts = [folder / ("%s.mkv" % sd["key"]) for sd in sides]
    missing = [p.name for p in parts if not p.exists()]
    if missing:
        print("faltam os videos: %s" % ", ".join(missing))
        return 1
    frames = min(probe_frames(p) for p in parts)
    if frames == 0:
        print("os videos nao tem quadros")
        return 1

    txt = folder / "txt"
    txt.mkdir(exist_ok=True)
    # A fatia sai do quadro sem reescalar: 634 de largura por 1080 de altura
    # e exatamente o que a coluna pede. `crop` da cena diz de onde: no meio
    # nem sempre esta o que interessa.
    pos = float(c.get("crop", 0.5))
    off = int(round((1920 - COL_W) * min(1.0, max(0.0, pos))))
    graph = ["color=c=black:s=%dx%d:r=60[bg]" % (1920, 1080)]
    for i in range(3):
        graph.append("[%d:v]crop=%d:%d:%d:0,setsar=1[c%d]"
                     % (i, COL_W, COL_H, off, i))
    last = "bg"
    for i in range(3):
        x = i * (COL_W + COL_GAP)
        graph.append("[%s][c%d]overlay=%d:0[o%d]" % (last, i, x, i))
        last = "o%d" % i
    # A faixa translucida, sobre a imagem e nao abaixo dela.
    graph.append("color=c=black@%.2f:s=%dx%d:r=60,format=rgba[band]"
                 % (BAND, 1920, STRIP))
    graph.append("[%s][band]overlay=0:%d:format=auto[bd]"
                 % (last, 1080 - STRIP))
    last = "bd"
    # Os rotulos na faixa, centrados em cada coluna.
    for i, sd in enumerate(sides):
        f = txt / ("col%d_%s.txt" % (i, lang))
        f.write_text(say(sd["label"], lang), encoding="utf-8")
        x = i * (COL_W + COL_GAP)
        graph.append(
            "[%s]drawtext=fontfile='%s':textfile='%s':fontsize=34"
            ":fontcolor=white:x=%d+(%d-text_w)/2:y=%d:borderw=0[t%d]"
            % (last, esc(FONT), esc(f), x, COL_W,
               1080 - STRIP + (STRIP - 34) // 2 - 4, i))
        last = "t%d" % i

    out = folder / ("%s_colunas.mp4" % name)
    cmd = ["ffmpeg", "-y", "-hide_banner", "-loglevel", "error"]
    for p in parts:
        cmd += ["-i", str(p)]
    som = folder / "som.wav"
    if som.exists():
        cmd += ["-i", str(som)]
    cmd += ["-filter_complex", ";".join(graph), "-map", "[%s]" % last]
    if som.exists():
        cmd += ["-map", "3:a"]
    cmd += ["-frames:v", str(frames), "-c:v", "libx264", "-preset", "slow",
            "-crf", "16", "-pix_fmt", "yuv420p", "-r", "60", str(out)]
    r = subprocess.run(cmd, capture_output=True, text=True)
    if r.returncode != 0 or not out.exists():
        print("falhou a montagem das colunas: %s" % r.stderr.strip()[-500:])
        return 1
    print("  colunas: %s (%d quadros)" % (out.name, probe_frames(out)))
    return 0


def probe_frames(path: Path) -> int:
    r = subprocess.run(
        ["ffprobe", "-v", "error", "-select_streams", "v:0",
         "-count_frames", "-show_entries", "stream=nb_read_frames",
         "-of", "csv=p=0", str(path)],
        capture_output=True, text=True)
    try:
        return int(r.stdout.strip())
    except ValueError:
        return 0


# ------------------------------------------------------- cenas de uma passada
# O fim do trailer era uma montagem de fotos com zoom lento. O usuario pediu
# video, entao cada lugar vira uma passada curta do piloto, gravada direto:
# aqui nao ha o que comparar, logo nao ha o que alinhar, e o par
# record/replay nao faz falta. A captura comeca na deixa e para no `quit`.
SHOW_TAIL = """pulse manual
record
{moves}quit
"""


def show(name: str, timeout_s: float, language: str = "en") -> int:
    """Grava uma passada so de um lugar, para a montagem do fim."""
    s = SHOW_BY_NAME[name]
    folder = CLIPS / name
    folder.mkdir(parents=True, exist_ok=True)
    copy_saves(folder)
    out = folder / ("%s.mp4" % name)
    raw = folder / "bruto.mkv"
    for p in (out, raw):
        if p.exists():
            p.unlink()

    cfg = folder / "show.ini"
    cfg.write_text(ini_for(SHOW_INI, WIDE, language), encoding="utf-8")
    auto = folder / "auto.txt"
    auto.write_text((PLAY_HEAD + SHOW_TAIL).format(timeout=9000000,
                                                   moves=s["moves"]),
                    encoding="utf-8")

    env = base_env(folder, cfg)
    env.update({
        "BOF4_WARP": warp_for(s["map_id"]),
        "BOF4_AUTO": str(auto),
        "BOF4_DEBUG_DIR": str(folder),
        "BOF4_CAPTURE": str(raw),
        "BOF4_CAPTURE_FROM": "cue",
        "BOF4_CAPTURE_LOCKED": "1",
        "BOF4_FAST": "1",
        "SDL_AUDIODRIVER": "dummy",
        # O usuario pediu tudo gravado com som: a passada de uma rodada
        # tambem guarda o seu, no mesmo recorte do video.
        "BOF4_AUDIO_DUMP": str(folder / "som_bruto.wav"),
    })
    print("  gravando: %s..." % name)
    log = folder / "show.log"
    try:
        with log.open("w", encoding="utf-8", errors="replace") as f:
            subprocess.run([str(EXE)], cwd=str(PORT), env=env,
                           stdout=f, stderr=f, timeout=timeout_s)
    except subprocess.TimeoutExpired:
        pass
    if not raw.exists() or raw.stat().st_size == 0:
        print("  falhou: %s nao saiu" % raw.name)
        return 1
    # Os primeiros quadros depois da deixa ainda pegam o lider parado: o
    # mesmo respiro das cenas comparadas tira isso.
    frames = max(1, probe_frames(raw) - LEAD_IN - 10)
    if not cut(raw, out, LEAD_IN, frames):
        return 1
    # O som corre desde o inicio da rodada e o video desde a deixa: o
    # recorte parte da deixa mais o mesmo respiro que o video levou.
    bruto_som = folder / "som_bruto.wav"
    if bruto_som.exists():
        cue = cue_present(log)
        cut_audio(bruto_som, folder / "som.wav",
                  (cue + LEAD_IN) / 60.0, frames / 60.0)
        bruto_som.unlink()
    raw.unlink()
    print("  %s: %d quadros" % (out.name, probe_frames(out)))
    return 0


# ------------------------------------------------------------- a abertura
# O comeco do trailer: a cinematica rodando em 4:3 e, no Start que pula para
# o titulo, as laterais abrindo para 16:9. Isso o port ja faz sozinho (o
# bloco `edges_open` de `edges_fill`, host/window.odin, meio segundo depois
# de um video), entao aqui so se filma.
#
# A deixa nao fica no primeiro quadro: a janela e redimensionada uma vez no
# boot (window_apply) e o ffmpeg so aceita um tamanho, entao a captura comeca
# depois que ela assentou. Dali em diante o tamanho nao muda mais, nem na
# passagem de 4:3 para 16:9: quem abre e o compositor, dentro da mesma
# janela, e e por isso que esta cena cabe numa captura so.
OPEN_TAIL = """timeout {timeout}
wait {settle}
record
wait {video}
press start 6
wait {title}
quit
"""
# Quadros antes da deixa. Dois motivos para serem tantos: a janela e
# redimensionada uma vez no boot, e ate o quadro ~460 o que esta na tela e o
# logo da Capcom e o branco depois dele. A captura comeca onde a animacao
# comeca.
OPEN_SETTLE = 610


def opening(video: int, title: int, timeout_s: float,
            language: str = "en") -> int:
    """Grava a abertura: a cinematica em 4:3 e o titulo abrindo para 16:9."""
    folder = CLIPS / "abertura"
    folder.mkdir(parents=True, exist_ok=True)
    copy_saves(folder)
    out = folder / "abertura.mp4"
    raw = folder / "bruto.mkv"
    for f in (out, raw):
        if f.exists():
            f.unlink()

    cfg = folder / "abertura.ini"
    cfg.write_text(ini_for(SHOW_INI, WIDE, language), encoding="utf-8")
    auto = folder / "auto.txt"
    auto.write_text(OPEN_TAIL.format(timeout=9000000, settle=OPEN_SETTLE,
                                     video=video, title=title),
                    encoding="utf-8")

    # Sem BOF4_WARP e sem carregar save: o jogo boota como boota para o
    # jogador, e e isso que o trailer abre mostrando.
    env = base_env(folder, cfg)
    env.update({
        "BOF4_AUTO": str(auto),
        "BOF4_DEBUG_DIR": str(folder),
        "BOF4_CAPTURE": str(raw),
        "BOF4_CAPTURE_FROM": "cue",
        "BOF4_CAPTURE_LOCKED": "1",
        "BOF4_FAST": "1",
        "BOF4_AUDIO_DUMP": str(folder / "som_bruto.wav"),
        "SDL_AUDIODRIVER": "dummy",
    })
    print("  gravando a abertura: %d quadros de video e %d de titulo..."
          % (video, title))
    log = folder / "abertura.log"
    try:
        with log.open("w", encoding="utf-8", errors="replace") as f:
            subprocess.run([str(EXE)], cwd=str(PORT), env=env,
                           stdout=f, stderr=f, timeout=timeout_s)
    except subprocess.TimeoutExpired:
        pass
    if not raw.exists() or raw.stat().st_size == 0:
        print("  falhou: %s nao saiu" % raw.name)
        return 1
    # A janela mudou de tamanho depois da deixa: a captura parou ali e o
    # resto do video sumiu. Vale dizer, porque o arquivo existe assim mesmo.
    txt = log.read_text(encoding="utf-8", errors="replace")
    if "no frame from here on" in txt:
        print("  atencao: a janela mudou de tamanho durante a captura.")
        print("  suba OPEN_SETTLE e grave de novo.")
    frames = probe_frames(raw)
    if not cut(raw, out, 0, frames):
        return 1
    som = folder / "som_bruto.wav"
    if som.exists():
        # O som corre desde o inicio da passada; a imagem, desde a deixa.
        cut_audio(som, folder / "som.wav", OPEN_SETTLE / 60.0, frames / 60.0)
        som.unlink()
    raw.unlink()
    print("  abertura.mp4: %d quadros (%.1f s)" % (frames, frames / 60.0))
    return 0


def replay(name: str, timeout_s: float, lang: str = "en") -> int:
    folder = CLIPS / name
    if not (folder / "input.rec").exists():
        print("sem sessao gravada para %s: rode `record %s` antes"
              % (name, name))
        return 1
    c = BY_NAME[name]
    print("cena %s" % name)
    counts = {}
    for sd in c["sides"]:
        p = one_pass(name, sd["key"], timeout_s)
        if p is None:
            return 1
        counts[sd["key"]] = probe_frames(p)
    print("  " + ", ".join("%s: %d quadros" % (k, n)
                           for k, n in counts.items()))
    if len(set(counts.values())) > 1:
        print("  atencao: os lados nao bateram em numero de quadros.")
        print("  o trailer corta pelo menor, mas vale conferir a cena.")
    if len(c["sides"]) >= 3:
        columns(name, lang)
    return 0


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    sub = ap.add_subparsers(dest="cmd", required=True)
    sub.add_parser("list", help="mostra as cenas e o que ja foi gravado")
    r = sub.add_parser("record", help="voce joga a cena, o port anota")
    r.add_argument("name", choices=sorted(BY_NAME))
    r.add_argument("--lang", default="en", choices=["pt", "en"])
    k = sub.add_parser("colunas", help="monta o trecho de tres colunas")
    k.add_argument("name", choices=sorted(BY_NAME))
    k.add_argument("--lang", default="en", choices=["pt", "en"])
    p = sub.add_parser("replay", help="repete a cena com e sem efeitos")
    p.add_argument("name", nargs="?", choices=sorted(BY_NAME))
    p.add_argument("--all", action="store_true")
    p.add_argument("--lang", default="en", choices=["pt", "en"])
    p.add_argument("--timeout", type=float, default=900)
    a = sub.add_parser("abertura",
                       help="grava a cinematica em 4:3 abrindo para 16:9")
    a.add_argument("--video", type=int, default=900,
                   help="quadros de cinematica antes do Start")
    a.add_argument("--titulo", type=int, default=360,
                   help="quadros de titulo depois do Start")
    a.add_argument("--lang", default="en", choices=["pt", "en"])
    a.add_argument("--timeout", type=float, default=1800)
    w = sub.add_parser("show", help="grava uma passada so, para a montagem")
    w.add_argument("name", nargs="?", choices=sorted(SHOW_BY_NAME))
    w.add_argument("--all", action="store_true")
    w.add_argument("--lang", default="en", choices=["pt", "en"])
    w.add_argument("--timeout", type=float, default=900)
    args = ap.parse_args()

    if not EXE.exists():
        print("port nao construido: rode port/build.bat", file=sys.stderr)
        return 1
    if not (PORT / "bof4_slot1.mcd").exists():
        print("sem save em port/bof4_slot1.mcd", file=sys.stderr)
        return 1

    if args.cmd == "list":
        for c in CLIP_LIST:
            folder = CLIPS / c["name"]
            rec = folder / "input.rec"
            if rec.exists():
                meta_path = folder / "clip.json"
                secs = ""
                if meta_path.exists():
                    meta = json.loads(meta_path.read_text(encoding="utf-8"))
                    secs = " (%.1f s)" % meta.get("seconds", 0)
                state = "gravada%s" % secs
                if all((folder / ("%s.mkv" % sd["key"])).exists()
                       for sd in c["sides"]):
                    state += ", repetida"
            else:
                state = "a gravar"
            print("%-10s %-22s mapa %04x  %d lados  %s"
                  % (c["name"], state, c["map_id"], len(c["sides"]),
                     say(c["caption"])))
        return 0

    if args.cmd == "record":
        return record(args.name, args.lang)

    if args.cmd == "colunas":
        return columns(args.name, args.lang)

    if args.cmd == "abertura":
        return opening(args.video, args.titulo, args.timeout, args.lang)

    if args.cmd == "show":
        names = (sorted(SHOW_BY_NAME) if args.all
                 else ([args.name] if args.name else []))
        if not names:
            print("diga o nome da cena, ou --all", file=sys.stderr)
            return 1
        bad = 0
        for n in names:
            bad |= show(n, args.timeout, args.lang)
        return bad

    names = sorted(BY_NAME) if args.all else [args.name]
    if names == [None]:
        print("diga o nome da cena, ou --all", file=sys.stderr)
        return 1
    bad = 0
    for n in names:
        if (CLIPS / n / "input.rec").exists():
            bad |= replay(n, args.timeout, args.lang)
        elif not args.all:
            bad |= replay(n, args.timeout, args.lang)
    return bad


if __name__ == "__main__":
    raise SystemExit(main())
