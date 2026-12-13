# Reprodução local

## Replay, classificação e testes

Execute na raiz do repositório com Python 3.10 ou superior. O replay e os testes Python usam a biblioteca padrão.

```powershell
python replay.py examples/synthetic.log --actions
python train_offline.py
python -m training.evaluate_batches
python -m unittest discover -s tests -v
python -m unittest discover -s evaluation -v
python -m unittest discover -s benchmark -v
```

O treino grava o modelo v1 em `training/best_model.json`. A avaliação lê esse arquivo e atualiza o [painel por cenário](../training/generalization_summary.md). Para testar o código Lua e seus callbacks com o runtime Lua 5.3 usado na CI:

```powershell
python -m venv .venv
.\.venv\Scripts\python -m pip install lupa==2.8
.\.venv\Scripts\python tests/check_lua.py
.\.venv\Scripts\python tests/check_benchmark_lua.py
```

O primeiro comando de teste compara os eventos emitidos pelo mod com a captura de exemplo e verifica seis desfechos. O segundo executa as asserções de linha de tiro, navegação, baús e auditoria. Com o jogo instalado, `tests/check_lua.py --json-lua` também aceita o caminho para `resources/scripts/json.lua`.

## Captura no jogo

1. Localize a instalação com `python probe_steam.py`. Use `--steam-root` para indicar outra raiz Steam. O argumento `--log` permite consultar a versão registrada em um log local.
2. Com o jogo fechado, copie a pasta [isaac_agent_telemetry](../mod/isaac_agent_telemetry/main.lua) para `mods` e ative **Isaac Agent Telemetry** no menu. Abra uma partida nova de Isaac solo no Normal.
3. Para medir uma sala, instale também o [mod de piloto](../benchmark/room_mod/main.lua) em uma pasta própria dentro de `mods`. No Basement I, use `isaacpilot legacy 1` para o piloto, `isaacpilot legacy 73 2` para a comparação original e `isaacpilot 73` em uma sessão nova para a política de linha de tiro. Para repetir a comparação, use a seed de desenvolvimento `16YT Q0HZ`.
4. Para uma [partida natural](../benchmark/NATURAL_RUN.md), instale o controlador natural e o [observador independente](../benchmark/run_audit_mod/main.lua). No ensaio de baús, use a versão [run_mod_v2](../benchmark/CHEST_LOOT.md) como controlador único. Comece uma nova partida com os mods ativos.
5. Ao encerrar, copie o `log.txt` antes de abrir novamente o jogo. Em Windows, consulte a pasta `My Games\Binding of Isaac Repentance+` nos Documentos do usuário. Em Repentance, ajuste o nome da pasta.

O leitor usa o marcador `ISAAC_AGENT` seguido de JSON. Uma captura íntegra de sala limpa contém `start → room → combat → clear` e um `end` por tentativa. Um fim de arquivo sem evento terminal fica como `incomplete`. O evento `obs` confere posições e velocidades da sala na primeira atualização e a cada três ticks. `hp_loss` mede o decréscimo observado de meios corações vermelhos e de alma, incluindo gastos de vida.

Passe o caminho da sua captura para a ferramenta correspondente:

```powershell
python replay.py $captura --actions
python replay.py $captura --wall-seconds $duracao
python benchmark/room_rate.py $logPiloto
python benchmark/room_pressure.py $logAnterior $logNovo
python benchmark/run_audit.py $logPartida
```

Em uma janela de telemetria sem piloto, a taxa é `3.600 × combates iniciados ÷ segundos de parede`. Cronometre de ponta a ponta, incluindo pausas, cargas e reinícios. O piloto tem marcadores próprios de tentativa e usa o primeiro início até o próximo início após o último ciclo completo.

## Comparação do classificador de projéteis

No piloto de sala, use `isaacpilot ab 73 76` no Basement I com Isaac no Normal e a seed de desenvolvimento `16YT Q0HZ`. O comando executa seis tentativas por política e por sala, na mesma sessão, com limite de 900 ticks por tentativa. A ordem é regra/modelo na primeira sala e modelo/regra na segunda. Cada bloco emite um sétimo início para fechar a janela de tempo.

O classificador usa os pesos selecionados no décimo lote da avaliação sintética noturna. Ele pode descartar uma ameaça apontada pela geometria quando faltam mais de três ticks para o ponto de maior aproximação. O cálculo da direção da esquiva continua sendo o de `firelane-v1`. O piloto divide as componentes relativas de posição por 48 e as de velocidade por 8, limitadas a −1 e 1. As escalas são hipóteses da integração ao jogo.

Os eventos `ISAAC_BENCH` incluem a identificação da política e do bloco (`condition`). Use `python benchmark/room_rate.py $logPiloto --ab` para auditar a captura. O resumo compara vida inicial, perda em meios corações, desfechos e tempo. `model_queries` conta as chamadas do classificador e `model_rejections` conta quantas retornaram negativo. O mesmo projétil pode gerar consultas e vetos em vários ticks. Capturas anteriores à inclusão do contador indicam consultas como `null`.

