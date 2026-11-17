# Profundidade para o jogo inteiro (levantamento, 13/11/2026)

Pergunta: dá para ter a profundidade de vista (view depth) de cada polígono
em todo o jogo, para a iluminação (`psx/render/light.odin`,
`shaders/hi_draw.glsl`) e para "coordenadas de mundo por pixel"? A que custo?

## Como medi

Contadores temporários (já removidos) em `exec_polygon`/`exec_rect`
(`psx/render/gpu.odin`) e na caminhada da lista do GPU (`psx/gpu/gpu_dma.odin`),
impressos no trace `perf` a cada 60 caminhadas: polígonos e área de tela
(pixels PS1, 320x240, com sobreposição, ou seja, pixels *desenhados*) por tipo
(`Prim_Kind` Packet/Screen/Sprite/World, mais retângulos GP0 0x60..0x7f) e por
quantos cantos tinham profundidade do cache GTE (`depth_fill`): nenhum,
parte, todos. Também o balde (bucket) da ordering table (OT) de cada
pacote, já conhecido pelo port (`ot_bucket` em `gpu_dma.odin`), e um ajuste
z ≈ k · balde nos polígonos com profundidade, com o erro relativo médio e a
taxa de inversões de ordem.

Cenas visitadas pelo piloto automático (save do usuário copiado, câmera
fixa do jogo, Vulkan, `BOF4_FAST`): 080f (nó de mapa com campo), 1000
(Sarai), 040f (masmorra) e batalha nela (`fight start`), 1026.0:9,9
(acampamento noturno), 0414.3 (caverna do acampamento), mapa-múndi (0805,
saindo de 080f pela borda) e os menus/título do prólogo.

## Cobertura hoje, por tipo de cena

Números por quadro, em regime (câmera parada). "Px" = pixels desenhados.

| Cena | Polígonos 3D com prof. completa | Sem prof. | Px com prof. | Px sem prof. (cena) | O que fica sem |
|---|---|---|---|---|---|
| Campo 080f | 244–297 | ~10 | 98% | ~2 100 | sprites de personagem (quads, `Packet` sem z) |
| Cidade 1000 (Sarai) | 1024 (+7 parciais) | ~80 | 94% | ~13 000 | sprites (NPCs), alguns cantos cortados |
| Masmorra 040f | 420–442 | ~10 | 99% | ~1 600 | sprites |
| Caverna 0414.3 | 176 | 0 | 100% | 0 | – |
| Acampamento 1026 (warp 9,9) | 358–388 | ~5 | 99% | ~1 000 | sprites, fogueira |
| Batalha (em 040f) | 217–257 | ~50 + 20 rect | 95% | ~7 000 + 4 000 rect | monstros e party (sprites), números/efeitos |
| Mapa-múndi (0805) | 189 | ~67 + ~60 rect | 63% | ~126 000 + 47 000 rect | todos os 67 polígonos sem z estão no balde 0 (desenhados por cima de tudo): céu/nuvens/marcadores/interface |
| Menus, título, telas 2D | 0 | tudo | 0% | tudo | não precisam |

Observações:

- **Campos, cidades, masmorras e cavernas já estão praticamente cobertos.**
  O cenário inteiro passa pela GTE no próprio quadro; o que falta são os
  sprites, que `SPRITE_DRAW` monta sem projetar os cantos (só a âncora).
- **Acampamento 1026:** neste levantamento, entrando por `BOF4_WARP=1026.0:9,9`
  e com a câmera do jogo, 99% dos pixels tinham profundidade. Não encontrei
  pacotes pré-projetados aqui. O caso "sem profundidade nenhuma" deve ser
  outra cena (a cena de acampamento disparada pelo menu de acampar no
  mapa-múndi, 101a e semelhantes, ou um quadro em que a lista é reenviada sem
  nova projeção). Vale reproduzir o caso exato antes de investir; os
  contadores abaixo (fase 0) dizem isso em um minuto.
- **Batalhas** acontecem sobre a geometria do campo, que tem profundidade.
  Faltam os combatentes (sprites) e efeitos.
- **Mapa-múndi** é o único caso grande: ~40% dos pixels de cena vêm de
  polígonos sem profundidade, todos ligados no balde 0 (o jogo os desenha
  depois de tudo). E toda a geometria com profundidade do mundo cai num
  balde só (320), então a OT não serve de profundidade ali.
- **Cutscenes no campo** usam o mesmo caminho de desenho do campo (scripts
  movendo câmera e personagens); a cobertura é a do mapa. Retratos de
  diálogo são `Screen` (sem profundidade, como deve ser, ~600 px).
- Parciais (alguns cantos com z, outros não) são raros (<1% dos pixels) e já
  levam a média dos cantos conhecidos.

## As três rotas

### (A) Capturar a profundidade quando a GTE projeta

Já é o que o cache (`psx/render/depth.odin`) faz, dentro do quadro. Extensões:

