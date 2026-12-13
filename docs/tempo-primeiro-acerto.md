# Estimar o primeiro acerto depois de um obstáculo

**Hipótese congelada antes do novo A/B.** Se a decisão comparar o tempo previsto até uma lágrima acertar o inimigo, uma linha curta que exige virar e atirar em movimento pode perder para outra que mantém a mira. O alvo inicial é o primeiro dano confirmado em um Horf. O tempo de limpeza e a vida perdida também devem ser publicados.

## O que o ensaio anterior mediu

Na sala 111, variante 56, da seed `BBND 6ML0`, o ensaio curto usou seis combates em três pares. O Horf foi colocado em (360, 200), Isaac em (280, 240) e o cocô na célula 37. O caminho livre exigia três passos entre centros da grade. A V2 estimou 25 ticks de contorno e 48 de quebra em cada par. As duas políticas limparam as três tentativas do próprio braço.

| Desde a montagem | Quebra V1 | Contorno V2 |
|---|---|---|
| Primeira lágrima criada | 9, 9, 9 ticks | 15, 15, 15 ticks |
| Intervalo entre a primeira e a segunda lágrima | 11, 11, 11 ticks | 30, 32, 30 ticks |
| Sala limpa | 94, 94, 94 ticks | 181, 91, 132 ticks |

O log antigo registrava criação de lágrimas e mudança de estado do cocô. A interrupção de disparos na V2 é observável, mas os eventos não identificam qual lágrima acertou o Horf, nem quanto tempo levou no voo. Alinhamento, projéteis do inimigo e escolhas de movimento são causas possíveis. A diferença fixa de seis ticks até o primeiro disparo não explica a amplitude dos tempos finais. O valor de 25 ticks da V2 estimava chegar a uma posição na grade; o agente já pode atirar enquanto se aproxima.

## Regra prospectiva

O pacote `--first-hit-poop` habilita a revisão de obstáculo `visible-first-hit-poop-v3`. O parâmetro por tentativa `IsaacAgentPair.obstacle_revision` permite alternar entre essa revisão, V1, V2 e `off` no mesmo pacote de driver. A nova regra usa a busca visível de até 48 células já existente. Diante de um tiro direto ou de uma esquiva imediata, conserva-se a prioridade anterior.

1. Para uma posição de tiro, estimar a caminhada cardinal como na V2. Acrescentar quatro ticks por mudança de eixo no trajeto da busca. A recarga remanescente e a caminhada podem ocorrer simultaneamente.
2. Estimar o voo em ticks a partir da distância ao alvo, descontado seu raio, e de uma velocidade nominal de `10 × ShotSpeed` unidades por tick. Usar a posição do inimigo visível nesse instante. O alcance e a linha de tiro continuam sendo verificados antes de precificar cada posição.
3. No contorno, estimar o deslocamento lateral da lágrima usando metade da velocidade lateral de chegada durante o voo. Se ele exceder a largura útil do alvo, acrescentar um intervalo de disparo e quatro ticks para estabilizar. Em repouso, usar a velocidade atual observada de Isaac. Ao abrir um cocô, aplicar a mesma checagem à face da célula de 40 unidades. A mira seguinte no inimigo acontece após os disparos para o obstáculo.
4. Para a quebra, representar os três impactos observados no piloto e a primeira oportunidade de atirar no inimigo. Esperar o maior valor entre três intervalos de tiro e dois intervalos mais o voo até o cocô, e somar o voo final até o inimigo. Velocidade de lágrima, fração de inércia e penalidade de estabilização são hipóteses de engenharia. A variação com dano, padrões especiais e movimento futuro do inimigo fica fora da estimativa.

O evento `poop_decision` passa a identificar `cost_target=first_enemy_hit` e traz o custo total de cada alternativa em ticks. `direct_walk`, `direct_turns`, `direct_settle` e `direct_flight` explicam o contorno. `break_walk`, `break_wait` e `break_flight` explicam a quebra. A mira é reavaliada a cada atualização. A telemetria emite nova decisão quando muda a escolha ou o obstáculo.

## Antes de abrir o jogo

Os testes de Lua reproduzem as matrizes de colisão dos casos curto e selado do lote anterior. O substituto local de colisão por células prevê **35 ticks para contornar e 48 para quebrar** no curto, e quebra no selado. Assim, a hipótese admite que a V3 continue contornando. A verificação decisiva mede quando o Horf recebe o primeiro dano de uma lágrima de Isaac, com o relógio iniciado na montagem. Registrar as decisões intermediárias, erro de previsão, danos a Isaac e eventuais tentativas sem acerto. Três pares por geometria constituem um piloto para diagnosticar a física.

## Resultado no motor

Seis pares de combates foram executados no Repentance+ com a mesma preparação dentro de cada par. Os 12 combates terminaram e Isaac saiu sem dano de todos. O primeiro acerto foi ligado a uma lágrima emitida por Isaac e à queda posterior de vida do Horf.

| Cenário | Primeiro acerto, V1 → V3 | Sala limpa, V1 → V3 |
| --- | ---: | ---: |
| Desvio de três passos | 35 → 14 ticks | 87 → 132 ticks |
| Barreira selada | 40 → 29 ticks | 88 → 77 ticks |

Os números são medianas de três tentativas por braço. No desvio curto, a V3 acertou primeiro em 14 ticks nos três pares. Entre o primeiro e o segundo dano, a V1 levou 28, 19 e 19 ticks, e a V3 levou 15, 52 e 53. A V3 precisou de 55, 132 e 136 ticks para limpar, contra 99, 86 e 87 da V1. O primeiro acerto melhorou nos três desvios. A cadência do restante do combate piorou em dois. A V3 continua experimental e a configuração padrão permanece como estava.
