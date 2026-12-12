# Aprender o custo de usar o D6 com observações anteriores

## Protocolo do ciclo 001

Hipótese registrada antes do teste. Em um ambiente estável, aprender com os resultados observáveis de explorações anteriores aumenta a taxa média de vitória em relação ao [planejador conservador](D6_CONSERVADOR.md), que supõe sempre 25% de neutralização e 25% de risco adicional na volta.

- Manter o mesmo simulador, as quatro famílias, os quatro regimes e as decisões permitidas. A comparação principal é contra o conservador fixo. Usar o planejador original e a coleta imediata como controles.
- Para cada regime e bloco, coletar 128 episódios de exploração por família. Rerrolar quando houver carga, reservar o primeiro pedestal quando possível e voltar quando disponível. Medir o excesso de itens neutros e de dano na volta sobre a frequência de base do simulador. Dividir o excesso pela soma das probabilidades de um resultado não neutro ou de uma volta ilesa, respectivamente. Limitar as estimativas a [0, 1]. Na ausência de evidência, usar o valor conservador.
- Congelar as duas estimativas antes da avaliação de cada bloco. O planejador só recebe a observação atual e os dois parâmetros. Nenhuma seed, resultado futuro, identificação ou taxa real do regime entra no ajuste. Cada bloco pressupõe observações do mesmo ambiente da avaliação.
- Oito blocos independentes. No bloco de índice i, usar as 128 seeds a partir de 210000 + 128i para ajuste e as 128 a partir de 220000 + 128i para teste. As quatro estratégias compartilham os sorteios de cada cenário. As mesmas seeds se repetem entre regimes para medir sensibilidade.
- Indicador principal por bloco é a diferença de vitórias em pontos percentuais, com pesos iguais para famílias e regimes. Relatar a média de oito diferenças e intervalo t aproximado de 95% entre blocos, além dos resultados por regime. Tratar como promissor se o limite inferior for positivo e nenhum regime perder mais de 1 ponto percentual contra o conservador. Registrar também rerrolagens e retornos.

O teste é sintético. Um resultado favorável justifica validar o método em condições novas. O controlador do jogo permanece inalterado.
