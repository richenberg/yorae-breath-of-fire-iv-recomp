# Painel de opções

O Painel é a tela de opções do port de Breath of Fire IV. Ele abre por cima do jogo (que fica pausado) em qualquer lugar: no campo, na batalha ou nas cenas. As mudanças valem na hora e são gravadas no arquivo `bof4.ini` quando você fecha o Painel.

As mesmas opções também aparecem no menu do acampamento (Setting > Extras e Screen) e na tela Options do jogo: o que você muda num lugar aparece nos outros.

## Como abrir e fechar

- **Teclado:** F1 abre e fecha.
- **Controle:** aperte **L3** (clique no analógico esquerdo) ou o **botão central** (Xbox, PS, Home). O jogo não usa esses botões, então nada mais acontece ao abrir.
- **Fechar:** Círculo, Start, F1 ou o botão "Fechar". As opções mudadas são gravadas no `bof4.ini` ao fechar. Se algo não puder ser gravado, aparece o aviso "Configurações não salvas". Se alguma mudança só vale depois de reiniciar, aparece o aviso "Algumas mudanças valem ao reiniciar".

## Controles do Painel

### Teclado

| Tecla | O que faz |
|---|---|
| Setas para cima e para baixo | Escolhem a linha |
| Setas para a esquerda e para a direita | Diminuem ou aumentam o valor (ligam/desligam, nas opções de liga/desliga) |
| Q e R | Trocam de aba (anterior e próxima) |
| PageUp e PageDown | Trocam de aba |
| 1 a 9 | Vão direto para a aba de mesmo número (a aba TRAPAÇAS só conta se estiver visível) |
| Tab | Restaura a opção escolhida ao padrão |
| Espaço | Restaura a aba inteira ao padrão |
| Esc ou F1 | Fecham |

Segurar uma direção repete a mudança depois de uma curta espera.

### Controle

| Botão | O que faz |
|---|---|
| Cima e Baixo | Escolhem a linha |
| Esquerda e Direita | Diminuem ou aumentam o valor. O Cruz não muda nada |
| L1 e R1 (ou L2 e R2) | Trocam de aba |
| Quadrado | Restaura a opção escolhida ao padrão |
| Triângulo | Restaura a aba inteira ao padrão |
| Círculo ou Start | Fecham o Painel |

### Mouse

- **Clique numa aba** para ir até ela.
- **Clique numa linha** para escolhê-la e aumentar o valor (ou ligar/desligar). **Botão direito** na linha diminui o valor.
- **Clique no "<"** da linha escolhida para diminuir o valor.
- **A roda do mouse rola a lista em qualquer ponto da tela** (3 linhas por giro); no Guia ela passa de inimigo em inimigo.
- **Barra de rolagem** (à direita da lista, quando ela é maior que a caixa): clique para pular até o ponto, ou arraste o marcador.
- **Arraste a barra de título** (a faixa do alto, com o nome "Painel") para mover o Painel pela tela, útil para comparar a imagem antes e depois de uma mudança.
- Os botões **Restaurar opção**, **Restaurar aba** e **Fechar** ficam no pé da caixa.

### Detalhes das linhas

- O valor de uma opção aparece à direita; o da linha escolhida vem entre "<" e ">". Opções com faixa de valores (porcentagens, multiplicadores) mostram também uma pequena régua.
- Um valor que você já mudou nesta abertura do Painel aparece em verde claro.
- Quando um valor só passa a valer depois de reiniciar o jogo, aparece "(reiniciar)" ao lado dele, em laranja.
- Embaixo da lista há uma linha de ajuda com a descrição da opção escolhida.
- "Restaurar" volta ao padrão de fábrica do port (os valores da coluna "Padrão" abaixo), não ao que estava no `bof4.ini`.
- O idioma do Painel (português ou inglês) é a opção **Idioma**, na aba JOGO.

## Abas

IMAGEM, TELA, SOM, JOGO, TEXTO, CONTROLES, ACESSIBILIDADE, GUIA e, escondida, TRAPAÇAS (só aparece com `enabled = true` na seção `[cheats]` do `bof4.ini`).

Legenda das tabelas: **GPU** = a opção só tem efeito com o desenho na placa de vídeo (veja "Desenho na GPU", na aba TELA). **Reiniciar** = só vale depois de reiniciar o jogo. Onde não há marca, a opção vale na hora e não depende da GPU. Os valores "Ligado/Desligado" são `true/false` no `bof4.ini`. Em porcentagens, "Desligado" é 0%.

---

## Aba IMAGEM

Tudo o que muda a aparência da imagem. Seção **Imagem**.

### Predefinição de imagem

A primeira linha da aba escolhe de uma vez os valores dos efeitos abaixo. Setas para a direita ou esquerda passam pelas predefinições; "Personalizado" aparece quando os valores não batem com nenhuma. Restaurar a linha volta todos os efeitos de imagem ao padrão de fábrica.

As predefinições **não** mexem em: Upscales, Daltonismo, Reduzir flashes, Tamanho do texto e nas opções da aba TELA.

O que cada predefinição liga (o que não está citado fica desligado, ou em 100% para contraste, saturação e sombra original):

