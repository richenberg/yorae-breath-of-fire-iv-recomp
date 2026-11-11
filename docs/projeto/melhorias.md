# Catálogo de Melhorias

Todas as Melhorias são opcionais. O Preset **Original** desliga tudo, e os outros Presets são **Recomendado** e **Personalizado**.
Termos: ver [GLOSSARY.md](GLOSSARY.md). Base: [ADR 0001](adr/0001-fork-do-bof4-recomp.md).

Status: **Upstream** = o bof4-recomp já faz · **Novo** = vamos fazer · **Futuro** = depende de pesquisa ou fica para depois.
Prioridade da primeira versão: qualidade de vida (QoL) primeiro.
Plataformas: Windows é o alvo principal, o Linux não pode quebrar, e o Steam Deck é alvo secundário (com perfil de controle e preset de desempenho).

## Roteiro

1. Painel
2. Melhorias de QoL
3. Trilha MP3 da versão GOG
4. Texturas (dump e troca, [ADR 0003](adr/0003-texturas-por-dump-e-troca-em-tempo-de-execucao.md))
5. (Feito: instalador e ícone; falta publicar) Instalador gráfico e publicação; ícone no `bof4.exe` e no atalho (pedido do usuário) ([ADR 0004](adr/0004-distribuicao-por-instalador-que-compila-localmente.md))

## 1. Painel

| Melhoria | Status | Notas |
|---|---|---|
| Painel em overlay que pausa o jogo | Feito | Abre segurando Select+Start por cerca de 0,5 s, ou com F1 na hora. Os dois atalhos podem ser remapeados. |
| Mesmas opções no Painel e na tela Extras | Feito | Um único registro de opções ([ADR 0002](adr/0002-painel-e-extras-compartilham-opcoes.md)). |
| Abas: Gráficos, Jogo, Batalha, Controles, Guia | Feito | Teclado, controle e mouse. Fonte Inter, em português ou inglês (opção Idioma). Cada opção avisa quando exige reiniciar, e há Restaurar opção/aba. |
| Presets Original / Recomendado / Personalizado | Feito | Primeira linha da aba Jogo. |

## 2. QoL

| Melhoria | Status | Notas |
|---|---|---|
| Velocidade da batalha de 1 a 8x | Upstream | |
| Turbo (fast-forward global, 1,5x a 8x) | Feito | Segurar F ou R3, ou alternar ("Turbo alternado"). Na batalha, multiplica a velocidade de batalha. |
| Save States | Futuro | Num recomp, a posição dentro do código nativo não pode ser gravada como num emulador. O "salvar em qualquer lugar" e o autosave do upstream cobrem boa parte. |
| Salvar em qualquer lugar pelo menu do acampamento | Upstream | |
| Portas instantâneas, carregamento instantâneo, minimapa, quest tracker | Upstream | |
| Multiplicador de EXP e dinheiro | Feito | No Painel (aba Batalha: EXP e Zenny). |
| Correr por padrão | Pausado | Decisão adiada. |
| Pular cena | Feito (a testar) | Segurar Start por 0,5 s durante uma cena: acelera tudo sem som até a cena acabar, e os textos avançam sozinhos. Escolhas esperam o jogador. Apertar outro botão para. |
| Não pausar quando a janela perde o foco | Feito | GRÁFICOS › "Pausa automática". |
| Contador de FPS | Feito | GRÁFICOS › Visual. |
| Trilha MP3 da versão GOG (PC 2003) | Feito | Cada `BGMnnn.DAT` guarda, em MP3, as mesmas sequências do pacote SEP do PS1, uma por trecho. `SsSepPlay(pacote, n)` toca o trecho n, em loop ou uma vez, conforme o bit 0 do registro. O sequenciador do PS1 continua rodando com volume zero, e o volume e os fades pedidos pelo jogo vão para o MP3. Lido da instalação do usuário (`[audio] pc_dir`). Verificado por correlação com o MP3 (0,92). |
| Slider de taxa de encontros (0%–200%) | Feito | Opção "Encontros" (0 desliga). |
| Repetir última ação na batalha | Feito (magias e habilidades) | R2 no menu de comandos repete a magia ou habilidade da rodada anterior. Se o alvo caiu, passa para o próximo inimigo. Ataque simples, itens e defesa ainda não. Opção "Repetir (R2)" na aba Batalha. |
| Informação na batalha: HP e fraquezas do inimigo, log de dano | Novo | Desligado por padrão. Só aparece para inimigos já vistos ou analisados com Observe (ligado ao Bestiário). |
| Modo foto | Feito (sem câmera livre) | F10 congela o jogo sem escurecer a tela e esconde minimapa, FPS e avisos. F12 salva a foto, no tamanho real da janela e com todos os efeitos, em `port/fotos/`. Funciona também fora do modo foto, e a foto nunca sai com o minimapa nem o FPS. O Painel (F1) abre por cima, para ajustar os efeitos antes. Falta: girar e aproximar a câmera com o jogo congelado. |
| Timer na tela (IGT) e autosplitter do LiveSplit | Novo | |

