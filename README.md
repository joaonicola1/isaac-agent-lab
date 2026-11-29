![Ilustração do Isaac Agent Lab com rotas luminosas atravessando câmaras subterrâneas](docs/assets/hero.jpg)

# Isaac Agent Lab

**Um agente local que joga The Binding of Isaac: Repentance+ e aprende a tomar decisões de uma run.**

A meta é chegar ao **Coração da Mãe** em seeds inéditas. O agente joga pelo mod em Lua. Os experimentos em Python ajudam a comparar combate, exploração e escolhas de recursos.

[Instalação](#instalação) · [Como funciona](#como-funciona) · [Resultados](#resultados) · [Próximos marcos](#próximos-marcos)

## Instalação

**Experimente sem abrir o jogo.** Clone o projeto e execute o replay com Python 3.10 ou superior.

```bash
git clone https://github.com/joaonicola1/isaac-agent-lab.git
cd isaac-agent-lab
python replay.py examples/synthetic.log --actions
```

**Jogue com o agente.** Com o Isaac fechado, copie [`benchmark/run_mod`](benchmark/run_mod) e [`benchmark/run_audit_mod`](benchmark/run_audit_mod) para a pasta `mods` de Repentance+. Ative os dois mods no menu e comece uma partida solo de Isaac no Normal em um perfil de teste. O primeiro mod assume os controles. O segundo registra as salas, os recursos e os itens confirmados no inventário. [Instruções de partida e logs](benchmark/NATURAL_RUN.md)

## Como funciona

| Componente | Trabalho |
| --- | --- |
| **Controle no motor** | Mira, esquiva, navegação pelas salas e execução de ações de coleta em Lua. |
| **Estratégia da run** | Comparar rotas e gastos com base no mapa descoberto, na build e no inventário. Uma bomba pode valer a chave que abre uma sala de tesouro depois. |
| **Avaliação** | Repetir as mesmas seeds entre versões e registrar avanço de andar, dano e itens adquiridos. Reservar seeds inéditas para medir generalização. |

O controle roda no PC. Nos testes de estratégia, resultados ainda ocultos são tratados como possibilidades. A avaliação mede o que ocorreu no motor. [Protocolo de reprodução](docs/reproducao.md)

## Resultados

| Marco | Resultado observado |
| --- | --- |
| Linha de tiro em combate | **0/12 a 12/12 limpezas** na mesma sala com quatro Horfs, após ajustar o posicionamento. [Experimento](docs/experimentos.md) |
| Esquiva de contato em salas nativas | **2 contra 4 corações perdidos** e **18/18 limpezas** com ambas as políticas em duas salas e três seeds. [Comparação V3 e V2](https://github.com/joaonicola1/isaac-agent-lab/pull/6) |
| Avanço em partida completa | **Basement II** em uma das três seeds de desenvolvimento, após derrotar Gemini. [Reteste de navegação](https://github.com/joaonicola1/isaac-agent-lab/pull/8) |

As condições e os limites de cada comparação ficam nos relatórios. As primeiras vitórias contra a Mom e o Coração são marcos a medir.

## Próximos marcos

1. Rodar lotes de partidas completas e acompanhar progresso, travamentos e itens em um painel local.
2. Comparar regras imediatas com planejamento de rota e build em cenários variados, e validar as melhores escolhas no jogo.
3. Medir a taxa de chegada à Mom e ao Coração em seeds reservadas.

[Testes e reprodução](docs/reproducao.md) · [Contribuindo](CONTRIBUTING.md)
