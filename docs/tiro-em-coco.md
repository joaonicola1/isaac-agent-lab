# Abrir uma linha de tiro bloqueada por cocô comum

No replay `BBND 6ML0` do lote `2026-11-28-saida-tesouro-v6`, o quadro por volta de 35,5 s mostra inimigos entre cocôs na sala 111, variante 56. O registro do motor situa a entrada no tick 1912 e a limpeza no 2845, cerca de 31,1 s. A captura histórica não registra a vida dos cocôs por tick, portanto o tempo gasto com cada obstrução permanece desconhecido.

Para habilitar a variante na próxima comparação, gerar um pacote em um diretório novo:

```powershell
python benchmark/package_run.py --policy driver --break-poop --output ..\piloto-coco
```

O parâmetro também funciona com `--policy v2` e `--policy v3`. A referência para o A/B é o mesmo pacote criado com a opção omitida. O controlador conserva o identificador da política de movimento e acrescenta `obstacle_policy=visible-plain-poop-v1` aos eventos da variante.

Quando Isaac já tem um tiro válido em um inimigo, ele usa esse tiro. Se houver ameaça imediata, a esquiva continua com prioridade. Para um inimigo sem linha livre, o controlador usa a posição do primeiro impacto do raio cardinal e verifica o tipo, a variante, a colisão e a visibilidade da célula. Se o impacto for em um cocô comum intacto ou parcialmente quebrado, o controlador pode se alinhar pela rota de combate existente e atirar pelos controles normais. A checagem exige um inimigo visível dentro do alcance calculado e distância de pelo menos 64 unidades dos inimigos para parar e disparar. Cada mudança de alvo de obstáculo gera um evento `poop_aim` com a célula e a direção. O evento comprova a decisão de atirar; confirmar o momento da destruição exige observar a mudança do obstáculo. [API de linha de tiro do motor](https://wofsauge.github.io/IsaacDocs/rep/Room.html#checkline)

Os testes Lua abrangem a aproximação fora de eixo a um inimigo cercado, a borda da célula ao atirar à esquerda, a troca para tiro direto após a abertura e a prioridade da esquiva. Também cobrem cocô especial, cocô invisível e rocha à frente do alvo. Esta variante foi validada offline. No próximo teste real, comparar tempo para limpar a sala, vida perdida e sequência de eventos de mira com a mesma política de movimento.
