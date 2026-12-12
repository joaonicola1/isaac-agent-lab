# Aprender o custo de usar o D6 com observações anteriores

## Protocolo do ciclo 001

Hipótese registrada antes do teste. Em um ambiente estável, aprender com os resultados observáveis de explorações anteriores aumenta a taxa média de vitória em relação ao [planejador conservador](D6_CONSERVADOR.md), que supõe sempre 25% de neutralização e 25% de risco adicional na volta.

- Manter o mesmo simulador, as quatro famílias, os quatro regimes e as decisões permitidas. A comparação principal é contra o conservador fixo. Usar o planejador original e a coleta imediata como controles.
- Para cada regime e bloco, coletar 128 episódios de exploração por família. Rerrolar quando houver carga, reservar o primeiro pedestal quando possível e voltar quando disponível. Medir o excesso de itens neutros e de dano na volta sobre a frequência de base do simulador. Dividir o excesso pela soma das probabilidades de um resultado não neutro ou de uma volta ilesa, respectivamente. Limitar as estimativas a [0, 1]. Na ausência de evidência, usar o valor conservador.
- Congelar as duas estimativas antes da avaliação de cada bloco. O planejador só recebe a observação atual e os dois parâmetros. Nenhuma seed, resultado futuro, identificação ou taxa real do regime entra no ajuste. Cada bloco pressupõe observações do mesmo ambiente da avaliação.
- Oito blocos independentes. No bloco de índice i, usar as 128 seeds a partir de 210000 + 128i para ajuste e as 128 a partir de 220000 + 128i para teste. As quatro estratégias compartilham os sorteios de cada cenário. As mesmas seeds se repetem entre regimes para medir sensibilidade.
- Indicador principal por bloco é a diferença de vitórias em pontos percentuais, com pesos iguais para famílias e regimes. Relatar a média de oito diferenças e intervalo t aproximado de 95% entre blocos, além dos resultados por regime. Tratar como promissor se o limite inferior for positivo e nenhum regime perder mais de 1 ponto percentual contra o conservador. Registrar também rerrolagens e retornos.

O teste é sintético. Um resultado favorável justifica validar o método em condições novas. O controlador do jogo permanece inalterado.

## Resultado

O modelo calibrado venceu 8.157 vezes, contra 8.017 do conservador. Houve 180 vitórias exclusivas do calibrado e 40 exclusivas do conservador. A diferença média foi de **+0,85 ponto percentual**, com intervalo t aproximado de **+0,65 a +1,06** entre oito blocos. A diferença ficou positiva em todos os blocos. As 16.384 comparações usam 4.096 combinações de família e seed repetidas nos quatro ambientes.

| Neutralização e risco extra | Pegar sempre | Original | Conservador | Calibrado | Diferença para o conservador |
| --- | ---: | ---: | ---: | ---: | ---: |
| 0% e 0% | 1.935 | 2.168 | 2.128 | 2.168 | +40 |
| 30% e 20% | 1.935 | 2.003 | 2.048 | 2.048 | 0 |
| 60% e 40% | 1.935 | 1.835 | 1.953 | 1.979 | +26 |
| 80% e 75% | 1.935 | 1.684 | 1.888 | 1.962 | +74 |

O calibrado fez 5.458 rerrolagens e 2.420 retornos. O conservador fez 5.959 e 2.177, respectivamente. A família de troca do ativo respondeu por 73 das 140 vitórias líquidas. No segundo ambiente, o saldo zero inclui duas vitórias exclusivas de cada política.

O critério foi atendido no simulador. O ajuste conhece as frequências de base dos itens e o risco nominal de cada volta. A coleta exploratória acontece no mesmo regime do teste e usa ações que podem ter custo em uma partida. A próxima verificação deve alterar o regime entre a coleta e o teste. A política continua experimental.

## Reprodução

Na raiz desta branch, com Python 3.10 ou superior, execute os comandos abaixo. O arquivo de episódios é opcional e deve ser novo. Em cada episódio, os valores de cada política são vitória (0 ou 1), probabilidade de vitória do simulador, rerrolagens e retornos, nessa ordem.

```sh
python -m unittest discover -s strategy
python strategy/d6_observed.py --output strategy/d6_observed_results.json --episodes episodios-d6.jsonl
```

[Modelo e experimento](d6_observed.py) · [Resultados por bloco e assinaturas do código](d6_observed_results.json) · [Testes](test_d6_observed.py)
