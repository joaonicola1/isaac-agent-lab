# Experimentos

## Navegação após os travamentos de exploração

Repetimos as mesmas três seeds com o combate V3 e a revisão de navegação `visible-frontier-v2`. O controlador passou a registrar portas visíveis, recuperar saídas conhecidas e revisitar salas grandes com áreas ainda por explorar. O lote rodou no mudo com uma tentativa por seed.

| Seed | Salas visitadas / limpas | Resultado |
| --- | ---: | --- |
| `BQES Q2CZ` | 12 / 8 | Derrotou Gemini, desceu ao Basement II e depois ficou sem rota na sala 59. O ensaio anterior gerou outro chefe. |
| `BLNS PPBG` | 10 / 4 | Saiu da sala de tesouro 111 pela porta 1, com travessia confirmada à 98. Morreu contra Little Horn no Basement I. |
| `BDAX 6YTT` | 3 / 0 | Travou na sala de armadilha 97 com as portas fechadas e a vida cheia. |

O reteste dirigido da terceira seed confirmou que a placa 67 fica em uma ilha cercada por seis rochas comuns e seis explosivas. A contagem de células e as conexões registradas pelo motor excluíram um caminho a pé naquela configuração. O planejador opcional encontrou uma passagem estrutural ao remover a rocha 69 e estimou um recuo até a célula 73. A primeira execução com bomba foi interrompida por uma falha de carregamento do módulo. Após corrigir o carregamento, o motor confirmou a revisão e Isaac chegou à célula de colocação 70. Nas 1.786 amostras posteriores, nenhuma reuniu ao mesmo tempo distância de até 4 unidades do centro e velocidade de até 0,5. Isaac oscilou em torno da posição e a bomba permaneceu no inventário. A placa ficou desligada e a sala continuou trancada.

A revisão opcional `visible-plate-brake-v5` usa uma faixa de frenagem e revalida a posição real antes de autorizar a bomba. Em replay da trajetória registrada, houve uma amostra que satisfaz as novas condições. Uma simulação de movimento com inércia verificou emissão única da ação. A detonação, a ativação da placa e a saída da sala 97 permanecem sem validação no motor.

## Partidas completas pareadas

Comparamos as versões congeladas V2 e V3, uma tentativa por versão em cada uma de três seeds de desenvolvimento. O motor iniciou cada tentativa em uma sala inicial natural do Basement I após selecionar a seed e regenerar o primeiro andar. O controlador e o auditor foram armados após conferir a seed e o estado inicial. Isaac no Normal iniciou com três corações, uma bomba e o D6 disponibilizado pelo perfil de desenvolvimento. Rota e coleta usaram o mesmo controlador nos dois braços. O lote medido rodou em uma sessão silenciada após duas inicializações técnicas descartadas antes de qualquer tentativa.

| Seed | Fim V2 / V3 | Salas visitadas e limpas, por versão | Dano V2 / V3 (meios corações) | Colecionáveis adquiridos V2 / V3 |
| --- | --- | ---: | ---: | --- |
| `BQES Q2CZ` | Morte na sala do chefe · morte na sala do chefe | 7 visitadas, 3 limpas | 6 · 6 | Nenhum · nenhum |
| `BLNS PPBG` | Travamento na exploração · travamento na exploração | 5 visitadas, 2 limpas | 3 · 1 | Lost Contact (213) · Big Chubby (473) |
| `BDAX 6YTT` | Travamento na sala de armadilha · travamento na sala de armadilha | 3 visitadas, 0 limpas | 0 · 0 | Nenhum · nenhum |

Nenhuma versão saiu do primeiro andar ou derrotou um chefe. A V3 perdeu sete meios corações, contra nove da V2, e mudou o movimento por risco de contato em 147 ticks, 121 na primeira seed e 26 na segunda. Todo o saldo favorável de dano veio da segunda seed. As duas versões permaneceram sem progresso por 5.400 ticks nas mesmas salas nas duas seeds com travamento.

A seed global, a seed do andar, a sala inicial e o inventário coincidiram dentro dos pares. O motor gerou variantes diferentes da sala de chefe na primeira seed (Duke of Flies e Dangle) e colecionáveis distintos na segunda. Essas diferenças limitam a atribuição causal e o teste serve como triagem de partidas completas. Os itens da tabela foram confirmados pelo aumento no inventário. [Controlador, empacotamento e auditoria](../benchmark/NATURAL_RUN.md)

## Diagnóstico das mudanças de esquiva

