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