| Predefinição | O que liga |
|---|---|
| **Original** | Nada: imagem do jogo sem efeitos. |
| **HD-2D** | Profundidade de campo 60%, Brilho da cena 50%, Partículas 50%, Luz nos sprites 60%, Iluminação 60%, Contorno nos sprites 50%, Relevo nos sprites 60%, Luzes automáticas 70%, Sombras dos personagens 60%, Sombras das tochas 60%, Sombra do sol bloqueado 100%, Sombra de contato 50%, Raios de luz 40%, Sombra de nuvens 50%, Sombra das árvores 50%, Folhas caindo 50%, Reflexo na água 60%, Sombra original 40%, Contraste 110%, Saturação 120%, Temperatura +30%, Nitidez 50%, Vinheta ligada. |
| **CRT** | Só a Máscara CRT em 50% (sem linhas de TV, que na maioria das escalas formam um padrão visível). |
| **Nítido** | Nitidez 50%, Antisserrilhado, Pixel art em "Sprites e 2D". |
| **Cinema** | Profundidade de campo 40%, Brilho da cena 40%, Contraste 115%, Saturação 90%, Temperatura +15%, Nitidez 30%, Vinheta. |
| **Vívido** | Contraste 110%, Saturação 130%, Nitidez 40%, Antisserrilhado. |
| **Suave** | Brilho da cena 30%, Antisserrilhado, Pixel art em "Sprites e 2D", Saturação 105%, Temperatura +10%. |

Observação: "Profundidade de campo" na tabela acima é a opção "Profundidade de campo" desta aba (efeito de maquete; `tilt_shift`), diferente do "Foco no líder" da aba TELA.

### Opções da seção Imagem

Todas ficam na seção `[window]` do `bof4.ini`, exceto onde indicado. Os valores em porcentagem vão de 0% a 100%, em passos de 10%, e o padrão é Desligado (0%) quando não há outra indicação.

