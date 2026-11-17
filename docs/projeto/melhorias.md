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
| Abas: Gráficos, Jogo, Batalha, Controles, Acessibilidade, Guia | Feito | Teclado, controle e mouse. Fonte Inter, em português ou inglês (opção Idioma). Cada opção avisa quando exige reiniciar, e há Restaurar opção/aba. |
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
| Estilo HD-2D (parecido com o Octopath Traveler) | Feito | GRÁFICOS › Imagem › Predefinição "HD-2D" (as outras: Original, CRT, Nítido; Personalizado quando nada bate) liga de uma vez: Miniatura (desfoque do alto e do baixo da tela), Brilho da cena, Partículas (só na GPU), cor mais quente e saturada, e vinheta. Cada efeito também pode ser ajustado sozinho. A miniatura e as partículas só aparecem no campo e na batalha. |
| CRT seletivo (só nos sprites 2D e na interface) | Futuro | Depende do renderer conseguir separar sprites do 3D. |
| Acessibilidade: tamanho de texto ajustável, filtros para daltonismo, reduzir flashes | Feito | Aba ACESSIBILIDADE (com o Tremor da câmera). "Tamanho do texto" (70–160%, com a Fonte TrueType ligada). "Daltonismo": correção (daltonização) para protanopia, deuteranopia e tritanopia. "Reduzir flashes": clarões semitransparentes que cobrem 70% ou mais da tela são desenhados a 30% da cor. O efeito dos flashes não foi verificado numa magia que tenha flash. |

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
| Sprites que reagem à luz do ambiente (tinting) | Feito | GRÁFICOS › Imagem › "Luz nos sprites" (a predefinição HD-2D liga a 60%). Os personagens pegam um pouco da cor e da luz do chão ao redor dos pés, medida no quadro anterior: escurecem em lugares escuros e puxam o tom de fogueiras e cavernas. Funciona na GPU e na CPU, com qualquer câmera. Pode também tingir um pouco algum elemento do HUD desenhado como sprite. |
| Iluminação HD-2D do cenário + contorno nos sprites | Protótipo feito | GRÁFICOS › Imagem › "Iluminação" e "Contorno nos sprites" (HD-2D: 60% e 50%; só renderer Vulkan). Sem normal maps: a normal de cada polígono do mundo sai dos cantos desprojetados com a projeção do GTE (`render/light.odin`), e o shader sombreia a cor texturizada com um sol fixo no mundo (55° de altura, alto à esquerda da câmera habitual do campo), levado ao espaço da câmera a cada desenho pela rotação da câmera do jogo (`CAM_MATRIX`, também na batalha; `qol/sun.odin`), mantendo o brilho médio. Os sprites ganham uma borda clara fina do lado da luz (texel vizinho transparente). Luzes pontuais automáticas feitas ("Luzes automáticas", `[window] point_lights`, HD-2D 70%): os desenhos aditivos brilhantes do próprio jogo (tochas, fogueiras, magias na batalha) viram luzes que iluminam chão/faces próximas e tingem os sprites, com piscar suave no fogo e respeito a "Reduzir flashes". Próximos passos: luzes pintadas na textura (janelas, lampiões) ainda precisam ser marcadas à mão por mapa no editor de mapas (F4); luz por mapa. |
| Sombra de contato (oclusão de ambiente em tela) | Feito | GRÁFICOS › Imagem › "Sombra de contato" (`[window] contact_shadows`, HD-2D 50%; só renderer Vulkan, campo e batalha). A profundidade de 6 bits do pixel (HI_DEPTH) satura no campo (z > 4032), então o desenho grava a profundidade cheia de cada pixel sólido no depth buffer (atomicMin, chave da caminhada) quando ele não está testando profundidade (sem câmera livre); `frame.comp` compara 24 amostras fixas (12 pares opostos, 3 raios) e escurece vincos (pé de parede, base de pedras e moitas); ganho dobrado (AO_MOST 1,0, vinco cheio a 1,2% da profundidade). Ao dar a volta na chave da caminhada (~18 min) o depth buffer da GPU também é zerado. Personagens quase não ganham (o sprite tem uma profundidade só); com a câmera livre (see-through) fica desligada. |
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
| Renderizar direto na resolução do monitor (6x, 8x, 9x) | Em andamento | Etapas: (1) planos na GPU, só os blocos (16×16 da VRAM) que mudam de lado são copiados: **feito** (no título a 4x, de ~22 GB para 1,8 GB por 1000 quadros, nada volta); (2) preenchimentos (GP0 02) na GPU: **feito** (no título, o que volta da GPU agora é só o quadro a apresentar); passadas de movimento suave desenhando direto na GPU: **feito** (no campo e na batalha a 4x, de ~45 GB para ~5 GB por 1000 quadros, tudo quadro a apresentar); (3) apresentar direto da GPU (swapchain): **feito** (compositor próprio em `host/canvas.odin`; sem limite, a 8x campo de ~53 para ~93 quadros/s e batalha de ~51 para ~75; falta: as telas 2D com laterais de widescreen ainda leem o quadro de volta para achar a cor da borda, ); (4) escala inteira: 8x **feito** (é potência de 2, entrou como `detail = 8`; no campo/batalha ~44 quadros/s sem limite, com a etapa 3, ~93 no campo e ~75 na batalha, sem limite); 6x **feito** (o `shift` virou `scale` inteiro; 1920×1440, o encaixe do 1440p); 9x falta só a opção e testar a memória (o alvo da VRAM inteira a 9x passa de 1 GB); (5) alvo só do tamanho necessário, não a VRAM inteira (a 8x os planos somam ~800 MB). Medir com `BOF4_TRACE=perf` (linha `vk:`). |

