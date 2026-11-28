# Isaac Agent Lab

Laboratório de agentes para **The Binding of Isaac: Repentance+**. O controlador Lua joga no motor e registra decisões, combates e coletas. O replay Python reconstrói as tentativas e calcula métricas. Um experimento offline avalia a classificação binária de ameaça a partir de estados sorteados de um projétil.

| Experimento | Resultado |
| --- | --- |
| Quatro Horfs no Basement I | **0/12 → 12/12 limpezas** após introduzir o reposicionamento para obter uma linha de tiro, na mesma sala e seed. |
| Primeira partida natural | **Morte contra Dingle no Basement I**. O agente recolheu Strange Attractor, 3 moedas e 2 chaves. |
| Classificação sintética | **86,23% de acurácia** na validação de 3.000 exemplos. A classe majoritária do treino obteve 59,00% nesses mesmos exemplos. |

```mermaid
flowchart LR
    A["Jogo e controlador Lua"] --> B["Telemetria"]
    B --> C["Replay e auditoria"]
    D["Estados sorteados de um projétil"] --> E["Regressão logística"]
    E --> F["Validação offline"]
```

## Experimente o replay

Com Python 3.10 ou superior, execute na raiz do projeto:

```powershell
python replay.py examples/synthetic.log --actions
```

O exemplo contém duas tentativas e três decisões calculadas pela regra determinística. Os desfechos do cenário foram definidos na captura.

- [Resultados e condições dos experimentos](docs/experimentos.md)
- [Reprodução local, testes e avaliação](docs/reproducao.md)
- [Fluxo de contribuição](CONTRIBUTING.md)