| Opção | O que faz | Valores (padrão) | Chave no bof4.ini | Observações |
|---|---|---|---|---|
| Carregar upscales | Desenha as texturas em `upscale/carregar/` no lugar das originais | Ligado/Desligado (**Ligado**) | `[assets] load` | GPU. Ao ligar em jogo, o pacote (~900 MB) carrega em segundo plano por alguns segundos: aparece "Carregando texturas..." e depois "N texturas carregadas" |
| Tom do upscale | Mantém uma textura do pacote no tom da arte que ela substitui, para o pacote não encostar na arte do jogo por um pedaço mais claro | Ligado/Desligado (**Ligado**) | `upscale_tone` | GPU. Era o que partia o chão da batalha em metade clara e metade escura: metade do piso vinha de um upscale ~53 níveis mais claro que o original. A razão fica presa entre 0,4x e 2,5x e segue a paleta, então o fade de cena continua certo |
| Chão inteiro da arena | Na tela larga, o chão da batalha além do palco segue com a terra do palco em vez do retalho liso que o jogo repete | Ligado/Desligado (**Ligado**) | `arena_ground` | Só na batalha e só em tela larga. Os 18 quadrados de preenchimento passam a ler o último retalho real de terra da mesma página e paleta |
| Luz nos sprites | Os personagens pegam a cor e a luz do chão ao redor | 0 a 100% (Desligado) | `light_sprites` | Escurece o personagem no máximo até 80% (antes 55%): chão escuro pintado e a própria sombra dos pés não o escurecem mais |
| Iluminação | Luz na cena pela forma dela: lados claros e sombreados | 0 a 100% (Desligado) | `lighting` | GPU. Encostas suaves (montes, dunas) recebem bem menos sombreado, sem triângulos duros de luz e sombra |
| Contorno nos sprites | Uma borda clara fina no lado iluminado dos personagens | 0 a 100% (Desligado) | `sprite_rim` | GPU |
| Contorno suave | O contorno clareia a cor de baixo (luz suave) em vez de pintar de branco | Ligado/Desligado (Desligado) | `rim_soft` | GPU; não faz parte das predefinições |
| Fechar frestas finas | Triângulos finos que o jogo descarta pelo arredondamento ao pixel são mantidos (frestas em alta resolução) | Ligado/Desligado (Desligado) | `sub_nclip` | Muda um pouco o descarte de faces do jogo; não faz parte das predefinições |
| Relevo nos sprites | Volume suave nos personagens, estimado da própria arte, iluminado pelo sol e pelas luzes | 0 a 100% (Desligado) | `sprite_relief` | GPU |
| Luzes automáticas | Tochas, fogueiras e magias iluminam as paredes e os personagens perto delas | 0 a 100% (Desligado) | `point_lights` | GPU; requer Iluminação. No mapa-múndi os brilhos não viram luzes (não piscam como fogueira); pó cinza e fraco (poeira de passos e corrida) também não |
| Sombras dos personagens | Os personagens projetam uma sombra suave no chão, longe da luz | 0 a 100% (Desligado) | `sprite_shadows` | GPU |
| Sombras das tochas | Perto de uma tocha ou fogueira, os personagens projetam uma segunda sombra, oposta a ela | 0 a 100% (Desligado) | `torch_shadows` | GPU; precisa de Sombras dos personagens ligada |
| Sombra do sol bloqueado | Debaixo de um telhado, arco ou parede, os personagens perdem a luz e a sombra do sol | 0 a 100% (Desligado) | `sun_occlusion` | GPU |
| Sombra do cenário | Poste, telhado, palmeira e caixa projetam a própria sombra no chão, e a mancha oval que o jogo pintava embaixo deles sai | 0 a 100% (Desligado) | `scenery_shadows` | GPU; campo e batalha. Não depende de Sombra do sol bloqueado |
| Sombra original | A sombra redonda do jogo sob os personagens, com Sombras dos personagens ligada (0% a esconde) | 0 a 100% (**100%**) | `blob_shadow` | GPU |
| Sombra de contato | Escurece de leve onde as paredes encontram o chão e ao pé das coisas | 0 a 100% (Desligado) | `contact_shadows` | GPU; campo e batalha |
| Pixel art | Arredonda as diagonais da pixel art ao ampliar | Desligado, Sprites e 2D, Tudo (Desligado) | `pixel_art` (`off`, `sprites`, `all`) | GPU |
| Profundidade de campo | Desfoca o alto e o baixo da cena, como numa maquete | 0 a 100% (Desligado) | `tilt_shift` | Campo e batalha; desfoca só o cenário: caixas de diálogo, menus, texto e o HUD ficam nítidos |
| Brilho da cena | Luz suave ao redor das partes claras | 0 a 100% (Desligado) | `scene_glow` | Só campo e batalha, e só no cenário (texto, caixas e menus não ganham halo); desligado no mapa-múndi |
| Partículas | Pontos de luz flutuando | 0 a 100% (Desligado) | `dust_motes` | GPU; campo e batalha. Presas ao mundo onde há chão sob elas: andar as deixa para trás; sobre o céu ficam na tela |
| Raios de luz | Feixes de sol descendo do céu, inclinados conforme o sol e barrados pelo que estiver no caminho | 0 a 100% (Desligado) | `god_rays` | GPU; campo e batalha; só em mapas de céu aberto |
| Brilho radiante | Feixes suaves de luz saindo das partes claras da cena, do lado do sol | 0 a 100% (Desligado) | `glow_rays` | GPU; campo e batalha; não é ligado por nenhuma predefinição |
| Sombra de nuvens | Sombras de nuvens passando devagar pelo chão, em mapas a céu aberto; os raios de luz aparecem entre elas | 0 a 100% (Desligado) | `cloud_shadows` | GPU; campo e batalha. No mapa-múndi saem bem menores (cerca de um sétimo) |
| Sombra das árvores | Sombras recortadas das copas balançando no chão, nas florestas | 0 a 100% (Desligado) | `canopy_shadows` | GPU; campo |
| Folhas caindo | Folhas rodando e caindo com o vento, nas florestas | 0 a 100% (Desligado) | `falling_leaves` | GPU; campo |
| Reflexo na água | O cenário espelhado na água, ondulando, nos mapas com água | 0 a 100% (Desligado) | `water_reflections` | GPU; campo |
| Tremor de calor | O ar ondula de leve, mais ao fundo | 0 a 100% (Desligado) | `heat_haze` | GPU; campo e batalha; só em mapas de deserto |
| Antisserrilhado | Suaviza bordas serrilhadas (FXAA) | Ligado/Desligado (Desligado) | `anti_alias` | |
| Linhas de TV | Linhas escuras de TV de tubo (CRT) | 0 a 100% (Desligado) | `scanlines` | As linhas só aparecem com Escala de resolução x2 ou x4 |
| CRT só no 2D | Linhas de TV e máscara só nos personagens, menus e texto, não no cenário 3D | Ligado/Desligado (Desligado) | `crt_selective` | Toda predefinição desliga esta opção: ligue-a depois de escolher a predefinição (a linha passa a dizer "Personalizado"). Com ela ligada, as laterais do widescreen também ficam sem o efeito no campo e na batalha, para não emoldurar o 4:3 |
| Máscara CRT | Colunas vermelha, verde e azul de TV de tubo | 0 a 100% (Desligado) | `crt_mask` | |
| Nitidez | Realça as bordas (FidelityFX CAS) antes de ampliar para a janela | 0 a 100% (**50%**) | `sharpen` | |
| Brilho | Brilho da imagem | -50% a +50%, passos de 5% (0%) | `brightness` | |
| Contraste | Contraste da imagem | 50% a 150%, passos de 5% (**100%**) | `contrast` | |
| Saturação | Intensidade das cores | 0% a 200%, passos de 10% (**100%**) | `saturation` | |
| Temperatura | Mais fria (azulada) ou mais quente (amarelada) | -100% a +100%, passos de 10% (0%) | `temperature` | |

Notas:

- Os efeitos de luz e sombra (Luz nos sprites até Sombra de contato, e os de campo) são o "estilo HD-2D". Com todos em 0%, a imagem fica igual à original.
- As opções de céu, floresta, água, deserto, caverna e noite dependem de marcações por mapa (`assets/map_tags.tsv`): um mapa sem a marcação certa não mostra o efeito.
- A opção Sombras das tochas só faz efeito junto das Luzes automáticas e das Sombras dos personagens; Luzes automáticas precisam da Iluminação.
- Reduzir flashes (aba ACESSIBILIDADE) atenua as luzes automáticas, os raios e o brilho radiante.

