# Diferenças em relação ao jogo original (PS1)

Este documento lista o que o port de PC de Breath of Fire IV muda em relação ao jogo original de PlayStation (versão dos EUA). Os itens estão agrupados por tema.

Para cada item, a marca indica:

- **Sempre ativo:** o port faz isso sem você pedir.
- **Opcional, ligado por padrão:** dá para desligar no Painel (F1) ou no `bof4.ini`.
- **Opcional, desligado por padrão:** você precisa ligar.

Para voltar o jogo ao comportamento original de uma vez, use a **Predefinição "Original"** da aba JOGO do Painel (ela desliga as melhorias de jogo) e a predefinição **"Original"** da aba IMAGEM (desliga os efeitos de imagem). Veja [painel.md](painel.md).

As fontes são o [CHANGELOG](../CHANGELOG.md), o [catálogo de melhorias](projeto/melhorias.md) e [port-changes.md](port-changes.md).

---

## O port em si

| Mudança | Situação |
|---|---|
| O executável do jogo e seus 24 overlays são recompilados de MIPS para Odin, sem emulador nem BIOS. A CPU, a GPU, o som, o CD, os filmes e os cartões de memória do PS1 são reimplementados. O tempo do jogo e os dados de save continuam compatíveis. | Sempre ativo |
| Os cartões de memória são arquivos: `bof4_slot1.mcd` e `bof4_slot2.mcd`. | Sempre ativo |
| Instalador e launcher próprios: escolhem a imagem do disco, a pasta do GOG e a pasta de instalação, recompilam o jogo na máquina do jogador e criam atalhos. O launcher tem ajustes rápidos, Jogar e "Importar saves" (saves da versão Windows/GOG ou de emuladores viram o cartão 1, com backup do cartão antigo). | Sempre ativo |
| Ícone do jogo e do executável (arte original). | Sempre ativo |

## Imagem e efeitos

| Mudança | Situação |
|---|---|
| Desenho em alta resolução (x1, x2, x4, x6, x8 ou x9 a resolução do PS1), na placa de vídeo (Vulkan) ou na CPU, em cores reais e sem o pontilhado (dither) do PS1. Padrão: x4 com filtro suave. | Opcional, ligado por padrão (Escala de resolução, Desenho na GPU) |
| Movimento a 60 fps: quadros intermediários para cada quadro repetido do jogo (que roda a 30). | Opcional, desligado por padrão (exige reiniciar) |
| Suavizar texturas de efeitos e do mundo; brilho em volta de efeitos luminosos. | Opcional, desligado por padrão |
| Foco no líder (desfoca o que está longe do líder), Cor da cena (cada cidade com a cor da sua luz) e Vinheta, na câmera em terceira pessoa. | Opcional, desligado por padrão |
| Céu de fundo: nos mapas abertos, o vazio além da borda do mapa é preenchido com um degradê de céu. | Sempre ativo |
| Buffer de profundidade na câmera em terceira pessoa: o chão não corta mais os personagens desenhados na ordem do jogo. | Sempre ativo |
| Transparência (see-through): só os pixels que escondem o líder ficam transparentes, pela profundidade real. | Sempre ativo |
| Fades de tela mais longos e suaves. | Sempre ativo |
| Nitidez FidelityFX CAS, brilho, contraste, saturação e temperatura de cor. | Opcional (Nitidez já vem em 50%; o resto em valores neutros) |
| Linhas de TV e máscara de tela CRT, e "CRT só no 2D" (só nos personagens, menus e texto, não no cenário 3D). | Opcional, desligado por padrão |
| Antisserrilhado (FXAA) e filtro de pixel art (arredonda as diagonais ao ampliar). | Opcional, desligado por padrão |
| Predefinições de imagem: Original, HD-2D (com nitidez 50% e sem tremor de calor), CRT (só a máscara, sem linhas de TV), Nítido, Cinema, Vívido, Suave. | Opcional |
| Estilo HD-2D (no espírito de Octopath Traveler): profundidade de campo de maquete e brilho da cena (só no cenário: texto, caixas de diálogo e menus ficam nítidos e sem halo), partículas de luz presas ao mundo, luz nos sprites, iluminação do cenário pela forma dos polígonos, contorno e relevo nos personagens, luzes automáticas (tochas, fogueiras e magias iluminam em volta), sombras dos personagens e das tochas, sombra do sol bloqueado, sombra de contato, raios de luz, sombra de nuvens, sombra das árvores, folhas caindo, reflexo na água, brilho radiante, tremor de calor. | Opcional, desligado por padrão (muitos só na GPU) |
| Ajustes finos do estilo HD-2D: a luz nos sprites escurece um personagem no máximo até 80%; encostas suaves recebem menos sombreado; pó cinza e fraco (passos, corrida) não vira brilho nem luz automática; no mapa-múndi não há brilho da cena nem luzes automáticas e as sombras de nuvens são bem menores. | Segue as opções da imagem |
| Efeitos por mapa (marcados em `assets/map_tags.tsv`, 318 mapas): cavernas com lamparina do líder, interiores com luz própria, brilho de lava, raios de luz em algumas cavernas e noite. Valem junto das opções HD-2D acima. | Segue as opções da imagem |
| Texturas em upscale: PNGs ampliados colocados em `upscale/carregar/` são desenhados no lugar das originais (só na GPU). O jogo traz as ferramentas para coletar as texturas (`Gravar texturas`), mas não distribui texturas ampliadas. | Opcional (a opção vem ligada, mas só age se houver PNGs na pasta) |
| Vídeo de abertura em alta: quadros ampliados em `upscale/video/hd/` substituem os originais durante o filme. | Opcional (só se houver os arquivos) |
| F9 marca na tela cada textura do pacote em uso e salva a imagem em `upscale/inspecao/`, para achar texturas ruins. | Ferramenta |
| Modo foto: F10 congela o jogo e esconde minimapa, FPS e avisos; F12 salva a foto em `fotos/`. | Sempre disponível |
| Contador de FPS (e cronômetro) nos cantos da janela (em janela larga, além da imagem 4:3). | Opcional, desligado por padrão |

