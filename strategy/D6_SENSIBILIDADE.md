# Quando o ganho do D6 desaparece

No teste de sensibilidade, o planejador original venceu 1.066 dos 2.048 episódios sem alteração das regras. Pegar sempre venceu 947. Quando metade das rerrolagens recebeu uma oferta neutra extra e metade dos retornos que seriam ilesos passou a causar dano, o planejador caiu para 902 vitórias. Nesse cenário houve 46 vitórias exclusivas do planejador e 91 da coleta imediata.

Cada célula da tabela mostra a diferença de taxa de vitória do planejador congelado em relação a pegar sempre, em pontos percentuais.

| Chance extra de oferta neutra | Sem risco extra na volta | 50% de risco extra | 90% de risco extra |
| --- | ---: | ---: | ---: |
| 0% | +5,81 | +1,81 | −1,22 |
| 50% | +2,15 | −2,20 | −4,83 |
| 90% | −0,83 | −5,08 | −7,47 |

Separadamente, cada mudança de 50% preservou parte do ganho. Juntas, inverteram a vantagem. Para o caso combinado de 50%, o intervalo aproximado da diferença foi de −3,31 a −1,09 pontos. A família de troca do D6 por outro ativo concentrou 41 das 45 vitórias líquidas perdidas. Só com risco de retorno a 90%, o intervalo foi de −2,46 a +0,01, deixando o sinal dessa célula incerto.

Um comparativo diagnóstico forneceu ao planejador apenas as taxas reais de cada cenário. Com ambas em 90%, a política original retornou 879 vezes e venceu 794 episódios. Conhecendo as taxas, o planejador fez zero retornos e venceu 955, oito a mais que pegar sempre. A qualidade da estimativa de custo de retorno merece ser medida antes de levar essa regra ao jogo.

### Protocolo

A avaliação preserva o [D6 originalmente selecionado](D6.md). O planejador congelado recebe a mesma observação pública e continua projetando resultados com as probabilidades do desenvolvimento. Os dois fatores são aplicados somente ao resolver a ação no mundo. A neutralização substitui o item sorteado por um item sem ganho. O risco adicional transforma um retorno ileso em perda de meio coração, até o máximo de um meio coração por retorno. A oferta inicial e o segundo pedestal mantêm suas distribuições originais.

Foram pré-fixadas as taxas de 0%, 50% e 90% para os dois fatores e as seeds 140.000–140.511 nas quatro famílias. As nove células compartilham os mesmos 2.048 pares e os mesmos sorteios por evento. Cada rerrolagem e retorno tem um sorteio adicional independente por evento, usado com limiares crescentes entre os níveis de estresse. A regra pegar sempre nunca dispara esses eventos. O diagnóstico informado conhece a distribuição de cada ação e continua sem acesso aos próximos sorteios.

O [resultado completo](d6_sensitivity_results.json) registra pares discordantes, número de retornos e rerrolagens, diferenças por família e chances esperadas antes do sorteio final do chefe. Os intervalos são normais aproximados de 95% para diferenças pareadas, com as quatro famílias ponderadas igualmente. São intervalos individuais por célula, sem correção para as nove comparações. As taxas de estresse são hipóteses do simulador e não estimativas do Isaac real.

Reproduza com Python 3.10 ou posterior a partir da raiz do repositório.

```powershell
python -m unittest discover -s strategy -p "test*.py"
python strategy/d6_sensitivity.py --output strategy/d6_sensitivity_results.json
```

A [avaliação do candidato conservador](D6_CONSERVADOR.md) mede em outro lote quanto se perde no ambiente original e quanto se recupera quando as premissas são otimistas.
