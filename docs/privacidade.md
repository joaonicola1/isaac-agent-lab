[← Isaac Agent Lab](../README.md)

# Privacidade e capturas

A [demonstração](../index.html) abre localmente. Os dados, o código e os estilos estão no HTML. A página não lê sua instalação do jogo, grava preferências ou envia dados pela rede.

## Ao usar o jogo

Os mods escrevem no `log.txt` do Isaac. As observações incluem seed, tempos, posições, velocidades, recursos e eventos da partida. O jogo e outros mods podem escrever informações adicionais no mesmo arquivo. A [sondagem da Steam](../probe_steam.py) também pode mostrar caminhos locais.

Mantenha o log integral, vídeos, saves, configurações e relatórios com caminhos pessoais fora dos commits. Use um perfil de teste. Os mods de controle assumem as ações de movimento e tiro durante a partida.

## Ao publicar um exemplo

1. Isole a sessão que deu origem à medição. Para um erro, prefira o menor exemplo que ainda reproduza o problema.
2. Para os lotes d.73, use o [extrator](../scripts/extract_horfs.py) em uma pasta nova. Ele seleciona campos de tempo, sala e resultado e extrai somente coordenadas e um indicador de movimento das observações.
3. Confira o conteúdo e os arquivos preparados com `git diff --cached`. Revise também os arquivos novos, as capturas de tela e os nomes dos caminhos. O `.gitignore` cobre apenas alguns formatos.

[Origem e formato dos dados publicados](creditos.md)
