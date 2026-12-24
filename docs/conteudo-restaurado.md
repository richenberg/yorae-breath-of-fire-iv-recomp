# Conteúdo cortado e censurado, e o que o port devolve

*Breath of Fire IV* saiu no Japão em 2000 e chegou ao ocidente com menos coisa
dentro. Parte foi corte de localização, parte foi censura, e parte simplesmente
ficou no disco sem nenhum caminho que levasse até lá. Esta página lista o que
faltava, o que o Yorae Project devolve e o que depende de arquivos seus.

Resumo rápido:

| O que faltava | Estado | Precisa de arquivo seu |
|---|---|---|
| Habilidade Identify, do Scias | Devolvida | Não |
| Loja Dengeki | Devolvida | Só a tradução, opcional |
| Vila de Noritake | Devolvida, traduzida pelo port | Não |
| Itens que as lojas americanas pararam de vender | Devolvidos | Não |
| Quatro cenas censuradas | Aplicáveis à sua própria cópia | Sim |

Cada item tem uma opção no Painel e pode ser desligado. Nada disso altera um
save: ligar e desligar deixa o jogo salvável dos dois jeitos.

---

## Identify, a habilidade perdida do Scias

No original japonês o Scias aprende **Analyze**, que em combate mostra o HP do
inimigo, seus pontos fracos, suas resistências e uma descrição curta.

A versão americana tirou a magia. O motivo é de espaço: no japonês cada
fraqueza e cada resistência cabia num caractere kanji, dentro de células de 12
pixels. Em inglês viraram palavras inteiras, "Fire", "Slash", que não cabiam e
se atropelavam. Em vez de redesenhar a tela, a Capcom removeu a magia. A tela
em si nunca saiu do disco: continua inteira no arquivo `MAGIC239.EMI`.

**O que o port faz.** Liga a magia de volta e conserta a tela em vez de
contorná-la. Enquanto a janela de dados é desenhada, as chamadas de texto que
escreveriam aquelas palavras são descartadas, e as mesmas células recebem
ícones da folha de ícones dos menus, coloridos pela regra original do jogo:
vermelho para fraqueza, cinza para normal, azul para resistência. Assim a
informação cabe e fica legível.

Ninguém aprende a magia na versão americana, então o port dá ela ao Scias entre
as magias dele a partir do **nível 3**, que é onde os patches de fãs também
colocam.

Painel: Batalha > Identify. A alternativa que já existia, apertar Quadrado no
PS1 para examinar o inimigo, continua lá, mas ela nunca mostrou fraquezas
elementais.

## A loja Dengeki

Uma loja de brinde da revista *Dengeki PlayStation*, cortada do lançamento
americano. São dois mapas, uma floresta com uma casa e a loja dentro dela, onde
um Manillo vende armas e itens e outro toca uma loteria.

Os mapas nunca saíram do disco americano. O que sumiu foi o caminho: o nó do
mapa-múndi a sudoeste do Monte Glom só aparece com um bit ligado, e a porta da
casa só abre com outro. Nada na versão americana liga nenhum dos dois.

**O que o port faz.** Liga os dois bits assim que o Monte Glom entra no seu
mapa, e desliga de novo se você desmarcar a opção, para que saves feitos de
qualquer um dos jeitos carreguem limpos. O texto da loja continua em japonês,
porque a tradução de fãs não acompanha o port. Se você tiver a sua cópia dela,
o `bof4tools dengeki-patch` monta os dois arquivos a partir dela e do seu
disco.

Painel: Campo > Dengeki.

![A floresta da loja Dengeki](../site/shots/cut-dengeki-forest.webp)

![A loja Dengeki por dentro, com os dois Manillo](../site/shots/cut-dengeki-store.webp)

## A vila de Noritake

Uma vila de teste que ficou no disco americano com o texto em japonês, sem
nenhuma entrada que leve a ela. Dentro tem aldeões que só dizem "fale", uma
loja, um Manillo que troca peixe, uma estátua do Deus Dragão e dois mestres de
um rascunho antigo do jogo: o pescador Gyosil e o Beito, que quer que seus
alunos levem a vida devagar e premia tempo de jogo.

**O que o port faz.** Duas coisas. Primeiro abre um caminho: a ponta norte sem
saída da floresta Dengeki, que é justamente onde a saída oeste da vila chega,
vira uma passagem para o portão oeste dela. Segundo, traduz: quando o texto do
mapa carrega e confere com o do disco, ele é trocado pela tradução literal do
próprio port, com as mesmas 256 mensagens e os códigos de texto japoneses
preservados, que é o que faz as escolhas, as cores e os nomes dos prêmios
continuarem funcionando.

Painel: Campo > Dengeki, a mesma opção.

![A vila de Noritake](../site/shots/cut-noritake.webp)

## Os itens que sumiram das lojas

