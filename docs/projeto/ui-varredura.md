# Varredura das palavras em bitmap sem entrada no labels.tsv

Gerada por `tools/assets/ui_sweep.py`. Cada caixa e uma regiao onde a
imagem limpa (`port/upscale/carregar/ui/`) difere do dump original
(`port/upscale/texturas/ui/`) e nenhuma linha do `port/assets/labels.tsv`
cobre: a placa perdeu a palavra e nao ganha nada no lugar. u, v sao da
pagina de textura, como na tabela.

| Arquivo | Tipo | Pagina | CLUT | Caixas sem linha (u, v, w, h) |
|---|---|---|---|---|
| `832_0_96_241_0_0_89x56_t0_110f10720c65dc95.png` | batalha | 832, 0 | 96, 241 | 0, 0, 1, 1; 15, 0, 1, 1 |

## Resumo

- Imagens limpas comparadas com o dump: 98
- **Com caixa sem linha no labels.tsv: 1**
- Com todas as caixas cobertas pela tabela: 96
- Iguais ao dump (nada foi tirado): 1
- Sem dump para comparar: 20

Sem dump (colete com `BOF4_SPRITES`, ou a arte mudou):
- `576_0_48_507_0_112_128x16_t0_06d9c3b4fba4d2c4.png`
- `640_0_0_248_0_0_256x192_t1_496a3d1888cf443c.png`
- `640_0_0_248_0_0_256x256_t1_676a1e1fc997761e.png`
- `832_0_112_241_48_16_112x64_t0_c82ef53c3ef86ae8.png`
- `832_0_112_241_80_16_32x16_t0_90861516c9a8664c.png`
- `832_0_176_241_16_136_32x8_t0_f738f425f8f88bb0.png`
- `832_0_64_241_0_0_252x144_t0_04b72ee7e522a476.png`
- `832_0_64_241_0_0_96x104_t0_b6245344c596fcf5.png`
- `832_0_64_241_0_0_96x144_t0_65c2d309a7622445.png`
- `832_0_80_241_0_56_144x88_t0_9d69c6624f7f8388.png`
- `832_0_80_241_0_56_192x88_t0_f855e73e3354a21d.png`
- `832_0_80_241_0_56_96x88_t0_6ae7c5ec32d6d82f.png`
- `832_0_80_241_0_72_176x72_t0_a8e0ed0f4a9dd808.png`
- `832_0_96_241_0_0_224x36_t0_847cee90d90ce700.png`
- `832_0_96_241_0_0_224x42_t0_73e9932410edda98.png`
- `832_0_96_241_0_0_224x44_t0_668279930effd70c.png`
- `832_0_96_241_0_0_224x48_t0_ea9cb77765775afc.png`
- `832_0_96_241_0_0_224x68_t0_b3e5e98344387d0b.png`
- `832_0_96_241_0_0_256x120_t0_935db3cb3b0d6fa0.png`
- `832_0_96_241_0_0_256x88_t0_35f197835bbf23e7.png`
