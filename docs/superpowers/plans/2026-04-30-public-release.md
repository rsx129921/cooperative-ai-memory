# Public Release Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Publish CAIMS as a public Apache-2.0 GitHub repo (`rsx129921/cooperative-ai-memory`) on a separate `public/main` branch with scrubbed history, multi-provider env templates, and provider-agnostic docs — without disturbing the existing private `master` branch or `origin` remote.

**Architecture:** Create a dedicated `public/main` branch from `master`. Use `git filter-repo` once to scrub the leaked Azure hostname from the branch's history. Layer 7 new commits on top for license, provider examples, doc genericization, and folder reorganization. Push only `public/main` to a new public remote.

**Tech Stack:** `git`, `git-filter-repo`, `gh` (GitHub CLI), Bash. No Python, no test framework — this is a config/docs/release task. Verification gates replace TDD where there's nothing executable to test.

**Reference design spec:** [`docs/superpowers/specs/2026-04-30-public-release-design.md`](../specs/2026-04-30-public-release-design.md)

---

## Task 1: Pre-flight tool checks

**Files:** none (read-only verification)

- [ ] **Step 1: Verify `git filter-repo` is installed**

Run: `which git-filter-repo && git-filter-repo --version`

Expected: a path and a version like `2.x.x`. If "not found":
```bash
pip install git-filter-repo
# or on macOS: brew install git-filter-repo
# or download single-file script from https://github.com/newren/git-filter-repo
```
Re-run the verify command before continuing.

- [ ] **Step 2: Verify `gh` is authenticated**

Run: `gh auth status`

Expected: "Logged in to github.com as rsx129921". If not authenticated, run `gh auth login` and follow the browser flow. Do not proceed until status is logged-in.

- [ ] **Step 3: Verify working tree is clean and on master**

Run:
```bash
git -C C:/dev/CAIMS status --short
git -C C:/dev/CAIMS rev-parse --abbrev-ref HEAD
```
Expected: empty status output, branch is `master`. If not clean, stop and ask the user how to handle pending changes — do not stash or discard automatically.

- [ ] **Step 4: Verify the public remote name is unused**

Run: `git -C C:/dev/CAIMS remote`

Expected output should NOT contain `public`. If it does, ask the user before reusing or removing.

- [ ] **Step 5: Verify the target GitHub repo does not yet exist**

Run: `gh repo view rsx129921/cooperative-ai-memory 2>&1 | head -3`

Expected: an error containing "Could not resolve" or "not found". If the repo already exists, stop — the design assumes a fresh repo. Ask the user.

---

## Task 2: Create `public/main` branch and scrub history

**Files:**
- Create branch: `public/main` from `master`
- Modify in-history: `.env.example` (only string content, via filter-repo)

- [ ] **Step 1: Create the branch**

Run: `git -C C:/dev/CAIMS branch public/main master`

Expected: silent success.

- [ ] **Step 2: Switch to the new branch**

Run: `git -C C:/dev/CAIMS checkout public/main`

Expected: `Switched to branch 'public/main'`.

- [ ] **Step 3: Confirm leaked hostname is present pre-rewrite**

Run:
```bash
git -C C:/dev/CAIMS log -p -- .env.example | grep -c "elo-azure-openai"
```
Expected: a positive number (the count of historical mentions). This is the baseline — we want this to drop to 0 after the rewrite.

- [ ] **Step 4: Run `git filter-repo` scoped to `public/main`**

Run:
```bash
cd C:/dev/CAIMS
echo '<your-azure-resource>.openai.azure.com==><your-azure-resource>.openai.azure.com' > /tmp/caims-replace.txt
git filter-repo --refs public/main --replace-text /tmp/caims-replace.txt --force
```

Notes:
- `--refs public/main` scopes the rewrite to just our branch; `master` and any other refs are untouched.
- `--force` is needed because filter-repo refuses to rewrite a non-fresh clone by default; we accept this because the rewrite is explicitly scoped to one ref and we have verified above that we know what we're doing.
- The replacement file uses the literal `==>` separator that filter-repo expects.

Expected: filter-repo prints progress, ends with something like "Completed successfully" and rewrites N commits.

- [ ] **Step 5: Verify the hostname is gone from `public/main` history**

Run:
```bash
git -C C:/dev/CAIMS log public/main -p -- .env.example | grep -c "elo-azure-openai"
```
Expected: `0`. If non-zero, do NOT proceed. Stop and re-investigate.

- [ ] **Step 6: Verify `master` history is unchanged**

Run:
```bash
git -C C:/dev/CAIMS log master -p -- .env.example | grep -c "elo-azure-openai"
```
Expected: same positive number from Step 3 (master untouched).

- [ ] **Step 7: Confirm we are still on `public/main` and the placeholder is in the latest commit's `.env.example`**

Run:
```bash
git -C C:/dev/CAIMS rev-parse --abbrev-ref HEAD
grep "your-azure-resource" C:/dev/CAIMS/.env.example
```
Expected: branch is `public/main`; grep shows the placeholder hostname is now in `.env.example`.

- [ ] **Step 8: Re-add origin remote (filter-repo strips it)**

`git filter-repo` removes all remotes by default to prevent accidental pushes. Re-add origin so future `master`-side work continues to work:
```bash
git -C C:/dev/CAIMS remote add origin https://github.com/rsx129921/caims.git
git -C C:/dev/CAIMS remote -v
```
Expected: origin appears in the output. Note that we will add `public` as a separate remote in a later task.

No commit yet — this whole task is the history rewrite, which is itself the change.

---

## Task 3: Add Apache 2.0 LICENSE (commit 1 of 7)

**Files:**
- Create: `C:/dev/CAIMS/LICENSE`

- [ ] **Step 1: Write LICENSE**

