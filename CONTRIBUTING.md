[← Isaac Agent Lab](README.md)

# Como contribuir

Para começar sem o jogo, rode os [testes e a demonstração](README.md#testes). Um bom primeiro exercício é alterar o cenário do [teste de linha de tiro](benchmark/test_firelane.lua) e observar quando o agente precisa contornar uma rocha.

## Relatar uma falha

Informe a versão, o cenário, o comportamento esperado e o que observou. Para partidas reais, inclua a seed de desenvolvimento, andar, sala, política e um trecho filtrado dos eventos. Preserve as [informações pessoais](docs/privacidade.md) e as seeds reservadas para a avaliação final.

## Enviar uma mudança

1. Crie uma branch `feature/*` ou `fix/*` a partir de `main`. Separe a correção de um experimento que dependa dela.
2. Escreva um teste que reproduza o problema. Rode as [suítes relevantes](docs/reproducao.md). Se alterar a demo, edite [o template](demo/template.html), execute `python scripts/build_demo.py` e inclua o HTML gerado. Confira a página offline em tela pequena e grande.
3. Abra uma PR com o [modelo do projeto](.github/pull_request_template.md). Descreva o resultado, as limitações e os dados usados. Para comparar políticas, informe tentativas por versão, condições, falhas e mudanças de configuração.
4. Ao atualizar o README, preserve a sequência de demonstração, caso concreto, funcionamento, resultados, instalação, testes e próximos marcos. Identifique quais resultados dependem de PRs experimentais.
5. Registre a revisão, inclusive a autorrevisão em trabalho individual. O projeto usa squash após revisão.