## 3. Guia (aba do Painel)

| Melhoria | Status | Notas |
|---|---|---|
| Painel de Mestres | Upstream | Reaproveitar no Guia. |
| Combo dog (combos) | Upstream | Reaproveitar no Guia. |
| Bestiário (inclui o que dá para aprender via Observe) | Feito | Registra cada inimigo na primeira batalha (`bestiary.txt`). Inimigos ainda não encontrados não aparecem. |
| Galeria de recordes da pesca | Novo | |
| Conquistas locais (todos os Mestres, todos os peixes, todas as transformações de dragão…) | Feito (33) | Além das abaixo: todos os ensinamentos dos 12 Mestres, combos de 10 e 20 golpes, 100 e 600 batalhas, 50 e 100 espécies de inimigos, as 20 fadas, primeiro peixe e 9.500 pontos de pesca, 120 tipos de itens, bola Platina, 50 horas, as 6 formas de dragão e as 6 evoluídas, nível 99, 999.999 Zenny. Os recordes de dano e de combo vêm dos próprios contadores do jogo (os mesmos dos Mestres). Terminar o jogo (chegar ao save depois dos créditos, mapa 048f), Platina (todas as outras), Mestres (1, 6, os 12, todos os ensinamentos de um), primeiro combo, combo de 10.000 numa rodada, golpes de 1.000 e 9.999, primeiro dragão, Ryu nível 30 e 60, 100 mil e 500 mil Zenny. Valem para todos os saves do computador e ficam em `port/conquistas.txt`. Aparecem com um aviso na tela e no Painel › GUIA (Quadrado alterna com o Bestiário). |
| Conquistas nativas, com RetroAchievements opcional | Novo | Pedido do usuário: desafios próprios (pescar todos os peixes lendários, um combo de 10.000+ de dano), com integração opcional ao RetroAchievements. Ponto em aberto: o RetroAchievements reconhece o jogo pelo hash do disco e lê a memória do PS1. Num recomp a RAM do PS1 existe, mas é preciso confirmar se o rcheevos aceita o port. |
| Áudio posicional 3D / estéreo moderno | Novo | Pan e volume dos efeitos seguem a câmera 360° conforme ela gira pelo cenário. Depende de saber a posição de quem emite cada som no SPU. |

## 4. Visual