1. **Sprites:** o jogo calcula a profundidade da âncora do sprite para
   escolher o balde (`sprite OT depth`, exe 0x8014a1ac) e o tamanho
   (0x8014a324). Um gancho ali, ou o `shape.z` que `see_through` já dá aos
   sprites quando ativo (`Prim_Shape.z`/`at`, `z_sprite_plane`), dá a cada
   sprite um plano de profundidade (vertical, de pé na âncora). Cobre o que
   falta em campos, cidades, masmorras e batalhas.
   Precisão: exata na âncora; plano vertical para o corpo (bom para luz).
   Custo: desprezível (um valor por sprite, ~10–80 por quadro).
2. **Listas pré-montadas** (se houver cena que reenvia pacotes projetados
   num quadro anterior): guardar a profundidade por *endereço de pacote*
   no quadro em que os cantos casaram no cache, e reaproveitar enquanto as
   palavras x,y do pacote não mudarem. Custo de memória: ~16 bytes por
   pacote vivo (algumas dezenas de KB); CPU: uma consulta por pacote sem
   z. Risco: endereços reaproveitados (o pool alterna dois buffers, ver
   graphics.md "Screen prims"), por isso a checagem das palavras x,y.

### (B) Balde da OT como profundidade grossa

O port já sabe o balde de cada pacote: `ot_bucket(a)` em `gpu_dma.odin`
reconhece os nós da OT (faixas de `dma_otc`, 1024 baldes), e a caminhada
passa por eles em ordem. Medido:

| Cena | Baldes usados | z / balde | Erro rel. médio de z ≈ k·balde | Inversões de ordem |
|---|---|---|---|---|
| 080f, 040f, 1026, 0414 | ~170–530 | 14,5–17 (≈ OTZ = z/16) | 5–11% | 0 |
| Sarai 1000 | 88–1023 | ~8 (não linear) | 43% (linear) | 0,1% |
| Batalha | 50–512 | ~13 | 51% | 0,5% |
| Mapa-múndi | só 320 (+ balde 0) | – | inútil | – |

Conclusão: a ordem é confiável (quase nenhuma inversão), mas a escala muda
por cena. Calibrando a cada quadro com os polígonos que *têm* z (tabela
balde → z, por interpolação entre os baldes conhecidos) o erro cai para o
tamanho do balde. Serve para pacotes sem z que estão em baldes > 0
(sprites, efeitos). Não serve para o balde 0 (HUD, e os 67 polígonos do
mapa-múndi), nem para o mapa-múndi em geral.
Custo: CPU uma consulta por pacote (já feita para o balde 0) e um ajuste
O(n) por quadro (n ≤ ~1000); memória 4 KB (tabela de 1024 baldes).

### (C) Plano do chão pela matriz da câmera

`CAM_MATRIX` (0x801381bc) e `CAM_TR` (0x801381d0) (`port/src/qol/game.odin`)
mais H permitem desprojetar um pixel no plano y = altura do chão. Exato
para chão plano na altura conhecida; errado em paredes, telhados, degraus
e qualquer coisa de pé (paredes viram "chão infinito"). Como o cenário do
campo já tem z real, C só valeria para o mapa-múndi (terreno quase plano
visto de cima) e como último recurso. Custo: uma desprojeção por pixel no
shader (barato), nenhum dado novo; mas precisa saber a câmera do
mapa-múndi (outro overlay; não verificado se usa o mesmo bloco).

## Por tipo de cena: rota recomendada

| Cena | Cobertura hoje (px) | Causa do que falta | Rota | Precisão esperada | Custo | Esforço |
|---|---|---|---|---|---|---|
| Campo / cidade / masmorra / caverna | 94–100% | sprites montados sem GTE nos cantos | A1 (z da âncora → plano do sprite) | exata na âncora | ~0 | 0,5–1 dia (reusa `Prim_Shape.z`/`z_sprite_plane`) |
| Acampamento 1026 (warp) | 99% | sprites, fogueira | A1 | idem | ~0 | junto com o acima; reproduzir o caso "sem profundidade" antes |
| Cutscenes no campo | = mapa | idem | A1 | idem | ~0 | – |
| Batalha | 95% | combatentes, efeitos | A1 para sprites; B calibrado para efeitos | âncora exata; efeitos ± 1 balde | ~0 | 1 dia (achar o equivalente de 0x8014a1ac no overlay de batalha) |
| Mapa-múndi | 63% | polígonos no balde 0 (provavelmente céu/nuvens/marcadores) | primeiro identificar o que são; céu = sem z (fundo distante, `z = max`); terreno sem z → C ou A2 | céu: trivial; terreno: boa em C | baixo | 1–2 dias |
| Menus / 2D | 0% | não é 3D | nada (tratar como sem luz) | – | – | – |

## Plano recomendado

1. **Fase 0 – contadores permanentes (½ dia).** Recolocar os contadores deste
   levantamento atrás de um canal de trace (`depth`), para qualquer cena
   dizer "x% dos pixels com z". Serve para achar o caso real do acampamento
   sem profundidade.
2. **Fase 1 – sprites (feita, 14/11/2026).** Todo sprite desenhado por
   `SPRITE_DRAW` leva a profundidade da âncora sempre (não só com
   see-through ativo). Ver "Fase 1: o que foi feito" abaixo.
