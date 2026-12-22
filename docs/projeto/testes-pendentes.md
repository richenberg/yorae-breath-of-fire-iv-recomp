# Testes pendentes (sessão de 11 a 17/11/2026)

Coisas feitas que os testes automáticos não conseguem conferir.

Se algo der errado, anote: o que fez, onde estava (mapa ou cena), e se estava em tela cheia ou janela. Se der, tire um print. Na maioria dos casos dá para contornar enquanto não sai a correção:

- `BOF4_CANVAS=sdl` volta à apresentação antiga.
- As opções de efeito ficam no Painel, aba GRÁFICOS, e podem ser desligadas lá.

## 1. Janela e apresentação (afeta tudo, conferir primeiro)

- [ ] O jogo abre normalmente, com som. Responda: faltou som em algum momento?
- [ ] Tela cheia (F11 ou Alt+Enter): entra e sai sem erro.
- [ ] Redimensionar a janela com o mouse: a imagem acompanha, sem esticar errado.
- [ ] 60 quadros por segundo estáveis jogando normalmente (o contador de FPS pode ficar ligado).
- [ ] Vídeos (abertura e cenas em FMV) aparecem certos.
- [ ] F12 tira foto, e a foto sai igual à tela.
- [ ] O ícone novo aparece na barra de tarefas. Se continuar o antigo, desafixe e fixe de novo.

## 2. Resolução (Painel, GRÁFICOS, Detalhe)

- [ ] 6x, que encaixa no seu 1440p: em tela cheia, campo e batalha a 60 FPS.
- [ ] 8x: também conferir.
- [ ] Trocar a resolução no meio do jogo funciona sem travar.

## 3. Texturas upscale

- [ ] Ligar e desligar "Carregar upscales": o jogo não trava. As texturas aparecem em poucos segundos.
- [ ] Ao abrir o jogo com upscales ligado, a janela não fica "Não está respondendo".
- [ ] Não há mais queda para ~15 FPS com upscales ligado (era aquela cena com o chocobo / o pássaro).
- [ ] F9 em qualquer cena: aparece a mensagem, e saem um .png e um .txt em `port/upscale/inspecao/`. Os números batem com as texturas.

## 4. Mouse e Painel

- [ ] O mouse acerta onde você clica, no jogo e no Painel, em janela e em tela cheia, com widescreen.
- [ ] Barra de rolagem do Painel: clicar e arrastar funcionam. Também na aba GUIA (bestiário e conquistas).
- [ ] Aba ACESSIBILIDADE: Daltonismo, Reduzir flashes, Tamanho do texto e Tremor funcionam como antes.
- [ ] Predefinição de imagem (GRÁFICOS, primeira linha): as setas trocam entre Original, HD-2D, CRT e Nítido, e mexer em qualquer valor vira "Personalizado".
- [ ] "Restaurar opção" na linha da predefinição volta ao padrão.
- [ ] A tecla E (botão X) não muda mais valores; só as setas mudam.
- [ ] Nítido usa Pixel art "Sprites e 2D". Diga se prefere "Tudo".

## 5. Textos em fonte (precisa de "Fonte TrueType" ligada; seu ini está com ela desligada)

- [ ] Copyright na tela de título, em fonte e nítido.
- [ ] Mapa-múndi: a faixa da região ("Deserto do Sul"...) e as legendas ("··Mapa", "··Menu"...).
- [ ] Mapa-múndi: o balão com o nome do lugar (Acidente, Penhasco...). Isso não foi visto em teste.
- [ ] Ainda falta: a aba laranja "Menu" no quadro da legenda continua em bitmap (já sabido).

## 6. Linhas de TV / CRT

- [ ] Com linhas de TV ou máscara CRT ligadas, nas telas de título e menus em widescreen, as laterais também têm o filtro, sem emenda visível.

## 7. Iluminação HD-2D (predefinição HD-2D liga tudo)

As opções ficam em GRÁFICOS, Imagem: Iluminação, Contorno nos sprites, Luzes automáticas, Sombras dos personagens, Sombra original, Sombra de contato, Raios de luz, Brilho radiante e Tremor de calor.

- [ ] Luz do sol: pedras e paredes com um lado claro e outro escuro. Ao girar a câmera, o lado claro fica no mesmo lugar do mundo.
- [ ] Intensidade agradável? Nem lavada, nem escura demais.
- [ ] Contorno nos sprites: uma borda clara sutil do lado da luz.
- [ ] Tochas e fogueiras: poça de luz quente ao redor, tremulando, e o personagem fica alaranjado ao passar perto.
- [ ] Magias na batalha iluminam o chão e os personagens em volta. O inimigo dentro da coluna de fogo não fica todo branco.
- [ ] "Reduzir flashes" ligado: a luz das magias fica bem mais fraca.
- [ ] A interface (HUD, menus, diálogos, números) nunca fica colorida pela luz.
- [ ] Sombras dos personagens: mancha suave com a forma do corpo saindo do pé (mais larga e mais desfocada na ponta do que antes, nada de risco fino), visível com a câmera em qualquer ângulo.
- [ ] Sombra original: com a predefinição HD-2D a bolinha do jogo fica mais clara (40%) e um pouco menor; em 0% some, e a sombra de quem pula continua no chão; com as Sombras dos personagens desligadas, nada muda.
- [ ] Sombra ao pular, ou de quem voa na batalha: fica no chão, não no ar. Isso não foi confirmado.
- [ ] Personagem de costas para uma parede: a sombra não sobe pela parede. Isso não foi confirmado.
- [ ] Sombra de contato: escurecimento bem visível em 50% no pé das paredes, das pedras e das moitas (Sarai e campo); sem sujeira, sem contorno escuro em volta das coisas, sem tremer ao girar a câmera.
- [ ] Sombra de contato: HUD, menus, diálogos e vídeos nunca escurecem.
- [ ] Raios de luz (HD-2D 40%): feixes descendo do alto da tela, inclinados conforme o sol; ao girar a câmera a inclinação acompanha; pedras, árvores e pessoas fazem sombra no feixe. Conferir numa floresta e numa caverna/interior (num interior escuro sem sol talvez precise desligar).
- [ ] Raios de luz: com "Reduzir flashes" ficam na metade; a gradação do mapa tinge os raios; os feixes se mexem devagar, sem piscar nem "chuviscar".
- [ ] Raios de luz e Brilho radiante: HUD, menus, diálogos e vídeos nunca ganham raio (caixas translúcidas mostram a cena por baixo com raio, isso é esperado).
- [ ] Brilho radiante (o efeito antigo, ligar à mão): igual ao "Raios de luz" de antes; um bof4.ini antigo com god_rays leva o valor para glow_rays.
- [ ] Tremor de calor (ligar à mão, padrão 0): o ar ondula de leve, mais no alto e nas bordas da tela e bem pouco no centro (onde fica o grupo); personagens, texto e menus não ondulam; nada pisca nem rasga nas bordas dos sprites.
- [ ] Desempenho com a predefinição HD-2D ligada: continua a 60 FPS?
- [ ] Jogo ligado por muito tempo (mais de 20 minutos no campo com Sombra de contato): nenhum quadro com sombras ou recortes errados.

## 8. Save e cartão

- [ ] O save do DexDrive (BOF403) aparece no cartão 1 e carrega.
- [ ] Os backups dos cartões estão em `port/bof4_slot1.backup-2026-11-13.mcd` e `port/bof4_slot2.backup-2026-11-13.mcd`.