| Melhoria | Status | Notas |
|---|---|---|
| Render a 1x/2x/4x, sem dithering | Upstream | |
| Integer scaling, filtro nearest/linear | Upstream | |
| Câmera livre (L1/R1 e analógico direito) | Upstream | Padrão: analógico direito gira quando a câmera livre está ligada. |
| Bloom, profundidade de campo, vinheta, névoa | Upstream | |
| Widescreen 16:9 / ultrawide (expande só o 3D, sem esticar os sprites) | Experimental | Proporção (4:3 a 32:9, ou a do monitor), tamanho da janela, e projeção comprimida no GTE + imagem esticada. Sprites e minimapa já corrigidos. Faltam: HUD e menus do próprio jogo (esticam), batalha e mapa-múndi não testados. |
| Remover bordas pretas | Novo | Verificar onde elas aparecem. |
| Filtro CRT global: linhas de TV e máscara de abertura (aperture grille), com compensação de brilho | Feito | GRÁFICOS › Imagem: "Linhas de TV" e "Máscara CRT", de 0 a 100%. Sem curvatura por enquanto. As linhas só aparecem com Detalhe 2x ou 4x. |
| Nitidez FidelityFX CAS (a parte de nitidez do FSR 1) | Feito | GRÁFICOS › Imagem › Nitidez (padrão 50%). Aplicada na imagem em alta resolução, antes da ampliação para a janela. |
| Ajustes de imagem: brilho, contraste, saturação, temperatura | Feito | GRÁFICOS › Imagem. Uma matriz de cor única, aplicada em todas as telas. Sem gama. |
| Filtro de pixel art (EPX com corte diagonal) | Feito | GRÁFICOS › Imagem › Pixel art: Desligado, Sprites e 2D, ou Tudo. Arredonda as diagonais da arte ao ampliar. Só na GPU. Com Detalhe 2x o efeito é sutil (2x2 pixels por texel); com 4x desenha diagonais de 45°. |
| "Cor da cena" com a câmera normal | Feito | A gradação por mapa também vale fora da câmera 3ª pessoa. |
| Antisserrilhado (FXAA) | Feito | GRÁFICOS › Imagem › Antisserrilhado. |
| Estilo HD-2D (parecido com o Octopath Traveler) | Feito | GRÁFICOS › Imagem › "Estilo HD-2D" liga de uma vez: Miniatura (desfoque do alto e do baixo da tela), Brilho da cena, Partículas (só na GPU), cor mais quente e saturada, e vinheta. Cada efeito também pode ser ajustado sozinho. A miniatura e as partículas só aparecem no campo e na batalha. |
| CRT seletivo (só nos sprites 2D e na interface) | Futuro | Depende do renderer conseguir separar sprites do 3D. |
| Acessibilidade: tamanho de texto ajustável, filtros para daltonismo, reduzir flashes | Feito | GRÁFICOS › Imagem. "Tamanho do texto" (70–160%, com a Fonte TrueType ligada). "Daltonismo": correção (daltonização) para protanopia, deuteranopia e tritanopia. "Reduzir flashes": clarões semitransparentes que cobrem 70% ou mais da tela são desenhados a 30% da cor. O efeito dos flashes não foi verificado numa magia que tenha flash. |

## 5. Controles

| Melhoria | Status | Notas |
|---|---|---|
| Remapeamento completo (teclado, mouse, controle) | Upstream | |
| DualSense, Xbox e Switch Pro via SDL, com ícones certos no Painel | Novo | |
| Ícones dos botões dentro do Menu do Jogo | Novo | Via Pacote de Substituição. |

## 6. Pacotes de Substituição

O port carrega os pacotes; o projeto não produz nem distribui o conteúdo deles.

| Melhoria | Status | Notas |
|---|---|---|
| Sistema de carregamento de pacotes (texturas, ícones, fonte, áudio) | Novo | |
| Fonte nova (TrueType) | Feito | Mulish por padrão (`[text] font`), desenhada no lugar da fonte do jogo no alvo em alta resolução, mantendo as cores da paleta (ADR 0006). Cada letra cabe na largura que o jogo dá a ela. |
| Pacotes de texto (traduções da comunidade, como PT-BR) | Feito | `port/translations/*.tsv` (extract.py), escolhidos em "Idioma do jogo". |
| Ícones de itens e habilidades em alta resolução | Novo | Via pacote. |
| Trilha sonora HD / arranjada | Novo | Via pacote. |

## 6b. Extração de recursos para upscale

Pedido do usuário: extrair **todas** as texturas, sprites e vídeos do jogo para pastas organizadas, para fazer upscale de tudo e devolver ao jogo pelo pacote de texturas (ADR 0003 e 0006).

