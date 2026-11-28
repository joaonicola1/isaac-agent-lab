# Partida natural de Isaac

O controlador em `run_mod/` assume movimento e tiro ao começar uma partida nova de Isaac, solo, no Normal. Ele termina a tentativa na morte, na derrota da Mom em Depths II ou equivalente, ou após 5.400 atualizações seguidas sem um destes eventos: descobrir uma sala ou andar, observar um inimigo perder vida, observar a morte de um NPC ou registrar mudança na contagem de itens. Uma saída manual também encerra o registro.

O combate usa a mesma política `firelane-v1` do piloto. O controlador limita as consultas de colisão ao espaço visível. Em uma sala limpa, ele tenta alcançar pedestais gratuitos, corações úteis, chaves, bombas e moedas. Registra as portas vistas e associa as salas depois de atravessá-las. Prefere uma sala do tesouro acessível, depois uma porta comum e depois uma porta de chefe. Quando esgota as opções locais, procura um caminho pelas salas já visitadas até outra porta ainda inexplorada. Na sala de chefe limpa, procura o alçapão para descer.

A versão inicial joga com movimento e tiro convencionais. Ela deixa compras, acordos, baús, uso de bombas e itens ativos para experimentos posteriores. Salas com inimigos invulneráveis ou temporariamente escondidos, trajetos em salas grandes e entradas com obstáculos podem interromper o avanço. O limite de inatividade registra esse desfecho separadamente de uma morte.

Cada linha `ISAAC_RUN` contém um evento JSON. `room` registra a entrada e se a sala é nova. `door` identifica a porta escolhida; a entrada seguinte confirma a travessia. `pedestal` identifica a intenção de aproximação. Para confirmar a coleta, consulte as variações de inventário do observador `ISAAC_AUDIT`. O evento periódico `progress` mostra vida, recursos, modo, posição e tempo desde o último progresso. `end` registra o desfecho e a razão.

O teste `benchmark/test_run_nav.lua` roda com Lua 5.3 a partir da raiz do projeto. Ele confere a seleção de tesouro, a volta de um beco, o tratamento de portas bloqueadas e a aproximação de objetos em uma grade com obstáculos.
