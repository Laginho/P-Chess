# Workflow com Gemini (Neon + Helium + Opus 5.6)

Guia prático do fluxo leve adaptado para o P-Chess (substitui o ciclo pesado em `AGENTS.md`, "How work is done here", mantendo revisão cross-provider e testes práticos).

## Papéis e modelos

- **Planejamento e coordenação:** `Orchestrator (Neon)` (`gemini-pro-orchestrator-neon`) — quebra o trabalho em waves, trava contratos compartilhados antes de paralelizar, coordena revisões/merges e reporta ao Bruno em linguagem simples (sem pedir para julgar diff).
- **Implementação e QA prático:** `Gemini Helium` (`gemini-helium-high` no `/swarm` ou `antigravity` / `gemini-helium` com `thought_level: "high"` via `delegate_task` + `isolation: "worktree"`) — desenvolvimento test-first (commit red -> commit green), gate completo e QA em janela real fora da tela (`--position 3000,3000`) com screenshots para itens visíveis ao jogador.
- **Revisão cross-provider:** `Claude Opus 5.6` (`claudeAgent` / `claude-opus-5-6`, `options: { effort: "medium" }`) via `delegate_task` fresco por rodada (máximo 3 rodadas, `pr-review-loop` §2), respondendo às duas perguntas do `AGENTS.md`: os testes provam os exemplos? isso dificulta mudar o projeto?

## Quando usar `/swarm` vs `delegate_task`

- **`delegate_task` (`isolation: "worktree"`):** usar para tickets em série ou 1–2 tarefas independentes (mais barato e simples).
- **`/swarm` (`workspace: "share"`):** ligar apenas em waves com 3+ tickets independentes em paralelo (ex.: Wave 2 com `COACH-005`, `COACH-006` e `COACH-007`). Exige `git config core.longpaths true` no Windows. Encerrar (`kill`) os workers assim que os PRs forem abertos e aprovados.

## Fluxo de cada ticket

1. Fechar exemplos e critérios de aceitação (e travar contratos compartilhados antes de paralelizar, ex.: interface em `coach/coach.gd`).
2. Implementar test-first no Helium (commit red -> commit green) e rodar o gate completo via `gate-lock.ps1`.
3. Abrir revisão fresca no Opus 5.6 medium até `VERDICT: APPROVED` (0 P0–P2; P3 opcionais ficam anotados no PR).
4. Para qualquer mudança visível ao jogador, rodar QA prático em janela real (`--position 3000,3000`) com um Helium fresco recebendo apenas os exemplos e o branch.
5. Abrir PR para o branch base certo (`coach` para `COACH-*`, `main` para o resto; usar branches `t3/coach-NNN-<slug>`). Fazer merge apenas com `--no-ff` (`method: "merge"`), nunca squash, mediante OK do Bruno.

## Cuidados práticos (Windows / Godot 4.7 / T3)

- **Caminhos longos no Windows:** rodar `git config core.longpaths true` no repo antes de usar worktrees do `/swarm`.
- **Gate serializado:** rodar sempre via `~/.gemini/config/skills/pr-review-loop/scripts/gate-lock.ps1` para evitar disputa de RAM e timeouts de 10 s. Em worktree novo (sem `.godot/imported`), rodar `godot --headless --import --quit` uma vez e restaurar diffs de `.import` antes de commitar.
- **Erros e leaks no Godot:** `tests/run.gd` reprova qualquer erro da engine — não usar `push_error()` em recusas esperadas, checar `peer.get_status() == StreamPeerTCP.STATUS_CONNECTED` antes de `get_available_bytes()`, e quebrar ciclos de referência (`WeakRef` + cleanup) para manter 0 leaks no exit.
- **Persistência e JSON no Godot 4.7 (Windows):** `JSON.stringify` emite `\v` para U+000B (que o próprio `JSON.parse` rejeita), `DirAccess.rename_absolute` não é atômico e `FileAccess.store_string` + `get_error()` podem reportar OK em escrita curta. Sempre normalizar/validar o `.tmp` (bytes exatos + parse) antes de renomear, sem apagar `.tmp` quando ele for a única cópia restante.
- **Cotas:** `Neon` e `Helium` compartilham o pool Gemini; `Opus 5.6` no `claudeAgent` usa cota separada. Conferir cota antes de abrir uma wave nova.

## Prompt pronto para retomar

```text
Vamos continuar implementando o Coach no P-Chess usando o fluxo em docs/agents/gemini-workflow.md (Neon planeja/coordena, Helium implementa e faz QA com --position 3000,3000, Claude Opus 5.6 medium revisa). Leia .scratch/coach/START.md e siga a partir de COACH-009 até a pausa COACH-015, na base `coach`. Confira a cota antes de abrir paralelismo e use delegate_task (sem /swarm) enquanto a sequência for serial.
```
