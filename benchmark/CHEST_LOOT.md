# Baús na partida natural

A versão `run-v2-chests` fica em `run_mod_v2/`. A primeira run usou `run_mod/`, cuja lista de alvos continha pedestais, corações e consumíveis soltos. Aquela versão só enviava comandos de movimento e tiro.

Na nova versão, Isaac toca baús comuns gratuitos. Para os dourados, verifica se possui chave, chave dourada ou Paper Clip. O jogo aplica o custo ao contato. Pedestais e recursos soltos continuam com preferência. Entre os baús, os acessíveis têm prioridade. Baús de espinhos, mímicos, explosivos, de pedra e demais variantes especiais ficam fora da seleção.

Para um baú isolado, o controlador verifica na grade visível se remover uma rocha comum conectaria a região alcançável de Isaac à região do baú. Só considera o gasto em sala limpa, com bomba convencional, espaço para recuar três células em linha reta e distância de obstáculos explosivos reconhecidos. Se houver uma rota a pé ou faltar uma das condições, conserva a bomba. Dá um único comando de bomba, recua, espera e observa a célula outra vez antes de voltar. O histórico impede um segundo gasto para o mesmo baú naquela sala. Cercas de várias rochas que exigem dois gastos, pedras especiais e bombas com os modificadores explicitamente excluídos no código ficam para avaliações futuras. As margens de recuo são uma hipótese de jogo a verificar em partidas.

## Validação

Da raiz do projeto, `lua benchmark/test_run_chests.lua` executa os casos sintéticos. O teste cobre o baú livre, a exigência de chave, uma parede indestrutível, a recusa sem recuo, o desbloqueio com uma rocha, a espera após o gasto e o estado aberto. A execução com Lua 5.3 passou. A primeira partida real não mede a nova versão.

No primeiro ensaio controlado com oito rochas, a primeira versão do módulo de baús provocou o encerramento do jogo ao consultar `GetBombVariant` antes de emitir o comando de bomba. A revisão `inventory-guard-v2` usa o inventário, os efeitos temporários conhecidos e o trinket Short Fuse para identificar situações em que deve guardar a bomba. A compilação Lua 5.3 e o teste de regressão passaram com as consultas nativas de variante e flags configuradas para lançar erro se invocadas. O campo `loot_revision` dos eventos identifica a revisão utilizada em cada repetição.

Para uma futura partida de teste, instale apenas `run_mod_v2/` como controlador e mantenha `run_audit_mod/` como observador. Verifique `v=run-v2-chests` no JSON das linhas `ISAAC_RUN`. `chest_target` registra intenção, `chest_bomb_input` registra o comando, `chest_bomb_seen` registra a presença da bomba ou a queda do saldo e `chest_rock_cleared` indica que a rocha mudou. `chest_opened` requer o estado ou a animação de abertura do baú observado. Um desaparecimento isolado gera `chest_stop`.

Após uma abertura, `chest_nearby_drop` registra pickups que apareceram perto do baú. `chest_reward_contact` registra contato com um deles e `chest_reward_balance` registra as variações de saldo observadas logo depois. Confira o inventário e os saldos no marcador independente `ISAAC_AUDIT`. Quando vários objetos aparecem ou são tocados juntos, a atribuição do ganho a um objeto específico permanece incerta.
