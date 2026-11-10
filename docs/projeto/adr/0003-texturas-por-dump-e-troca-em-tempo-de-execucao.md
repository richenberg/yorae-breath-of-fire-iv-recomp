# Texturas: dump e troca em tempo de execução, sem modificar a ISO

As texturas do PS1 ficam dentro dos contêineres `.EMI` com 4 ou 8 bits por pixel, e a paleta de cada uma só é conhecida quando o jogo a desenha. Por isso, substituir texturas no disco não permite alta resolução nem mostra as cores certas. Decidimos fazer o dump das texturas durante o jogo, em PNG com a paleta em uso e nome igual ao hash do conteúdo. As versões editadas são carregadas de um Pacote de Substituição e trocadas na hora de desenhar, no renderer de alta resolução, sem passar pela VRAM emulada. A ISO é sempre só lida.

## Consequences

- O dump só salva as texturas que aparecem na tela. Um extrator em lote, que percorra os mapas, fica para depois.
- Apagar a pasta do pacote volta o jogo ao original.
