# Generalização sintética

Classificador v1 fixo, três lotes de 600 exemplos por cenário. O baseline prevê sempre a classe majoritária do treino. O parâmetro `count` altera o limiar do rótulo de um único estado de projétil.

| Lote | Cenário | Acurácia v1 | Baseline |
| ---: | --- | ---: | ---: |
| 1 | nominal | 0.8733 | 0.5967 |
| 1 | fast | 0.7817 | 0.6100 |
| 1 | slow | 0.7600 | 0.5833 |
| 1 | dense | 0.8600 | 0.5833 |
| 1 | sparse | 0.8833 | 0.6200 |
| 1 | fast_dense | 0.7900 | 0.5917 |
| 2 | nominal | 0.8600 | 0.5683 |
| 2 | fast | 0.7933 | 0.5783 |
| 2 | slow | 0.7417 | 0.5633 |
| 2 | dense | 0.8517 | 0.5600 |
| 2 | sparse | 0.8783 | 0.5867 |
| 2 | fast_dense | 0.7917 | 0.5667 |
| 3 | nominal | 0.8683 | 0.5967 |
| 3 | fast | 0.7717 | 0.6067 |
| 3 | slow | 0.7583 | 0.5833 |
| 3 | dense | 0.8517 | 0.5800 |
| 3 | sparse | 0.8817 | 0.6167 |
| 3 | fast_dense | 0.7633 | 0.5883 |

O painel avalia o v1. Uma avaliação final com conjunto reservado está fora deste painel.
