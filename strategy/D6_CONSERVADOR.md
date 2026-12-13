# Um planejador D6 que desconta o valor da volta

O candidato conservador assume que 25% das rerrolagens darão uma oferta neutra adicional e que 25% das voltas ilesas custarão meio coração. Essas taxas são fixas. A decisão continua a considerar item, build, vida, carga e oportunidade de recarga. A avaliação colocou a mesma política em quatro ambientes sem revelar suas taxas reais.

| Taxas reais de neutralização e risco extra | Pegar sempre | Planejador original | Conservador | Conservador menos original |
| --- | ---: | ---: | ---: | ---: |
| 0% e 0% | 990 | 1.102 | 1.079 | −1,12 pp |
| 30% e 20% | 990 | 1.027 | 1.043 | +0,78 pp |
| 60% e 40% | 990 | 957 | 1.008 | +2,49 pp |
| 80% e 75% | 990 | 870 | 968 | +4,79 pp |

Cada linha representa 2.048 pares. No controle, o candidato voltou 253 vezes e o original voltou 834. A cautela custou 23 vitórias, com intervalo pareado aproximado de −1,75 a −0,50 pontos percentuais. Quando as taxas reais chegaram a 60% e 40%, o candidato ganhou 51 episódios a mais que o original, com intervalo de +1,69 a +3,29 pontos, e ficou 18 vitórias à frente de pegar sempre. Na condição mais severa, recuperou 98 vitórias frente ao original, mas ficou 22 atrás de pegar sempre.

O candidato atende à hipótese de reduzir a perda quando o primeiro modelo subestima os custos. Nos cenários originais, a política anterior venceu mais. A escolha para partidas reais depende de medir com que frequência o D6 produz um item útil para a build e quanto custa revisitar pedestais no motor.

### Critério e reprodução

A [sensibilidade anterior](D6_SENSIBILIDADE.md) motivou o candidato. Antes de executar a avaliação final, foram fixados os 25% como ponto médio do intervalo moderado de 0% a 50%, os quatro regimes e as seeds. O desenvolvimento usou 160.000–160.015 por família. O teste usou 180.000–180.511 por família, sem interseção com os lotes anteriores. Não houve seleção entre vários valores nem treinamento. O controle repete o ambiente original com seeds novas. Os três ambientes alterados usam combinações que não participaram da grade de sensibilidade anterior.

O planejador original, o conservador e pegar sempre compartilham o estado, os sorteios de itens, os retornos e o sorteio do chefe em cada par. Os intervalos individuais usam a diferença pareada por seed, estratificada pelas quatro famílias, sem correção por múltiplas comparações. O [relatório completo](d6_conservative_results.json) inclui pares discordantes, resultados por família e os custos de comportamento.

```powershell
python -m unittest discover -s strategy -p "test*.py"
python strategy/d6_conservative.py --output strategy/d6_conservative_results.json
```