Equipamentos e itens que existem no jogo americano mas que nenhuma loja vende e
nenhum evento entrega: o **Cray's Pole**, o **Slayer**, o **Wassail +** e o
**Draught +**.

**O que o port faz.** Põe os quatro à venda. O preço do Slayer foi ajustado,
porque a tabela original nunca precisou que ele coubesse numa loja: ele custava
o dobro do Slicer apesar de às vezes atacar os próprios aliados, então ficou
abaixo do Slicer. Os outros três já combinavam com os irmãos deles.

Ficam de fora de propósito as armaduras 49 a 69 da Ershin, o Spanner e as
sementes de Speed, Reflex e Sight, além do Wassail e do Draught comuns: esses
já têm dono, o ferreiro forja as armaduras, o Gyosil dá o Spanner e a vila das
fadas cultiva o resto.

Painel: Campo > Cut goods.

## As quatro cenas censuradas

A localização ocidental, tanto no PS1 quanto nos relançamentos de PC, cortou ou
encurtou quatro cenas do original japonês.

1. **O banho em Saldine.** Com o grupo preso na ilha pela maré alta, Nina e
   Ursula tomam banho juntas enquanto Ryu observa de perto.
2. **O navio em Shikk.** Para provar que têm coragem de embarcar, o capitão Zig
   ameaça bater nas meninas com um pedaço de madeira se errarem. Nina se
   indigna, e a Ursula baixa as calças diante dos marinheiros, o que
   surpreende a tripulação e garante a passagem.
3. **A morte do Imperador Soniel.** No final japonês, um clarão vermelho e uma
   silhueta preta mostram o Fou-Lu decapitando o imperador, e ele senta no
   trono diante do corpo com a Yuna assistindo. Na versão ocidental a tela
   escurece logo depois da fala do Fou-Lu.
4. **Ryu e a Ursula.** Uma cena de comédia considerada sugestiva, em que o Ryu
   acaba encostando nos seios da Ursula.

**O que o port faz, e o que ele não faz.** Nada disso é distribuído aqui. O
port aplica os patches na *sua* imagem do jogo, antes de recompilar, a partir
do patcher "Breath of Fire IV Uncensored" que você mesmo baixa. A terceira
cena, a morte do Soniel, precisa também do **disco japonês**, porque o arquivo
dela é montado juntando as seções do arquivo americano com os retratos e dois
pedaços do roteiro do japonês.

No instalador são dois campos, a pasta do patcher e a ISO japonesa. Na linha de
comando é `bof4tools uncensor`, ou `python tools/uncensor.py <patcher> --jp
<ISO japonesa>`, que dá o mesmo resultado byte a byte.

**Aviso do patcher, que vale repetir:** saves antigos feitos depois do Pabpab
podem quebrar no mapa alterado da terceira cena.

---

## Como saber se as cenas entraram na sua instalação

O processo deixa um marcador. Depois de aplicar, existe o arquivo
`disc/.uncensored`, e ele guarda o SHA-1 do executável patcheado. Se o hash de
`disc/SLUS_013.24` for igual ao conteúdo desse arquivo, as cenas estão dentro:

```
python -c "import hashlib; print(hashlib.sha1(open('disc/SLUS_013.24','rb').read()).hexdigest())"
type disc\.uncensored
```

Os dois têm que bater. A terceira cena não tem marcador próprio, mas dá para
conferir pelo cabeçalho do arquivo dela: em `disc/BIN/WORLD/AREAD145.EMI`, o
offset `0xC0` fica `00 70` e o `0xE0` fica `4C 22` depois do patch.

## Fotos

As capturas desta página foram tiradas no próprio port, nos mapas
restaurados: a floresta da Dengeki (`0x0444`), a loja por dentro (`0x0234`) e
a vila de Noritake (`0x1013`). As quatro cenas censuradas não têm foto aqui,
porque são eventos de história e não lugares: para fotografar é preciso um
save no ponto certo e deixar a cena rodar.

## O que o port não devolve

- **Scias bêbado.** Essa é lenda. Fomos atrás na ISO japonesa e o Scias gagueja
  e faz pausas no original também, sem "hic", sem fala arrastada e sem bebida
  nenhuma. A gagueira do inglês e da tradução em português é fiel ao japonês.

## Fontes

- [The Cutting Room Floor](https://tcrf.net/Breath_of_Fire_IV)
- [Giant Bomb](https://wiki-origin.giantbomb.com/wiki/Games/Breath%5Fof%5FFire%5FIV)
- [Wikipedia, lista de jogos censurados por região](https://en.wikipedia.org/wiki/List_of_regionally_censored_video_games)
- Patcher "Breath of Fire IV Uncensored" v1.12, de Navarchos, Lazarus_DS e
  FlamePurge (GPLv2)
- Dengeki Store Restoration v1.0, de Navarchos, Ratty e FlamePurge