| Melhoria | Status | Notas |
|---|---|---|
| Extrator de texturas e sprites (PNG com as cores certas) | Feito | Painel › Sistema › "Gravar texturas": tudo o que é desenhado vai para `port/upscale/texturas/`, em `campo/mapa_XXXX`, `batalha`, `menus` e `outros`, sem repetir. Jogue pelas áreas que quer coletar. |
| Vídeo de abertura em alta | Feito (carregador) | Faça o upscale dos quadros de `port/upscale/video/frames/` (qualquer tamanho) e coloque-os, com os mesmos nomes (`ZBOF4_00001.png`…), em `port/upscale/video/hd/`. Durante o filme, cada quadro encontrado substitui o original. Quadro faltando mostra o original. |
| Extrator de vídeos (o filme de abertura) | Feito | `tools/assets/extract_video.py`: `port/upscale/video/ZBOF4.mp4` e `frames/` (1379 PNG). |
| Carregar os upscales no jogo | Feito | Coloque os PNGs ampliados (2x, 4x… até 16x), com o mesmo nome do dump, em `port/upscale/carregar/` (pode usar subpastas). São desenhados em cores próprias no lugar das originais, tanto em retângulos (2D) quanto em polígonos (3D), com precisão abaixo do texel. Só no desenho pela GPU. Painel › GRÁFICOS › Imagem › Carregar upscales. Nomes do dump: `paginaX_paginaY_clutX_clutY_u_v_LxA_tN.png`. |

## 7. Trapaças/Debug (aba escondida por padrão)

| Melhoria | Status | Notas |
|---|---|---|
| HP/AP infinito, teleporte de sala, mostrar o FPS | Novo | Desligadas por padrão. O upstream tem ferramentas de debug por variáveis de ambiente. |

## 8. Futuro / pesquisa

- Áudio japonês (precisa dos dados da versão JP).
- Restaurar diferenças da localização: primeiro confirmar quais existem de verdade.
- Trocar equipamento durante a batalha.
- Automatizar tarefas repetitivas na Vila das Fadas (definir quais).
- New Game+ (mexe no fluxo de progressão do jogo).
- Discord Rich Presence.
- Nomes de itens e magias editáveis (hoje vêm do bloco do tradutor, que juntou palavras como "ErvaMédica" para caber): virar tabela editável e remontar o bloco, respeitando o espaço de 7940 bytes e a largura das janelas.
- Logo da Capcom em alta resolução no lugar do original (pedido do usuário, referência: logos-world.net/wp-content/uploads/2022/06/Capcom-Logo.png). Via substituição de texturas (ADR 0006). A imagem é marca registrada: fica como arquivo local do jogador, fora do git.
- Pesca: opção de melhorar o tempo de resposta da linha (desligada por padrão, porque altera a dificuldade).

## 9. Modding e iluminação (pedidos do usuário, depois do roteiro principal)

| Melhoria | Status | Notas |
|---|---|---|
| Arquitetura aberta para mods (scripts Lua / dados em JSON) | Novo | Ganchos do port (eventos, menus, batalha) expostos a scripts. Os dados (itens, inimigos, textos) em JSON editável. |
| Luzes dinâmicas nos cenários 3D | Novo | Fontes de luz em tempo real (tochas, magias, sol entre árvores) com sombras. O renderer já tem profundidade por pixel, o que permite luz em espaço de tela. Sombras projetadas exigem a geometria da cena. |
| Sprites que reagem à luz do ambiente (tinting) | Feito | GRÁFICOS › Imagem › "Luz nos sprites" (o Estilo HD-2D liga a 60%). Os personagens pegam um pouco da cor e da luz do chão ao redor dos pés, medida no quadro anterior: escurecem em lugares escuros e puxam o tom de fogueiras e cavernas. Funciona na GPU e na CPU, com qualquer câmera. Pode também tingir um pouco algum elemento do HUD desenhado como sprite. |
| Normal maps nos sprites (sombreamento de pixel art) | Novo | Mapas de normais gerados para os sprites, para a luz do cenário dar relevo e brilho à arte 2D. Usa o mesmo mecanismo dos pacotes de textura (uma imagem a mais por sprite). |

## Bugs anotados

- (Corrigido) O rótulo "Attack" aparecia como "Memory", e "Slot 1" aparecia como "lot 1".