A captura original registrou 402 mudanças de movimento da V2 em relação à V1. Ela guarda totais por tentativa, sem o tick de cada mudança ou a fonte de cada dano. Dos cinco meios corações adicionais da V2, quatro vieram da d.75. Nessa sala, a V1 perdeu dois meios corações em todas as tentativas e a V2 perdeu quatro em duas tentativas.

Um diagnóstico separado repetiu seis tentativas da V2 na d.75 com o mesmo cenário e seed, acrescentando o rastreio por tick. Houve 205 mudanças e 11 débitos de vida. Todos os 11 coincidiram com um único callback de dano cujo agente era uma Attack Fly (tipo 18); nenhum teve um projétil como fonte. Cinco ocorreram antes da primeira mudança da tentativa. Só um ocorreu de um a oito ticks após uma mudança, janela que cobriu 736 de 4.999 ticks (14,7%). A proximidade temporal não sustenta atribuir o dano à preferência de mira. O padrão de contato motivou testar uma defesa que também dispara quando não há projéteis próximos.

### Reteste da esquiva de contato

A V3 prevê contato nos próximos seis ticks e considera uma saída que melhore a separação sem atravessar a grade ou piorar a proteção contra projéteis além da margem prevista. O A/B comparou V2 e V3 em d.74 e d.75, na mesma seed `16YT Q0HZ`, com quatro Clotties extras, três corações iniciais, áudio desligado e seis tentativas por versão em cada sala.

| Sala | Limpezas V2 / V3 | Dano total V2 / V3 (meios corações) | Dano por contato V2 / V3 | Dano por projétil V2 / V3 | Mediana até o próximo impacto V2 / V3 |
| --- | ---: | ---: | ---: | ---: | ---: |
| d.74 | 1/6 · 1/6 | 10 · 5 | 2 · 1 | 8 · 4 | 24 · 28 ticks |
| d.75 | 6/6 · 6/6 | 14 · 4 | 11 · 1 | 3 · 3 | 16 · 12 ticks |
| Total | 7/12 · 7/12 | 24 · 9 | 13 · 2 | 11 · 7 | — |