## Tela e widescreen

| Mudança | Situação |
|---|---|
| Tela cheia (Alt+Enter ou F11), escala ajustada ou inteira, filtro nítido ou suave. O "Nítido" só mantém pixels duros ao ampliar: quando o quadro é maior que a janela, a redução é suavizada. | Opcional |
| Proporção de 4:3 a 32:9, ou a do monitor, e tamanho da janela. | Opcional (padrão 4:3) |
| Widescreen (experimental): a visão 3D do campo e da batalha se alarga, o HUD volta ao formato normal, e o 2D mantém o formato. Menus e título ficam em 4:3 com um fundo nas laterais. O céu de fundo se estica e preenche os lados. Depois de um filme (4:3), as laterais se abrem a partir das bordas em meio segundo. Fora da batalha, o fundo translúcido da caixa de mensagem estreita junto com a moldura, e os riscos vermelhos nos painéis do mapa-múndi (retângulos estreitados) foram corrigidos. | Opcional, desligado por padrão |
| Pausar quando outra janela está ativa. | Opcional, desligado por padrão (por padrão o jogo continua rodando) |

## Som

| Mudança | Situação |
|---|---|
| Música em alta qualidade da versão de PC da GOG (MP3) no lugar das sequências do PS1. Lida da instalação do jogador (`pc_dir`). Exige reiniciar. | Opcional, ligado por padrão (precisa da instalação da GOG) |
| Volume da música em alta qualidade. | Opcional |
| Som surround 5.1: o estéreo é distribuído em centro, subwoofer e ambiente atrás. | Opcional, desligado por padrão |
| Som posicional: efeitos ligados a um objeto pendem para o lado da tela de onde vêm e diminuem com a distância (no campo e na batalha). | Opcional, desligado por padrão |
| Latência de áudio ajustável (20 a 250 ms), para o tempo dos minijogos de ritmo. | Opcional (padrão 50 ms) |

## Jogabilidade (campo)

