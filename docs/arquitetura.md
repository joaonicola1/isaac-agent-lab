[← Isaac Agent Lab](../README.md)

# Da decisão ao resultado

O mod usa a API Lua do jogo e escolhe movimento e tiro. As ferramentas Python analisam os registros depois da execução. A demonstração lê uma cópia filtrada de dois experimentos.

```mermaid
flowchart LR
    G[Repentance+] -->|Sala visível| C[Controlador Lua]
    C -->|Movimento e tiro| G
    G --> A[Observadores Lua]
    C --> L[log.txt]
    A --> L
    L --> P[Análise Python]
    P --> R[Comparação de partidas]
    P --> D[Dados filtrados]
    D --> H[Demo offline]
```

## Qual registro usar

| Prefixo | Quem escreve | Quem lê | Unidade de análise |
| --- | --- | --- | --- |
| `ISAAC_AGENT` | [Telemetria](../mod/isaac_agent_telemetry/main.lua) | [replay.py](../replay.py) | Observação, combate, vida perdida e desfecho |
| `ISAAC_BENCH` | [Piloto de sala](../benchmark/room_mod/main.lua) | [room_rate.py](../benchmark/room_rate.py) | Ciclo de combate e reinício |
| `ISAAC_RUN` | [Controlador de partida](../benchmark/run_mod/main.lua) | [run_audit.py](../benchmark/run_audit.py) | Intenção de coleta, travessia e desfecho |
| `ISAAC_AUDIT` | [Auditor](../benchmark/run_audit_mod/main.lua) | [run_audit.py](../benchmark/run_audit.py) | Visitas, mudanças no inventário e recursos |

Para auditar uma partida, use um arquivo com uma única tentativa desde o início. Em lote, o observador pode copiar o `run_id` do controlador quando a seed coincide. O [auditor](../benchmark/NATURAL_RUN.md#integridade-dos-registros-por-tentativa) confere os identificadores disponíveis e a ordem dos eventos. Capturas antigas sem identificador comum continuam exigindo cuidado ao separar sessões. Para exportar o CSV do comparador, ative também a telemetria. O replay precisa de eventos `ISAAC_AGENT`.

## O que cada política sabe

- **Combate.** A política procura uma posição acessível com alvo ao alcance e tiro livre. A partida usa [run_firelane.lua](../benchmark/run_mod/run_firelane.lua). O teste com quatro Horfs exercita [firelane.lua](../benchmark/room_mod/firelane.lua).
- **Navegação.** O [mapa do andar](../benchmark/run_mod/run_nav.lua) guarda ligações depois da travessia. A prioridade local favorece tesouro, portas comuns e depois chefe. A V7 experimental permite verificar de novo uma saída visível marcada como bloqueada. A V8 também guarda uma volta à sala depois de explorar as outras rotas.
- **Replay.** A opção `--actions` aplica [regras em Python](../rules.py) às observações gravadas. Essas ações são sugestões recalculadas. As trajetórias da demo vêm das posições registradas no motor.
- **Aprendizado.** A [regressão logística](../train_offline.py) aprende um rótulo calculado para um projétil sintético de cada vez. O [painel de generalização](../training/generalization_summary.md) varia a velocidade e o limiar do rótulo. Acurácia nessa tarefa e taxa de vitória no jogo medem coisas diferentes.

## Critério de vitória

O controlador encerra a tentativa ao derrotar Mom em Depths II ou variante elegível. A meta futura de alcançar o Coração exige ampliar o encerramento e a avaliação. O [comparador](../evaluation/compare.py) prioriza vitórias e, em empate, compara a mediana da diferença de placar nas vitórias comuns. O [protocolo](reproducao.md#protocolo-de-comparação) descreve o cálculo próprio do laboratório.