---

## Aba TELA

Duas seções: **Visual** e **Tela**.

### Seção Visual

| Opção | O que faz | Valores (padrão) | Chave no bof4.ini | Observações |
|---|---|---|---|---|
| Foco no líder | Suaviza o que fica longe do líder | Ligado/Desligado (Desligado) | `[window] depth_of_field` | Câmera em terceira pessoa; só com Escala de resolução x2 ou x4 |
| Cor da cena | Colore cada cidade conforme sua luz | Ligado/Desligado (Desligado) | `[window] color_grade` | |
| Vinheta | Escurece os cantos do campo | Ligado/Desligado (Desligado) | `[window] vignette` | |
| Proporção | Formato da tela: a imagem do jogo fica centralizada | 4:3, 16:10, 16:9, 21:9, 32:9, Monitor (**4:3**) | `[window] aspect` | |
| Widescreen | Amplia a visão 3D para a proporção | Ligado/Desligado (Desligado) | `[window] widescreen` | Experimental: o 2D estica. Fora da batalha, o fundo translúcido da caixa de mensagem estreita junto com a moldura (sem faixa escura ao lado); o céu de fundo se estica e preenche as laterais; retângulos estreitados não deixam mais riscos vermelhos (ex.: painéis do mapa-múndi); depois de um filme as laterais se abrem a partir das bordas |
| Tamanho da janela | Tamanho da janela fora da tela cheia | Lista de tamanhos prontos (**1280x960**) | `[window] size` | |
| Contador de FPS | Quadros desenhados por segundo, no canto superior direito da janela | Ligado/Desligado (Desligado) | `[window] fps_counter` | Fica no canto da janela (em janela larga, além da imagem 4:3) |

### Seção Tela

| Opção | O que faz | Valores (padrão) | Chave no bof4.ini | Observações |
|---|---|---|---|---|
| Tela cheia | Preenche a tela (F11 também alterna) | Ligado/Desligado (Desligado) | `[window] fullscreen` | |
| Escala | Ajustar, ou múltiplos inteiros de 640x480 | Ajustar, Inteira (**Ajustar**) | `[window] scale` (`fit`, `integer`) | |
| Escala de resolução | Desenha a cena em 1, 2, 4, 6, 8 ou 9 vezes a resolução do PS1 (6x, 1920x1440, para 1440p; 9x, 2880x2160, para 4K; 8x e 9x pedem cerca de 1,6 e 2 GB de memória de vídeo) | x1, x2, x4, x6, x8, x9 (**x4**) | `[window] detail` (1, 2, 4, 6, 8, 9) | |
| Filtro | Pixels nítidos, ou suavizados | Nítido, Suave (**Suave**) | `[window] filter` (`nearest`, `linear`) | "Nítido" mantém pixels duros só quando a imagem é ampliada; se o quadro é maior que a janela (ex.: 6x numa janela de 1080 linhas), é suavizado, para não perder linhas nem serrilhar texto e bordas |
| Pausa automática | Pausa quando outra janela está ativa | Ligado/Desligado (Desligado) | `[window] pause_unfocused` | |
| 60 fps | Desenha quadros intermediários: movimento a 60 fps | Ligado/Desligado (Desligado) | `[window] smooth_motion` | **Reiniciar**. Com ele ligado, mexer num controle de imagem com o Painel aberto redesenha o quadro parado na hora, em vez de só depois de fechar o Painel. Para desligar só isso: `[window] live_preview = false` |
| Desenho na GPU | Desenha na placa de vídeo: mais suave | Ligado/Desligado (**Ligado**) | `[window] hardware` | **Reiniciar**. Desligado, o jogo desenha na CPU e as opções marcadas "GPU" não funcionam |
| Efeitos suaves | Suaviza texturas de efeitos translúcidos | Ligado/Desligado (Desligado) | `[window] smooth_effects` | Escala de resolução x2 e x4 |
| Texturas suaves | Suaviza as bordas das texturas do mundo e pessoas | Ligado/Desligado (Desligado) | `[window] smooth_textures` | Escala de resolução x2 e x4 |
| Brilho dos efeitos | Luz ao redor de efeitos brilhantes | Ligado/Desligado (Desligado) | `[window] bloom_effects` | Escala de resolução x2 e x4. Só no cenário, sem halo no texto |

---

## Aba SOM

Seção **Áudio**.

| Opção | O que faz | Valores (padrão) | Chave no bof4.ini | Observações |
|---|---|---|---|---|
| Som posicional | Os efeitos sonoros pendem para o lado da tela de onde vêm e diminuem com a distância | Ligado/Desligado (Desligado) | `[audio] positional` | Campo e batalha |
| Som surround 5.1 | Distribui o estéreo em 5.1: centro, subwoofer e ambiente atrás | Ligado/Desligado (Desligado) | `[audio] surround` | Uma saída estéreo dobra o som de volta |
| Música em alta qualidade | Trilha em alta qualidade da versão de PC da GOG, no lugar da do PS1 | Ligado/Desligado (**Ligado**) | `[audio] pc_music` | **Reiniciar**. A pasta do jogo da GOG é indicada por `pc_dir` no `bof4.ini` |
| Volume da música | Volume da trilha em alta qualidade | 0% a 200%, passos de 10% (**100%**) | `[audio] music_volume` | |
| Latência | Menor responde antes; aumente se chiar | 20 a 250 ms, passos de 10 (**50 ms**) | `[audio] latency_ms` | |

