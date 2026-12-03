# Planejamento de build e rota fora do jogo

Em 2.048 pares de episódios abstratos, um planejador de até três decisões venceu o chefe em **1.231 episódios (60,11%)**. A regra gulosa venceu em **1.183 (57,76%)**. O ganho observado foi de **2,34 pontos percentuais**. Em 62 pares só o planejador venceu e em 14 só a regra gulosa venceu. As duas políticas escolheram ações iniciais diferentes em 651 pares.

| Cenário | Pares | Vitórias da gulosa | Vitórias do planejador | Só planejador | Só gulosa |
| --- | ---: | ---: | ---: | ---: | ---: |
| Bomba, chave e tesouro | 512 | 257 | 271 | 16 | 2 |
| Comprar agora ou guardar para o segundo mercado | 512 | 292 | 297 | 7 | 2 |
| Descansar ou arriscar um desvio | 512 | 260 | 259 | 8 | 9 |
| Preservar escudo ou trocá-lo por conversor | 512 | 374 | 404 | 31 | 1 |

No tesouro, o agente sabe que existe uma porta trancada. Gastar uma bomba dá 75% de chance de obter uma chave. Quem já tem chave pode poupar a bomba. O planejador usou a bomba na primeira decisão em 131 casos. No desvio, preferiu explorar em 101 casos e morreu antes do chefe em seis. A gulosa escolheu descansar nos 512 e chegou ao chefe em todos. A maior diferença de vitórias apareceu na troca de equipamento, na qual a reserva de moedas também pode financiar cura depois da oficina.

| Custo médio por episódio antes do chefe | Gulosa | Planejador |
| --- | ---: | ---: |
| Vida perdida (meios corações do modelo) | 0,0000 | 0,0264 |
| Moedas gastas | 1,7524 | 2,1919 |
| Bombas gastas | 0,0000 | 0,0640 |
| Chaves gastas | 0,1265 | 0,1768 |

### Como as decisões funcionam

O estado público traz vida, recursos, força, tipo de build, equipamento ativo, pressão do chefe do cenário, local atual e memória de locais vistos. As ações disponíveis representam as portas e os serviços acessíveis nessa observação. O estoque do segundo mercado e a estação da oficina só aparecem ao entrar. A função de decisão recebe o estado e o horizonte. Ambas as políticas conhecem as probabilidades do modelo e a mesma função de valor.

A gulosa escolhe a ação que maximiza a expectativa de sobreviver se fosse enfrentar o chefe após o evento atual. A outra política projeta até três eventos, pondera cada observação futura por sua probabilidade e considera a melhor ação que poderá tomar **depois** de recebê-la. Empates seguem a mesma ordem fixa. Nenhuma política teve os parâmetros ajustados em dados.

O simulador resolve o chefe por um modelo binomial. Força e bomba em reserva reduzem o número de ataques que o personagem precisa suportar. Cada ataque tem 52% de chance de custar um meio coração. O escudo suporta um acerto adicional. Esses valores, as lojas e as sinergias foram definidos para o experimento. A reserva de uma bomba melhora o valor do combate final no modelo. Os custos da tabela contam somente recursos efetivamente consumidos nos eventos antes do chefe.

### Reprodução

Na raiz do repositório, com Python 3.10 ou superior:

```powershell
python -m unittest discover -s strategy -p test_benchmark.py
python strategy/benchmark.py --split dev
python strategy/benchmark.py --split holdout --output strategy/results.json
```

O lote de desenvolvimento usa seeds de 0 a 31 por cenário. Antes de rodar o lote reservado, foram fixadas as políticas e as seeds de 40.000 a 40.511 por cenário. Para cada par, a montagem usa um fluxo de sorteios e os resultados dos eventos usam outro. Cada local tem seu próprio sorteio, inclusive o chefe, para que uma mudança de rota preserve as condições comuns. O [relatório JSON](results.json) identifica a versão do código pelo SHA-256 do texto com quebras de linha normalizadas e detalha ações, chegadas ao chefe e custos. O campo `wins_expected` soma as probabilidades de vitória nas condições em que cada agente terminou a fase de decisões.

As frequências foram medidas nesse simulador com quatro famílias de cenários. O planejador conhece as mesmas distribuições que o simulador usa para gerar os desfechos. As taxas descrevem o desempenho sob essas regras. A transferência das decisões para uma partida real de Isaac continua em aberto.
## Loja e sorte no jogo real

O Instinct, para Slay the Spire, recebe o ouro, o deck, o estado da run e as mercadorias com seus preços. Ele aprende a comprar e a remover cartas com a recompensa da partida inteira. Para avaliar, o autor usa as mesmas seeds reservadas entre políticas e testa que resultados escondidos, como a ordem futura de compra de cartas, não alteram a saída da política. [Arquitetura do Instinct](https://tfriedel.github.io/spire-mentor/ai.html#hidden-information)

No Isaac, os eventos de oferta registram sala, tick, item revelado e preço. O log de recursos permite reconstruir o saldo antes da decisão e verificar o gasto. A compra exige evidência no saldo e na aquisição. Se a política sair sem comprar, a rota subsequente permite medir se guardou o dinheiro ou voltou à loja. O controlador de partida deste lote ainda usa a política de coleta gratuita; a alternativa compra ou reserva foi medida no simulador.

Avaliar decisões em várias seeds pareadas mede o resultado sob condições iniciais comuns. Também vale repetir uma política em algumas seeds, porque o método de início já produziu diferenças de chefe e item no Isaac. As ofertas devem ser contabilizadas antes da escolha do bot, e a comparação final deve usar seeds excluídas da seleção e do treino. A pesquisa sobre aleatoriedade no Slay the Spire encontrou diferenças associadas ao resultado, com escopo nesse jogo. [Estudo sobre aleatoriedade](https://aeau.github.io/assets/papers/2023/andersson2023-cog03.pdf)

O [experimento do D6](D6.md) compara pegar a oferta disponível, rerrolar imediatamente e guardar a carga para um pedestal posterior.
