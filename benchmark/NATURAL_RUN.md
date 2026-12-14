# Partida natural de Isaac

O controlador em `run_mod/` assume movimento e tiro ao começar uma partida nova de Isaac, solo, no Normal. Ele termina a tentativa na morte, na derrota da Mom em Depths II ou equivalente, ou após 5.400 atualizações seguidas sem um destes eventos: descobrir uma sala ou andar, observar um inimigo perder vida, observar a morte de um NPC ou registrar mudança na contagem de itens. Uma saída manual também encerra o registro.

O combate usa a mesma política `firelane-v1` do piloto. O controlador limita as consultas de colisão ao espaço visível. Em uma sala limpa, ele tenta alcançar pedestais gratuitos, corações úteis, chaves, bombas e moedas. Registra as portas vistas e associa as salas depois de atravessá-las. Prefere uma sala do tesouro acessível, depois uma porta comum e depois uma porta de chefe. Quando esgota as opções locais, procura um caminho pelas salas já visitadas até outra porta ainda inexplorada. Na sala de chefe limpa, procura o alçapão para descer.

A versão inicial joga com movimento e tiro convencionais. Ela deixa compras, acordos, baús, uso de bombas e itens ativos para experimentos posteriores. Salas com inimigos invulneráveis ou temporariamente escondidos, trajetos em salas grandes e entradas com obstáculos podem interromper o avanço. O limite de inatividade registra esse desfecho separadamente de uma morte.

Cada linha `ISAAC_RUN` contém um evento JSON. `room` registra a entrada e se a sala é nova. `door` identifica a porta escolhida; a entrada seguinte confirma a travessia. `pedestal` identifica a intenção de aproximação. Para confirmar a coleta, consulte as variações de inventário do observador `ISAAC_AUDIT`. O evento periódico `progress` mostra vida, recursos, modo, posição e tempo desde o último progresso. `end` registra o desfecho e a razão.

O observador registra os pedestais visíveis, seus preços e as mudanças de oferta em `pedestal_offer`. Com Curse of the Blind, a oferta omite o ID do item. `boss_seen` registra chefes visíveis e `boss_death` registra o callback de morte da entidade. O comando `python benchmark/run_audit.py caminho/do/log.txt` resume dano por andar a partir dos débitos registrados, rota com revisitas, ofertas, chefes e itens em ordem. Em capturas antigas, a ausência de eventos de oferta ou chefe indica que esse rastreio ainda não estava disponível. A coleta só é confirmada por ganho de inventário.

O teste `benchmark/test_run_nav.lua` roda com Lua 5.3 a partir da raiz do projeto. Ele confere a seleção de tesouro, a volta de um beco, o tratamento de portas bloqueadas e a aproximação de objetos em uma grade com obstáculos.

## Comparar V2 e V3 em partidas completas

O pacote de avaliação usa a navegação e a coleta de `run_mod/` com cópias byte a byte de `room_mod/firelane.lua` e `room_mod/short_search.lua`. Ambos recebem posições, velocidades e obstáculos visíveis. A V2 tenta conservar a linha de tiro durante esquivas seguras. A V3 acrescenta uma intervenção em caso de contato iminente. O mod de auditoria `run_audit_mod/` acompanha ambos e registra o inventário separadamente.

Crie um pacote em diretório novo, a partir da raiz do projeto.

```powershell
python -B benchmark/package_run.py --policy driver --output work/isaac_agent_natural_run
```

O modo `driver` alterna a política entre tentativas no mesmo processo. Antes do início de cada partida, o driver define `_G.IsaacAgentPair` com os campos `policy` (`v2` ou `v3`), `seed` (inteiro), `run_id` (texto) e `finish(outcome, reason)`. O controlador começa apenas em partida nova de Isaac, solo, Normal, no primeiro andar, quando a seed numérica informada coincide com a do motor. Ao iniciar, disponibiliza `pair.stop()` para o limite administrativo de 1.800 segundos de relógio. O driver mede esse tempo e, se atingir o limite, chama a função. Ao encerrar, o controlador desarma a entrada e chama `finish`. Para um lançamento por versão, use `--policy v2` ou `--policy v3`; nesses modos, o operador verifica a seed no evento inicial.

Cada `ISAAC_RUN start` identifica a política efetiva, seed, vida inicial, personagem e dificuldade. O identificador da tentativa acompanha os eventos no modo driver. A avaliação usa `room` para reconstruir o caminho. `progress` e `end` incluem vida, contagem de itens, dano acumulado e `contact_overrides`, o número de decisões em que a V3 escolheu um movimento diferente da V2. O dano soma quedas observadas no saldo de corações vermelhos e de alma, em meios corações. A leitura final inclui a variação letal observável; `terminal_hp_positive` sinaliza mortes nas quais o motor ainda exibiu saldo positivo na última leitura. Escudos e variações de recipientes ósseos exigem interpretação separada. `stalled`, `wall_limit`, morte e vitória contra Mom têm códigos de encerramento distintos.

