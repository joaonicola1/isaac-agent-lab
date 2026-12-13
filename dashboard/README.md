# Painel local de partidas

Na raiz do repositório, execute com Python 3.10 ou superior:

```powershell
python -m dashboard.server
```

Abra [Painel de partidas](http://127.0.0.1:8732/). A opção `--port` troca a porta. Por padrão, o servidor escuta apenas em IPv4 loopback, expõe resumos e serve três arquivos estáticos. Ele lê capturas locais e não envia comandos ao jogo. O navegador verifica os dados a cada três segundos.

Selecione a seed de uma tentativa para abrir a timeline auditada. Ela agrupa salas, limpezas e chefes por andar e lista aquisições e revisitas na ordem do log. Quando a captura não inclui o nome do chefe, aparece o identificador da sala. Se o auditor registrar ofertas de loja, o painel mostra preço e sala. O JSON exportado inclui a lista auditada completa, os eventos de chefe e a origem dos tempos.

## Acesso na rede local

Para abrir o painel no celular na mesma rede, indique o IPv4 privado da interface Ethernet ou Wi-Fi do PC e o CIDR que limita os clientes a essa rede. Exemplo:

```powershell
python -m dashboard.server --bind 192.168.1.3 --lan-subnet 192.168.1.0/24
```

No celular conectado à mesma rede, abra `http://192.168.1.3:8732/`. O endereço e o CIDR devem corresponder à interface do PC. HTTP na LAN compartilha capturas e gravações com todos os dispositivos permitidos nessa sub-rede. Se a página estiver inacessível, confira se o firewall aceita conexões TCP de entrada nessa porta para a sub-rede e se o roteador permite comunicação entre o Wi-Fi e a rede Ethernet.

## Desenvolvimento da interface

O frontend usa React, Tailwind CSS e componentes instalados pelo CLI oficial do [shadcn/ui](https://ui.shadcn.com/docs/installation/vite). O checkout inclui o frontend compilado para servir com Python. Para reconstruí-lo a partir das fontes com Node.js 24:

```powershell
cd dashboard/ui
npm ci
npm run build
```

O build atualiza `dashboard/index.html`, `dashboard/dashboard.css` e `dashboard/dashboard.js`. O servidor Python serve esses arquivos pelas rotas existentes. Recarregue a página depois do build. O comando que instalou os componentes foi `npx --yes shadcn@4.23.1 add button badge card input native-select tabs -y`, dentro de `dashboard/ui`.

## Imagem ao vivo

Um produtor local pode gravar JPEGs da janela do jogo, de forma atômica, em `benchmark/captures/<lote>/<id>.jpg`. A run correspondente precisa estar em andamento no manifesto. O painel só mostra imagens atualizadas nos últimos cinco segundos. Quando a fonte fica indisponível, a área de vídeo mostra o estado da prévia. A página só lê a imagem fornecida pelo produtor.

Para guardar um trecho, grave um MP4 finalizado de até 32 MiB como `benchmark/captures/<lote>/<id>.mp4`. O detalhe da partida o mostra em **Trecho gravado**. Em Windows, se a troca atômica de JPEG falhar porque um leitor está com o arquivo aberto, o produtor pode tentar novamente e pular o quadro se necessário. A data de entrega de um quadro pode ser posterior à captura original, portanto o atraso de ponta a ponta precisa ser medido no produtor.

Quando houver partidas simultâneas, `/api/runs` informa cada fonte em `videos`, identificada pelo lote e pelo ID da tentativa. O navegador consulta somente `GET /api/frame/<lote>/<id>` da partida selecionada. O endpoint anterior `GET /api/frame` continua disponível quando existe exatamente uma fonte ativa.

## Entradas

- O painel lê `benchmark/captures/<lote>/*.log` com eventos JSON `ISAAC_RUN` e `ISAAC_AUDIT`. Cada início do controlador abre uma tentativa distinta. De preferência, use um arquivo por tentativa. Ao ler um arquivo em gravação, o painel espera a quebra de linha final para processar o último evento.
- Para lotes em andamento, grave `benchmark/captures/<lote>/live.json` por substituição atômica. Use `schema_version: 1`, `updated_at` em ISO 8601 com fuso e uma lista `runs`. Cada registro aceita `id`, `log_filename` (padrão `<id>.log`), `seed`, `seed_id`, `policy`, `status`, `floor`, `stage`, `rooms`, `cleared`, `half_hearts`, `damage_half_hearts`, `elapsed_seconds`, `ending_reason` e `pair_id` opcional para pares planejados.
- Um log avulso pode ter o vizinho `<arquivo>.log.live.json` com `state: "running"` e `heartbeat_utc` em ISO 8601. Estados ativos expiram após 45 segundos sem atualização.
- O painel mostra `wall_limit` como **Tempo esgotado** e `other_ending` como **Outro final**. Ambos contam como tentativas encerradas sem vitória. A derrota de Mom (`mom`) conta como vitória. O desfecho do controlador prevalece sobre uma saída do auditor, independentemente da ordem dos dois eventos. Um aviso de execução em andamento não reabre uma tentativa encerrada.
- Um par exige exatamente dois resultados encerrados sob políticas distintas, mesma seed e mesmo lote, com `pair_id` explícito ou identificado pelo `plan.json` histórico. Nenhum par é inferido pela seed em lotes comuns.

As aquisições vêm de aumentos de inventário em `ISAAC_AUDIT item_change`. O dano é perda acumulada registrada em meios corações, que pode incluir gasto de vida. O painel mostra tempo de parede quando o manifesto o fornece. Capturas antigas usam uma estimativa de 30 ticks por segundo. O nome da pasta determina o escopo de todo o lote. Se contiver `baus-controlados`, `placa`, `correcao-exploracao` ou `detour-ab`, as tentativas ficam em **Diagnósticos**, inclusive quando aparecem apenas no manifesto ou o log ainda está sendo gravado. As métricas de partidas e os pares válidos excluem esses registros. Use uma pasta separada para cada escopo.

```powershell
python -m unittest discover -s dashboard -v
```
