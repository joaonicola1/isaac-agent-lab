# D6 quando o ambiente muda

## Protocolo do ciclo 002

Hipótese prévia. Os parâmetros do [ciclo 001](D6_OBSERVADO.md) podem prejudicar a decisão se o risco da volta ou a distribuição das ofertas mudar. Recalibrar por uma janela recente de 64 episódios exploratórios independentes deve recuperar vitórias sem precisar saber se ocorreu uma mudança. O custo da coleta adicional fica fora do placar.

Comparar três políticas com o mesmo planejador. A fixa usa os riscos adicionais de 25% do conservador. A congelada usa a estimativa do ciclo 001 no regime de origem. A recente usa somente a última janela de observações do regime de destino, com oito observações equivalentes de risco 25% por parâmetro para suavizar a estimativa. Para cada evento calcular o excesso observado sobre o esperado, somar 2 e dividir pela exposição disponível mais 8. Limitar a [0, 1]. Na decisão, nenhuma política recebe a seed, os riscos verdadeiros ou o identificador do regime. Os parâmetros ficam congelados antes do teste.

Usar os quatro regimes do ciclo 001 em todas as 16 combinações de origem e destino. Oito blocos independentes com quatro famílias. No bloco i, reservar 128 seeds por família para treino em 230000 + 128i, 16 para coleta recente em 240000 + 16i e 64 para teste em 250000 + 64i. Os sorteios se repetem entre políticas e condições. Reutilizar o resultado de políticas independentes da origem no mesmo destino. As 12 mudanças têm pesos iguais no indicador primário. Publicar também as quatro condições estáveis e os resultados da congelada contra a fixa.

Critério para avançar na simulação. O limite inferior do intervalo t aproximado de 95% entre as oito diferenças médias por bloco da recente contra a congelada nas mudanças deve superar zero. A recente também deve pelo menos empatar em média com a fixa nas mudanças e perder no máximo 1 ponto percentual em média para a congelada nos ambientes estáveis. Relatar o pior caso mesmo se o critério passar. Sem promoção para o motor.
