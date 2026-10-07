# Config changes (container copy of `openclaw.json`)

Only the changed keys are shown. The gateway token and everything else is deliberately omitted.

| Key | Host original | Container copy | Why |
|---|---|---|---|
| `agents.defaults.workspace`, `agentDir` | `/home/<user>/.openclaw/...` | `/home/node/.openclaw/...` | container user's home |
| `models.providers.ollama.baseUrl` (x2) | `http://127.0.0.1:11434` | `http://host.docker.internal:11434` | reach host Ollama via host-gateway |
| `gateway.bind` | `loopback` | `lan` | container-internal; host publish is still `127.0.0.1` only |
| `agents.defaults.model.primary` | `ollama/qwen3-coder:30b-a3b-q8_0` (tag gone from Ollama) | `ollama/qwen3.5:9b-vram-fit` | working model |
| `models.providers.ollama.models` | 35 frozen entries from onboarding | one override entry (below) | rely on runtime discovery |

```json
{ "id": "qwen3.5:9b-vram-fit", "reasoning": false, "input": ["text","image"],
  "contextWindow": 262144, "contextTokens": 262144, "maxTokens": 8192,
  "compat": { "supportsTools": true, "supportsUsageInStreaming": true,
              "supportsJsonSchemaResponseFormat": true } }
```