---

## Aba JOGO

A primeira linha é a **Predefinição de jogo**, seguida de seis seções: Campo, Batalha, Equilíbrio, Inimigos, Ritmo e Sistema.

### Predefinição de jogo

- **Original:** o jogo como no PS1, sem melhorias. Todos os recursos do port nas seções de jogo ficam desligados, todas as taxas em x1, a IA dos inimigos "Original" e a perda de HP no KO em "Desligado". A única opção que o PS1 tem ligada é o Tremor da câmera, que fica ligado.
- **Recomendado:** os padrões do port.
- **Personalizado:** aparece quando os valores não batem com nenhuma das duas (você não escolhe, só vê).

A predefinição **não** mexe na imagem, na aba TELA, nas opções de áudio (aba SOM), no Idioma, no Turbo nem no Slot automático: esses são da sua configuração, não do comportamento do jogo.

### Seção Campo

| Opção | O que faz | Valores (padrão) | Chave no bof4.ini | Observações |
|---|---|---|---|---|
| Encontros | Batalhas aleatórias: 0 nenhuma, x2 o dobro | x0 a x16, passos de 0,25 (**x1**) | `[field] encounter_rate` | |
| Minimapa | Mapa no canto; Select liga e desliga | Ligado/Desligado (Desligado) | `[field] minimap` | |
| Portas rápidas | Salas já vistas abrem sem carregar | Ligado/Desligado (**Ligado**) | `[field] instant_doors` | |
| Dengeki | Loja cortada a sudoeste do Mt. Glom | Ligado/Desligado (Desligado) | `[field] dengeki` | Os textos ficam em inglês se os arquivos de `dengeki/` (feitos por `bof4tools dengeki-patch`) estiverem presentes |
| Itens cortados | Lojas vendem itens que a versão dos EUA não traz | Ligado/Desligado (Desligado) | `[field] restored_items` | |
| Cão dos combos | Um cão nas cidades ensina combos de magia | Ligado/Desligado (**Ligado**) | `[field] teacher` | |
| Treino de combos | Combos feitos encadeiam mais vezes, até sempre | Ligado/Desligado (**Ligado**) | `[battle] combo_mastery` | |

### Seção Batalha

| Opção | O que faz | Valores (padrão) | Chave no bof4.ini | Observações |
|---|---|---|---|---|
| Velocidade | Velocidade das batalhas em tempo real | x1 a x8, passos de 0,5 (**x1**) | `[battle] speed` | |
| Turnos rápidos | Sem espera entre uma ação e outra | Ligado/Desligado (**Ligado**) | `[battle] quick_turns` | |
| Espera curta | Sem espera quando a rodada só fica parada | Ligado/Desligado (**Ligado**) | `[battle] quick_idle` | |
| Vitória rápida | Contagens curtas; resultados avançam sozinhos | Ligado/Desligado (**Ligado**) | `[battle] quick_victory` | |
| Esconder dano | Esconde os números de dano e de cura | Ligado/Desligado (**Desligado**, como no original) | `[battle] hide_damage` (antes `damage_numbers`, invertido) | |
| Aprender certo | Ver uma habilidade inimiga a ensina, sem Guard | Ligado/Desligado (**Ligado**) | `[battle] sure_learn` | |
| AP ao defender | Defender na rodada recupera um quinto do AP máximo | Ligado/Desligado (**Ligado**) | `[battle] guard_ap` | |
| Examinar | Lista habilidades a aprender no início da batalha | Ligado/Desligado (**Ligado**) | `[battle] examine` | |
| Identificar | Scias sabe Identify (dados do inimigo) desde o nível 3 | Ligado/Desligado (**Ligado**) | `[battle] identify` | |
| Menu de combos | Combos na lista de Magia do Special (ou Select) | Ligado/Desligado (**Ligado**) | `[battle] combo_command` | |

### Seção Equilíbrio

| Opção | O que faz | Valores (padrão) | Chave no bof4.ini | Observações |
|---|---|---|---|---|
| EXP | EXP das batalhas: 0 nenhuma, x2 o dobro | x0 a x16, passos de 0,25 (**x1**) | `[battle] exp_rate` | |
| Zenny | Zenny das batalhas: 0 nenhum, x2 o dobro | x0 a x16, passos de 0,25 (**x1**) | `[battle] zenny_rate` | |
| Dano causado | Dano que o grupo causa | x0,25 a x16, passos de 0,25 (**x1**) | `[battle] damage_dealt` | |
| Dano sofrido | Dano que o grupo sofre | x0,25 a x16, passos de 0,25 (**x1**) | `[battle] damage_taken` | |
| Efeitos negativos | Chance dos estados do grupo pegarem nos inimigos | x0 a x4, passos de 0,25 (**x1**) | `[battle] status_rate` | Quem é imune continua imune |
| Perda de HP no KO | KO tira HP máximo até a pousada, ou o acampamento | Pousada, Acampamento, Desligado (**Pousada**) | `[battle] ko_hp_loss` (`inn`, `camp`, `off`) | Perde um décimo do HP máximo (até 5 vezes) |
| Ataques no tempo | Aperte quando o golpe acerta para dano extra | Ligado/Desligado (Desligado) | `[battle] timed_attacks` | Perfeito x1,5, bom x1,2 |
| Aparar | Aperte quando o ataque inimigo acerta para bloquear | Ligado/Desligado (Desligado) | `[battle] timed_parry` | Perfeito: sem dano; bom: metade |
| Rebalancear | Inimigos mais fortes, magia compensa, menos Zenny | Ligado/Desligado (Desligado) | `[battle] balance` | |