## 11. Conteúdo censurado na versão americana (pedido do usuário)

Diferente do conteúdo cortado (seção 6/10): cenas e textos que a localização americana alterou em relação à japonesa.

| Censura | O que mudou | Viabilidade |
|---|---|---|
| Morte do Imperador Soniel (3ª cena) | Na versão japonesa, Fou-Lu decapita Soniel (em silhueta) e senta no trono diante do corpo, com Yuna assistindo. Na americana, a cena escurece antes. | **Feito**: `tools/uncensor.py <patcher> --jp <ISO japonesa Track 1>` monta o AREAD145 como o `transfer1` do patcher (saída idêntica byte a byte) e aplica o xdelta. Saves antigos de depois do Pabpab podem quebrar nesse mapa (aviso do README do patcher). No instalador também (campos do patcher e da ISO japonesa; `bof4tools uncensor`). |
| Banho de Nina e Ursula no lago; Ursula baixando as calças diante dos marinheiros | Encurtadas nas primeiras tiragens americanas e removidas nas seguintes e na europeia. | **Feito** com o patcher "Breath of Fire IV Uncensored" v1.12 (`tools/uncensor.py`), aplicado na imagem do jogador; o patcher é do jogador. A pesquisar (antigo): descobrir de qual tiragem é o disco do usuário e se as cenas ainda estão nos arquivos. |
| Scias bêbado | No japonês ele tem problema com bebida e fala arrastado; no inglês virou uma gagueira. | Só texto: a tradução PT-BR pode devolver a fala embriagada. |