| Mudança | Situação |
|---|---|
| **Câmera em terceira pessoa:** segue atrás do líder enquanto anda, com giro livre em todos os mapas e zoom com L1/R1 (ou a roda do mouse). A câmera se aproxima antes de telhados, toldos e paredes. | Opcional, ligado por padrão |
| Câmera: giro mais rápido com L1/R1 (padrão x3), girar continuamente, analógico direito e arrastar com o botão direito do mouse (em todos os mapas, se quiser). Tremor da câmera pode ser desligado. | Opcional |
| Movimento: o analógico esquerdo anda no ângulo exato (corre a partir de certa inclinação), a caminhada começa no primeiro quadro, e o líder anda livremente em qualquer ângulo em vez de célula a célula. | Opcional (analógico e partida rápida ligados por padrão) |
| Motor de campo nativo: colisão, alturas, pisos e desenho dos mapas reescritos, com o mesmo resultado do original. Mapas editados podem ser carregados de uma pasta (`BOF4_MAPS`), e F4 no campo abre um editor de mapas. | Sempre ativo (o editor é ferramenta de modding) |
| Seções vizinhas de um mapa são desenhadas em volta da carregada, então salas e corredores se juntam sem corte. | Sempre ativo |
| Portas rápidas: uma porta de cidade para uma sala já vista abre na hora, sem carregar. | Opcional, ligado por padrão |
| Taxa de encontros aleatórios de 0 a 16x. | Opcional (padrão x1) |
| Minimapa redondo no canto, que gira com a câmera, e Select liga e desliga. Substitui a bússola do jogo. | Opcional, desligado por padrão |
| Rastreador de missão: o botão de Menu no campo mostra o objetivo atual, e há uma linha Diário no menu do acampamento. | Sempre ativo |
| Start abre o menu do acampamento (a tela PAUSE some). | Sempre ativo |
| Cão dos combos: um cachorro viajante nas cidades ensina os combos de magia aos poucos (Sarai, Synesta, Wyndia e Shyde), e em quatro cenas "?" do mapa-múndi ensina os especiais dos personagens. | Opcional, ligado por padrão |
| Loja Dengeki (cortada da versão dos EUA) reaberta numa floresta a sudoeste do Mt. Glom. | Opcional, desligado por padrão |
| Itens cortados: as lojas vendem equipamentos e itens que a versão dos EUA nunca entrega. | Opcional, desligado por padrão |
| Retratos dos diálogos não somem mais na terceira pessoa. | Sempre ativo |
| Mouse nos menus: o ponteiro escolhe as linhas, e clicar confirma. | Opcional, ligado por padrão |

## Batalha

| Mudança | Situação |
|---|---|
| Velocidade de 1 a 8x em tempo real. | Opcional (padrão x1) |
| Turnos rápidos (sem espera entre ações), espera curta (sem tempo morto quando só há um número de dano assentando) e vitória rápida (contagens curtas, resultados avançam sozinhos). | Opcional, ligados por padrão |
| Números de dano e de cura sobre os combatentes. | Opcional, ligado por padrão |
| Pular a cinemática de uma habilidade já vista (como as transformações de dragão). | Opcional, ligado por padrão |
| Aprender certo: ver uma habilidade inimiga que se pode aprender sempre a ensina, sem precisar de Guard. O excesso vai para as habilidades reatribuídas no acampamento. | Opcional, ligado por padrão |
| Examinar: o primeiro comando da batalha lista as habilidades a aprender de cada inimigo (verde quando já aprendida). | Opcional, ligado por padrão |
| Defender recupera um quinto do AP máximo. | Opcional, ligado por padrão |
| Identify (habilidade 239, cortada da versão dos EUA) restaurada: Scias a aprende no nível 3 e ela mostra HP, resistências e itens do inimigo. | Opcional, ligado por padrão |
| Combos: uma linha Combos na lista de Magia do Special (ou Select) arma os dois membros de uma vez, e o Treino de combos (5 níveis de uso, +5 de chance de encadear cada, o quinto garantido). | Opcional, ligados por padrão |
| R2 no menu de comandos repete a magia ou habilidade da rodada anterior (se o alvo caiu, passa ao próximo inimigo). Ataque simples, itens e defesa ainda não. | Opcional, ligado por padrão |
| Info. de batalha: no menu de comandos, HP e fraquezas dos inimigos já vistos e o registro dos últimos golpes. | Opcional, desligado por padrão |
| Ajustes de dificuldade: EXP e Zenny (0 a 16x), dano causado e sofrido (0,25 a 16x), chance dos efeitos negativos nos inimigos (0 a 4x; quem é imune continua imune). | Opcional (padrão x1) |
| Perda de HP no KO: quem cai ao fim da batalha perde um décimo do HP máximo (até 5 vezes) até a pousada, ou até o acampamento, ou nunca. | Opcional (padrão: até a pousada) |
| Ataques no tempo e Aparar: apertar no momento do golpe dá dano extra (x1,5 perfeito, x1,2 bom) ou bloqueia (sem dano perfeito, metade bom). | Opcional, desligado por padrão |
| IA dos inimigos em sete níveis acima do original (Atento, Esperto, Astuto, Tático, Ardiloso, Implacável, Mente mestra), "Por força" (o nível segue o HP do inimigo em relação ao grupo, chefes pensam mais) e "Humores" (cada tipo de inimigo tem personalidade e reage ao rumo da luta). Com qualquer nível, inimigos não usam habilidades para as quais lhes falta AP. | Opcional, desligado por padrão |
| Modo Rebalancear: inimigos com 1,5x o HP (2x a partir de 10000), magias de ataque mais fortes e mais caras, curas e debuffs mais caros, cajados, mantos e anéis dão Wisdom, mais HP por nível, menos EXP dos Gold Gang e Gold Fly, menos Zenny no fim do jogo, golpes nos inimigos limitados a 9999 e combos encadeados que custam AP extra ao segundo membro. | Opcional, desligado por padrão |
| Minijogos (pesca, caça aos Sandfliers e Kecak) em câmera lenta, a partir de 0,25x, com o som no ritmo. | Opcional (padrão x1) |