Use the Write tool to create `C:/dev/CAIMS/LICENSE` with the exact Apache 2.0 license text. The standard text starts with `Apache License\n                           Version 2.0, January 2004\n                        http://www.apache.org/licenses/` and ends with the appendix and the copyright line:

```
Copyright 2026 rsx129921

Licensed under the Apache License, Version 2.0 (the "License");
you may not use this file except in compliance with the License.
You may obtain a copy of the License at

    http://www.apache.org/licenses/LICENSE-2.0

Unless required by applicable law or agreed to in writing, software
distributed under the License is distributed on an "AS IS" BASIS,
WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
See the License for the specific language governing permissions and
limitations under the License.
```

The full Apache 2.0 license body is canonical and unchanging — fetch it via `curl -fsSL https://www.apache.org/licenses/LICENSE-2.0.txt -o C:/dev/CAIMS/LICENSE` if you prefer not to inline the long form. After fetching, append the copyright stanza above to the bottom of the file (Apache 2.0's text itself ends with appendix instructions; the copyright line is what you fill in).

- [ ] **Step 2: Verify LICENSE renders as Apache 2.0**

Run: `head -5 C:/dev/CAIMS/LICENSE && echo "---" && tail -5 C:/dev/CAIMS/LICENSE`

Expected: top contains "Apache License" and "Version 2.0"; bottom contains "Copyright 2026 rsx129921".

- [ ] **Step 3: Commit**

```bash
git -C C:/dev/CAIMS add LICENSE
git -C C:/dev/CAIMS commit -m "chore: add Apache 2.0 LICENSE"
```

---

## Task 4: Add per-provider env templates (commit 2 of 7)

**Files:**
- Create: `examples/env/openai.env`
- Create: `examples/env/anthropic.env`
- Create: `examples/env/gemini.env`
- Create: `examples/env/ollama.env`
- Create: `examples/env/azure-classic.env`
- Create: `examples/env/azure-foundry.env`
- Create: `examples/env/README.md`

All values below are derived from Cognee's upstream `.env.template` and `CLAUDE.md` provider documentation. Model names are illustrative — users should pick a current model for their provider.

- [ ] **Step 1: Create `examples/env/openai.env`**

Use Write to create `C:/dev/CAIMS/examples/env/openai.env`:

```env
# -----------------------------------------------------------------------------
# CAIMS — OpenAI (direct) provider template
# Copy to .env at the repo root, fill in API key, then `docker compose up -d`.
# -----------------------------------------------------------------------------

# === LLM (extraction) ===
LLM_PROVIDER=openai
LLM_API_KEY=sk-...
LLM_MODEL=openai/gpt-4o-mini
LLM_ENDPOINT=
LLM_API_VERSION=

# === Embeddings ===
EMBEDDING_PROVIDER=openai
EMBEDDING_API_KEY=sk-...
EMBEDDING_MODEL=openai/text-embedding-3-large
EMBEDDING_ENDPOINT=
EMBEDDING_API_VERSION=

# === Graph database (Neo4j sibling container) ===
GRAPH_DATABASE_PROVIDER=neo4j
GRAPH_DATABASE_URL=bolt://neo4j:7687
GRAPH_DATABASE_USERNAME=neo4j
GRAPH_DATABASE_PASSWORD=

# === Vector + relational stores (embedded defaults) ===
VECTOR_DB_PROVIDER=lancedb
DB_PROVIDER=sqlite

# === MCP server ===
TRANSPORT_MODE=sse
HTTP_PORT=8000
MCP_ALLOWED_HOSTS=localhost,127.0.0.1

# === Cognee runtime ===
ENVIRONMENT=local
ENABLE_BACKEND_ACCESS_CONTROL=false
```

- [ ] **Step 2: Create `examples/env/anthropic.env`**

Use Write to create `C:/dev/CAIMS/examples/env/anthropic.env`. **Anthropic does not offer a hosted embedding model**, so embeddings still need OpenAI (or another embedding provider). This is the canonical mixed-provider pattern.

```env
# -----------------------------------------------------------------------------
# CAIMS — Anthropic (Claude) provider template
# NOTE: Anthropic has no embedding API. This template uses OpenAI for embeddings.
# You will need API keys for BOTH services.
# -----------------------------------------------------------------------------

# === LLM (extraction) — Anthropic ===
LLM_PROVIDER=anthropic
LLM_API_KEY=sk-ant-...
LLM_MODEL=claude-3-5-sonnet-20241022
LLM_ENDPOINT=
LLM_API_VERSION=

# === Embeddings — OpenAI fallback (Anthropic doesn't embed) ===
EMBEDDING_PROVIDER=openai
EMBEDDING_API_KEY=sk-...
EMBEDDING_MODEL=openai/text-embedding-3-large
EMBEDDING_ENDPOINT=
EMBEDDING_API_VERSION=

# === Graph database ===
GRAPH_DATABASE_PROVIDER=neo4j
GRAPH_DATABASE_URL=bolt://neo4j:7687
GRAPH_DATABASE_USERNAME=neo4j
GRAPH_DATABASE_PASSWORD=

# === Vector + relational stores ===
VECTOR_DB_PROVIDER=lancedb
DB_PROVIDER=sqlite

# === MCP server ===
TRANSPORT_MODE=sse
HTTP_PORT=8000
MCP_ALLOWED_HOSTS=localhost,127.0.0.1

# === Cognee runtime ===
ENVIRONMENT=local
ENABLE_BACKEND_ACCESS_CONTROL=false
```

- [ ] **Step 3: Create `examples/env/gemini.env`**

Use Write to create `C:/dev/CAIMS/examples/env/gemini.env`. Gemini does have hosted embeddings.

```env
# -----------------------------------------------------------------------------
# CAIMS — Google Gemini provider template
# Requires: a Gemini API key from https://aistudio.google.com/
# -----------------------------------------------------------------------------

# === LLM (extraction) ===
LLM_PROVIDER=gemini
LLM_API_KEY=
LLM_MODEL=gemini/gemini-2.0-flash-exp
LLM_ENDPOINT=
LLM_API_VERSION=

# === Embeddings — Gemini text-embedding-004 ===
EMBEDDING_PROVIDER=gemini
EMBEDDING_API_KEY=
EMBEDDING_MODEL=gemini/text-embedding-004
EMBEDDING_ENDPOINT=
EMBEDDING_API_VERSION=

# === Graph database ===
GRAPH_DATABASE_PROVIDER=neo4j
GRAPH_DATABASE_URL=bolt://neo4j:7687
GRAPH_DATABASE_USERNAME=neo4j
GRAPH_DATABASE_PASSWORD=

# === Vector + relational stores ===
VECTOR_DB_PROVIDER=lancedb
DB_PROVIDER=sqlite

# === MCP server ===
TRANSPORT_MODE=sse
HTTP_PORT=8000
MCP_ALLOWED_HOSTS=localhost,127.0.0.1

# === Cognee runtime ===
ENVIRONMENT=local
ENABLE_BACKEND_ACCESS_CONTROL=false
```

- [ ] **Step 4: Create `examples/env/ollama.env`**

Use Write to create `C:/dev/CAIMS/examples/env/ollama.env`. **Critical Docker gotcha**: `localhost` from inside the cognee-mcp container points at the container, not the host. To reach an Ollama daemon on the host, use `host.docker.internal`.

```env
# -----------------------------------------------------------------------------
# CAIMS — Ollama (local) provider template
# Requires: Ollama installed on the host, with models pulled:
#   ollama pull llama3.1:8b
#   ollama pull nomic-embed-text
# Network note: cognee-mcp runs in a Docker container, so we point at
# host.docker.internal:11434 (NOT localhost — that would resolve inside
# the container).
# -----------------------------------------------------------------------------

# === LLM (extraction) ===
LLM_PROVIDER=ollama
LLM_API_KEY=ollama
LLM_MODEL=llama3.1:8b
LLM_ENDPOINT=http://host.docker.internal:11434/v1
LLM_API_VERSION=

# === Embeddings — Ollama nomic-embed-text ===
# Cognee requires HUGGINGFACE_TOKENIZER when EMBEDDING_PROVIDER=ollama;
# the value below matches nomic-embed-text. If you use a different embedding
# model, look up the matching tokenizer ID on huggingface.co.
EMBEDDING_PROVIDER=ollama
EMBEDDING_API_KEY=ollama
EMBEDDING_MODEL=nomic-embed-text:latest
EMBEDDING_ENDPOINT=http://host.docker.internal:11434/api/embed
EMBEDDING_DIMENSIONS=768
HUGGINGFACE_TOKENIZER=nomic-ai/nomic-embed-text-v1.5

# === Graph database ===
GRAPH_DATABASE_PROVIDER=neo4j
GRAPH_DATABASE_URL=bolt://neo4j:7687
GRAPH_DATABASE_USERNAME=neo4j
GRAPH_DATABASE_PASSWORD=

# === Vector + relational stores ===
VECTOR_DB_PROVIDER=lancedb
DB_PROVIDER=sqlite

# === MCP server ===
TRANSPORT_MODE=sse
HTTP_PORT=8000
MCP_ALLOWED_HOSTS=localhost,127.0.0.1

# === Cognee runtime ===
ENVIRONMENT=local
ENABLE_BACKEND_ACCESS_CONTROL=false
```

- [ ] **Step 5: Create `examples/env/azure-classic.env`**

Use Write to create `C:/dev/CAIMS/examples/env/azure-classic.env`. This is the classic Azure OpenAI shape (`*.openai.azure.com/openai/deployments/<name>` URL with `LLM_PROVIDER=azure`).

```env
# -----------------------------------------------------------------------------
# CAIMS — Azure OpenAI (classic) provider template
# Use this if your endpoint URL ends in /openai/deployments/<deployment-name>.
# For the newer Azure AI Foundry v1 endpoint shape, see azure-foundry.env.
# -----------------------------------------------------------------------------

# === LLM (extraction) ===
# LLM_MODEL must be prefixed with "azure/" for LiteLLM provider routing.
# LLM_ENDPOINT must include the full deployment path.
LLM_PROVIDER=azure
LLM_API_KEY=
LLM_ENDPOINT=https://<your-azure-resource>.openai.azure.com/openai/deployments/<your-extraction-deployment>
LLM_MODEL=azure/<your-extraction-deployment>
LLM_API_VERSION=2024-12-01-preview

# === Embeddings — separate deployment, same prefix/path convention ===
EMBEDDING_PROVIDER=azure
EMBEDDING_API_KEY=
EMBEDDING_ENDPOINT=https://<your-azure-resource>.openai.azure.com/openai/deployments/<your-embedding-deployment>
EMBEDDING_MODEL=azure/<your-embedding-deployment>
EMBEDDING_API_VERSION=2024-12-01-preview

# === Graph database ===
GRAPH_DATABASE_PROVIDER=neo4j
GRAPH_DATABASE_URL=bolt://neo4j:7687
GRAPH_DATABASE_USERNAME=neo4j
GRAPH_DATABASE_PASSWORD=

# === Vector + relational stores ===
VECTOR_DB_PROVIDER=lancedb
DB_PROVIDER=sqlite

# === MCP server ===
TRANSPORT_MODE=sse
HTTP_PORT=8000
MCP_ALLOWED_HOSTS=localhost,127.0.0.1

# === Cognee runtime ===
ENVIRONMENT=local
ENABLE_BACKEND_ACCESS_CONTROL=false
```

- [ ] **Step 6: Create `examples/env/azure-foundry.env`**

Use Write to create `C:/dev/CAIMS/examples/env/azure-foundry.env`. This is the newer Azure AI Foundry v1 endpoint shape, routed through Cognee's `custom` provider (which maps to LiteLLM's `openai/...` adapter).