O teste `lua benchmark/test_full_run_policy.lua` simula duas tentativas sequenciais com os módulos canônicos e verifica seleção, contagem e encerramento.

## Reteste de navegação no Basement I

Nos registros originais, Isaac pegou o pedestal na sala de tesouro 111 da segunda seed. A auditoria registrou a sala limpa, mas o controlador passou à exploração sem voltar a selecionar uma porta. Na terceira seed, a sala 97 entrou com o sinal de sala limpa desligado e as amostras mostraram zero inimigos visíveis. A captura original não registrava estado de placas ou portas.

Na revisão `visible-frontier-v2`, o agente lembra portas, células de chão e ligações entre células que já observou ao mover a câmera em uma sala grande. Quando acaba a lista de portas inéditas que conhece, pode voltar de uma folha do grafo para procurar outras saídas nessa sala. Em um tesouro já visitado, também pode retornar pela entrada observada. Um alvo de exploração sem aproximação mensurável por 90 ticks cede lugar a outro.

Em sala ainda não limpa, sem inimigo ou projétil visível, a revisão tenta alcançar uma placa de liberação comum ainda não pressionada. Se não houver uma acessível, pode usar uma porta que vê aberta. Todas as transições usam movimento normal do personagem. O agente continua a explorar quando não encontra nenhuma dessas opções. Os eventos `plate` indicam intenção; a mudança de estado da placa ou da sala permite verificar o resultado.

Os eventos `ISAAC_RUN` trazem `navigation_revision`. A amostra `progress` inclui o estado da sala, portas e placas visíveis, célula atual, ação de caminhada e motivo da decisão de rota. Um evento `door` identifica se a aproximação começou a partir da memória de uma porta fora da tela. Os testes de regressão em `test_run_nav.lua` e `test_full_run_policy.lua` cobrem o retorno de um tesouro a um salão parcialmente explorado, o caminho através de áreas vistas em momentos diferentes e o uso de placas e portas em salas sem alvos visíveis.

Na sala 97, a primeira correção observou a placa comum da célula 67 levantada e as três portas fechadas. A primeira busca de caminho falhou e o controlador marcou a placa como ignorada por toda a visita. A revisão `visible-plate-retry-v3` tenta novamente quando Isaac muda de célula ou após 15 ticks. Se a consulta de caminho do motor falhar, verifica as colisões físicas em uma faixa da largura do personagem antes de caminhar. O jogo continua responsável por pressionar a placa ao contato. Para reproduzir a regra anterior, o driver pode definir `pair.navigation_revision="visible-frontier-v2"`.

O evento `plate_geometry` guarda a primeira rejeição do caminho do motor para cada placa por visita. A célula de índice zero corresponde ao primeiro caractere de `collision_cells` e `ground_edges`; um ponto indica espaço não observado ou fora da sala. Em `ground_edges`, os bits 1, 2, 4 e 8 indicam que o motor aceitou a aresta entre os centros para esquerda, direita, cima e baixo. A lista `features` contém índice, tipo, variante e estado dos objetos de grade observados. O campo `method` do evento `plate` informa o caminho escolhido.

A revisão opcional `visible-plate-breach-v4` é ativada no driver com `pair.navigation_revision="visible-plate-breach-v4"`. O agente considera gastar uma bomba quando observa uma placa comum inacessível, as portas fechadas numa sala de uma tela, nenhum alvo ou projétil visível, pelo menos seis meios corações e uma bomba de inventário compatível. Ele verifica se remover uma rocha comum adjacente liga as duas componentes e exige três ou quatro passos de recuo em linha reta. Só pede uma bomba por sala e andar. Deve observar a bomba ou a queda no inventário, o desaparecimento da bomba e a liberação da célula antes de voltar a caminhar até a placa.

A preferência é por uma colocação sem TNT, rocha explosiva ou rocha de aranhas próxima. Quando só há opção com risco, o planejador estima a cadeia ligando centros a até 120 unidades. Entre as rotas curtas testadas, maximiza a distância do refúgio à fonte mais próxima e usa o número de fontes para desempate. Essa aproximação tem incerteza de tempo, propagação e dano. A decisão fica registrada em `plate_breach_plan`, com campo `risk=chain_risk_accepted`, além de rocha, posição, refúgio, distância e número de fontes. Os eventos seguintes distinguem entrada de bomba, gasto observado, liberação da rocha e mudança de estado da placa.