## Texto e tradução

| Mudança | Situação |
|---|---|
| Tradução para português do Brasil, a partir dos textos da tradução de fãs PT-BR (não do patch dela), incluindo nomes de itens, habilidades e inimigos. O idioma do jogo é escolhido no Painel. | Opcional (o padrão é inglês) |
| Idioma do Painel e dos avisos do port, em português ou inglês. | Opcional (padrão português) |
| Texto do jogo numa fonte TrueType (Mulish; títulos em Crimson Pro). Palavras que o jogo desenha como imagem (menus, rótulos da batalha, dígitos de HP/AP, tela de título, mapa-múndi) também são redesenhadas em TrueType, com as cores do jogo. Tamanho ajustável. O texto não tem sombra e usa um mapa mais fino (8x8 amostras por texel), com letras mais redondas em alta resolução. Com a fonte desligada, as imagens de `upscale/carregar/ui/` ficam de fora do pacote e aparecem as do jogo, com texto. | Opcional, ligado por padrão |
| Legendas em inglês nas falas em japonês do filme de abertura (que a versão dos EUA deixou sem tradução). | Opcional, ligado por padrão |
| Descrições de equipamento revistas: 22 armas, armaduras e acessórios cujos efeitos ocultos o texto dos EUA omitia agora dizem o que fazem. | Opcional, ligado por padrão |
| Mensagens instantâneas (cada página de uma vez) ou segurar o botão de confirmar para passar as páginas. | Opcional (segurar vem ligado) |
| Pular cenas: segurar Start numa cena a acelera até o fim. As escolhas esperam o jogador. O aviso "Segure para pular" só aparece depois de 10 s de cena, no canto inferior direito da janela. | Opcional, ligado por padrão |
| Os ícones de botão nos textos, ajudas e legendas do mapa-múndi seguem o aparelho em uso (controle PlayStation, Xbox, Nintendo, ou teclado e mouse). | Sempre ativo |

## Conveniência

| Mudança | Situação |
|---|---|
| Salvar em qualquer lugar pelo menu do acampamento. | Opcional, ligado por padrão |
| Salvar automático a cada mapa novo, no cartão 2 (padrão: save 15), então os saves do cartão 1 nunca são sobrescritos. | Opcional, ligado por padrão |
| Carga rápida: o jogo roda na velocidade máxima enquanto o disco lê atrás de uma tela parada. Pular tela preta: velocidade máxima com a tela preta. Filmes e áudio em fluxo mantêm o ritmo normal. | Opcional, ligados por padrão |
| Turbo: segurar F ou R3 acelera o jogo (padrão x3, até x8), ou alternar. | Opcional |
| Painel de Mestres: F2 ou o comando Mestres do acampamento lista cada Mestre com retrato, aluno, contador, recompensas e o que falta (verde quando pronto), e avisa quando um Mestre pode ensinar. | Opcional, ligado por padrão |
| Setting do jogo com um quinto comando, Extras, com todas as opções do port, e a tela de botões redesenhada como tela de controles. | Sempre ativo |
| Remapeamento completo de teclado, mouse e controle, também dentro do jogo. | Sempre disponível |
| Painel de opções (F1, ou L3 / botão central no controle) com abas, mouse e teclado, predefinições e restaurar padrões. Veja [painel.md](painel.md). | Sempre disponível |
| Guia no Painel: bestiário (cada inimigo é registrado na primeira batalha), conquistas locais e recordes de pesca. | Sempre disponível |

## Acessibilidade

| Mudança | Situação |
|---|---|
| Correção de cores para protanopia, deuteranopia e tritanopia. | Opcional, desligado por padrão |
| Reduzir flashes: atenua os clarões de tela cheia de magias e eventos. | Opcional, desligado por padrão |
| Tamanho do texto ajustável (com a fonte TrueType). | Opcional |
| Tremor da câmera pode ser desligado. | Opcional (o padrão mantém o tremor, como no original) |

## Extras