Fontes: [TCRF](https://tcrf.net/Breath_of_Fire_IV), [Giant Bomb](https://wiki-origin.giantbomb.com/wiki/Games/Breath%5Fof%5FFire%5FIV), [Wikipedia: lista de jogos censurados](https://en.wikipedia.org/wiki/List_of_regionally_censored_video_games).


## Relatos do teste de 13/11/2026

| Item | Situação | Notas |
|---|---|---|
| Queda para ~15–17 quadros/s com as texturas upscale ligadas | **Feito** (a confirmar jogando) | O pacote (~900 MB) era lido pela GPU da memória do PC a cada texel; agora fica na memória da placa. Sem limite, com o pacote: 6x campo ~105 e batalha ~86 quadros/s. |
| Ligar/desligar as texturas upscale trava o jogo um instante | **Feito** | Carga em segundo plano, em vários núcleos (~4 s para 1531 imagens, antes ~1 min com o jogo parado). Resta uma pausa curta ao enviar os ~900 MB à placa. |
| Achar qual textura upscale ficou ruim | **Feito** | F9: salva a tela em `upscale/inspecao/` com um retângulo numerado em cada lugar onde uma imagem do pacote foi desenhada, e um .txt com o arquivo de cada número. |
| Tela de copyright (CAPCOM...) ainda em bitmap | **Feito** | As três linhas (página 896,256 8bpp) redesenhadas em `labels.tsv` com a fonte do texto; texto legal igual nos dois idiomas. |
| Mapa-múndi: vários textos ainda em bitmap | **Feito** (nomes de lugares a confirmar jogando) | Faixa da região, nomes de lugares (atlas de imagens, uma célula por nome, páginas 768/512/576), palavras das legendas e abas Menu em `labels.tsv`. Falta a aba Menu do painel Mapa/Menu (montada de dois pedaços da textura). |
| Mouse impreciso no jogo e no painel | **Feito** (a confirmar jogando) | Com a janela Vulkan as posições vinham em pixels da janela; agora são convertidas para a tela lógica (tarjas, escala inteira e escala do Windows), como o SDL fazia. |
| Painel: barra de rolagem | A fazer | |
| Painel: acessibilidade numa categoria própria | A fazer | Daltonismo, reduzir flashes, tamanho do texto etc. |
| Painel: "Estilo HD-2D" vira "Presets" (HD-2D, Original, ...) | Feito | Predefinição em GRÁFICOS › Imagem: Original, HD-2D, CRT, Nítido (Personalizado quando nada bate). |

Ideias de conteúdo novo (campanha paralela, arena de desafios, novos mestres, Vila das Fadas): [ideias-dlc.md](ideias-dlc.md).

## Efeitos no estilo HD-2D (ideias de 13/11/2026)

| Item | Situação | Notas |
|---|---|---|
| Coordenadas de mundo por pixel (matriz da câmera) | A fazer (base) | Sol já preso ao mundo pela rotação da câmera (`CAM_MATRIX`, campo e batalha): faces iluminadas, contorno e sombras dos personagens ficam do mesmo lado do mundo quando a câmera gira. Falta a posição de mundo por pixel, que destrava sombra de nuvens, tom por mapa e dia/noite. Levantamento da profundidade por cena: [profundidade.md](profundidade.md). |
| Sombra dos personagens (silhueta projetada) | Protótipo (Vulkan, `[window] sprite_shadows`; HD-2D 60%) | Cópia achatada e inclinada do sprite, oposta à luz, escura e desfocada, presa ao chão: parte da linha da âncora do sprite (o ponto que o jogo projeta; fase 1 de [profundidade.md](profundidade.md)), igual para todas as partes do sprite, então quem pula ou voa na batalha tem a sombra no chão e as tiras de um personagem formam uma sombra só; sem âncora, usa a "bolinha" do jogo embaixo dele ou a borda inferior. A "bolinha" do jogo fica como sombra de contato, com força própria ("Sombra original", `[window] blob_shadow`, padrão 100%; HD-2D 40% e 80% do tamanho; 0% esconde, mas a posição continua valendo para o pulo). Silhueta 1,3x mais larga em volta do pé, desfoque 5x5 que abre até 4 texels na ponta. Comprimento fixo (0,6 da altura do sprite na tela), direção do sol do mundo mas presa entre 45% e 50% para cima na tela (no máximo 80% para baixo): nunca um risco horizontal longo nem escondida atrás do sprite. Só no chão: o buffer de profundidade tem de ficar mais perto alguns pixels abaixo (parede ou objeto em pé não), então a sombra não sobe paredes. No pulo do campo, fica na "bolinha" do jogo (no chão) em vez de subir com a âncora (não testado num pulo real). Com luzes pontuais, sombra extra para o lado oposto da tocha. Cuidado com a ordem de desenho (sobre o chão, sob o personagem). |
| Sombra de contato / oclusão ambiente na tela | A fazer | Escurece cantos e bases usando a profundidade por pixel que o alvo já guarda. Barato. |
| Sombra de nuvens passando | A fazer | Ruído que escurece o chão, preso ao mundo, só em mapas abertos (precisa da lista de mapas externos). |
| God rays | A fazer | 1º automático na tela (raios a partir das áreas claras na direção da luz); depois raios posicionados à mão no editor (janelas, clareiras, cavernas). |
| Tremor de calor (desertos) | A fazer | Ondulação leve do ar. Barato. |
| Tom por mapa e hora (tarde, noite, caverna) | A fazer | Depende da lista de mapas e das coordenadas de mundo. |
| Reflexo na água | Futuro | Mais difícil. |

## Ideias anotadas (17/11/2026)

| Item | Situação | Notas |
|---|---|---|
| Transição do vídeo de abertura (4:3) para a tela "Press Start" em widescreen | A fazer | Hoje a imagem salta da proporção 4:3 do vídeo para o menu 16:9/21:9. Ideia: o menu "expande" — as laterais abrem a partir das bordas do 4:3 em ~0,5 s (no compositor da janela, `host/window.odin` compose/edges_fill). |