A regressão `lua benchmark/test_plate_breach.lua` usa a grade observada na sala 97. Na origem 22, o plano seleciona a posição 70 e a rocha 69 para conectar à célula 68. O refúgio 73 fica a três passos. A aproximação inclui nove fontes secundárias, a mais próxima a 89,4 unidades do refúgio. A simulação confirma conectividade se a rocha sair. Dano, mudança de estado da placa e continuidade da partida dependem de observação no jogo.

### Frenagem para posicionar a bomba

A execução V4 na sala 97 chegou à célula 70 e emitiu zero comandos de bomba. Em 1.786 amostras de posicionamento, Isaac chegou a quatro unidades do centro 766 vezes e também esteve lento em 51 amostras. Essas duas condições nunca coincidiram. O motor registrou a oscilação em [position.csv](captures/2026-11-28-placa-bomba-carga/position.csv).

Para testar a correção, o driver pode selecionar `pair.navigation_revision="visible-plate-brake-v5"`. Dentro da célula planejada, o controlador solta o direcional a até 12 unidades do centro e mantém a frenagem enquanto permanece a até 16. Quando a velocidade chega a 0,5, revalida a posição efetiva. A rocha precisa estar a até 44 unidades, o primeiro segmento de recuo precisa estar livre e a previsão da cadeia e da folga do refúgio precisa continuar dentro do plano original. Se a posição falhar, tenta centralizar antes de frear novamente. O evento de comando inclui posição, velocidade e distância até a rocha.

Com a trajetória registrada mantida fixa, a primeira amostra aceita pela V5 foi o frame 285, a 6,829 unidades do centro e velocidade 0,286. Em uma simulação separada com inércia, a V4 oscilou e a V5 freou até emitir o comando exatamente uma vez. A V5 ainda não jogou no motor. Colocação da bomba, dano, ativação da placa e passagem de andar continuam pendentes de confirmação no jogo.

### Decisões com item ativo

A auditoria emite `active_state` quando o item ou a carga do slot muda, e `active_use` quando o motor informa um uso. `d6_pedestal_ready` registra um pedestal visível observado com o D6 carregado. Registra o preço e preserva a ocultação da Maldição da Cegueira. A amostra é por pedestal e visita. Para contar oportunidades por visita, agrupe por andar, sala e visita, pois um uso pode rerrolar vários pedestais.

Uma oportunidade registrada pode terminar em pegar, rerrolar ou voltar depois. Julgue a decisão a partir da build, da carga e das ofertas visíveis no momento. Compare o resultado do reroll só depois de executado. As capturas antigas têm troca de inventário e contato, com carga, ofertas completas e uso indisponíveis.

### Retorno de sala do tesouro

Na seed `BBND 6ML0`, a V4 coletou Multidimensional Baby na sala 82. A saída 2 observada estava aberta, mas o controlador manteve seu bloqueio até o limite de 5.400 ticks sem progresso. A revisão experimental `visible-treasure-exit-retry-v6` conserva a base V4 e permite até duas novas tentativas por visita à sala do tesouro, após 45 ticks, quando a porta usada na entrada está visível e aberta. Se a busca habitual falhar outra vez, verifica o piso visível e considera a posição de entrada observada. O teste de regressão simula a recusa da consulta de caminho seguida de uma rota de piso livre.

Na retomada do lote no motor, a mesma seed e variante de sala geraram Glitter Bombs. O controlador emitiu `door_retry` na porta 2 no tick 1262, e o jogo confirmou a entrada na sala 83 no tick 1329. A tentativa derrotou Baby Plum e desceu ao Basement II. As ofertas variaram entre as tentativas com essa seed.

### Escolha entre dois pedestais gratuitos