| Mudança | Situação |
|---|---|
| **RetroAchievements:** o conjunto oficial (jogo 11292, 129 conquistas), só modo softcore (o port não é um cliente validado). O jogo é reconhecido pelo hash do disco dos EUA. Configuração em `[retroachievements]` (`enabled`, `user`, `token`). As conquistas não são conferidas enquanto uma trapaça, o teleporte de sala, um teleporte de depuração ou o piloto automático estiver ligado. | Opcional, desligado por padrão |
| **Conquistas locais:** 33 conquistas do port (Mestres, combos, dano, dragões, pesca, fadas, nível, Zenny, final do jogo, Platina). Valem para todos os saves do computador e aparecem num aviso na tela e na aba Guia. | Sempre ativo |
| **Cronômetro** (relógio de jogo no canto superior esquerdo) e **LiveSplit** (deixa o relógio, o mapa e o modo de jogo numa área de memória que um autosplitter do LiveSplit lê; nada é enviado a lugar nenhum; veja `docs/livesplit`). | Opcional, desligados por padrão |
| **Trapaças** (aba escondida TRAPAÇAS, só com `[cheats] enabled = true`): HP infinito, AP infinito, Zenny no máximo, inimigos com 1 HP e teleporte de sala. | Opcional, desligado por padrão |
| Cenas censuradas na versão dos EUA restauradas: o instalador aceita a pasta do patcher "Breath of Fire IV Uncensored" (que não vem com o port) e, opcionalmente, o disco japonês (para a terceira cena, a morte do Imperador Soniel), e aplica os patches na imagem do próprio jogador antes de recompilar. Saves antigos de depois do Pabpab podem quebrar no mapa alterado. | Opcional (só se você fornecer os arquivos) |
| Ferramentas de modding e depuração (gravação de entradas, captura de vídeo, teleporte para outro mapa com um save, piloto automático de testes, troca de sprites, e as notas em `docs/`). | Para quem faz mods |

## Correções

| Mudança | Situação |
|---|---|
| Teleporte de sala (trapaça): um grupo que cai numa parede ou fora da grade do mapa novo é levado ao chão mais próximo. | Sempre ativo |
| O contador de FPS no `bof4.ini` era ignorado; agora o valor do arquivo vale. | Corrigido |
| O jogo continua rodando quando a janela perde o foco (pausar é opcional). | Corrigido |
| O mouse apontava para o lugar errado no jogo e no Painel com a janela Vulkan; agora as posições são convertidas para a tela do jogo, com as tarjas e a escala. | Corrigido |
| O brilho da cena só vale no campo e na batalha: o título (logo da Capcom) e os menus não ficam mais brancos. | Corrigido |
| Textos da tela de título sem granulado, "Attack" não aparece mais como "Memory Card", "Slot 1" não aparece mais cortado, o "?" não vem dobrado e há linhas laterais corrigidas na tela de título em widescreen. | Corrigido |
| O extrator de traduções mantinha os operandos dos códigos de controle: antes, 2300 falas da tabela PT-BR (a maioria abertas por um código de falante) ficavam com a caixa vazia. | Corrigido |
| Os símbolos do Painel que a fonte Inter não tem (□ △ ○ ★ ☆ ✓ ✕) vêm de uma fonte embutida e não aparecem mais como "?". | Corrigido |
| Retratos de diálogo não piscam mais por um quadro enquanto o texto aparece. | Corrigido |
| Fim do atraso longo ao ligar as texturas em upscale: elas carregam em segundo plano, em vários núcleos, e o jogo não para mais; ao ligar em jogo, avisos "Carregando texturas..." e "N texturas carregadas" mostram o andamento. | Corrigido |
| Filmes saíam só brancos (só o som) com desenho na GPU e escala de resolução acima de x1; a imagem do filme volta a aparecer. | Corrigido |
| Texto e menus não ganham mais desfoque nem halo de brilho de cena (o nome "Sarai" brilhava); o texto TrueType não tem mais a sombra que parecia um borrão. | Corrigido |
| "ST/OPC" da tela de título não aparece mais sobre o painel Menu do mapa-múndi, e as legendas voltam a aparecer. | Corrigido |
| No mapa-múndi, os brilhos não viram mais luzes automáticas piscando; em todo lugar com chão, as partículas ficam presas ao mundo. | Corrigido |
| Feixes de luz, sombras de nuvens e reflexos ajustados em várias passadas (ficam no chão certo, não sobem paredes, não cortam personagens), e a linha que atravessava o corpo dos personagens no relevo e no contorno foi removida. | Corrigido |

---

## O que o port não faz

Algumas ideias aparecem nas notas do projeto mas ainda não foram feitas, ou foram descartadas. Por exemplo: salvar e restaurar o estado do jogo em qualquer ponto (save states, descartado), correr por padrão (pausado), câmera livre do modo foto (falta), trocar equipamento durante a batalha, New Game+ e Discord Rich Presence (ideias para o futuro).