### Seção Inimigos

| Opção | O que faz | Valores (padrão) | Chave no bof4.ini | Observações |
|---|---|---|---|---|
| Info. de batalha | No menu de comandos: HP e fraquezas dos inimigos já vistos e os últimos golpes | Ligado/Desligado (Desligado) | `[battle] enemy_info` | |
| Repetir (R2) | R2 no menu de comandos repete a magia ou habilidade da rodada anterior | Ligado/Desligado (**Ligado**) | `[battle] repeat` | |
| IA dos inimigos | Esperteza: alvos, curas, elementos, melhorias | Original, Atento, Esperto, Astuto, Tático, Ardiloso, Implacável, Mente mestra (**Original**) | `[battle] enemy_ai` (`original`, `aware`, `smart`, `clever`, `tactical`, `cunning`, `ruthless`, `mastermind`) | Cada nível soma ao anterior |
| Por força | Inimigos fortes pensam mais, até a IA escolhida | Ligado/Desligado (Desligado) | `[battle] ai_by_strength` | |
| Humores | Personalidades reagem ao rumo da luta | Ligado/Desligado (Desligado) | `[battle] ai_moods` | |

### Seção Ritmo

| Opção | O que faz | Valores (padrão) | Chave no bof4.ini | Observações |
|---|---|---|---|---|
| Carga rápida | Pula cargas feitas sobre uma tela parada | Ligado/Desligado (**Ligado**) | `[disc] instant_loading` | |
| Pular tela preta | Velocidade total com a tela preta | Ligado/Desligado (**Ligado**) | `[disc] skip_black` | |
| Minijogos | Pesca, caça aos Sandfliers e Kecak | x0,25 a x1, passos de 0,25 (**x1**) | `[minigame] speed` | Câmera lenta, com o som no ritmo |
| Turbo | Velocidade enquanto F ou R3 está pressionado (ou ligado) | x1,5 a x8, passos de 0,5 (**x3**) | `[turbo] speed` | |
| Turbo alternado | F ou R3 liga e desliga o turbo em vez de segurar | Ligado/Desligado (Desligado) | `[turbo] toggle` | |
| Pular já vistas | Acelera cinemáticas de habilidade já vistas | Ligado/Desligado (**Ligado**) | `[battle] skip_seen` | |
| Cronômetro | O relógio de jogo no canto superior esquerdo (para speedrun) | Ligado/Desligado (Desligado) | `[speedrun] timer` | Fica no canto da janela (em janela larga, além da imagem 4:3) |
| LiveSplit | Deixa o relógio de jogo onde um autosplitter do LiveSplit o lê | Ligado/Desligado (Desligado) | `[speedrun] livesplit` | Veja `docs/livesplit` |

### Seção Sistema

| Opção | O que faz | Valores (padrão) | Chave no bof4.ini | Observações |
|---|---|---|---|---|
| Idioma | Idioma do Painel e dos avisos do port | Português, Inglês (**Português**) | `[ui] language` (`pt`, `en`) | |
| Gravar texturas | Grava as texturas desenhadas em `upscale/texturas/` para fazer upscale | Ligado/Desligado (Desligado) | `[assets] dump` | Jogue pelas áreas que quer coletar |
| Salvar em qualquer | Salvar do acampamento funciona em todo lugar | Ligado/Desligado (**Ligado**) | `[save] anywhere` | |
| Salvar auto | Salva a cada mapa novo, no cartão 2 | Ligado/Desligado (**Ligado**) | `[save] autosave` | Os saves do cartão 1 nunca são sobrescritos |
| Slot automático | Número do save que o salvar auto usa no cartão 2 | 1 a 15 (**15**) | `[save] autosave_slot` | Não faz parte das predefinições |
| Mestres | Comando Mestres no menu do acampamento | Ligado/Desligado (**Ligado**) | `[masters] tracker` | |
| Aviso de Mestres | Aviso quando um Mestre pode ensinar | Ligado/Desligado (**Ligado**) | `[masters] alerts` | |

---

## Aba TEXTO

Seção **Texto**.

