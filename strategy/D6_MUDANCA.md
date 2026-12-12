# D6 quando o ambiente muda

## Protocolo do ciclo 002

Hipótese prévia. Os parâmetros do [ciclo 001](D6_OBSERVADO.md) podem prejudicar a decisão se o risco da volta ou a distribuição das ofertas mudar. Recalibrar por uma janela recente de 64 episódios exploratórios independentes deve recuperar vitórias sem precisar saber se ocorreu uma mudança. O custo da coleta adicional fica fora do placar.

Comparar três políticas com o mesmo planejador. A fixa usa os riscos adicionais de 25% do conservador. A congelada usa a estimativa do ciclo 001 no regime de origem. A recente usa somente a última janela de observações do regime de destino, com oito observações equivalentes de risco 25% por parâmetro para suavizar a estimativa. Para cada evento calcular o excesso observado sobre o esperado, somar 2 e dividir pela exposição disponível mais 8. Limitar a [0, 1]. Na decisão, nenhuma política recebe a seed, os riscos verdadeiros ou o identificador do regime. Os parâmetros ficam congelados antes do teste.

Usar os quatro regimes do ciclo 001 em todas as 16 combinações de origem e destino. Oito blocos independentes com quatro famílias. No bloco i, reservar 128 seeds por família para treino em 230000 + 128i, 16 para coleta recente em 240000 + 16i e 64 para teste em 250000 + 64i. Os sorteios se repetem entre políticas e condições. Reutilizar o resultado de políticas independentes da origem no mesmo destino. As 12 mudanças têm pesos iguais no indicador primário. Publicar também as quatro condições estáveis e os resultados da congelada contra a fixa.

Critério para avançar na simulação. O limite inferior do intervalo t aproximado de 95% entre as oito diferenças médias por bloco da recente contra a congelada nas mudanças deve superar zero. A recente também deve pelo menos empatar em média com a fixa nas mudanças e perder no máximo 1 ponto percentual em média para a congelada nos ambientes estáveis. Relatar o pior caso mesmo se o critério passar. Sem promoção para o motor.

## Resultado

Quando o ambiente mudou, o planejamento com taxas congeladas perdeu **0,79 ponto percentual** para o conservador fixo. Com a janela recente, o agente recuperou **1,71 ponto** frente ao congelado e ganhou **0,93 ponto** frente ao fixo. A tabela mostra o saldo de vitórias da janela recente contra a congelada, com 2.048 pares em cada célula. A linha identifica a origem do treino e a coluna, o ambiente de avaliação. Cada rótulo indica as probabilidades adicionais de neutralização e dano na volta.

| Origem / destino | 0% e 0% | 30% e 20% | 60% e 40% | 80% e 75% |
| --- | ---: | ---: | ---: | ---: |
| 0% e 0% | 0 | +21 | +69 | +135 |
| 30% e 20% | +14 | −1 | +20 | +41 |
| 60% e 40% | +48 | +2 | +2 | +3 |
| 80% e 75% | +60 | +6 | +2 | 0 |

Nas 12 mudanças, houve 521 vitórias exclusivas da recente e 100 da congelada. O intervalo aproximado de 95% da diferença média entre blocos foi de +1,40 a +2,03 pontos. Nas quatro condições estáveis houve nove vitórias exclusivas da recente e oito da congelada, diferença de +0,01 ponto com intervalo de −0,08 a +0,10. A pior célula perdeu uma vitória no ambiente estável de 30% e 20%. Não há evidência de ganho consistente em condições estáveis.

O teste atende ao critério prévio. A vantagem depende de observar 64 explorações recentes no ambiente de destino antes de avaliar. Não há detecção automática da mudança e as explorações não entram na contagem de vitórias. As 32.768 comparações reutilizam 2.048 combinações de família e seed. O modelo recente e o fixo independem da origem e cada um foi executado uma vez por combinação e destino. O estudo não mede vitórias em partidas reais.

## Reprodução

Na raiz da branch, com Python 3.10 ou superior, use caminhos de saída novos. O [resumo](d6_shift_summary.json) conserva os campos hashes, regimes e summary do relatório completo. O JSONL opcional contém bloco, destino, política, família, seed, vitória, chance de vitória, rerrolagens e retornos, nessa ordem. O índice dos regimes segue a ordem da tabela, começando em zero.

```sh
python -m unittest discover -s strategy
python strategy/d6_shift.py --output resultado-mudanca.json --episodes episodios-mudanca.jsonl
```

[Implementação](d6_shift.py) · [Testes](test_d6_shift.py)
