# Partida natural de Isaac

O controlador em `run_mod/` assume movimento e tiro ao começar uma partida nova de Isaac, solo, no Normal. Ele termina a tentativa na morte, na derrota da Mom em Depths II ou equivalente, ou após 5.400 atualizações seguidas sem um destes eventos: descobrir uma sala ou andar, observar um inimigo perder vida, observar a morte de um NPC ou registrar mudança na contagem de itens. Uma saída manual também encerra o registro.

O combate usa a mesma política `firelane-v1` do piloto. O controlador limita as consultas de colisão ao espaço visível. Em uma sala limpa, ele tenta alcançar pedestais gratuitos, corações úteis, chaves, bombas e moedas. Registra as portas vistas e associa as salas depois de atravessá-las. Prefere uma sala do tesouro acessível, depois uma porta comum e depois uma porta de chefe. Quando esgota as opções locais, procura um caminho pelas salas já visitadas até outra porta ainda inexplorada. Na sala de chefe limpa, procura o alçapão para descer.

A versão inicial joga com movimento e tiro convencionais. Ela deixa compras, acordos, baús, uso de bombas e itens ativos para experimentos posteriores. Salas com inimigos invulneráveis ou temporariamente escondidos, trajetos em salas grandes e entradas com obstáculos podem interromper o avanço. O limite de inatividade registra esse desfecho separadamente de uma morte.

Cada linha `ISAAC_RUN` contém um evento JSON. `room` registra a entrada e se a sala é nova. `door` identifica a porta escolhida; a entrada seguinte confirma a travessia. `pedestal` identifica a intenção de aproximação. Para confirmar a coleta, consulte as variações de inventário do observador `ISAAC_AUDIT`. O evento periódico `progress` mostra vida, recursos, modo, posição e tempo desde o último progresso. `end` registra o desfecho e a razão.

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