3. **Fase 2 – batalha (1 dia).** O mesmo para os combatentes; para efeitos
   sem z em baldes > 0, a tabela balde → z calibrada por quadro (rota B).
4. **Fase 3 – mapa-múndi (1–2 dias).** Identificar os polígonos do balde 0
   (imagem em falsa cor); céu/HUD sem luz, terreno pela matriz da câmera
   (rota C) ou cache por pacote (A2).
5. **Só se aparecer cena com listas reenviadas:** cache por endereço de
   pacote (A2).

Custo total em tempo de execução: desprezível (dezenas de consultas por
quadro e uma tabela de 4 KB); nenhuma passada nova na GPU.

## Fase 1: o que foi feito (14/11/2026)

Rota A1. O gancho de `SPRITE_DRAW` (`port/src/qol/third_person.odin`,
`sprite_draw`/`sprite_anchor`) agora arquiva, também com a câmera do jogo,
cada sprite da lista de objetos com a sua âncora: o pixel em que o jogo
projetou o objeto (`SPRITE_AT`) e a profundidade de vista ali, calculada
com `CAM_MATRIX`/`CAM_TR` (a mesma projeção de 0x8014a1ac, que nem sempre é
chamada), mais as linhas do topo e da base dos quads do sprite. O que é
desenhado logo depois sem objeto próprio (a sombra do jogo, as cópias) leva
a profundidade do último objeto, sem lugar na tela. O arquivo é o `Flat` de
`port/src/scene/see.odin` (campos `anchor`, `span`); um `Flat` só com âncora
continua sendo `Packet` para o see-through e é gasto pela caminhada que o
desenha (o pool de pacotes é reaproveitado).

No renderer (`Prim_Shape.anchor/span`, `Prim_Mode.light_z`,
`light.odin sprite_depth`): um sprite sem profundidade própria grava a
profundidade da âncora nos seus pixels (`HI_DEPTH`; no shader,
`hi_draw.glsl`, `P.z.x` de um triângulo sem `F_DEPTH`). É um valor só por
sprite (plano de frente para a câmera; o passo de `HI_DEPTH` é 64 unidades,
metade de uma célula). Só vale com `lighting`, `sprite_rim` ou
`sprite_shadows` acima de 0: com tudo em 0 nada é arquivado e os hashes de
quadro são idênticos aos de antes.

Surpresa boa: os combatentes da batalha também passam por `SPRITE_DRAW`
com objeto, então a fase 2 ficou em boa parte feita para eles (faltam os
efeitos, rota B).

Cobertura medida (mesmo contador do levantamento, pixels de cena desenhados
por polígonos, câmera do jogo, opções de luz ligadas):

| Cena | Antes | Depois | O que sobra |
|---|---|---|---|
| Campo 080c | 99,3% | 100% | – |
| Cidade 1000 (Sarai) | 94,6% | 100% | ver nota |
| Masmorra 040f | 98,0% | 100% | ver nota |
| Batalha (em 080c) | 97,8% | 99,4% | HUD (painel de HP, nomes), que não deve ter profundidade |

Nas três cenas de campo o que faltava eram só os sprites (personagens e NPCs), e todos passam por `SPRITE_DRAW`. Na batalha sobram ~850 px por quadro, os 8 polígonos do HUD.

Uso: as sombras dos personagens (`gpu.odin shadow_flush`) partem da linha
da âncora, igual para todas as partes do sprite.

Limites: sprites desenhados por outros caminhos que não `SPRITE_DRAW`
(efeitos, o que os overlays montam por conta própria) continuam sem
profundidade; um objeto cujo salto move a própria posição (e não só o
desenho) leva a âncora junto; a profundidade é uma por sprite, não um plano
inclinado; com a câmera própria e a profundidade de campo ligada, o grupo
passa a ter profundidade (fica no foco, sem mudança visível esperada).

## Fase 2 mínima: balde da OT (17/11/2026)

O percurso da lista da GPU (`gpu_dma.odin`) anota o balde da OT em que está
(`render.ot_now`). A cada quadro, os polígonos com profundidade alimentam um
ajuste por mínimos quadrados profundidade = a * balde + c (`light.odin ot_fit`,
mínimo de 24 amostras); no quadro seguinte, um polígono sem profundidade
(efeito de batalha montado na CPU) recebe a profundidade da reta no seu
balde, só dentro da faixa de baldes ajustada (o HUD, balde 0, fica de fora).

Uso: só para a iluminação (luzes pontuais e sombras ligadas): o brilho do
efeito vira luz pontual com posição em 3D, e os pixels do efeito sólido
guardam essa profundidade (`light_z`). Não muda a rasterização (sem
perspectiva, sem teste de profundidade), e com as opções em 0 nada muda.

Limites: uma reta por quadro (a OT da batalha não é exatamente linear na
profundidade); efeitos não ganham sombra; cenas sem polígonos com
profundidade (telas fixas) ficam sem ajuste.
