# Aprender a antecipar o movimento

O controlador atual estima a posição futura mantendo a velocidade do inimigo. Para aprender com os próprios erros, usamos um sinal que já existe nos registros. Após cada previsão, o jogo mostra onde o inimigo realmente foi parar.

O primeiro modelo usa 30 capturas de desenvolvimento com 20.762 observações de sala. Delas extraímos 6.089 exemplos de treino em oito seeds e 171 de validação em outras duas. Uma seed responde por 4.814 exemplos de treino. Os exemplos se sobrepõem no tempo. A unidade de comparação é a seed.

Veja a continuação em [Retreino automático e experimento com comandos do NitroGen](ciclo-automatico.md).

## O que o modelo aprende

A cada observação, o extrator considera um inimigo visível movendo-se em direção à linha de tiro com o mesmo sentido lateral por três atualizações. Estima o tempo de voo para uma lágrima comum, arredonda ao tick mais próximo e espera de 1 a 15 ticks. Só produz um exemplo se o alvo continuar visível sem lacuna, troca de sala ou mudança de identidade. O desaparecimento de inimigos deixa alguns movimentos fora da análise.

A entrada da regressão é a velocidade lateral multiplicada pelo tempo de voo. A resposta é o deslocamento lateral observado. Há 135 coeficientes, um para cada combinação de três faixas de velocidade, três tendências e 15 horizontes. Cada coeficiente usa mínimos quadrados com regularização em torno de 1, dado por `(400 + Σxy) / (400 + Σx²)`, limitado ao intervalo de 0 a 1,5. Sem exemplos, a previsão mantém a velocidade. O mod usa a duração fracionária no cálculo final e o índice arredondado para escolher o coeficiente.

O modelo decide apenas a antecipação lateral de tiros normais com velocidade de disparo igual a 1. Respeita o tiro já escolhido, o alcance, os obstáculos e o intervalo entre disparos. Outros valores de velocidade mantêm a previsão linear. O treino estima movimento mesmo com o tiro em recarga. Uma boa previsão pode chegar em um momento em que o agente não consegue atirar.

## Como reproduzir

Na raiz do repositório com Python 3.10 ou superior, execute os comandos abaixo. O primeiro reconstrói os pesos, confere se são idênticos ao arquivo distribuído e cria uma candidata em um arquivo novo. O segundo refaz a comparação no motor a partir das contagens filtradas.

```powershell
python -m training.retrain_motion --candidate work/next_motion.lua
python -m training.motion_report
python -m unittest discover -s tests -p test_motion.py
```

O [corpus filtrado](../examples/motion.csv) contém grupo de seed, velocidades, horizonte e deslocamento observado. O [resumo dos combates](../examples/motion-pairs.csv) contém os pares e as decisões observadas. A coluna `lead` identifica qual mira controlou a partida. O valor verdadeiro corresponde à treinada. As duas usam antecipação. As colunas `linear` e `trained` contam ordens sobre o mesmo estado, inclusive quando a versão só observou. `lookups` conta alvos avaliados. Vários alvos podem aparecer numa atualização.

Para coletar outras partidas, use o [controlador natural](../benchmark/NATURAL_RUN.md) no modo `driver` com `IsaacAgentPair.record_motion = true`. Guarde um log separado por partida e preserve apenas dados de desenvolvimento. A marca `ISAAC_MOTION` registra alvos visíveis para a arma comum com velocidade padrão. A coleta é opcional. O piloto usou o capturador de diagnóstico externo equivalente, com arquivos `*-motion.jsonl`.

```powershell
python -m training.motion capturas/a.log capturas/b.log --train 1001 --test 1002 --output work/lote-novo
```

Substitua os números ilustrativos pelas seeds das suas capturas. O extrator exige grupos explícitos e separados, rejeita logs com erros de execução e gera as amostras, as métricas e uma nova tabela Lua em uma pasta inédita. O treino ocorre em lote. A instalação continua usando a versão anterior até uma decisão de promoção.

Para comparar no motor, configure `IsaacAgentPair.lead_revision` como `visible-lead-v1` ou `visible-lead-ridge-v1`. Com `compare_motion = true`, as duas recebem a mesma observação e só a escolhida emite comandos. O evento `shadow` registra as ordens. No encerramento, `motion_queries` conta as previsões da versão treinada quando ela controla a partida.

## Resultados de desenvolvimento

Treinamos com a posição futura registrada pelo motor. Na validação inicial o erro lateral absoluto médio caiu de 9,84 para 8,84 unidades. Reaplicando as duas previsões às 1.000 observações elegíveis dos novos combates, passou de 8,83 para 8,40. O erro diminuiu em cada um dos oito grupos de seed.

| Métrica do jogo | Linear | Treinada |
| --- | ---: | ---: |
| Salas limpas | 8/8 | 8/8 |
| Acertos por lágrimas disparadas | 117/224 (52,2%) | 112/230 (48,7%) |
| Acertos de tiros antecipados | 6/7 | 9/10 |
| Mediana até limpar, em ticks | 386 | 386 |
| Dano sofrido em corações | 0,5 | 0 |

O jogo executou as salas 349 e 1007 do primeiro andar. Cada seed de desenvolvimento apareceu uma vez com cada mira. Cada sala teve duas duplas por ordem de execução. Houve limite de 900 atualizações. A comparação usa a versão da coleta com fogueira, a busca V3 e a navegação V8. Música e efeitos ficaram em zero.

As seeds internas de geração diferiram nos oito pares. Os tipos e as variantes iniciais de inimigos coincidiram em seis. **O único dano ocorreu em um dos dois pares que começaram com grupos de inimigos diferentes.** O dano é a soma das perdas, conferida com eventos de dano. Uma tentativa recebeu vida extra e uma simples subtração entre início e fim teria produzido dano negativo.

Em paralelo, as duas miras avaliaram os mesmos 198 alvos em 185 atualizações. A linear sugeriu 27 tiros antecipados e a treinada sugeriu 14. Houve 13 divergências. O jogo só executou uma política por sala. Um tiro sugerido pela outra versão não conta como acerto nem erro.

Para o retreino, os primeiros seis pares forneceram 676 novos exemplos. Nos 324 dos últimos dois pares, a linear teve erro 9,08, a primeira versão treinada 8,49 e a candidata atualizada 8,12. Essa divisão é exploratória. A candidata foi medida apenas offline. Nenhuma versão treinada foi promovida. A melhoria geométrica ainda precisa se traduzir em vantagem no jogo.

**Controle de qualidade.** Descartamos 16 combates e quatro verificações de diagnóstico anteriores. O acesso à tabela de pesos falhou durante a atualização do jogo. O pacote passou a incorporar os coeficientes na montagem, validar as 135 células antes de armar e incrementar a contagem depois de cada leitura. A análise exclui as tentativas inválidas e seus derivados. O reteste terminou sem erros no log integral.
