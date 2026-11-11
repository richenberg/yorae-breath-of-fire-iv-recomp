# Texturas de substituição em alta resolução: forma nova, cor do jogo

O renderer em alta resolução lê as texturas da VRAM emulada na resolução do PS1, então letras e imagens de texto continuam pixeladas mesmo a 4x. Decidimos acrescentar ao renderer, nos caminhos da GPU e da CPU, um mecanismo de substituição. Quando um primitivo é desenhado com um pedaço de textura conhecido (página, paleta, região), o alvo em alta resolução lê a **forma** (cobertura e transparência) de uma imagem do port em alta resolução. A **cor** de cada ponto continua vindo da textura original naquela posição, através da paleta. Assim cores de seleção, degradês, fades e efeitos do jogo continuam iguais, e só o contorno fica nítido. A VRAM continua idêntica à do PS1.

O primeiro uso é a fonte do jogo, gerada de uma TrueType (Mulish, configurável). Depois vêm as palavras-imagem de menus e título (Crimson Pro e Mulish, no idioma escolhido) e o pacote de texturas do ADR 0003.

## Considered Options

- **Camada de texto do host por cima da imagem:** mais simples, mas o texto ficaria por cima de fades, janelas e efeitos que o jogo desenha depois dele.
- **Substituir a fonte na VRAM:** não ganha nitidez, porque a VRAM tem a resolução do PS1.
- **Imagem de substituição com cor própria:** perderia as cores de seleção e os degradês que o jogo aplica pela paleta.
