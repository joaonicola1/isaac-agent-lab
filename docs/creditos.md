[← Isaac Agent Lab](../README.md)

# Imagens, dados e créditos

Isaac Agent Lab é um projeto independente de fã. *The Binding of Isaac: Repentance+* e o material do jogo pertencem aos respectivos titulares. A demonstração mostra dados de posição com símbolos próprios. O repositório não distribui o jogo.

## Material visual

A composição da capa segue o formato do [Rotom Desk](https://github.com/joaonicola1/rotom-desk). A moldura, a gota em pixel art e os gráficos são desenhados pelo [HTML e SVG da demonstração](../demo/template.html).

| Imagem | Origem |
| --- | --- |
| [Capa](assets/capa.png) | Abra `index.html#capa` em 1600 × 590. Mostra a amostra 185 da oitava tentativa com linha de tiro. |
| [Regra anterior](assets/anterior.png) e [linha de tiro](assets/linha.png) | Cartões da primeira tentativa com o trajeto inteiro, em uma janela de 1200 pixels de largura. |

## De onde vieram as 5.149 amostras

São dois lotes históricos do [experimento de combate](experimentos.md#combate-no-motor) no Basement I, sala d.73. As [capturas públicas](../examples/horfs/) separam os marcadores de ciclo das observações. A demonstração não preenche lacunas com movimentos simulados.

- `anterior.txt` e `linha.txt` contêm os eventos de 12 ciclos e o início seguinte, com o relógio relativo ao primeiro início. O medidor inclui o tempo de reinício em cada ciclo.
- Nos dois arquivos JSON, cada uma das 12 listas representa uma tentativa. Cada amostra tem o formato `[x, y, quase_imóvel, inimigos, projéteis]`. As duas últimas listas contêm pares de coordenadas arredondadas. O indicador vale 1 quando a velocidade original do agente tem módulo abaixo de 0,1 por atualização.
- A telemetria registra as posições a cada três atualizações. A última amostra pode anteceder o encerramento. O marcador de fim determina o resultado. Os gráficos não reconstroem as posições das rochas ou dos disparos do jogador.

Os dados públicos bastam para executar `python scripts/build_demo.py`. Quem tiver capturas próprias no mesmo formato pode gerar recortes em outra pasta com o comando abaixo.

```sh
python scripts/extract_horfs.py caminho/anterior.log caminho/linha.log work/recortes
```

Revise os recortes antes de compartilhar. [Cuidados com dados locais](privacidade.md)
