# Distribuição: instalador que compila na máquina do usuário

O código recompilado é derivado do código da Capcom, então nunca é distribuído: nem no repositório, nem num exe pronto. O projeto público oferece um instalador gráfico. O usuário aponta a própria ISO e, se quiser, a pasta GOG. O instalador obtém as ferramentas (MSVC e Odin), recompila tudo localmente e cria o atalho na área de trabalho e no Menu Iniciar, com ícone.

## Considered Options

- **Exe pronto no GitHub Releases** (como o Zelda64Recomp): experiência mais simples, mas distribui código derivado do jogo. É uma área cinzenta de direitos autorais, com risco de remoção. Rejeitado.

## Consequences

- O usuário precisa de cerca de 10 GB de RAM livre, e a primeira instalação leva alguns minutos.
- O instalador é a última etapa do roteiro, depois que o port estiver estável.