```env
# -----------------------------------------------------------------------------
# CAIMS — Azure AI Foundry (v1 endpoint) provider template
# Use this if your endpoint URL ends in /openai/v1 (Foundry projects).
# For classic Azure OpenAI deployments, see azure-classic.env.
# -----------------------------------------------------------------------------

# === LLM (extraction) ===
# Foundry exposes an OpenAI-compatible v1 endpoint. We route via Cognee's
# `custom` provider, which uses LiteLLM's openai/... adapter.
LLM_PROVIDER=custom
LLM_API_KEY=
LLM_ENDPOINT=https://<your-foundry-resource>.services.ai.azure.com/openai/v1
LLM_MODEL=openai/<your-extraction-deployment>
LLM_API_VERSION=

# === Embeddings — same Foundry resource, same v1 path ===
EMBEDDING_PROVIDER=custom
EMBEDDING_API_KEY=
EMBEDDING_ENDPOINT=https://<your-foundry-resource>.services.ai.azure.com/openai/v1
EMBEDDING_MODEL=openai/<your-embedding-deployment>
EMBEDDING_API_VERSION=

# === Graph database ===
GRAPH_DATABASE_PROVIDER=neo4j
GRAPH_DATABASE_URL=bolt://neo4j:7687
GRAPH_DATABASE_USERNAME=neo4j
GRAPH_DATABASE_PASSWORD=

# === Vector + relational stores ===
VECTOR_DB_PROVIDER=lancedb
DB_PROVIDER=sqlite

# === MCP server ===
TRANSPORT_MODE=sse
HTTP_PORT=8000
MCP_ALLOWED_HOSTS=localhost,127.0.0.1

# === Cognee runtime ===
ENVIRONMENT=local
ENABLE_BACKEND_ACCESS_CONTROL=false
```

