# Fork do bof4-recomp como base

Decidimos fazer fork de plaught-armor/bof4-recomp (recompilação estática MIPS→Odin, versão US SLUS-01324) em vez de usar o framework RetroPortingToolKit/psxrecomp ou começar do zero. Ele já recompila o jogo e reimplementa o hardware do PS1, e já traz câmera livre, render em alta resolução e acelerações de texto e portas. Windows é o alvo principal, e o Linux do upstream não pode quebrar.

## Considered Options

- **psxrecomp**: framework mais maduro, mas exigiria criar do zero todo o projeto específico do BoF4. A licença é não-comercial.
- **Do zero**: meses ou anos só para chegar ao ponto onde o upstream já está.

## Consequences

- Herdamos a licença GPL-3.0 e a linguagem Odin.
- Os scripts de Windows do upstream não foram testados, então o primeiro trabalho é fazer o jogo rodar no Windows.
- Só a versão US. Itens que dependem da versão JP ficam como "Futuro".
