# Retreino automático da mira

A pergunta é se aprender com a trajetória dos inimigos melhora o combate na próxima partida. O laboratório testa essa hipótese e, separadamente, mede o que dá para prever conhecendo apenas os comandos de jogadores.

Veja a próxima etapa em [treino com o contexto da sala](contexto-sala.md).

## Rodar sem abrir o jogo

Na raiz do repositório, com Python 3.12, execute `python -m unittest discover -s tests -p test_learning_cycle.py -v`. O teste usa um adaptador sintético em pasta temporária. Exercita dois lotes, retomada, escolha de pesos, áudio, isolamento dos vídeos e rejeição de trajetórias repetidas. Os números dessa simulação só servem para testar o código.

## Coletar e retreinar

```sh
python -m training.cycle --root work/runs --runner /caminho/para/adaptador.py --cycles 2
```

O comando requer um adaptador local de confiança que inicie uma cópia licenciada do jogo em perfil de teste. O adaptador usado neste PC depende de WSL, Steam e instrumentação local e fica fora do repositório. O comando executa esse arquivo Python com a pasta absoluta do lote como argumento.

1. O programa lê apenas `train` e `update` de [motion.csv](../examples/motion.csv), totalizando 6.765 exemplos iniciais. Escreve `job.json` com a ordem e `played.lua` com os pesos a executar.
2. O adaptador executa oito combates nas salas 349 e 1007 do Basement I, dois por seed, alternando a ordem. O campo `enabled` indica, a partir de 1, os combates com mira treinada. As duas políticas calculam sugestões para os mesmos alvos. Só uma comanda os tiros.
3. Para cada índice N de 1 a 8, o adaptador entrega `SN-V3.log` com os eventos FULL_PAIR e ISAAC_RUN e `SN-V3-motion.jsonl` com motion, tear e damage_observed. Veja o [contrato executável](../tests/test_learning_cycle.py). Após auditar o log integral e encerrar o jogo, grava o SHA-256 do modelo de `job.json` em `engine-ok`. Qualquer falha deve interromper o processo com código diferente de zero.
4. A análise verifica áudio, versão, seeds, salas, trajetórias, consultas e dano. Usa os quatro primeiros combates para o [ajuste](movimento-aprendido.md) e reserva os quatro restantes, em duas outras seeds, para comparar a candidata antes e depois.
5. A nova tabela só avança para o próximo experimento se o erro absoluto médio cair e a raiz do erro quadrático médio não subir. Se falhar, os exemplos ficam arquivados no lote e o próximo ajuste parte da última base aceita. O controlador padrão permanece intacto. A promoção para uso normal exige avaliação de combate independente.

Cada pasta `batch-NNNN` inclui `report.md`, `combats.json`, `observations.json` e `refit.lua`. O último arquivo gravado, `result.json`, confirma a conclusão. Reutilize a raiz para continuar com outras seeds. Um lote incompleto bloqueia a retomada até investigação. Crie `STOP` na raiz dos lotes para parar entre execuções. Evite duas execuções na mesma instalação.

## Resultado em 16 combates no motor

Em oito pares de desenvolvimento, as duas políticas enfrentaram os mesmos tipos e variantes de inimigos no início. A seed interna de geração da sala divergiu em todos os pares. A comparação é exploratória. Os combates são diagnósticos preparados, sem avaliação de exploração ou de partidas completas.

| Mira | Salas limpas | Acertos | Dano em corações | Mediana em ticks |
| --- | ---: | ---: | ---: | ---: |
| Linear atual | 8/8 | 129/251 (51,4%) | 0 | 434 |
| Treinada | 8/8 | 115/230 (50,0%) | 1 | 412 |

Em 261 oportunidades de decisão sobre os mesmos alvos, as políticas divergiram nove vezes. O motor executou somente uma sugestão por vez. A mira treinada acertou 9 dos 14 tiros antecipados e a linear acertou 8 de 8. A amostra é pequena e as trajetórias diferem.

| Lote e seeds | Novos exemplos | Validação | Erro absoluto médio antes → depois | Raiz do erro quadrático médio antes → depois |
| --- | ---: | ---: | ---: | ---: |
| 1 · 340001–340004 | 300 | 239 | 7,634 → 7,633 | 11,501 → 11,515 |
| 2 · 340005–340008 | 250 | 496 | 5,982 → 5,987 | 8,633 → 8,628 |

O primeiro ajuste piorou o peso dos erros grandes e o segundo aumentou o erro absoluto médio. Ambos foram rejeitados. A mesma candidata inicial jogou os dois lotes. Cada linha tem validação própria. A diferença entre linhas não mede evolução.

Para recalcular o placar com os [16 registros resumidos](../examples/cycle-pairs.csv), rode na raiz do repositório. O CSV expressa dano em meios corações. A nova estimação de pesos exige as trajetórias locais.

```sh
python -c "import csv; from training.motion_report import summarize; print(summarize(csv.DictReader(open('examples/cycle-pairs.csv'))))"
```

## Comandos de jogadores

Usamos anotações do [NVIDIA NitroGen](https://huggingface.co/datasets/nvidia/NitroGen), revisão `b171bc8ed2e3c311e9305ebb993c56ef565ab509`, sob [CC BY-NC 4.0](https://creativecommons.org/licenses/by-nc/4.0/). Para pesquisa não comercial. O extrator lê prefixos limitados dos arquivos compactados e seleciona metadados e comandos processados de Isaac. Os vídeos, dados e pesos derivados ficam fora do Git.

Para reproduzir a amostra, use uma pasta nova. Os seis prefixos que contribuíram para o treino somam até 2.656 MiB. Exemplo em PowerShell com Python 3.12 em ambiente virtual.

```powershell
python -m pip install numpy==2.5.5 pyarrow==26.0.1
$limites = @{24=512; 39=480; 41=256; 57=640; 63=256; 72=512}
foreach ($parte in $limites.Keys) {
    python -m training.nitrogen_extract --shard $parte --mib $limites[$parte] --output work/nitrogen
    if ($LASTEXITCODE -ne 0) { throw "Falha no arquivo $parte" }
}
python -m training.gamepad work/nitrogen --test XeuA9v3KTqk VysFfgDgFEs --output work/controller
```

Obtivemos 7.478 blocos de 20 segundos de 11 vídeos, sendo 6.797 identificados como Rebirth e 681 apenas como Isaac. A amostra não confirma Repentance+, habilidade ou recordes. Excluímos 72 blocos com pouca atividade. Verificamos integridade, intervalos sem sobreposição, duplicação e valores dos analógicos.

Para cada analógico usamos neutro e oito direções a 10 Hz. Um modelo de Markov usa até três observações recentes para prever o par de comandos 200 ms depois. Com menos de 32 ocorrências, reduz o histórico até precisar repetir o último comando. Ignoramos históricos inteiramente neutros e janelas entre blocos.

| Conjunto | Vídeos | Exemplos |
| --- | ---: | ---: |
| Treino | 9 | 968.927 |
| Teste | 2 | 223.271 |

O modelo acertou 119.741 previsões (53,63%) e repetir o último comando acertou 119.611 (53,57%). Quando houve mudança, acertou apenas 1.776 de 103.660 (1,71%). As janelas vizinhas compartilham dados. Dois vídeos de teste dão pouca evidência de generalização.

Apenas comandos não identificam inimigos, obstáculos ou acertos. Por isso esse modelo fica offline. Para avaliar uma política que jogue, o próximo experimento precisa alinhar contextos visuais autorizados aos comandos ou coletar pares de estado e ação no próprio mod.