- [ ] **Step 7: Create `examples/env/README.md`**

Use Write to create `C:/dev/CAIMS/examples/env/README.md`:

```markdown
# Provider env templates

CAIMS works with any LLM provider Cognee supports. Pick the template matching your setup, copy it to the repo root as `.env`, fill in keys, then `docker compose up -d`.

| Provider | Template | When to use it |
|---|---|---|
| OpenAI (direct) | [`openai.env`](openai.env) | Easiest start. One API key covers extraction and embeddings. |
| Anthropic Claude | [`anthropic.env`](anthropic.env) | If you already have an Anthropic key. **Embeddings still need OpenAI** (or another embedding provider) — Anthropic has no embedding API. |
| Google Gemini | [`gemini.env`](gemini.env) | If you have an AI Studio / Vertex key. Gemini provides both LLM and embeddings. |
| Ollama (local) | [`ollama.env`](ollama.env) | Fully local — no LLM API calls leave your machine. Requires Ollama installed on the host. See template for the `host.docker.internal` networking note. |
| Azure OpenAI (classic) | [`azure-classic.env`](azure-classic.env) | If your endpoint URL is `*.openai.azure.com/openai/deployments/<name>`. |
| Azure AI Foundry (v1) | [`azure-foundry.env`](azure-foundry.env) | If your endpoint URL is `*.services.ai.azure.com/openai/v1` (Foundry projects). |

## Setup

```bash
# 1. Pick a template (example: OpenAI)
cp examples/env/openai.env .env

# 2. Fill in API keys and a Neo4j password
#    Generate a Neo4j password: openssl rand -base64 24 | tr -d /+= | cut -c1-24
$EDITOR .env

# 3. Start the stack
docker compose up -d
```

## Switching providers

Just copy a different template over `.env` and recreate the cognee-mcp container so it picks up the new vars:

```bash
cp examples/env/anthropic.env .env
# fill in keys
docker compose up -d --force-recreate cognee-mcp
```

`docker compose restart` does NOT reload `.env` — `--force-recreate` does.

## Adding a provider not listed here

Cognee supports more providers than CAIMS templates here (AWS Bedrock, Mistral, llama.cpp, etc.). See Cognee's documentation for the full list and `LLM_PROVIDER` value to use: <https://docs.cognee.ai>.

If you build a working template for another provider, a PR adding it here is welcome.
```

- [ ] **Step 8: Verify all 7 files exist**

Run: `ls C:/dev/CAIMS/examples/env/`

Expected: `README.md anthropic.env azure-classic.env azure-foundry.env gemini.env ollama.env openai.env`.

- [ ] **Step 9: Commit**

```bash
git -C C:/dev/CAIMS add examples/env/
git -C C:/dev/CAIMS commit -m "feat: add per-provider env templates in examples/env/"
```

---

## Task 5: Genericize `.env.example` (commit 3 of 7)

**Files:**
- Modify: `C:/dev/CAIMS/.env.example`

The current `.env.example` is Azure-specific. We'll slim it to provider-neutral variable names with a banner pointing at `examples/env/` for working starters. The fully-populated provider-specific files we just added remove the need for `.env.example` to carry Azure-specific defaults.

- [ ] **Step 1: Replace `.env.example` content**

Use Write to overwrite `C:/dev/CAIMS/.env.example` with:

