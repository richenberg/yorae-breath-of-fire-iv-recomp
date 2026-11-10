# Um repositório só: ps-recomp como subtree

O upstream traz o `ps-recomp` (recompilador e PS1 reimplementado) como submódulo git. Decidimos trazer o `ps-recomp` para dentro do repositório com `git subtree`, mantendo o histórico. Assim o código do jogo, o host do PS1 e a documentação ficam versionados num lugar só. Atualizações do `ps-recomp` original continuam possíveis com `git subtree pull`. A parte de PS2 (`ps2/`, `recomp/r5900`) fica, embora o BoF4 não a use: apagá-la geraria conflitos em cada atualização.

No GitHub, o projeto é publicado como repositório novo, não como fork pelo botão do GitHub. Assim ele pode ficar privado até o lançamento. O histórico e os créditos do upstream vão junto, e a GPL-3.0 é mantida.

## Considered Options

- **Dois forks (bof4-recomp e ps-recomp), com o submódulo apontando para o nosso:** dois repositórios para manter, e forks de repositório público não podem ser privados.