Na gravação S3-V3 da sala 82, a auditoria viu Tractor Beam (#397) e Cracked Orb (#675), ambos revelados e gratuitos. O controlador mirou primeiro o Orb no tick 956. Quando mudou para o Beam no tick 971, o motor já registrava contato com o Orb no mesmo frame físico. A variação de inventário confirmou a coleta do Orb. Os relógios do controlador e da auditoria têm origens diferentes.

O driver pode selecionar `pair.pickup_revision="visible-pedestal-choice-v1"` junto de qualquer revisão de navegação. Entre pedestais gratuitos reconhecidos, a nova regra lê a qualidade do jogo em `Isaac.GetItemConfig():GetCollectible(id).Quality`. O valor maior tem prioridade sobre distância. Se as qualidades empatarem e os dois itens forem oferecidos ao Isaac inicial (até um colecionável), Tractor Beam recebe preferência pelo benefício direto ao tiro. A regra de empate tem escopo nessa dupla. A versão instalada fornece o valor numérico durante a execução. Os dados da documentação da API confirmam ambos como passivos e os atributos de tiro de Tractor Beam. [ItemConfigItem](https://wofsauge.github.io/IsaacDocs/rep/ItemConfig_Item.html) · [Definições de itens](https://github.com/wofsauge/IsaacDocs/blob/main/scripts/data/items.xml)

Em empate, o agente mantém um alvo alcançável. A busca de caminho trata as células dos outros pedestais como ocupadas e tenta contorná-las ao caminhar. Se esse caminho falhar, pode selecionar outra oferta acessível. A regra não controla a física de colisão, a inércia ou a exclusividade que o motor aplica ao contato. O evento `pedestal` registra a célula, o item e a qualidade quando conhecidos e o motivo da seleção. O log também registra `pickup_revision`.

Ativos e ofertas de identidade desconhecida preservam a preferência por distância. Sob Curse of the Blind, os IDs dos pedestais ficam ocultos para a política e para seu evento de escolha. Se a extensão disponibilizar `IsBlind()`, o agente também respeita esse indicador por pedestal. Na API base, trata os pedestais das salas de tesouro de andar alternativo como desconhecidos. Disfarces adicionais introduzidos por mods podem exigir detecção própria.

Execute `lua benchmark/test_full_run_policy.lua` para reproduzir a regressão. A captura antiga demonstra a coleta do Orb. A preferência corrigida e o desvio da célula foram testados no controlador com geometria simulada.

### Integridade dos registros por tentativa

Passe uma única tentativa a `benchmark/run_audit.py`. O auditor aceita uma captura parcial desde o início e mantém os finais ausentes como `null`. Um controlador presente deve começar com `ISAAC_RUN start`. Os dois inícios devem preceder o primeiro término se os dois canais estiverem presentes. A ordem dos callbacks pode variar. Um controlador travado seguido de uma saída manual, por exemplo, conserva os dois desfechos.

No modo de lote, o observador copia o `run_id` disponível no início da partida quando a seed do driver coincide com a do jogo. O leitor exige que o identificador permaneça estável em cada fluxo e confere as seeds e os identificadores disponíveis. Reserve IDs distintos por tentativa dentro de cada lote. Capturas antigas sem ID no observador continuam legíveis. Em arquivos legados, o leitor não consegue distinguir todas as misturas possíveis de duas partidas na mesma seed. Preserve as fronteiras originais de captura e não use fragmentos concatenados como uma única tentativa.

Para exercitar os casos de sequência, rode `python -m unittest discover -s benchmark -p test_attempt_boundary.py`. A verificação do identificador no mod está em `benchmark/test_run_audit.lua`.


### Porta aberta em sala normal

O driver pode selecionar `visible-frontier-retry-v7` em `IsaacAgentPair.navigation_revision`. A revisão preserva o retorno da V6 no tesouro. Em sala normal limpa, se a busca no grafo esgotar as rotas, ela reconsidera portas inéditas marcadas como bloqueadas. A porta precisa estar visível, aberta e destrancada. O agente espera 45 ticks depois do último bloqueio e tenta novamente até duas vezes por porta a cada visita. Se a consulta de caminho falhar, verifica a largura do trajeto no piso visível. O evento `door_retry` registra `open_unvisited_exit`, o número da porta e o da tentativa.

Execute `python tests/check_benchmark_lua.py` para comparar os comandos da V6 e da V7 com a mesma recusa simulada de caminho e 36 posições iniciais. Sem outras rotas, a V7 deu o comando de saída para o chefe em 36 casos e a V6 em zero. Com outra rota atrás da entrada, ambas voltaram por ela em quatro casos. A V7 deu o comando para o chefe em 32 casos, abaixo da meta de 33 nesse segundo cenário. O teste move o personagem quatro unidades por passo. A travessia, o dano e o avanço no motor ainda precisam de validação.


### Volta depois de explorar outro caminho

Com `visible-frontier-revisit-v8`, o agente pode lembrar que deixou uma saída aberta e inédita marcada como bloqueada. A lembrança só fica registrada quando o jogo confirma a saída por outra porta. Primeiro ele termina as rotas normais e a exploração das salas grandes. Quando essas opções acabam, pode voltar pelos caminhos conhecidos uma vez por sala a cada andar. O motivo de navegação é `return_to_blocked_frontier`. Ao chegar, ele descarta o lembrete e a lógica da V7 volta a verificar a porta com as observações atuais.

O teste em `benchmark/test_full_run_policy.lua` simula o que acontece depois da volta pela entrada. Nos quatro casos anteriores, todas as revisões encontraram a sala alternativa. Só a V8 voltou para chegar ao chefe. Em 24 variações adicionais, a V8 entrou na sala do chefe 24 vezes e a V7 nenhuma. O custo total passou de 24 para 96 revisitas. A maior sequência da V8 foi de quatro revisitas antes de uma descoberta. As duas revisões são opcionais. Esses resultados medem navegação com movimento simplificado, sem combate nem vitória no jogo.

### Mira experimental em alvos junto à parede

No driver de partidas, defina `IsaacAgentPair.aim_revision = "visible-wall-aim-v2"` antes do início da partida. Omita o campo para usar o controle. A opção é independente da navegação V8. A verificação normal de alcance e alinhamento continua valendo. Se a linha de projétil até o eixo central do alvo falhar, o agente testa até meio ponto dentro da borda voltada para ele, descontando o desvio lateral. O centro precisa estar em piso livre ou poço. A segunda linha precisa estar livre dentro da sala e os pontos consultados precisam estar visíveis.

O evento `wall_aim` marca a primeira seleção dessa linha na visita. O campo `wall_aim_ticks` em `progress` conta as decisões que a selecionaram na visita. Para medir disparos e dano efetivo, registre separadamente a emissão do projétil e o efeito no alvo.

Execute `python tests/check_benchmark_lua.py` para verificar as quatro direções, trajetórias de raspão, visibilidade, alcance, poços e rochas. No motor, uma bateria exploratória usou navegação V8 e combate V3. Cada linha abaixo teve uma tentativa por configuração, com limite de 900 atualizações. Os números de vida representam meios corações perdidos.

| Sala preparada | Controle | Com mira de borda | Vida perdida, controle → experimental |
| --- | --- | --- | --- |
| Cellar II, 277 | Limite | Limpa em 196 | 1 → 0 |
| Flooded Caves I, 563 | Limite | Limpa em 258 | 0 → 1 |
| Flooded Caves I, 563, Dr. Fetus | Limite | Limpa em 151 | 0 → 2 |

As posições iniciais dos dois inimigos de parede coincidiram em cada par. As seeds internas das salas diferiram e outros inimigos puderam variar. A primeira tentativa de correção, restrita a uma célula de parede sólida, atingiu o limite nos três cenários. A V2 ainda precisa de mais repetições e partidas completas para medir o efeito sobre dano e avanço de andar.

### Antecipação de alvos móveis

Para testar a previsão, defina `IsaacAgentPair.lead_revision = "visible-lead-v1"` no driver antes da partida. Para o controle, omita o campo. Os dois braços do piloto usam `visible-wall-aim-v2`, navegação V8 e combate V3.

O agente só complementa uma decisão que deixou o tiro livre. Exige lágrimas comuns prontas e movimento lateral no mesmo sentido nas três últimas observações visíveis. Estima até 15 atualizações de voo, considera o desvio pelo movimento do jogador e rejeita trajetórias fora da sala, obstruídas ou acima do alcance. O evento `lead_aim` registra a direção, o tempo estimado de voo e o erro lateral previsto. O deslocamento escolhido pela esquiva continua valendo.

#### Piloto no Basement I

Execute `python benchmark/lead_report.py` para recalcular os resultados de [16 combates preparados](../examples/lead-aim.csv). Em cada variante, quatro pares alternaram a ordem de execução e tiveram limite de 900 atualizações. A unidade de dano é meio coração. As três últimas colunas são medianas em atualizações desde o início da medição.

| Sala e mira | Limpas | Acertos / lágrimas | Dano | 1º acerto | 2º acerto | Limpeza |
| --- | --- | --- | --- | --- | --- | --- |
| 349, controle | 4/4 | 82/166 (49,4%) | 0 | 28,5 | 44,5 | 669,0 |
| 349, antecipação | 4/4 | 93/191 (48,69%) | 0 | 28,0 | 43,5 | 600,5 |
| 1007, controle | 4/4 | 32/77 (41,56%) | 0 | 104,5 | 117,0 | 357,5 |
| 1007, antecipação | 4/4 | 32/61 (52,46%) | 1 | 91,5 | 111,5 | 289,5 |
| Total, controle | 8/8 | 114/243 (46,91%) | 0 | 32,5 | 74,0 | 487,5 |
| Total, antecipação | 8/8 | 125/252 (49,6%) | 1 | 34,5 | 67,0 | 492,5 |

O identificador de cada lágrima foi cruzado com a origem dos eventos de dano em inimigos. Cada disparo conta uma vez, mesmo que atinja mais de um alvo. Das 22 ordens antecipadas, 21 coincidiram com uma lágrima na direção prevista na atualização seguinte e 18 dessas lágrimas atingiram algum inimigo. O alvo atingido pode ser diferente do previsto.

No CSV, `lead` indica o braço experimental, `spawn` é a seed interna da sala e `initial` descreve tipo, variante e quantidade de inimigos visíveis no início. `confirmed_hp` conta acertos em que foi possível observar queda de vida no alvo em até duas atualizações. Um golpe letal pode remover o alvo antes dessa leitura.

As seeds internas diferiram nos oito pares, apesar de usarem a mesma seed de partida dentro do par. A amostra não permite atribuir as diferenças apenas à antecipação nem estimar progresso de andar. A opção permanece experimental.

### Desvio ao se aproximar do alçapão

Use `IsaacAgentPair.trap_revision = "visible-trap-detour-v1"` no driver para testar. Omita o campo para manter a travessia anterior. A opção só altera a aproximação a um alçapão visível e alcançável em sala de chefe. Um pedestal vazio ainda pode empurrar o personagem quando a busca na grade indica passagem livre.

Se a posição permanecer a até 22 unidades por eixo do ponto de referência por 45 atualizações, o agente procura uma passagem lateral a 48 unidades. Ele verifica o piso visível em três segmentos, considerando o tamanho do jogador. Registra `trap_detour` quando decide sair da rota original. O desvio expira em 120 atualizações e há no máximo duas tentativas por aproximação contínua. Uma nova visita começa sem o trajeto anterior.

Execute `python tests/check_benchmark_lua.py`. Na simulação com um pedestal que empurra o jogador, a referência travou nas 12 combinações de posição e limite lateral. A candidata chegou nas 12 e preservou as 12 aproximações desobstruídas. Também há testes para bloqueio dos dois lados, limite de tentativas e reinício ao entrar na sala.

Em três partidas de desenvolvimento com V8, combate V3, mira de borda e antecipação, houve três mortes, 16 salas limpas em 28 visitadas e uma passagem para o segundo andar. Essa passagem usou o caminho comum. A sala 277 de Cellar II, que antes travara na mesma seed interna, foi limpa em 270 atualizações sem perda de vida. As demais salas puderam variar entre partidas.

Em quatro diagnósticos separados no motor, o controle desceu em 0/2 e a opção experimental em 2/2. O teste posicionou Isaac atrás do pedestal coletado em uma sala de chefe preparada e liberou o controle por até 240 atualizações. A contagem do desvio só começou depois da liberação. O chefe e o item puderam variar entre os braços. A amostra mede a saída dessa posição, sem avaliar o combate nem o progresso em partidas naturais.

### Perigos e recompensas em salas limpas

Duas opções independentes do driver permitem testar o comportamento depois de um combate. Omita os campos para manter a política anterior.

- `IsaacAgentPair.clear_revision = "visible-clear-room-v1"` dá prioridade a se afastar dos perigos de explosão visíveis antes de voltar a coletar ou atravessar uma porta. O agente compara quatro direções com a posição atual e espera se já estiver afastado. A verificação usa o piso visível, o tamanho do personagem e o movimento dos perigos. O evento `clear_hazard` registra o início da reação. O limite de 90 atualizações evita uma espera indefinida.
- `IsaacAgentPair.reward_revision = "visible-reward-v1"` preserva o D6 se o agente estiver prestes a buscar um ativo gratuito visível de qualidade inferior. Se a busca normal de caminho falhar para um pedestal gratuito, testa o piso visível e permite até 15 atualizações para uma nova tentativa. Registra `pedestal_retry` e `pedestal_skip` com o motivo. A regra ainda não estima sinergias nem decide quando usar o D6.

Execute `python tests/check_benchmark_lua.py` para verificar a retomada da coleta, um caminho temporariamente bloqueado, o D6, um espaço de ativo vazio e itens ocultos.

No motor, seis pares preparados alternaram a ordem das versões. A medição terminou ao sair da sala ou após 180 atualizações. Nos três pares com perigo, ambas coletaram três moedas. A referência perdeu um coração em uma tentativa e a candidata não perdeu vida. A coleta ocorreu após 23 atualizações nos três controles e após 85, 85 e 116 na candidata. A janela inicial de 85 atualizações não cobria a última coleta. Sem perigo, ambas pegaram a moeda na atualização 23.

No teste com Flush!, o controle trocou o D6 e a candidata o manteve. Ambas coletaram Divorce Papers em caminho livre. Esse teste não reproduz a geometria da sala de Gemini em que o item foi deixado para trás. A amostra é pequena e mede situações preparadas.

Na segunda partida natural da seed `CWH8 XJG0` deste teste, a sala 108 de Cellar II repetiu a variante 1000 e a seed interna 2970281315 da morte anterior. O agente registrou três perigos após limpar a sala, se afastou e voltou para pegar cinco moedas. Entrou e saiu com três corações. Na sala 95, ainda em combate, perdeu meio coração por explosão. O resultado da sala 108 mostra uma recuperação observada e não garante proteção durante lutas.

## Retorno pela placa e distância em combate

O driver aceita duas opções independentes. A comparação parte da navegação V8 com combate V3, mira de borda V2, previsão V1, desvio de alçapão V1 e as opções de coleta e segurança após a limpeza. As duas opções novas ficam desligadas por padrão.

- `IsaacAgentPair.plate_exit_revision = "visible-plate-exit-v1"` verifica o piso quando o caminho normal falha numa sala comum já limpa, com placa pressionada e interior visível. Aguarda ao menos dez atualizações. Se os espinhos continuarem ativos, espera até 30 e abandona essa alternativa. Mantém a prioridade das portas, inclusive tesouro visível quando há chave. Registra `plate_floor`, `plate_exit` e `door_blocked`.
- `IsaacAgentPair.combat_distance_revision = "visible-combat-distance-v1"` usa a busca da V3 para comparar ficar parado com quatro movimentos perto de Ticking Spiders e bombas visíveis. Projeta nove atualizações, rejeita mudanças com colisões previstas e preserva a direção de tiro. Entre alternativas com pelo menos 88 unidades de separação projetada, favorece a linha de tiro. As distâncias são parâmetros experimentais. O evento `combat_evade` marca o início de uma mudança de movimento.

Para conferir a lógica sem o jogo, execute `python tests/check_benchmark_lua.py`. Os testes exercitam placa, espinhos, chaves, bloqueios e projéteis. Para reproduzir os cenários no motor, compare as opções desligadas e ligadas com Isaac em dificuldade normal. Alterne a ordem dos pares. Salas preparadas ficam fora da taxa de vitórias.

Na variante 700 de Caves I, sala 60 de `CWH8 XJG0`, a busca do motor rejeitou a passagem mesmo com os espinhos recolhidos. Entrar direto pela ferramenta de teste deixava a porta da esquerda inédita e mascarava o problema. Reconstituímos no teste a conexão de retorno à sala 59 e uma rota conhecida a partir dela. A versão anterior ficou parada nas duas configurações até o limite de 240 atualizações. A nova entrou na sala de tesouro em 92 atualizações partindo da esquerda com duas chaves e voltou à sala 59 em 61 partindo da placa sem chave. Ambas perderam um coração a caminho da placa quando começaram à esquerda. A medição termina na transição e não avalia o saque do tesouro.

Na primeira tentativa de manter distância, duas das três lutas preparadas com Ticking Spiders passaram de 240 atualizações sem limpeza. Com a preferência por linha de tiro, as duas versões limparam 3/3 no reteste com limite de 480. A referência sofreu três danos por explosão de meio coração e a candidata nenhum.

O lote final usou quatro novas seeds de inimigo (881243 a 881246) e as posições relativas (80, 0), (-80, 0), (128, 0) e (0, 96) em sala inicial, com um inimigo por teste. As duas versões limparam 4/4. A referência perdeu 1½ coração por explosões e a candidata nenhum. Até a primeira indicação de sala limpa, a referência levou 54, 105, 66 e 57 atualizações e a candidata 104, 87, 114 e 57. O tempo médio subiu de 70,5 para 90,5 atualizações. A pequena amostra e a variação na simulação impedem conclusões sobre partidas completas.

### Reteste do retorno em Cellar II

A partida natural com a primeira versão dessas opções derrotou Dingle, coletou Rotten Meat e parou com três corações e quatro salas limpas na sala 86 de Cellar II, variante 277. Houve dano por espinhos e nenhum evento de dano por explosão. A única saída aberta era uma porta visitada. Depois de uma falha na busca de caminho, o agente não a reconsiderou quando mudou de posição.

Com a V8 e as opções acima, a busca de distância passou a rejeitar novas trajetórias sobre perigos visíveis. A navegação permite até duas novas tentativas por visita para uma porta de retorno visível, aberta e ligada a uma rota conhecida. Uma sala já limpa pode continuar bloqueada por uma fogueira comum. Se ela estiver próxima, alinhada e mais perto da saída que o jogador, o agente tenta apagá-la com lágrimas por até 60 atualizações e reavalia a passagem. Os eventos são `door_retry` com motivo `open_return_path`, `return_fire` e `return_recheck`.

No primeiro reteste com os inimigos removidos e as duas fogueiras acesas, as duas versões ficaram presas. No último teste, com a ação para fogueiras, usamos a seed interna 32269885, retorno conhecido para a sala 85 e posições iniciais (121, 169) e (71, 162). A referência ficou parada até o limite de 300 atualizações nos dois casos. A candidata apagou a fogueira da direita e saiu sem dano em 222 atualizações nas duas tentativas. As trajetórias convergiram. A versão final ainda precisa de partidas naturais em outras seeds.

## Como o agente decide quando há fogo entre Isaac e um item

Na BKM9 4F0S, o caminho até Roid Rage passava por uma fogueira. A consulta de colisão permitia atravessar a célula. Na partida original, o agente perdeu três corações tentando chegar ao pedestal e o último meio coração ao voltar à sala. O erro era tratar todo piso transitável como seguro.

O controlador local faz uma nova escolha a cada atualização do jogo. A instrução `IsaacAgentPair.loot_revision = "visible-loot-fire-v1"` habilita a proteção no driver. A opção fica desligada por padrão. Ela opera depois do combate, sobre as ofertas gratuitas que o agente vê.

1. **Observar.** Identificar a posição do jogador, do pedestal e das fogueiras visíveis. Manter as células com fogo fora das rotas de aproximação.
2. **Abrir a passagem.** Se uma chama comum estiver entre o jogador e o pedestal, alinhar Isaac e atirar lágrimas sem avançar. O jogo pode continuar indicando dano na base apagada. A animação de extinção da chama comum permite reavaliar o piso.
3. **Reavaliar.** Recalcular o caminho após liberar a passagem. A coleta é confirmada no inventário. Em caso de dano durante a aproximação, de falha de caminho ou de esgotamento do limite de 90 atualizações para alinhamento e disparo, abandonar a tentativa.
4. **Lembrar.** Cada sala do mapa do andar guarda o pedestal, a oferta observada, o obstáculo quando identificado e o motivo da falha. Ao voltar, pular a tentativa se o estado relevante não mudou. Reconsiderar se a oferta mudou ou a fogueira registrada desapareceu do local visível. Ao trocar de andar, descartar a memória. Um item oculto permanece desconhecido.

Os eventos `pedestal_fire`, `pedestal_resume`, `pedestal_skip` e `pedestal_remember` permitem conferir a decisão. A memória é temporária. As mudanças entre versões vêm do código e dos testes. O classificador de projéteis treinado em Python é um experimento separado.

### Evidência no motor

O diagnóstico usou a sala 59 de Basement II, variante 31, seed interna 2568449281. O jogo sorteou itens diferentes. Só nos quatro testes preparados o driver colocou Roid Rage (14) no pedestal antes da primeira decisão. A fogueira original estava em (320, 280) e o item em (320, 200). A posição inicial foi (320, 398), salvo o caso lateral em (344, 398).

| Cenário | Resultado observado |
| --- | --- |
| Referência da PR #28 | Perdeu meio coração. O teste encerrou no primeiro dano. |
| Proteção com Isaac alinhado | Fogo apagando, contato, ganho confirmado. Sem dano. |
| Proteção com deslocamento lateral | Mesma sequência. O inventário confirmou o ganho na transição de sala. Sem dano. |
| Falha forçada e retorno | O diagnóstico removeu as lágrimas apenas na primeira visita. O agente desistiu ao atingir o limite, reconheceu o mesmo obstáculo ao voltar e saiu sem dano. |

Na primeira implementação, a chama já estava apagada e o agente ainda esperava o indicador de dano mudar. O primeiro lote também trocava o item após a primeira decisão. Os quatro resultados da tabela vêm do reteste corrigido. São casos da mesma geometria, não quatro partidas independentes. A regra não cobre toda combinação de ataque, terreno e fogo.

Execute `python tests/check_benchmark_lua.py` para conferir o comportamento sem abrir o jogo. O teste em `benchmark/test_full_run_policy.lua` verifica os comandos emitidos, a interrupção por dano, a revisita, a mudança de oferta e o isolamento da memória entre salas e andares.

## Mira treinada com observações do jogo

Veja o [treino de movimento](../docs/movimento-aprendido.md) para reproduzir os pesos, conferir os 16 combates válidos e gravar novas trajetórias. A versão treinada é experimental e requer ativação no driver.