```env
# -----------------------------------------------------------------------------
# CAIMS — environment template (provider-neutral)
#
# This file documents every variable CAIMS reads. It does NOT have working
# defaults for any specific provider. To get up and running:
#
#   1. Pick a working template from examples/env/ (openai, anthropic, gemini,
#      ollama, azure-classic, azure-foundry — see examples/env/README.md).
#   2. Copy it to .env at the repo root.
#   3. Fill in API keys and a Neo4j password.
#   4. docker compose up -d
#
# DO NOT commit your filled-in .env — it is gitignored for a reason.
# -----------------------------------------------------------------------------

# === LLM (extraction) ===
# Cognee provider name: openai, anthropic, gemini, ollama, azure, custom, ...
LLM_PROVIDER=
LLM_API_KEY=
LLM_MODEL=
LLM_ENDPOINT=
LLM_API_VERSION=

# === Embeddings ===
# Often the same provider as LLM, but Anthropic users typically use OpenAI here.
EMBEDDING_PROVIDER=
EMBEDDING_API_KEY=
EMBEDDING_MODEL=
EMBEDDING_ENDPOINT=
EMBEDDING_API_VERSION=
# Required for Ollama embeddings; optional otherwise.
# EMBEDDING_DIMENSIONS=768
# HUGGINGFACE_TOKENIZER=nomic-ai/nomic-embed-text-v1.5

# === Graph database (Neo4j running in sibling container) ===
GRAPH_DATABASE_PROVIDER=neo4j
GRAPH_DATABASE_URL=bolt://neo4j:7687
GRAPH_DATABASE_USERNAME=neo4j
GRAPH_DATABASE_PASSWORD=

# === Vector + relational stores (embedded defaults) ===
VECTOR_DB_PROVIDER=lancedb
DB_PROVIDER=sqlite

# === MCP server ===
TRANSPORT_MODE=sse                         # entrypoint converts to --transport sse
HTTP_PORT=8000                             # container-internal listen port (host maps 8001 -> 8000)
MCP_ALLOWED_HOSTS=localhost,127.0.0.1      # DNS-rebinding protection allowlist

# === Cognee runtime ===
ENVIRONMENT=local                          # affects debug logging
ENABLE_BACKEND_ACCESS_CONTROL=false        # single-user local; required when using neo4j as graph backend
```

- [ ] **Step 2: Verify the leaked Azure URL is gone from `.env.example`**

Run: `grep -c "elo-azure-openai\|gpt-5\.4" C:/dev/CAIMS/.env.example`

Expected: `0`.

- [ ] **Step 3: Commit**

```bash
git -C C:/dev/CAIMS add .env.example
git -C C:/dev/CAIMS commit -m "refactor: genericize .env.example to provider-neutral"
```

---

## Task 6: Refactor hooks for portable paths (commit 4 of 7)

**Files:**
- Modify: `C:/dev/CAIMS/hooks/preload-cognee-context.sh`
- Modify: `C:/dev/CAIMS/hooks/install-hooks.sh`
- Modify: `C:/dev/CAIMS/hooks/uninstall-hooks.sh`

Hooks must work regardless of where the user clones CAIMS. Replace any hard-coded `C:/dev/CAIMS/...` paths with self-resolution via `$(dirname "$(realpath "$0")")`.

- [ ] **Step 1: Read each hook file to find hard-coded paths**

```bash
grep -n "C:/dev/CAIMS\|C:\\\\dev\\\\CAIMS" C:/dev/CAIMS/hooks/*.sh
```

Expected: a list of line numbers — these are what we need to replace.

- [ ] **Step 2: Update `preload-cognee-context.sh`**

Read the current file. Find the line(s) that reference an absolute `.env` path or repo path. Replace each with the script-relative form.

Pattern to introduce near the top of the script (right after the shebang and any `set -e` line):
```bash
SCRIPT_DIR="$(cd "$(dirname "$(realpath "$0")")" && pwd)"
CAIMS_HOME="$(cd "$SCRIPT_DIR/.." && pwd)"
ENV_FILE="$CAIMS_HOME/.env"
```

Then in the rest of the file, replace `C:/dev/CAIMS/.env` with `$ENV_FILE` and `C:/dev/CAIMS` with `$CAIMS_HOME`. Keep `realpath` for the `$0` resolution — it survives symlinks (e.g. when `~/.claude/settings.json` runs the hook by absolute path that may be a symlink).

- [ ] **Step 3: Update `install-hooks.sh`**

Same pattern: introduce `SCRIPT_DIR` and `CAIMS_HOME` at the top, then replace any hard-coded path references. The hook entry that gets injected into `~/.claude/settings.json` should use the resolved absolute path of `preload-cognee-context.sh` at install time (so the settings file ends up with a real, stable path that does not depend on `$CAIMS_HOME` being exported in future shells).

Concretely, where the script writes the hook command into the JSON, the command field should be:
```
"command": "bash $CAIMS_HOME/hooks/preload-cognee-context.sh"
```
where `$CAIMS_HOME` is expanded by the install script before writing — so the JSON file gets a literal absolute path like `/home/alice/cooperative-ai-memory/hooks/preload-cognee-context.sh`.

- [ ] **Step 4: Update `uninstall-hooks.sh`**

Same pattern. The uninstaller's job is to remove the hook entry, so it needs to know what to match. Use the same `$CAIMS_HOME/hooks/preload-cognee-context.sh` resolution to identify the entry to remove.

- [ ] **Step 5: Smoke-test from outside the repo**

```bash
cd /tmp && bash C:/dev/CAIMS/hooks/preload-cognee-context.sh ; echo "exit:$?"
```