A V3 mudou 74 decisões em relação à V2, quatro na d.74 e 70 na d.75. Não houve mortes. As medianas são estimativas Kaplan–Meier desde a perda da linha, incluindo episódios que terminaram antes de um impacto como censurados. Na d.75, o contato com Attack Fly caiu de nove para um meio coração e o contato com Clotty caiu de dois para zero. Na d.74, a redução observada veio principalmente de projéteis, e a camada de contato interveio pouco. O A/B usa duas salas e uma seed, com variação nos combates reiniciados. [Comando de reprodução](reproducao.md#comparação-da-busca-de-esquiva)

### Validação em salas nativas e três seeds novas

As mesmas políticas congeladas foram comparadas em d.60 e d.80, com inimigos nativos, três tentativas por política em cada par de sala e seed, Isaac solo no Normal e três corações no início. As seeds e as variantes foram fixadas antes do lote. A ordem das políticas foi invertida entre os pares, sem usar variantes de reserva. O jogo trocou de seed dentro de um único processo silenciado.

| Seed | Dano na d.60, V2 / V3 (meios corações) | Dano na d.80, V2 / V3 (meios corações) | Limpezas V2 / V3 |
| --- | ---: | ---: | ---: |
| `B900 TMH6` | 3 · 1 | 0 · 0 | 6/6 · 6/6 |
| `B9ZW 14F4` | 1 · 0 | 0 · 0 | 6/6 · 6/6 |
| `B9Y3 0JTN` | 3 · 3 | 1 · 0 | 6/6 · 6/6 |
| Total | 7 · 4 | 1 · 0 | 18/18 · 18/18 |

A V3 perdeu quatro meios corações contra oito da V2. O dano de contato com Attack Fly passou de sete para quatro. O único meio coração de projétil ocorreu na V2, num par em que a camada de contato não interveio. A V3 mudou 264 decisões, 263 delas na d.60. Em três dos seis pares a V3 tomou menos dano e nos demais houve empate. As duas políticas limparam todas as tentativas, o que limita o teste da taxa de limpeza a estas salas de desenvolvimento. Todas as fontes de dano foram conferidas por pareamento do callback com o débito de vida no mesmo intervalo.

## Preferência por manter linha de tiro

Comparamos a busca anterior (V1) com uma variante que prefere preservar a mira entre esquivas previstas como seguras (V2). Usamos d.74 e d.75 com os mesmos quatro Clotties adicionais, seed `16YT Q0HZ`, três corações, seis tentativas por versão em cada sala, um processo e áudio desligado.

| Sala | Limpezas V1 / V2 | Dano V1 / V2 (meios corações) | Mediana da perda até o próximo impacto V1 / V2 |
| --- | ---: | ---: | ---: |
| d.74 | 0/6 · 1/6 | 3 · 4 | 14 · 16,5 ticks |
| d.75 | 6/6 · 6/6 | 12 · 16 | 12 · 14 ticks |
| Total | 6/12 · 7/12 | 15 · 20 | 13 · 14 ticks |

A V2 mudou a escolha da V1 em 402 ticks, com mudanças nas 12 tentativas. As perdas de linha próximas de esquiva caíram de 167 para 122. A mediana da recuperação da linha caiu de 12,5 para 11 ticks, e o tempo acumulado sem linha nesses episódios caiu de 84,2 para 79,2 segundos nominais. Considerando o combate inteiro, a proporção de decisões com linha de tiro passou de 53,5% para 47,8%, e os impactos por segundo nominal passaram de 1,06 para 1,00. Houve 8 episódios sem impacto observado na V1 e 9 na V2.

As medianas da tabela usam os impactos observados. Na estimativa Kaplan–Meier que inclui episódios encerrados antes do próximo impacto como censurados, a mediana foi de 23 ticks para as duas políticas na d.74 e passou de 12 para 15 ticks na d.75. O teste registrou uma limpeza adicional com a V2, mais dano e nenhum ganho de tempo até o próximo impacto. Os impactos são notificações de dano direto por lágrima e podem vir de disparos que já estavam em voo. [Comando e métricas](reproducao.md#comparação-da-busca-de-esquiva)

## Linha de tiro e impactos após esquiva

Repetimos a busca curta nas mesmas salas d.74 e d.75, com a seed `16YT Q0HZ` e os mesmos quatro Clotties extras por entrada. As 24 tentativas rodaram no mudo em uma sessão. Os dois controladores foram mantidos; esta rodada acrescentou telemetria de mira e impactos.

| Métrica nas duas salas | Regra | Busca curta |
| --- | ---: | ---: |
| Perdas de linha perto de uma esquiva | 101 | 159 |
| Tempo observado sem linha nesses episódios | 42,4 s | 75,4 s |
| Mediana até recuperar a linha | 12 ticks | 11 ticks |
| Mediana até o próximo impacto após a perda | 9,5 ticks | 12 ticks |
| Proporção dos ticks com linha de tiro | 51,4% | 48,0% |
| Impactos de lágrima por segundo nominal de combate | 1,17 | 1,04 |
| Limpezas | 8/12 | 6/12 |

Na d.74, o tempo acumulado sem linha passou de 747 para 1.550 ticks e a latência mediana até o próximo impacto passou de 9 para 12 ticks. Na d.75, foram 525 e 712 ticks acumulados, com medianas de 10 e 10,5 ticks até o impacto. A busca ficou fora de linha com mais frequência nas duas salas. A duração mediana de cada perda, sozinha, não explica o tempo acumulado.

As medianas usam episódios com recuperação ou impacto observado. Houve 3 episódios sem recuperação e 3 sem impacto observado com a regra, e 4 de cada com a busca. Em 37 episódios da regra e 53 da busca, o próximo impacto ocorreu antes de a linha voltar ou sem que ela voltasse. A medição associa a perda à proximidade de uma esquiva. O movimento de inimigos também pode alterar a linha, e uma lágrima já em voo pode provocar o primeiro impacto. [Definição das métricas](reproducao.md#comparação-da-busca-de-esquiva)

## Busca curta em salas com fogo cruzado

Em um único lançamento no mudo, Isaac no Normal jogou as variantes d.74 e d.75 do Basement I na seed `16YT Q0HZ`. O cenário controlado acrescentou quatro Clotties por entrada em posições fixas e antes do início da contagem. A d.74 teve oito inimigos e 15 obstáculos. A d.75 teve nove inimigos e 28 obstáculos. Cada versão começou com três corações, em seis tentativas por sala, com limite de 900 ticks e ordem alternada entre as salas.

| Sala | Limpezas, regra / busca | Dano em meios corações, regra / busca | Mudanças de movimento com a busca |
| --- | ---: | ---: | ---: |
| d.74 | 3/6 · 0/6 | 7 · 5 | 836 |
| d.75 | 4/6 · 2/6 | 8 · 10 | 513 |
| Total | 7/12 · 2/12 | 15 · 15 | 1.349 |

Os picos foram de 16 a 18 projéteis hostis simultâneos nos quatro blocos. Nenhuma tentativa terminou em morte. Todos os ciclos sem limpeza atingiram o limite. A busca alterou o movimento em todas as 12 tentativas do seu braço. O teste mostrou a mesma perda acumulada de vida e menos limpezas com a busca. A janela de cada versão inclui o tempo até a limpeza ou o limite, por isso o dano acumulado também depende do tempo de exposição. [Procedimento de reprodução](reproducao.md#comparação-da-busca-de-esquiva)

## Classificador de ameaça no motor

Isaac solo no Normal, seed de desenvolvimento `16YT Q0HZ`, duas salas do Basement I e seis tentativas por versão em cada sala. Todas começaram com três corações, com teto de 900 ticks e áudio desligado.

| Sala | Limpezas com a regra | Limpezas com o classificador | Perda com a regra (meios corações) | Perda com o classificador (meios corações) |
| --- | ---: | ---: | ---: | ---: |
| d.73, quatro Horfs | 6/6 | 6/6 | 1 | 0 |
| d.76, seis inimigos | 6/6 | 6/6 | 4 | 1 |

No primeiro lote, o classificador descartou zero ameaças e a quantidade de consultas ainda não era registrada. Repetimos o A/B com o contador ativo e obtivemos 24 limpezas em 24 tentativas. O braço do modelo recebeu 156 consultas em 10 das 12 tentativas e vetou zero.

| Sala | Regra: limpezas | Modelo: limpezas | Consultas | Tentativas com consulta | Vetos | Perda de vida, regra/modelo (meios corações) |
| --- | ---: | ---: | ---: | ---: | ---: | ---: |
| d.73 | 6/6 | 6/6 | 73 | 4/6 | 0 | 0/3 |
| d.76 | 6/6 | 6/6 | 83 | 6/6 | 0 | 2/1 |

O mesmo projétil pode ser consultado em mais de um tick. As ações seguiram a regra em todas as tentativas. O motor variou subtipos de rocha e o total de projéteis entre repetições, e os dados não permitem atribuir a diferença de dano ao classificador. [Procedimento de reprodução](reproducao.md#comparação-do-classificador-de-projéteis)

## Combate no motor

Os lotes foram executados em Repentance+ v1.9.7.20.J514, build Steam 26934614, com Isaac solo no Normal. Cada lote mede 12 ciclos consecutivos, incluindo os resets. O limite por tentativa foi de 900 atualizações, cerca de 30 s.

| Basement I | Política | Limpezas | Timeouts | Janela | Tentativas/h |
| --- | --- | ---: | ---: | ---: | ---: |
| d.1, piloto | Mira, recuo e esquiva | 10/12 | 2 | 119,952 s | 360,14 |
| d.2, 38 obstáculos | Mira, recuo e esquiva | 10/12 | 2 | 132,371 s | 326,36 |
| d.73, quatro Horfs | Mira, recuo e esquiva | 0/12 | 12 | 366,318 s | 117,93 |
| d.73, quatro Horfs | Reposicionamento para linha de tiro | 12/12 | 0 | 161,169 s | 268,04 |

As duas condições da d.73 usaram a seed `16YT Q0HZ` e 12 células de rocha. A mediana por ciclo passou de 30,517 s para 12,791 s. A comparação usa uma condição histórica na mesma sala e seed. O RNG avançou entre reentradas e os valores horários extrapolam janelas curtas. O [controlador de linha de tiro](../benchmark/room_mod/firelane.lua) procura uma posição alcançável para alinhar o tiro horizontal ou vertical.

## Partida natural

O [controlador de navegação](../benchmark/NATURAL_RUN.md) visitou 9 salas distintas em 11 entradas, limpou 4 salas e morreu contra **Dingle, no Basement I**, em 1 min 52,5 s. A auditoria confirmou **Strange Attractor**, **3 moedas** e **2 chaves**. O jogo sorteou a seed `38X1 2J69`. A partida começou com três corações vermelhos e uma bomba, preservada até o fim.

## Baús

Em um ensaio controlado do [controlador de baús](../benchmark/CHEST_LOOT.md), um baú dourado livre abriu e o saldo de chaves passou de 1 para 0. No cenário com anel de rochas, a bomba quebrou rochas. A auditoria registrou a destruição da rocha-alvo e o encerramento por caminho ainda bloqueado, sem confirmação de abertura. O ensaio confirma a abertura no cenário livre e apenas a etapa de desobstrução no cenário com anel.

## Classificação sintética

A regressão logística v1 obteve **86,23%** de acurácia em 3.000 exemplos de validação, após aprender em 9.000 exemplos. A classe majoritária escolhida no treino acertou **59,00%** na mesma validação. Cada exemplo sorteia a posição relativa e a velocidade de um único projétil e aplica uma regra matemática de rótulo binário. O painel varia a escala da velocidade e, com `count`, o limiar da regra de rótulo. O [painel de três lotes](../training/generalization_summary.md) ficou entre 74,17% e 88,33% de acurácia, com baselines entre 56,00% e 62,00%. São métricas de classificação de estados sintéticos. O conjunto final reservado permanece por implementar.
## Lote piloto de runs completas

Em 28 de novembro de 2026, uma instância do Repentance+ no mudo rodou três seeds de desenvolvimento em sequência. O objetivo configurado foi Mom. O lote usou combate V3 e navegação `visible-plate-breach-v4` fixos. As seeds deste piloto devem ficar fora da avaliação final.

| Seed | Último andar | Salas visitadas / limpas | Dano em meios corações | Desfecho |
| --- | --- | ---: | ---: | --- |
| `LC0B ZRNN` | Basement I | 8 / 4 | 6 | Morte |
| `M9M1 AK88` | Catacombs II | 43 / 28 | 23 | Morte na sala de Bumbino |
| `BBND 6ML0` | Basement I | 3 / 2 | 0 | Travamento de navegação |

Na segunda run, o agente venceu Gemini, Duke of Flies e The Frail. Pegou Friend Zone, Meat!, Polyphemus, Unicorn Stump e Midnight Snack, nessa ordem. Começou com o D6 e trocou pelo Unicorn Stump. A política do piloto não emitia o comando de item ativo. Na terceira run, começou com o D6 e pegou Multidimensional Baby. A porta aberta da sala do tesouro permanecia marcada como bloqueada pelo controlador. A revisão seguinte tem um teste simulado específico para esse caso.

O lote durou 1.208,543 s, equivalente a 8,94 partidas/h nessas seeds. A mediana em 323 intervalos de combate foi 30 ticks/s, com percentil 5 de 29,97. Nos 148 intervalos com o produtor de vídeo contínuo, a mediana foi 30 ticks/s e o mínimo foi 29,56. O consumo mediano do processo foi 547 MiB de RAM residente, 0,256 de um núcleo de CPU e 1% de atividade de GPU. A memória disponível do sistema chegou a 5.343 MiB. O teste mediu uma instância em um Ryzen 7 7800X3D, 32 GB de RAM e RTX 2060. A capacidade com várias instâncias depende de isolar os perfis e medir o rendimento agregado com a mesma carga.

O OBS capturou somente a janela do jogo. As runs dois e três têm gravações locais sem áudio. A prévia perdeu quadros em alguns momentos enquanto o jogo continuava emitindo telemetria. O [painel local](../dashboard/README.md) oferece os trechos disponíveis e a rota por andar. O [benchmark de estratégia](../strategy/README.md) usa simulações pareadas para medir decisões de rota, build e loja.

### Reteste no jogo e sondagem de isolamento

A revisão `visible-treasure-exit-retry-v6` repetiu a seed `BBND 6ML0` no mudo. O jogo gerou a mesma sala 82 (variante 46 e mesma seed de sala), com Tractor Beam e Cracked Orb nos pedestais. O bot pegou Cracked Orb e saiu pela porta 2, voltando à sala 83. A saída ocorreu pela navegação habitual, antes de qualquer evento `door_retry`. A partida terminou contra Little Horn no Basement I, com 8 salas visitadas e 4 limpas em 115,6 s. As ofertas diferentes limitam a comparação com o travamento anterior.

Na sondagem de paralelismo, o primeiro executável recebeu pasta de usuário e opções descartáveis, diretório de mods exclusivo e desktop privado. Mesmo assim, o motor declarou o caminho compartilhado de `Documents/My Games` para o perfil do Windows e criou um log na guarda instalada ali. O supervisor abortou antes da segunda instância e confirmou que os 89 arquivos originais do perfil e os 4 da Steam permaneceram íntegros. A sondagem mediu a colisão de caminhos. A taxa de partidas paralelas depende de outro perfil efetivo do sistema ou de um ambiente separado.
