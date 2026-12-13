![Isaac Agent Lab · Isaac diante de um mapa rabiscado com uma chave e o D6](docs/assets/capa.png)

# Isaac Agent Lab

**Como ensinar um agente a jogar Isaac da melhor forma possível, mesmo em uma partida que ele nunca viu?** A ambição do Isaac Agent Lab é construir um modelo que domine *The Binding of Isaac: Repentance+* da primeira sala ao Coração da Mãe.

Imagine gastar a última bomba para alcançar uma chave. A decisão muda se o agente lembra de uma sala do tesouro trancada, se já tem outra chave ou se precisa guardar a bomba para abrir uma passagem. Queremos que ele avalie essas consequências enquanto explora o andar, escolhe itens e desvia de projéteis.

Hoje, o agente joga localmente com regras em Lua. Python permite testar estratégias e treinar modelos para partes do problema. A demonstração mostra o primeiro salto em combate, de **0 para 12 limpezas em 12 tentativas** na sala dos quatro Horfs.

[Experimentar offline](#experimente-em-um-minuto) · [Instalar](#instalação) · [Arquitetura](docs/arquitetura.md) · [Resultados](#resultados) · [Privacidade](docs/privacidade.md) · [Testes](#testes) · [Contribuir](CONTRIBUTING.md)

## Experimente em um minuto

Baixe o [**index.html**](index.html) pelo botão **Download raw file** do GitHub e abra o arquivo no navegador. A demonstração funciona offline, sem instalar o jogo, Python ou um servidor.

1. Selecione **01**. Na primeira estratégia, o agente avança pelo centro e para. Na segunda, ele muda de direção para alinhar o tiro.
2. Arraste a barra para ver onde estavam o agente, os inimigos e os projéteis. Cada ponto vem de uma observação do jogo.
3. Selecione **08** e avance até a amostra **185** para ver como o agente se posicionou em relação ao último inimigo na estratégia de linha de tiro. Clique em **Ver trajeto inteiro** para comparar os tempos finais.

<table>
<tr><th width="50%">Antes · Mira e esquiva</th><th width="50%">Depois · Busca de linha de tiro</th></tr>
<tr>
<td valign="top"><img src="docs/assets/anterior.png" alt="Tentativa 1 da regra anterior. O agente para entre quatro inimigos e atinge o limite de tempo."></td>
<td valign="top"><img src="docs/assets/linha.png" alt="Tentativa 1 com reposicionamento. O agente percorre os dois eixos e limpa a sala em 13,003 segundos."></td>
</tr>
</table>

## O que mudou na sala dos quatro Horfs

Na sala `d.73` do Basement I, 12 células de rocha limitavam o movimento. A regra anterior podia escolher uma direção de tiro sem conseguir atingir o alvo. Em **90,7% das amostras**, o personagem estava quase imóvel.

A [nova regra em Lua](benchmark/room_mod/firelane.lua) verifica alcance, alinhamento e obstáculos. Se o disparo não chega ao alvo, procura uma posição acessível na horizontal ou na vertical. O [teste de regressão](benchmark/test_firelane.lua) coloca uma rocha entre o jogador e o inimigo e verifica se o agente consegue contorná-la e voltar a mirar.

| Medida em 12 tentativas por estratégia | Regra anterior | Linha de tiro |
| --- | ---: | ---: |
| Salas limpas | 0 | 12 |
| Tentativas que atingiram o limite de tempo | 12 | 0 |
| Tempo mediano por ciclo, com reinício | 30,517 s | 12,791 s |
| Amostras com velocidade abaixo de 0,1 unidade por atualização | 3.264 de 3.600 | 747 de 1.549 |

Os lotes históricos usaram a mesma sala e a seed `16YT Q0HZ`. A aleatoriedade avançou entre tentativas. O resultado vale para esse cenário. Os [dados dos 24 combates](examples/horfs/) permitem conferir a comparação.

## Como funciona

| Etapa | O que o código faz |
| --- | --- |
| [Combate](benchmark/room_mod/) | Avalia inimigos visíveis, projéteis e colisões para decidir a direção de movimento e tiro. |
| [Exploração](benchmark/run_mod/) | Registra ligações entre salas do andar, tenta coletar itens gratuitos e procura uma saída. |
| [Auditoria](benchmark/run_audit_mod/) | Acompanha inventário e recursos. Tocar em um pedestal e adquirir o item são eventos distintos. |
| [Avaliação](evaluation/compare.py) | Compara vitórias nas mesmas seeds e usa o placar das vitórias comuns para desempatar. |

O controlador principal usa regras. O [treino de um classificador de projéteis](train_offline.py) é um experimento separado. Veja [como os módulos trocam dados](docs/arquitetura.md).

## Como medir uma partida melhor

A prioridade é **vencer mais em seeds inéditas**, sem saber o que há atrás da próxima porta. Em caso de empate, comparamos o placar nas partidas que os dois agentes venceram. Cada meio coração perdido custa 100 pontos e cada segundo de jogo custa um ponto. Uma rota dez minutos mais longa ainda pode vencer se aumentar a taxa de vitórias.

O [protocolo atual](docs/reproducao.md#protocolo-de-comparação) considera a derrota de **Mom** uma vitória. Para avaliar o objetivo final, o controlador e o observador precisarão acompanhar a partida até o **Coração da Mãe**. Uma boa sequência de vitórias mede progresso, sem provar que toda decisão foi ótima.

## Resultados

| Pergunta | Evidência | Onde conferir |
| --- | --- | --- |
| Até onde o agente avançou em uma partida? | Em uma das três partidas do lote piloto, chegou a **Catacombs II**, limpou 28 de 43 salas visitadas e morreu na sala de Bumbino. As outras duas terminaram no Basement I. | [Lote piloto · PR #10](https://github.com/joaonicola1/isaac-agent-lab/blob/51d76401c87662da615ba08b201fadda0e467caa/docs/experimentos.md#lote-piloto-de-runs-completas) |
| A esquiva reduziu o dano? | A V3 perdeu 2 corações e a V2 perdeu 4 no total. Ambas limparam 18 de 18 tentativas em duas salas e três seeds. | [Esquiva de contato · PR #6](https://github.com/joaonicola1/isaac-agent-lab/pull/6) |
| O classificador mudou as decisões? | Acertou 86,23% de 3.000 exemplos sintéticos. No teste com contador no jogo, recebeu 156 consultas e vetou **zero** esquivas. | [Treino](docs/experimentos.md#classificação-sintética) · [Teste no jogo · PR #2](https://github.com/joaonicola1/isaac-agent-lab/pull/2) |
| Acertar primeiro basta? | Em um desvio curto, o primeiro acerto caiu de 35 para 14 atualizações, mas a mediana para limpar a sala subiu de 87 para 132. Foram três tentativas por versão nesse cenário. | [Obstáculos · PR #15](https://github.com/joaonicola1/isaac-agent-lab/pull/15) |
| O agente encontra o chefe depois de um desvio? | Em 24 cenários simulados, a V8 voltou à porta bloqueada e chegou ao chefe 24 vezes. A V7 chegou zero vezes. A V8 fez três revisitas a mais por cenário, em média. | [Teste de navegação](benchmark/NATURAL_RUN.md#volta-depois-de-explorar-outro-caminho) |
| Quando vale a pena guardar o D6? | No simulador, atualizar as estimativas de risco com observações recentes melhorou a taxa de vitória em 1,71 ponto percentual em relação às estimativas congeladas quando o ambiente mudou. | [Experimento do D6](strategy/D6_MUDANCA.md) |

Os testes de navegação e do D6 usam cenários artificiais. Ainda precisamos medir o efeito em partidas completas. A instalação padrão mantém a política original.

## Instalação

Para analisar os dados com **Python 3.10 ou superior**, use a biblioteca padrão.

```sh
git clone https://github.com/joaonicola1/isaac-agent-lab.git
cd isaac-agent-lab
python benchmark/room_rate.py examples/horfs/anterior.txt
python benchmark/room_rate.py examples/horfs/linha.txt
```

Para jogar com o agente, feche o Repentance+ e copie as pastas [run_mod](benchmark/run_mod/) e [run_audit_mod](benchmark/run_audit_mod/) para `mods`. Ative **Isaac Agent Natural Run** e **Isaac Agent Run Audit**. Em um perfil de teste, inicie uma partida nova de Isaac solo no Normal. O primeiro mod assume o movimento e o tiro. Desative-o antes de voltar a jogar manualmente.

Para acompanhar as capturas locais, rode `python -m dashboard.server` na raiz do projeto e abra o [painel de partidas](http://127.0.0.1:8732/). O [guia do painel](dashboard/README.md) explica como visualizar a rota, os itens e os desfechos.

[Guia de partida](benchmark/NATURAL_RUN.md) · [Repetir o teste dos Horfs e analisar logs](docs/reproducao.md)

## Testes

Na raiz do projeto, execute as suítes Python e reconstrua a demonstração a partir dos dados públicos.

```sh
python -m unittest discover -s tests
python -m unittest discover -s evaluation
python -m unittest discover -s benchmark
python -m unittest discover -s strategy
python -m unittest discover -s dashboard
python scripts/build_demo.py
```

O [guia de reprodução](docs/reproducao.md) inclui os testes de Lua 5.3 com Lupa, o treino e o replay sintético. O [workflow de CI](.github/workflows/ci.yml) executa as verificações offline.

## Próximos marcos

1. Validar no jogo a recuperação de portas da V8 e a identificação das tentativas pelo auditor.
2. Medir travamentos, dano por andar e progresso até Mom em um lote de seeds reservadas.
3. Comparar escolhas de itens, uso do D6 e gastos de recursos no jogo com as previsões do simulador.
4. Estender o controle até o Coração da Mãe e medir a taxa de vitória do agente completo.

## Estrutura

| Caminho | Conteúdo |
| --- | --- |
| [mod/](mod/) e [benchmark/](benchmark/) | Telemetria, controladores, auditoria e testes de sala |
| [training/](training/) e [evaluation/](evaluation/) | Classificação de projéteis e comparação de partidas |
| [strategy/](strategy/) e [dashboard/](dashboard/) | Simulações de recursos, decisões do D6 e painel de partidas |
| [examples/](examples/) e [tests/](tests/) | Capturas filtradas, exemplo sintético e testes offline |
| [demo/](demo/) e [scripts/](scripts/) | Interface da demonstração, extração e geração do HTML |
| [docs/](docs/) | Arquitetura, experimentos e instruções de reprodução |

Projeto independente de fã. [Créditos e origem dos dados](docs/creditos.md) · [Como contribuir](CONTRIBUTING.md)