| Opção | O que faz | Valores (padrão) | Chave no bof4.ini | Observações |
|---|---|---|---|---|
| Tamanho do texto | Tamanho dos textos em TrueType | 70% a 160%, passos de 5% (**115%**) | `[text] font_scale` | Vale com Fonte TrueType ligada |
| Pular cenas | Segure Start numa cena para acelerá-la até o fim | Ligado/Desligado (**Ligado**) | `[text] scene_skip` | O aviso "Segure para pular" só aparece depois de 10 s de cena (ou com Start segurado), no canto inferior direito da janela, e não reaparece a cada botão |
| Idioma do jogo | Idioma dos textos do jogo | Português, Inglês (**Inglês**) | `[text] game_language` | Usa as traduções da pasta `translations/` (feita por `extract.py`) |
| Fonte TrueType | Textos do jogo numa fonte TrueType | Ligado/Desligado (**Ligado**) | `[text] ttf` | A fonte é escolhida em `[text] font`. O texto não tem sombra e é desenhado de um mapa mais fino (8x8 amostras por texel, antes 4x4): letras mais redondas em escalas altas. Desligada, as imagens de interface de `upscale/carregar/ui/` (sem as palavras, feitas para o redesenho) ficam de fora e aparecem as do próprio jogo, com texto; ligar ou desligar recarrega o pacote |
| Legendas | Falas em inglês no filme de abertura | Ligado/Desligado (**Ligado**) | `[text] subtitles` | |
| Texto dos itens | Descrições mostram efeitos ocultos do equipamento | Ligado/Desligado (**Ligado**) | `[text] descriptions` | |
| Instantâneo | Mostra cada página da mensagem de uma vez | Ligado/Desligado (Desligado) | `[text] instant` | |
| Segurar p/ avançar | Segurar confirmar passa as páginas | Ligado/Desligado (**Ligado**) | `[text] hold_to_advance` | |

---

## Aba CONTROLES

Quatro blocos: **Movimento**, **Câmera**, **Mouse** e, de novo, **Câmera** (a opção Câmera 3ª pessoa aparece por último, depois do bloco Mouse).

| Opção | O que faz | Valores (padrão) | Chave no bof4.ini | Observações |
|---|---|---|---|---|
| Partida rápida | Anda já no primeiro quadro segurado | Ligado/Desligado (**Ligado**) | `[move] instant_start` | Movimento |
| Analógico | O analógico esquerdo anda no ângulo exato | Ligado/Desligado (**Ligado**) | `[move] stick` | Movimento |
| Inclinação p/ correr | Inclinação que corre; menos que isso anda | 0% a 100%, passos de 5% (**70%**) | `[move] run_tilt` | Movimento |
| Giro | Velocidade do giro da câmera com L1/R1 | x1 a x8, passos de 0,5 (**x3**) | `[camera] rotate_speed` | Câmera |
| Girar contínuo | Continua girando enquanto L1/R1 estiver preso | Ligado/Desligado (Desligado) | `[camera] hold_to_spin` | Câmera |
| Analógico dir. | O analógico direito gira a câmera | Ligado/Desligado (**Ligado**) | `[camera] stick` | Câmera |
| Veloc. analógico | Graus por segundo com o analógico no máximo | 1 a 720 por segundo, passos de 10 (**120**) | `[camera] stick_speed` | Câmera |
| Todos os mapas | Giro livre também em mapas de ângulo fixo | Ligado/Desligado (Desligado) | `[camera] stick_all_maps` | Câmera |
| Mouse (câmera) | Arrastar com o botão direito gira a câmera | Ligado/Desligado (**Ligado**) | `[camera] mouse` | Câmera |
| Veloc. do mouse | Graus por pixel arrastado | 0,01 a 4, passos de 0,05 (**0,3**) | `[camera] mouse_speed` | Câmera |
| Mouse nos menus | O ponteiro escolhe as linhas dos menus | Ligado/Desligado (**Ligado**) | `[mouse] menus` | Mouse |
| Câmera 3ª pessoa | Câmera segue atrás do líder no campo | Ligado/Desligado (**Ligado**) | `[camera] third_person` | Câmera |

O remapeamento de teclas, botões do controle e do mouse não fica no Painel: é feito na tela Setting do jogo (as teclas em `[keys]`, o controle em `[pad]`, os botões de ação em `[controller]` no `bof4.ini`).

---

## Aba ACESSIBILIDADE

Seção **Acessibilidade**.

| Opção | O que faz | Valores (padrão) | Chave no bof4.ini | Observações |
|---|---|---|---|---|
| Daltonismo | Corrige as cores para protanopia, deuteranopia ou tritanopia | Desligado, Protanopia, Deuteranopia, Tritanopia (Desligado) | `[window] colorblind` (`off`, `protanopia`, `deuteranopia`, `tritanopia`) | |
| Reduzir flashes | Atenua os clarões de tela cheia de magias e eventos | Ligado/Desligado (Desligado) | `[window] reduce_flashes` | Também deixa as luzes automáticas, os raios e o brilho radiante mais fracos |
| Tremor | Tremor da câmera em ataques e eventos | Ligado/Desligado (**Ligado**) | `[camera] screen_shake` | |

O tamanho do texto (aba TEXTO) também ajuda a leitura.

---

## Aba GUIA

Uma consulta, sem opções para mudar. O botão Quadrado (□) alterna entre três páginas, em ordem: **Bestiário**, **Conquistas** e **Pesca**, e volta ao Bestiário.

