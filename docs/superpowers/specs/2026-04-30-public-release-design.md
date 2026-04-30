# CAIMS public release — design

**Status:** approved 2026-04-30
**Owner:** rsx129921
**Target:** new public GitHub repo `rsx129921/cooperative-ai-memory`

## Goal

Publish CAIMS as a public, Apache-2.0-licensed, provider-agnostic project on GitHub without disturbing the existing private working repo. Public users should be able to clone, pick any LLM provider Cognee supports, fill in keys, and run the stack — without the docs assuming Azure or Windows.

## Non-goals

- Migrating `master` or the existing `origin` remote (`rsx129921/caims`).
- CI/CD pipelines.
- A docs site beyond the existing `README.md` + `docs/` tree.
- A `CONTRIBUTING.md` (the project is too young for meaningful contribution guidance).
- Multi-language docs.

## Strategy

Create a dedicated branch `public/main` from `master`. Run `git filter-repo --refs public/main` once to scrub the leaked Azure hostname from history. Add new commits on top for the public-release changes. Push only `public/main` to a new public remote. The existing private workflow on `master` → `origin` is untouched.

### Why a separate branch instead of in-place rewrite

`git filter-repo` rewrites object hashes for every affected commit. If we rewrote `master` in place, every existing clone (the user's local repo, any backup, the `origin` remote) would diverge. A dedicated branch contains the surgery: `master` keeps its true history, `public/main` gets the cleaned version, the two share no commit hashes after the rewrite, and that's exactly the boundary we want between private and public histories.

The trade-off is that we cannot easily merge between the two branches afterwards. Future cross-publishing happens via cherry-pick. That cost is acceptable for a project of this size.

## Scrub inventory

### In committed history (must rewrite)

| String | Where | Replacement |
|---|---|---|
| `<your-azure-resource>.openai.azure.com` | `.env.example` across all 21 commits | `<your-azure-resource>.openai.azure.com` |

### In working tree only (fix via new commits)

| Issue | Where | Action |
|---|---|---|
| `gpt-5.4` deployment name | `README.md`, `AGENTS.md`, `.env.example`, design specs, plans | Replace with `<your-extraction-deployment>` or generic placeholder. |
| `C:/dev/CAIMS` hard-coded paths | 50+ references across `README.md`, `AGENTS.md`, hooks, plans | Replace with `$CAIMS_HOME` env var pattern in docs; `realpath`-based resolution inside hook scripts. |
| Azure-only assumption in narrative | `README.md`, `AGENTS.md` | Rewrite intro and install sections as provider-agnostic; point at `examples/env/` for variants. |
| `superpowers/` namespace in spec/plan paths | `docs/superpowers/specs/`, `docs/superpowers/plans/` | `git mv` to `docs/design/` and `docs/plans/`; add a one-line header to each file noting it was drafted during private development. |

### Not a leak — flagged for user-side rotation

The real Azure API key and Neo4j password live in the gitignored local `.env`. Neither has ever been committed. Both were visible to the session that produced this spec. Defensive practice is to rotate them after the public release ships. Steps live in the implementation plan, not the spec.

## Repo creation

```
gh repo create rsx129921/cooperative-ai-memory \
    --public \
    --description "Local Docker stack for persistent, project-aware memory in Claude Code (Cognee + Neo4j + MCP). Multi-provider, runs entirely on your workstation."
```

We deliberately do **not** pass `--license apache-2.0`. That flag makes `gh` create an initial commit containing GitHub's generated LICENSE on the remote, which would conflict with our local first commit and force a rebase or force-push on first sync. We ship our own `LICENSE` file in commit 1 of `public/main`; GitHub auto-detects it and displays the "Apache 2.0" sidebar badge. Result: the remote starts truly empty, and `git push -u public public/main:main` is a clean fast-forward.

## File changes

### New files

| Path | Content |
|---|---|
| `LICENSE` | Apache 2.0 verbatim. Copyright `2026 rsx129921`. |
| `examples/env/openai.env` | OpenAI direct (`LLM_PROVIDER=openai`, `LLM_MODEL=gpt-4.1-mini` placeholder). |
| `examples/env/anthropic.env` | Anthropic (`LLM_PROVIDER=anthropic`, `LLM_MODEL=claude-sonnet-4-5` placeholder). |
| `examples/env/gemini.env` | Gemini (`LLM_PROVIDER=gemini`, `LLM_MODEL=gemini-2.5-pro` placeholder). |
| `examples/env/ollama.env` | Local Ollama (`LLM_PROVIDER=ollama`, `LLM_ENDPOINT=http://host.docker.internal:11434/v1`). Notes the embedding-model gotcha (Ollama embeddings are limited; recommend mixing with a hosted embedding provider). |
| `examples/env/azure-classic.env` | Classic Azure OpenAI (`LLM_PROVIDER=azure`, `/openai/deployments/<name>` URL form). |
| `examples/env/azure-foundry.env` | Azure AI Foundry v1 endpoint via `LLM_PROVIDER=custom`. Demonstrates the OpenAI-compat adapter. |
| `examples/env/README.md` | One-page table mapping provider → file plus copy-paste install instructions. |

### Modified files

| Path | Change |
|---|---|
| `.env.example` | Slim to provider-neutral variable names and comments. Top banner directs users to pick a starter from `examples/env/`. |
| `README.md` | Provider-agnostic narrative; placeholder model names; portable paths in shell snippets via the `$CAIMS_HOME` pattern (one-time `export CAIMS_HOME=/path/to/clone` near the top of the install section, every subsequent command uses `$CAIMS_HOME` instead of an absolute path); new "pick a provider" install section that links `examples/env/`. Three-memory-systems section preserved (project identity). |
| `AGENTS.md` | Same scrubbing as README. Install flow structure preserved. File-map updated for new `docs/` layout. |
| `hooks/preload-cognee-context.sh` | Replace hard-coded `C:/dev/CAIMS/.env` with `$(dirname "$(realpath "$0")")/../.env`. |
| `hooks/install-hooks.sh`, `hooks/uninstall-hooks.sh` | Auto-resolve their own location via `$(dirname "$(realpath "$0")")` and reference sibling files relatively. No reliance on the `$CAIMS_HOME` env var (that pattern is for human-facing docs only — scripts must self-resolve so they work whether the user exported the var or not). |
| `docs/superpowers/specs/*` → `docs/design/*` | `git mv`. One-line preservation note at top of each file. |
| `docs/superpowers/plans/*` → `docs/plans/*` | `git mv`. Same one-line note. |

### Files unchanged

`docker-compose.yml` (already uses env vars and relative paths). `.gitignore` (already correct). The Cognee upstream clone path `.cognee-source/` (still gitignored).

## Commit plan on `public/main`

After the filter-repo rewrite, in order:

1. `chore: add Apache 2.0 LICENSE`
2. `feat: add per-provider env templates in examples/env/`
3. `refactor: genericize .env.example to provider-neutral`
4. `refactor: hooks resolve CAIMS_HOME from script location`
5. `docs: genericize README for multi-provider, portable paths`
6. `docs: scrub AGENTS.md for public release`
7. `docs: move design specs and plans out of superpowers/ namespace`

Each commit is independently reviewable and revertable.

## Push

```
git push -u public public/main:main
```

This pushes the local branch `public/main` to remote branch `main` on the new repo, matching GitHub's default-branch convention. The remote starts empty (or, if `gh repo create` auto-initialized it with a generated LICENSE, the push overwrites — confirmed in implementation step).

## Verification

1. `gh repo view rsx129921/cooperative-ai-memory --web` — repo public, license badge "Apache 2.0", default branch `main`, README renders.
2. Fresh-clone smoke test in `/tmp` — clone the public repo, walk the README install section using `examples/env/openai.env`, confirm doc paths resolve and instructions are coherent. Stack does not need to actually start; this is a docs-drift check.
3. `git -C C:/dev/CAIMS log public/main -p -- .env.example | grep elo-azure` — must return nothing.

## Aftercare

User-side, post-release:

- **Rotate Azure key.** Azure portal → resource → Keys and Endpoint → Regenerate Key 1. Update local `.env`. `docker compose up -d --force-recreate cognee-mcp`.
- **Rotate Neo4j password.** Two paths:
  - Live (preserves graph data): connect via `cypher-shell` and run `ALTER USER neo4j SET PASSWORD '<new>'`. Then update `.env` and recreate the neo4j container.
  - Destructive (drops graph data): `docker compose down -v` (only neo4j volume), update `.env`, `docker compose up -d`. Recommended only if the graph is small or recently rebuilt.
- **Document the cherry-pick workflow** for future sync between `master` and `public/main`. (Optional — can defer until first sync need actually arises.)

## Failure modes the implementation must handle

| Failure | Detection | Mitigation |
|---|---|---|
| `git filter-repo` not installed | Check via `which git-filter-repo` before running | Prompt user to `pip install git-filter-repo` (or platform equivalent); do not proceed silently. |
| `gh` not authenticated | `gh auth status` returns non-zero before repo creation | Surface the error verbatim; user runs `gh auth login`. |
| Public repo name already taken | `gh repo create` returns 422 | Stop and surface; user picks a new name. No automatic fallback. |
| Push rejected (e.g. GitHub auto-init created a conflicting commit) | `git push` exits non-zero | Diagnose with `git fetch public main` and inspect; do not force-push without user approval. |
| filter-repo replace text accidentally rewrites unrelated history | Verify with explicit grep of `public/main` log post-rewrite | Fail-loud check before continuing to commits. |

## Open questions

None at design time. All clarifying questions resolved in the brainstorming pass.
