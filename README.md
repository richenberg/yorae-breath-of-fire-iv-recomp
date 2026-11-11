# Breath of Fire IV para PC

Um port nativo de **Breath of Fire IV** (PlayStation, versão americana SLUS-01324) para Windows, feito por recompilação estática do código do jogo. Não é um emulador: o código do jogo vira código nativo de PC, rodando sobre uma reimplementação do PS1. Este projeto parte do [bof4-recomp](https://github.com/plaught-armor/bof4-recomp) de plaught-armor e acrescenta:

- **Painel de opções** (F1 ou Select+Start), em português ou inglês, com mouse e teclado
- **Widescreen** de verdade, inclusive ultrawide (21:9, 32:9), e qualquer resolução
- **Tradução PT-BR** dos textos, nomes de itens, habilidades e inimigos, em fonte TrueType nítida
- **Trilha sonora da versão de PC** (GOG), se você tiver o jogo da GOG
- **Visual**: nitidez FidelityFX CAS, estilo HD-2D (miniatura, brilho, partículas), filtro CRT, antisserrilhado, filtro de pixel art, ajustes de cor, luz nos sprites
- **Conveniência**: turbo, pular cenas, repetir ação na batalha, modo foto (F10/F12), contador de FPS, bestiário, 33 conquistas
- **Acessibilidade**: tamanho do texto, correção para daltonismo, redução de flashes
- **Conteúdo cortado restaurado** (opções do Painel): a **Loja Dengeki**, cortada da versão americana, reaberta numa floresta a sudoeste do Mt. Glom; a vila de teste **Noritake's Town**, com loja e Manillo, acessível pela mesma floresta; os **itens** que as lojas da versão americana deixaram de vender; a habilidade **Identify** (Scias aprende no nível 3); e as **falas em japonês do filme de abertura**, legendadas
- **Pacotes de textura e vídeo em alta**: extraia as texturas, faça o upscale e o jogo carrega

## Instalação (Windows)

**Este repositório não contém nada do jogo.** Você precisa da sua própria cópia do disco americano, como imagem `.cue` + `.bin`.

1. Baixe este repositório (Code › Download ZIP) e extraia numa pasta.
2. Dê dois cliques em **`Instalar.bat`**.
3. Escolha o arquivo `.cue` do seu disco e, se tiver, a pasta do Breath of Fire IV da GOG.
4. Clique em **Instalar**. O instalador baixa as ferramentas que faltarem (Visual Studio Build Tools e o compilador Odin), recompila o jogo **na sua máquina** e cria o atalho na Área de Trabalho.

Requisitos: Windows 10/11 de 64 bits, cerca de 10 GB de RAM livre durante a instalação (leva alguns minutos) e, para desenhar na placa de vídeo, Vulkan 1.3.

Depois de instalado: **F1** abre o Painel, **F10** o modo foto, **F12** salva uma foto, **F11** alterna a tela cheia.

## Upscale de texturas e vídeo

- Texturas do disco: `python tools/assets/extract_textures.py "<Track 1 .bin>" port/upscale` grava tudo em `port/upscale/disco/`. No jogo, Painel › "Gravar texturas" grava em `port/upscale/texturas/` as texturas com as cores exatas, conforme aparecem.
- Coloque as versões ampliadas (mesmo nome, 2x a 16x) em `port/upscale/carregar/`.
- Vídeo de abertura: `tools/assets/extract_video.py` grava os quadros em `port/upscale/video/frames/`. Os quadros ampliados vão em `port/upscale/video/hd/`.

## Aviso legal

Breath of Fire IV é © Capcom. Este projeto não é afiliado nem endossado pela Capcom. Nenhum código, imagem ou som do jogo é distribuído: tudo é gerado a partir da cópia do próprio jogador (veja [docs/projeto/adr/0004](docs/projeto/adr/0004-distribuicao-por-instalador-que-compila-localmente.md)). Licença GPL-3.0.

---

# Breath of Fire IV recomp (upstream notes, English)

A native PC port of Breath of Fire IV (PlayStation, US release SLUS-01324),
made by statically recompiling the game's MIPS code to [Odin](https://odin-lang.org/).
The recompiled code runs on a reimplemented PS1 (CPU, GTE, GPU, SPU, CD-ROM,
MDEC, XA, pads, memory cards), with no emulator core and no BIOS image. On
top of that, a quality-of-life layer adds hi-res Vulkan rendering, smooth
60/120/240 Hz motion, a free third-person camera, seamless towns, faster
doors and text, battle and balance options, restored cut content and more.
See [docs/port-changes.md](docs/port-changes.md) for the full list.

**This repository contains no game code or data.** You need your own copy of
the disc. The recompiled code (`port/src/rec`) is generated from it on your
machine by `setup.sh` (`setup.bat` on Windows).

## Building

Requirements:

- Linux, x86-64. Only Linux is tested: the Windows scripts (`setup.bat`,
  `port\build.bat`) are untested, and macOS is untested and has no scripts
- [Odin](https://odin-lang.org/) (developed with `dev-2026-10`); on Windows
  Odin also needs the MSVC build tools and Windows SDK (see Odin's install
  guide)
- on Linux SDL2 (Windows uses the `SDL2.dll` that ships with Odin)
- about 10 GB of free RAM to build
- for drawing on the GPU: a Vulkan 1.3 driver with dynamic rendering local
  read and 64-bit shader integers and floats (without one the port draws in
  software)
- ps-recomp (its recompiler, the emulated PS1 in its `psx` package, and
  the `core` package: tracing, capture, PNG, environment): kept in
  `ps-recomp/` as a git subtree of plaught-armor/ps-recomp (updated with
  `git subtree pull --prefix=ps-recomp <ps-recomp repo> <branch>`);
  `PS_RECOMP` names another checkout

Steps:

1. Rip your disc as a cue plus raw (2352-byte sector) bin tracks. Put
   `Breath of Fire IV.cue`, `Breath of Fire IV (Track 1).bin` and
   `Breath of Fire IV (Track 2).bin` in the repository root.
2. Run `./setup.sh` (on Windows, `setup.bat` from an
   "x64 Native Tools Command Prompt"). It does the following:
   - builds the tools into `tools/bof4tools` (`tools/build.sh`, or
     `tools\build.bat` on Windows);
   - extracts the disc's files to `disc/` (`bof4tools disc-extract`);
   - checks that the executable is the US release;
   - extracts the code overlays to `overlays/` (`bof4tools emi-extract`);
   - recompiles everything into `port/src/rec` (ps-recomp's recompiler, with
     `tools/recomp.tsv`);
   - builds the port (`port/build.sh`, or `port\build.bat` on Windows,
     which also copies `SDL2.dll` next to `bof4.exe`).
3. Run the port from `port/`: `cd port && ./bof4` (Windows: `cd port`,
   then `bof4`).

The build targets the build machine's CPU (`-microarch:native`). To build a
binary for other machines, set `BOF4_ARCH=x86-64-v3` before running setup.
After the first setup, `port/build.sh` (`port\build.bat`) rebuilds on its
own; `port/build.sh debug` (`port\build.bat debug`) adds debug info.

On Windows the port does not load rooms ahead in the background: Linux does
that in a `fork()` copy of the game, which Windows lacks. Rooms load when the
party walks in, as on the PS1.

The hi-res picture is drawn with Vulkan by default. The environment variable
`BOF4_GPU` picks the renderer: `vk` (Vulkan) or `sw` (the CPU rasterizer,
also `[window] hardware = false` in bof4.ini). With no Vulkan device that
will do, the port draws in software. See
[docs/graphics.md](docs/graphics.md#hardware-renderer).

Settings are in `port/bof4.ini` (written when a setting changes in game;
missing means defaults). Most can also be changed in game, from the
camp menu's Setting > Extras page. Memory cards are
`port/bof4_slot1.mcd` and `port/bof4_slot2.mcd`.

## Layout

| Path | What |
|---|---|
| `port/src/qol` | features and mods, hooked into game functions |
| `port/src/rec` | generated: the recompiled game code (not in the repo) |
| `tools/` | `bof4tools` (in Odin): setup, disc and overlay extractors, map block tool, research helpers; Ghidra scripts |
| `docs/` | reverse-engineering and modding notes: start at [docs/README.md](docs/README.md) |
| `tests/` | `run.py`: replays recorded sessions and routes headless and compares every present against a recorded reference, see [tests/README.md](tests/README.md) |

## Modding

[docs/architecture.md](docs/architecture.md) explains how the port runs the
game and how to hook a game function. The other guides record what is known
about the game's field engine, maps and story flags, battle, text, and
graphics, with addresses.

## License

GPL-3.0; see [LICENSE](LICENSE). Breath of Fire IV is © Capcom. This project
is not affiliated with or endorsed by Capcom.