- **Bestiário:** lista à esquerda os inimigos que você já enfrentou (cada um entra na primeira batalha contra ele). À direita, HP, EXP e Zenny, os elementos em que ele é fraco, resiste, é imune ou absorve, os tipos de ataque em que é fraco ou resiste e as habilidades que você pode aprender com ele (marcadas como "aprendida" ou "não aprendida"). Cima e Baixo passam de inimigo em inimigo; Esquerda e Direita pulam uma página. A roda do mouse também.
- **Conquistas:** as conquistas locais do port, com contagem no topo. As desbloqueadas ficam primeiro, com estrela cheia; as que faltam ficam apagadas, com estrela vazia. Cima e Baixo rolam a lista.
- **Pesca:** os 30 tipos de peixe com o seu recorde em pontos (os que o Gyosil soma), os pescados primeiro; os que faltam aparecem como "?????". No topo, quantos tipos você pescou e o total de pontos.

Nesta aba só o botão "Fechar" funciona; "Restaurar opção" e "Restaurar aba" não têm efeito.

---

## Aba TRAPAÇAS (escondida)

Só aparece com `enabled = true` na seção `[cheats]` do `bof4.ini`. Seção **Trapaças**. Todas desligadas por padrão. Enquanto uma trapaça está ligada, nenhuma conquista do RetroAchievements é conferida.

| Opção | O que faz | Valores (padrão) | Chave no bof4.ini | Observações |
|---|---|---|---|---|
| HP infinito | O HP do grupo fica sempre cheio, no campo e na batalha | Ligado/Desligado (Desligado) | `[cheats] infinite_hp` | Quem está nocauteado continua nocauteado |
| AP infinito | O AP do grupo fica sempre cheio na batalha | Ligado/Desligado (Desligado) | `[cheats] infinite_ap` | |
| Zenny no máximo | O dinheiro fica em 999.999 | Ligado/Desligado (Desligado) | `[cheats] max_zenny` | |
| Inimigos com 1 HP | Na batalha os inimigos ficam com 1 HP: qualquer golpe derruba | Ligado/Desligado (Desligado) | `[cheats] one_hit` | |
| Teleporte de sala | Mapa (em hexadecimal) em que um save recomeça ao ser carregado | Desligado ou número hex de 0001 a ffff (Desligado) | `[cheats] warp_map` | Se o grupo cair dentro de uma parede, é levado para o chão mais próximo |

---

## Quais opções precisam de GPU ou de reinício

- **Reiniciar:** 60 fps, Desenho na GPU e Música em alta qualidade. O Painel mostra "(reiniciar)" ao lado do valor e, ao fechar, avisa que algumas mudanças valem ao reiniciar.
- **GPU** (Desenho na GPU ligado, que é o padrão): Carregar upscales, Iluminação, Luzes automáticas, Contorno e Relevo nos sprites, Sombras dos personagens, das tochas e do sol bloqueado, Sombra original, Sombra de contato, Pixel art, Partículas, Raios de luz, Brilho radiante, Sombra de nuvens, Sombra das árvores, Folhas caindo, Reflexo na água, Tremor de calor e CRT só no 2D.
- **Só com Escala de resolução x2 ou x4:** Linhas de TV, Foco no líder, Efeitos suaves, Texturas suaves e Brilho dos efeitos.
- Todo o resto vale na hora.

## Abrir direto numa aba (para testes)

Para abrir o Painel direto numa aba (por exemplo, para tirar capturas), a variável de ambiente `BOF4_PAINEL=<aba>[:<quadro>]` abre o Painel na aba de número 1 a 6 no quadro indicado (padrão 120).


## Predefinições suas (pasta `presets/`)

As predefinições de imagem, menos a **Original** (que fica no jogo, para sempre haver como voltar ao visual do PS1), são arquivos na pasta `port/presets/`, um por predefinição. Na primeira vez que o jogo abre sem essa pasta, ele a cria com as predefinições padrão (HD-2D, HD-2D suave, HD-2D forte, CRT, Nítido, Cinema, Vívido e Suave).

- **Ordem:** a do nome do arquivo (`01 HD-2D.ini`, `02 HD-2D suave.ini`...).
- **Editar:** abra o arquivo e mude os valores (as mesmas chaves de `[window]` do `bof4.ini`). Uma chave que faltar fica com o valor Original (efeito desligado).
- **Criar pelo Painel:** ajuste a imagem e clique em **Salvar predefinição**; ela vira `presets/Minha 1.ini` (depois Minha 2...). Para renomear, mude `name =` dentro do arquivo (e o nome do arquivo, se quiser outra ordem).
- **Importar:** coloque o arquivo `.ini` de outra pessoa na pasta `presets/` e reabra o jogo.
- **Apagar:** apague o arquivo. Para recuperar as padrão, apague a pasta inteira: o jogo a recria.

Formato de um arquivo:

```
[preset]
name = Meu HD-2D
name_en = My HD-2D
lighting = 0.8
scene_glow = 0.3
tilt_shift = 0.4
```

Seções `[preset.Nome]` dentro do `bof4.ini` também funcionam. Uma predefinição só aparece como escolhida quando todos os valores de imagem batem com ela; mexendo em qualquer controle, o Painel volta a mostrar "Personalizado".