## Comparação da busca de esquiva

No piloto de sala, execute `isaacpilot searchab ROOM1 ROOM2`. Com a mesma seed na sessão, o piloto mede seis tentativas por versão em cada sala, alternando qual versão joga primeiro. Fixe a composição do cenário antes do teste, registre os inimigos adicionados quando houver preparação controlada e compare a vida inicial.

A busca mantém a mira e a regra de referência de `firelane-v1`. Quando prevê que esse movimento passa perto de um projétil, compara ficar parado e mover-se nas quatro direções num horizonte de nove ticks. Ela projeta a posição e a velocidade de Isaac, verifica obstáculos e mede a menor folga ao longo dos segmentos de movimento. O modelo de movimento supõe retenção de 0,72 da velocidade por tick e velocidade-alvo de cinco vezes `MoveSpeed`. Essas constantes são hipóteses do piloto. O planejador recalcula a cada tick e prefere o movimento da referência quando não encontra melhora suficiente.

Use `python benchmark/room_rate.py $logPiloto --search-ab` para resumir os quatro blocos. `motion_overrides` conta os ticks em que a busca aplicou um movimento diferente da regra, incluindo ficar parado. O total de intervenções mostra quanto o experimento realmente expôs cada versão a decisões diferentes.

Em capturas com `aim_trace`, use `python benchmark/room_rate.py $logPiloto --aim-ab`. O rastreio registra uma perda quando havia linha de tiro no tick anterior e a linha desaparece em uma transição com esquiva no tick anterior ou atual. A linha exige alvo em alcance e trajetória livre. A relação é temporal, pois o inimigo também pode se mover ou morrer. O resumo distingue tempo até recuperar a linha e tempo até o próximo callback de dano de lágrima do Isaac. Uma lágrima que já estava em voo pode acertar antes de a linha voltar, e episódios sobrepostos podem apontar para o mesmo acerto.

As medianas são descritivas e usam apenas episódios com o evento observado. As contagens de episódios encerrados sem recuperar a linha ou sem observar novo acerto aparecem separadamente. Para converter ticks lógicos em segundos nominais, divida por 30.

Para comparar a busca anterior com a versão que prioriza manter a mira, execute `isaacpilot aimbiasab 74 75` com o mesmo cenário e audite com `python benchmark/room_rate.py $logPiloto --aim-bias-ab`. A variante só considera a mira quando há uma linha aberta e motivo para esquiva. Exige trajeto livre, folga de projéteis acima da margem e ausência de contato projetado com inimigos. Entre os movimentos elegíveis, prioriza a sequência inicial mais longa com linha de tiro e depois a quantidade de ticks com linha. Em empate com a escolha da V1, ou se não houver alternativa segura que preserve a linha, fica com a V1. `aim_overrides` conta os ticks em que essa preferência mudou a ação escolhida pela V1 no mesmo estado.

Para investigar dano, `isaacpilot aimdiag 75` registra seis tentativas da V2 e grava cada mudança em `ISAAC_AIM_DIAG`, com ações, margens previstas e ameaças visíveis. O mesmo marcador registra a tentativa de dano, com a fonte informada pelo motor, e o débito de vida. Parear ambos pelo intervalo lógico evita tratar um callback cancelado como dano real.

O comando `isaacpilot contactab 74 75` compara a V2 com a V3 e registra tentativas de dano e débitos de vida nos dois braços. `python benchmark/room_rate.py $logPiloto --contact-ab` resume dano, impactos e limpezas. `contact_overrides` conta as decisões em que a camada de contato muda o movimento da V2.

## Protocolo de comparação

O comparador espera 100 seeds por padrão, uma tentativa por seed e por agente. Use Isaac solo, Normal e as mesmas condições. A vitória exige a morte de Mom em Depths II ou variante elegível, incluindo XL. O placar de vitória é `10.000 − 100 × meios corações perdidos − piso(ticks / 30)`. A classificação compara vitórias primeiro. Em empate, compara a mediana da diferença de placar nas seeds que ambos venceram. Quem conduz o experimento deve reservar as seeds antes do treino e manter o manifesto separado. O comparador verifica se os dois CSVs têm o mesmo conjunto de seeds e a contagem esperada. Ele não verifica se as seeds são inéditas, se o jogo gerou as mesmas condições ou se a pontuação veio do replay.

Para verificar a interface com as duas seeds fictícias, exporte um CSV novo e compare-o consigo mesmo. O resultado esperado é empate e uma vitória comum.

```powershell
python replay.py examples/synthetic.log --csv exemplo.csv
python evaluation/compare.py exemplo.csv exemplo.csv --seeds 2
```