## 10. Anotado em 2026-11-11 (pedidos do usuário)

| Melhoria | Status | Notas |
|---|---|---|
| Som 5.1 (surround) | Feito (upmix) | Opção "Som surround 5.1": centro = o que os dois lados têm em comum, subwoofer = graves do centro, traseiras = a diferença entre os lados com 16 ms de atraso. Falta: cada voz do SPU no seu canal (verdadeiro 5.1), junto com o áudio posicional. Não testado em um sistema 5.1 real. |
| (antes) | — | O SPU do PS1 mistura em estéreo. Um 5.1 exige decidir para onde vai cada voz: música na frente e atrás, efeitos e vozes no centro, sons da batalha pela posição na tela. O miniaudio suporta 6 canais. Junto com o áudio posicional 3D (seção 2). |
| Importar saves da versão GOG e de emuladores | Feito | Botão "Importar saves" no launcher (faz backup do cartão). |
| (antes) | — | Os saves do Windows (`BOF4-NN.DAT`) já são o save cru do PS1 (`bof4tools save-to-mcd` converte). Cartões de emulador (`.mcd`/`.mcr` de 128 KB) já funcionam se copiados para `port/bof4_slot1.mcd`. Falta um botão no launcher/Painel que faça isso sozinho. |
| Procurar mais conteúdo cortado | Pesquisa | Já restaurados: loja Dengeki, Noritake's Town, itens das lojas, Identify, falas do filme. Procurar textos sem uso no disco, mapas sem entrada, inimigos e itens que nada usa. |
| A barra "/" entre números em TrueType | Feito | Célula u126 v224 da página da fonte, em `labels.tsv`. |
| HUD da batalha em TrueType (Hp, Ap, números da caixa pequena) | Feito (falta Enter Command) | Hp e Ap marcados `loose` em `labels.tsv`; os números já eram TrueType. "Enter Command" é desenhado como polígono, e a troca de rótulos só vale para retângulos. |
| Renderizar direto na resolução do monitor (6x, 8x, 9x) | Em andamento | Hoje o quadro vai da GPU para a memória da CPU e volta, e a 8x isso custa 134 MB por quadro (13 fps). Mostrar o quadro direto da GPU e aceitar escalas que não sejam potência de 2. |

## 11. Conteúdo censurado na versão americana (pedido do usuário)

Diferente do conteúdo cortado (seção 6/10): cenas e textos que a localização americana alterou em relação à japonesa.

| Censura | O que mudou | Viabilidade |
|---|---|---|
| Morte do Imperador Soniel (3ª cena) | Na versão japonesa, Fou-Lu decapita Soniel (em silhueta) e senta no trono diante do corpo, com Yuna assistindo. Na americana, a cena escurece antes. | **Feito**: `tools/uncensor.py <patcher> --jp <ISO japonesa Track 1>` monta o AREAD145 como o `transfer1` do patcher (saída idêntica byte a byte) e aplica o xdelta. Saves antigos de depois do Pabpab podem quebrar nesse mapa (aviso do README do patcher). No instalador também (campos do patcher e da ISO japonesa; `bof4tools uncensor`). |
| Banho de Nina e Ursula no lago; Ursula baixando as calças diante dos marinheiros | Encurtadas nas primeiras tiragens americanas e removidas nas seguintes e na europeia. | **Feito** com o patcher "Breath of Fire IV Uncensored" v1.12 (`tools/uncensor.py`), aplicado na imagem do jogador; o patcher é do jogador. A pesquisar (antigo): descobrir de qual tiragem é o disco do usuário e se as cenas ainda estão nos arquivos. |
| Scias bêbado | No japonês ele tem problema com bebida e fala arrastado; no inglês virou uma gagueira. | Só texto: a tradução PT-BR pode devolver a fala embriagada. |

Fontes: [TCRF](https://tcrf.net/Breath_of_Fire_IV), [Giant Bomb](https://wiki-origin.giantbomb.com/wiki/Games/Breath%5Fof%5FFire%5FIV), [Wikipedia: lista de jogos censurados](https://en.wikipedia.org/wiki/List_of_regionally_censored_video_games).