Expected: exit 0 with no output (silent fail when run outside the project, which is the intended behavior — see hook's existing logic). If it errors with "file not found" or path issues, the path resolution is broken — fix before continuing.

- [ ] **Step 6: Verify no hard-coded paths remain**

```bash
grep -n "C:/dev/CAIMS\|C:\\\\dev\\\\CAIMS" C:/dev/CAIMS/hooks/*.sh
```

Expected: no output (or only matches inside comments/docstrings, which are fine).

- [ ] **Step 7: Commit**

```bash
git -C C:/dev/CAIMS add hooks/
git -C C:/dev/CAIMS commit -m "refactor: hooks resolve CAIMS_HOME from script location"
```

---

## Task 7: Genericize README (commit 5 of 7)

**Files:**
- Modify: `C:/dev/CAIMS/README.md`

The current README is well-structured but Azure-locked and Windows-pathed. We do an in-place rewrite — preserving the cooperative-three-systems narrative and overall structure, swapping provider-specific details for provider-neutral language.

- [ ] **Step 1: Read the current README to confirm scope**

Run: `wc -l C:/dev/CAIMS/README.md`

Expected: ~286 lines.

- [ ] **Step 2: Apply substitutions**

Use the Edit tool with `replace_all: true` for each of these substitutions, applied to `C:/dev/CAIMS/README.md`:

1. Old: `C:/dev/CAIMS` → New: `$CAIMS_HOME`
2. Old: `cd C:/dev/CAIMS && ` → New: `cd "$CAIMS_HOME" && `
3. Old: ``Azure OpenAI` — does the extraction (`gpt-5.4` deployment) and embeddings (`text-embedding-3-large`).`` → New: ``one of several supported LLM providers (OpenAI, Anthropic, Gemini, Ollama, Azure) — does the extraction and embeddings. See [`examples/env/`](examples/env/) for the full list.``
4. Old: `gpt-5.4` → New: `<your-extraction-model>` (this catches remaining mentions of the deployment name)
5. Old: `Azure OpenAI / Foundry resource with two deployments:` → New: `An LLM provider with both extraction and embedding models. Easiest path is OpenAI direct (one API key covers both). See [`examples/env/README.md`](examples/env/README.md) for setup variants.`

After substitutions, the "Prerequisites" and "First-time setup" sections will be slightly out of step. Edit them by hand to:
- In "Prerequisites": replace the Azure-specific bullets with a single bullet "An LLM provider — see `examples/env/` for working configs (OpenAI is easiest)."
- In "First-time setup": change step 1 from `cp .env.example .env` (with Azure-specific instructions in the comment) to:
  ```bash
  # 1. Pick a provider template and copy it to .env
  cp examples/env/openai.env .env       # or anthropic.env, gemini.env, ollama.env, azure-classic.env, azure-foundry.env
  # 2. Edit .env — fill in API key(s) and a Neo4j password
  $EDITOR .env
  ```

Add a new step right at the very top of "First-time setup" (before step 1):
```bash
# 0. Set CAIMS_HOME so the rest of the commands in this README work as written.
export CAIMS_HOME="$(pwd)"
```

- [ ] **Step 3: Verify no Azure-only assumptions remain in the body**

```bash
grep -nE "elo-azure|elots-|services\.ai\.azure|Azure-only|Azure OpenAI / Foundry resource" C:/dev/CAIMS/README.md
```

Expected: no output. Some Azure mentions are fine (it's still one of the supported providers); we're hunting "Azure as the only assumption" patterns.

- [ ] **Step 4: Verify all path references use `$CAIMS_HOME`**

```bash
grep -nE "C:/dev/CAIMS|C:\\\\dev\\\\CAIMS" C:/dev/CAIMS/README.md
```

Expected: no output.

- [ ] **Step 5: Commit**

```bash
git -C C:/dev/CAIMS add README.md
git -C C:/dev/CAIMS commit -m "docs: genericize README for multi-provider, portable paths"
```

---

## Task 8: Scrub AGENTS.md (commit 6 of 7)

**Files:**
- Modify: `C:/dev/CAIMS/AGENTS.md`

Same surgery as README, applied to the AI-agent-facing install guide.

- [ ] **Step 1: Apply the same substitutions as Task 7**

Use Edit with `replace_all: true` on `C:/dev/CAIMS/AGENTS.md` for:

1. Old: `C:/dev/CAIMS` → New: `$CAIMS_HOME`
2. Old: `gpt-5.4` → New: `<your-extraction-model>`
3. Old: `gpt-4.1` → New: `<extraction-model-with-function-calling>` (covers a related mention in the prereqs section)
4. Old: `git clone <REPO_URL> C:/dev/CAIMS\ncd C:/dev/CAIMS` → New:
   ```
   git clone https://github.com/rsx129921/cooperative-ai-memory.git
   cd cooperative-ai-memory
   export CAIMS_HOME="$(pwd)"
   ```

- [ ] **Step 2: Update the cloud-prerequisites section**

Find the "Cloud prerequisites" section. Replace its body with provider-agnostic guidance:

```markdown
## Cloud prerequisites

CAIMS needs an LLM provider for entity extraction and an embedding model. Several providers are supported — see [`examples/env/`](examples/env/) for working templates. The most common starting points:

- **OpenAI** (one API key covers extraction and embeddings) — easiest.
- **Anthropic** (extraction only — embeddings still need OpenAI or similar).
- **Google Gemini** (both extraction and embeddings).
- **Ollama** (local, no API calls — slowest but private).
- **Azure OpenAI / Foundry** (two flavours; pick the template matching your endpoint URL shape).

If the chosen resource has private/VNet networking, add your workstation's public IP to the firewall allowlist.
```

- [ ] **Step 3: Update the "Install" section's env step**

Find step 2 in the install flow ("Copy env template and fill in real values"). Replace it with:

```bash
# 2. Pick a provider template, copy it to .env, fill in keys
cp examples/env/openai.env .env       # or another provider — see examples/env/README.md
# Required fields per template — typically:
#   LLM_API_KEY=<your-key>
#   EMBEDDING_API_KEY=<your-key or same key>
#   GRAPH_DATABASE_PASSWORD=$(openssl rand -base64 24 | tr -d /+= | cut -c1-24)
$EDITOR .env
```

- [ ] **Step 4: Update the file-map**

Find the file-map table at the bottom. Update these rows to reflect the new structure:
- Add a row for `LICENSE` — "Apache 2.0 license."
- Add a row for `examples/env/` — "Per-provider env templates. Pick one, copy to `.env`."
- Update `docs/superpowers/specs/` and `docs/superpowers/plans/` paths to `docs/design/` and `docs/plans/` (these get moved in Task 9 — pre-write the AGENTS.md file map for the post-move state since this commit and the move commit will both be on `public/main`).

- [ ] **Step 5: Verify**

```bash
grep -nE "elo-azure|gpt-5\.4|C:/dev/CAIMS" C:/dev/CAIMS/AGENTS.md
```

Expected: no output.

- [ ] **Step 6: Commit**

```bash
git -C C:/dev/CAIMS add AGENTS.md
git -C C:/dev/CAIMS commit -m "docs: scrub AGENTS.md for public release"
```

---

## Task 9: Move design specs and plans out of `superpowers/` (commit 7 of 7)

**Files:**
- Move: `docs/superpowers/specs/*` → `docs/design/*`
- Move: `docs/superpowers/plans/*` → `docs/plans/*`
- Modify (header note): each moved file

**Note:** This plan file itself (`2026-04-30-public-release.md`) lives in `docs/superpowers/plans/` on `master` and gets moved to `docs/plans/` on `public/main`. That's intentional and only affects `public/main`. The original location on `master` is unchanged.

- [ ] **Step 1: Move the spec directory**

```bash
mkdir -p C:/dev/CAIMS/docs/design
git -C C:/dev/CAIMS mv docs/superpowers/specs/2026-04-30-cognee-mcp-deployment-design.md docs/design/
git -C C:/dev/CAIMS mv docs/superpowers/specs/2026-04-30-memory-harmony-v0.2-design.md docs/design/
git -C C:/dev/CAIMS mv docs/superpowers/specs/2026-04-30-public-release-design.md docs/design/
```

- [ ] **Step 2: Move the plans directory**

```bash
mkdir -p C:/dev/CAIMS/docs/plans
git -C C:/dev/CAIMS mv docs/superpowers/plans/2026-04-30-cognee-mcp-deployment.md docs/plans/
git -C C:/dev/CAIMS mv docs/superpowers/plans/2026-04-30-memory-harmony-v0.2.md docs/plans/
git -C C:/dev/CAIMS mv docs/superpowers/plans/2026-04-30-public-release.md docs/plans/
```

- [ ] **Step 3: Remove the now-empty `superpowers/` parent**

```bash
rmdir C:/dev/CAIMS/docs/superpowers/specs C:/dev/CAIMS/docs/superpowers/plans C:/dev/CAIMS/docs/superpowers
```

If any of those directories aren't empty (untracked files), inspect and decide whether to keep or remove. Do NOT use `rm -rf`.

- [ ] **Step 4: Add preservation header to each moved file**

For each of the 6 moved files, prepend a one-line note. Use Edit to insert immediately after the H1 title line:

```markdown
> _Originally drafted during private development; preserved here as design reference._
```

- [ ] **Step 5: Update internal links**

Files that reference the old `docs/superpowers/...` paths must be updated to the new `docs/design/...` and `docs/plans/...` paths. Find them:

```bash
grep -rn "docs/superpowers/" C:/dev/CAIMS/ --include="*.md"
```

Update each reference. Likely candidates: `README.md`, `AGENTS.md`, the design specs and plans themselves (cross-references between v0.1 and v0.2 docs).

- [ ] **Step 6: Verify**

```bash
ls C:/dev/CAIMS/docs/design/   # should list 3 specs
ls C:/dev/CAIMS/docs/plans/    # should list 3 plans
ls C:/dev/CAIMS/docs/superpowers/ 2>&1   # should error: no such directory
grep -rn "docs/superpowers/" C:/dev/CAIMS/ --include="*.md"   # should be empty
```

- [ ] **Step 7: Commit**

```bash
git -C C:/dev/CAIMS add -A docs/
git -C C:/dev/CAIMS add README.md AGENTS.md   # only if internal links were updated
git -C C:/dev/CAIMS commit -m "docs: move design specs and plans out of superpowers/ namespace"
```

---

## Task 10: Create the public GitHub repo

**Files:** none locally; creates a new remote repo

- [ ] **Step 1: Create the repo via `gh`**

```bash
gh repo create rsx129921/cooperative-ai-memory \
    --public \
    --description "Local Docker stack for persistent, project-aware memory in Claude Code (Cognee + Neo4j + MCP). Multi-provider, runs entirely on your workstation."
```

We deliberately omit `--license apache-2.0` — see the design spec for the rationale (avoids a remote initial commit that would conflict with our local first commit).

Expected: command outputs the URL of the new repo. If it errors with "already exists" or "name already taken", stop and ask the user.

- [ ] **Step 2: Verify the repo is empty**

```bash
gh api repos/rsx129921/cooperative-ai-memory/commits 2>&1 | head -5
```

Expected: a "Git Repository is empty" error response. If commits already exist on the remote, `gh repo create` may have auto-initialized — investigate before pushing.

---

## Task 11: Add `public` remote and push `public/main`

**Files:**
- Modify: `C:/dev/CAIMS/.git/config` (via `git remote add`)

- [ ] **Step 1: Confirm we're on `public/main`**

```bash
git -C C:/dev/CAIMS rev-parse --abbrev-ref HEAD
```

Expected: `public/main`. If not, `git checkout public/main` first.

- [ ] **Step 2: Add the public remote**

```bash
git -C C:/dev/CAIMS remote add public git@github.com:rsx129921/cooperative-ai-memory.git
git -C C:/dev/CAIMS remote -v
```

Expected: both `origin` (the private repo) and `public` (the new public repo) appear.

If you prefer HTTPS over SSH, use `https://github.com/rsx129921/cooperative-ai-memory.git` instead. SSH is recommended if your `gh auth login` already configured it.

- [ ] **Step 3: Push**

```bash
git -C C:/dev/CAIMS push -u public public/main:main
```

Expected: a normal push output ending with "Branch 'public/main' set up to track 'public/main' from 'public'." (or similar — `gh` will show "main" on the remote side regardless).

If the push is rejected, do NOT force-push. Diagnose:
```bash
git -C C:/dev/CAIMS fetch public
git -C C:/dev/CAIMS log public/main..public/main 2>/dev/null   # check for divergence
```
And ask the user before any forceful resolution.

---

## Task 12: Verify on GitHub

**Files:** none

- [ ] **Step 1: Open the repo in browser**

```bash
gh repo view rsx129921/cooperative-ai-memory --web
```

Visual checks (manual):
- Repo is **Public** (not Private).
- License sidebar shows **Apache-2.0**.
- Default branch is **main**.
- README renders without broken images or links.
- File tree shows `LICENSE`, `README.md`, `AGENTS.md`, `examples/env/`, `docs/design/`, `docs/plans/`, `hooks/`.
- No `docs/superpowers/` directory visible.

- [ ] **Step 2: Confirm the leaked hostname is absent from the public history**

```bash
gh api -H "Accept: application/vnd.github.cloak-preview" \
    /search/commits?q=repo:rsx129921/cooperative-ai-memory+elo-azure-openai 2>&1 | head -30
```

Expected: `total_count: 0`. (GitHub's commit search API requires the cloak preview header.)

- [ ] **Step 3: Spot-check `.env.example` content on the remote**

```bash
gh api repos/rsx129921/cooperative-ai-memory/contents/.env.example --jq '.content' | base64 -d | head -20
```

Expected: the provider-neutral `.env.example` content from Task 5. No Azure hostname, no `gpt-5.4`.

---

## Task 13: Fresh-clone smoke test

**Files:** scratch directory only

- [ ] **Step 1: Clone the public repo into `/tmp`**

```bash
rm -rf /tmp/caims-pubtest
git clone https://github.com/rsx129921/cooperative-ai-memory.git /tmp/caims-pubtest
cd /tmp/caims-pubtest
```

- [ ] **Step 2: Walk the README install path mentally**

Read `/tmp/caims-pubtest/README.md`. Walk through "First-time setup" line by line. For each command, confirm:
- The command is copy-pasteable as written.
- File paths referenced exist (`examples/env/openai.env`, `.env.example`, etc.).
- No `C:/dev/CAIMS` survives.
- The CAIMS_HOME `export` step (added in Task 7) is the very first step.

- [ ] **Step 3: Test the env-template copy step**

```bash
cd /tmp/caims-pubtest
export CAIMS_HOME="$(pwd)"
cp examples/env/openai.env .env
head -15 .env
```

Expected: a copy of `openai.env` in `.env` with empty `LLM_API_KEY=sk-...` placeholder visible.

- [ ] **Step 4: Confirm hooks resolve correctly outside the original repo**

```bash
bash /tmp/caims-pubtest/hooks/preload-cognee-context.sh ; echo "exit:$?"
```

Expected: exit 0 with no output (no Neo4j running, so silent fail per design — but the script must not error on its own path resolution).

If anything is off in steps 2-4, return to the relevant task (5/6/7) on `public/main` in `C:/dev/CAIMS`, fix, amend the relevant commit (or add a new "fix:" commit), and `git push public public/main:main` again. Then re-run this smoke test.

- [ ] **Step 5: Cleanup**

```bash
rm -rf /tmp/caims-pubtest
```

---

## Task 14: User-side aftercare (informational — no code action by the engineer)

This is a checklist to surface to the user after Task 13 succeeds. Do not run these — they are user actions involving live credentials.

- [ ] **Notify the user that the public release is live** at `https://github.com/rsx129921/cooperative-ai-memory`.

- [ ] **Surface the rotation reminders:**

> The Azure API key in your local `.env` (`6myxmyZg...` and the Neo4j password (`xVltSO...`) were never committed, but they were visible to the session that built this release. Defensive practice is to rotate both:
>
> **Azure key:** Azure portal → resource → Keys and Endpoint → Regenerate Key 1 → update `.env` → `docker compose up -d --force-recreate cognee-mcp`.
>
> **Neo4j password (graph-preserving route):**
> ```bash
> docker compose exec neo4j cypher-shell -u neo4j -p '<old-password>' \
>   "ALTER USER neo4j SET PASSWORD '<new-password>'"
> ```
> Then update `GRAPH_DATABASE_PASSWORD` in `.env` and `docker compose up -d --force-recreate cognee-mcp` (Neo4j keeps the live password). The `cognee-mcp` container has the old password baked into its env — `--force-recreate` reloads it.

- [ ] **Document the future cross-publish workflow** (suggest adding to a CONTRIBUTING-style note when you do your first sync — not now, while the workflow is hypothetical):
> When you make a `master` commit you want public, cherry-pick it onto `public/main`:
> ```bash
> git checkout public/main
> git cherry-pick <commit-from-master>
> # resolve conflicts if any (likely if the commit touches files we genericized)
> git push public public/main:main
> git checkout master
> ```

---

## Self-review checklist (for the implementing engineer)

After completing all tasks, run:

```bash
# 1. Both branches still exist locally
git -C C:/dev/CAIMS branch --list 'master' 'public/main'

# 2. master history is unmodified (count of historical Azure hostname mentions)
git -C C:/dev/CAIMS log master -p -- .env.example | grep -c "elo-azure-openai"
# Expected: same number as the pre-rewrite baseline from Task 2 Step 3.

# 3. public/main has zero historical mentions
git -C C:/dev/CAIMS log public/main -p -- .env.example | grep -c "elo-azure-openai"
# Expected: 0.

# 4. Both remotes are configured
git -C C:/dev/CAIMS remote -v
# Expected: origin (the private repo) and public (cooperative-ai-memory).

# 5. The remote default branch is main and the repo is public
gh repo view rsx129921/cooperative-ai-memory --json visibility,defaultBranchRef
# Expected: visibility=PUBLIC, defaultBranchRef.name=main.
```

If any of these fail, return to the offending task and fix before declaring the release done.
