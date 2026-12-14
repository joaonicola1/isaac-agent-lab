# O que muda quando a mira enxerga a sala?

Na [primeira experiência](movimento-aprendido.md), estimamos o deslocamento lateral do alvo com base na velocidade e no tempo de voo. Dois inimigos igualmente rápidos podem ter destinos diferentes se um deles estiver prestes a esbarrar numa pedra. Este experimento mede se observar a sala ajuda a corrigir a previsão.

## Como o agente aprende

1. Quando há uma oportunidade de tiro antecipado, as duas miras recebem os mesmos alvos visíveis. O mod registra o contexto disponível antes da decisão. Só a política designada para o combate controla o tiro.
2. O extrator espera entre 1 e 15 atualizações do jogo e calcula quanto o alvo realmente se deslocou. Uma lacuna, troca de sala, mudança de identidade ou perda de visibilidade invalida a amostra.
3. Uma regressão ridge ajusta a diferença entre o deslocamento observado e a previsão do modelo congelado de 6.765 exemplos. O treino acumula as estatísticas de todas as amostras de treino válidas, inclusive quando a proposta é rejeitada. Dados de validação ficam de fora.
4. O lote seguinte usa a proposta se houver pelo menos 16 exemplos nas duas seeds de validação juntas, com ambas representadas, o erro absoluto médio cair e a raiz do erro quadrático médio não subir. Uma mudança de pesos vale só para a mira experimental.

O [código Lua](../training/room.lua) calcula 22 entradas, incluindo a constante. Elas resumem movimento do alvo e do jogador, distância, duração estimada do voo, tamanho e vida do alvo, outros inimigos, projéteis, colisões, obstáculos no caminho, linha de tiro, vida do jogador, riscos e coletas consideradas. O registro também inclui recursos e posições. O cálculo não recebe seed, ID da sala, resultado futuro ou comandos do NitroGen.

A correção no multiplicador de movimento fica entre −0,4 e +0,4, com valor final limitado a 0–1,5. O [extrator](../training/context.py) confere a saída de Lua com o cálculo em Python. O agente só preenche uma ação de tiro livre. Esquiva, navegação e escolhas de itens continuam com as políticas anteriores.

## Protocolo

Cada lote executa oito combates no motor em quatro pares de desenvolvimento. A ordem das políticas alterna. Para treino usamos a sala 349 e alternamos entre 1007, 76 e 2. A validação mantém as salas 349 e 1007 com novas seeds. A primeira seed é 350001 e cada lote avança quatro posições. As seeds internas e os grupos iniciais de inimigos podem divergir mesmo dentro de um par.

O primeiro lote usa correção inicial zero. Houve 96 consultas, 61 exemplos de treino e 35 de validação. O erro absoluto médio caiu de 7,2606 para 6,9515 e a raiz do erro quadrático médio caiu de 11,8498 para 11,6389. O modelo ajustado entrou no segundo lote. As duas políticas do primeiro lote limparam quatro salas cada sem dano. Esse é um resultado de previsão em desenvolvimento. Para concluir que a política joga melhor precisamos de partidas completas em seeds reservadas.

## Executar

O teste offline usa um adaptador sintético. Exercita retomada, seleção, controles de integridade e descarte de trajetórias interrompidas.

```sh
python -m unittest discover -s tests -p "test_context.py"
python -m unittest discover -s tests -p "test_learning_cycle.py"
```

Para jogar, use Python 3.12 e o [contrato do adaptador local](ciclo-automatico.md). O adaptador precisa respeitar as salas de `job.json`, incorporar `played.lua` na montagem, registrar eventos `room_query` e alinhar o relógio das trajetórias com `Game():GetFrameCount()`. O adaptador específico do PC, o jogo e as capturas ficam fora do repositório.

```sh
python -m training.context_loop --root work/context --runner /caminho/adaptador.py --cycles 2
python -m training.context_summary work/context
```

Para continuar automaticamente, substitua `--cycles 2` por `--loop`. Um arquivo `STOP` na raiz de dados impede o lançamento do lote seguinte. O processo também para diante de um erro, com menos de 14 GiB livres na unidade de trabalho ou ao esgotar os 1.000 lotes planejados. A trava `active.pid` evita duas execuções na mesma raiz. Verifique o processo e os arquivos antes de tratar qualquer interrupção.

- `index.md` mostra o estado e liga cada lote a seu relatório.
- `coverage.md` resume acertos, dano e cobertura do contexto dos lotes concluídos no momento da consulta.
- `batch-NNNN/report.md` compara as políticas e registra a justificativa da seleção.
- `result.json` confirma a conclusão. Ao retomar, o programa confere os hashes e recalcula os pesos a partir dos exemplos por lote.

Os relatórios separam exposições, propostas e decisões. A mesma cena pode gerar várias consultas correlacionadas. Uma política em observação não recebe crédito pelo tiro disparado pela outra.
