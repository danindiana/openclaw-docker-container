<p align="center">
  <img src="assets/logo.svg" alt="openclaw-docker-container logo" width="480">
</p>

<p align="center">
  <img alt="license" src="https://img.shields.io/badge/license-MIT-blue.svg">
  <img alt="platform" src="https://img.shields.io/badge/platform-Linux-informational">
  <img alt="made-with-docker" src="https://img.shields.io/badge/made%20with-Docker-2496ED">
  <img alt="openclaw" src="https://img.shields.io/badge/OpenClaw-2026.9.8-ff3d9a">
  <img alt="made-with-claude-code" src="https://img.shields.io/badge/made%20with-Claude%20Code-d97757">
  <img alt="diagrams" src="https://img.shields.io/badge/diagrams-8%20%C3%97%202%20formats-orange">
  <img alt="rendered-with" src="https://img.shields.io/badge/rendered%20with-Graphviz-2e8b57">
  <a href="https://github.com/danindiana/openclaw-docker-container/actions/workflows/verify-diagrams.yml"><img alt="CI" src="https://github.com/danindiana/openclaw-docker-container/actions/workflows/verify-diagrams.yml/badge.svg"></a>
  <img alt="last-commit" src="https://img.shields.io/github/last-commit/danindiana/openclaw-docker-container">
  <img alt="repo-size" src="https://img.shields.io/github/repo-size/danindiana/openclaw-docker-container">
</p>

# openclaw-docker-container

[OpenClaw](https://openclaw.ai/) is an agent harness: a gateway process that gives LLM agents shell,
file and browser tools. On one Linux workstation it had been installed on the host with no service
manager, so `openclaw gateway status` reported **"Service unit not found"**, and whenever the gateway
did run, its agents ran as the host user with full access to that user's home directory. This repo
documents moving the whole gateway into a hardened Docker container: it gets a real restart lifecycle,
a read-only filesystem, and an egress policy that blocks the LAN while leaving the internet and the
host's Ollama reachable.

Every claim below comes from commands actually run on the machine on 2026-10-06. Things that were
**not** tested are called out explicitly.

## Contents

- [The problem](#the-problem)
- [Design choice: whole gateway vs built-in sandbox](#design-choice-whole-gateway-vs-built-in-sandbox)
- [The container](#the-container)
- [Network and egress policy](#network-and-egress-policy)
- [State and config migration](#state-and-config-migration)
- [Findings along the way](#findings-along-the-way)
- [qwen3.5:9b at full context](#qwen359b-at-full-context)
- [Neon lobster splash](#neon-lobster-splash)
- [Verification](#verification)
- [Rollback](#rollback)
- [Not tested](#not-tested)
- [Reproducing](#reproducing)
- [Diagrams](#diagrams)
- [License](#license)

## The problem

The original install used `--skip-daemon` on purpose: an on-demand gateway with no daemon and no
channels keeps the attack surface small. The cost was that "no gateway service" was the permanent state,
the gateway did not survive a reboot, and the agents' tools ran with the host user's full privileges.

See [`diagrams/01_before_after`](diagrams/01_before_after.svg).

## Design choice: whole gateway vs built-in sandbox

OpenClaw also ships a Docker-based `sandbox` mode (`openclaw sandbox list|explain|recreate`) that runs
only tool execution in containers while the gateway, its token and its config stay on the host. This
setup instead puts the **entire gateway and its agents** in one container, which isolates the token and
config as well and gives the gateway a proper `--restart unless-stopped` lifecycle. Combining both
would need Docker-in-Docker or a mounted Docker socket, which would weaken the isolation, so it was not
done.

## The container

`scripts/Dockerfile` builds `openclaw-sandbox:latest` from `node:26-slim` with a pinned
`openclaw@2026.9.8`, plus `git curl ripgrep jq`, running as the non-root `node` user.
`scripts/run.sh` starts it with:

| Flag | Effect |
|---|---|
| `--read-only` + tmpfs `/tmp`, `/home/node/.cache` | root filesystem cannot be modified |
| `--cap-drop ALL`, `no-new-privileges` | no capabilities, no setuid escalation |
| `--pids-limit 512`, `--memory 4g` | contains runaway processes |
| `-p 127.0.0.1:18789:18789` | gateway is not reachable from the LAN |
| `-v <state dir>:/home/node/.openclaw` | the only host path the agents can see |
| `--network openclaw-sbx` | the egress policy below |
| `--restart unless-stopped` | survives crashes and daemon restarts |

See [`diagrams/03_hardening_flags`](diagrams/03_hardening_flags.svg) and
[`diagrams/04_dockerfile_layers`](diagrams/04_dockerfile_layers.svg).

The first start looped with `Unable to create fallback OpenClaw temp dir: /home/node/.cache/openclaw-1000`.
The read-only root filesystem left nowhere to write; the `--tmpfs /home/node/.cache` flag fixes it
([`diagrams/05_deployment_sequence`](diagrams/05_deployment_sequence.svg)).

## Network and egress policy

A dedicated bridge network, `openclaw-sbx` (172.31.0.0/24), is filtered by an iptables chain,
`OPENCLAW-SBX-EGRESS`, jumped to from `DOCKER-USER`. It rejects `10/8`, `172.16/12`, `192.168/16`,
`169.254/16` and `100.64/10` (LAN, other containers, cloud metadata, CGNAT) and returns for everything
else, so the internet stays open. A oneshot systemd unit (`scripts/openclaw-sandbox-egress.*`) re-applies
the chain whenever Docker starts. Host Ollama is reached via `host.docker.internal` (the host-gateway
address); that traffic takes the host's INPUT path rather than FORWARD, so it is governed by UFW, with a
single rule allowing the container subnet to port 11434/tcp.

See [`diagrams/02_network_egress`](diagrams/02_network_egress.svg).

## State and config migration

The container uses a **copy** of the original state directory (the original is untouched, for rollback).
Paths are rewritten to `/home/node/...`, the Ollama `baseUrl` becomes
`http://host.docker.internal:11434`, and `gateway.bind` becomes `lan` *inside* the container
(the host publish remains loopback-only). Exact changed keys are in
[`scripts/config-diff.md`](scripts/config-diff.md). The gateway token and the config file itself are
deliberately not in this repo.

## Findings along the way

- **The configured primary model no longer existed.** `qwen3-coder:30b-a3b-q8_0` returns a 404 from
  Ollama, so agent turns were already failing before the migration. This is independent of Docker.
- **The model list was frozen at onboarding.** 35 entries had been written into the config in September;
  20 were no longer on disk and 16 models that are on disk were missing. Clearing the static list lets
  OpenClaw discover models from Ollama at runtime (30 chat/vision models, matching disk;
  the embedding model is not listed). The trade-off: discovered models all default to
  `contextTokens` 32768, so per-model overrides must be re-added by hand.
  See [`diagrams/06_model_list_drift`](diagrams/06_model_list_drift.svg).
- **A Docker daemon restart stops containers that have no restart policy.** The test restart also
  stopped an unrelated sandbox container on the same host that was not configured with one.
- OpenClaw logs a warning that it cannot verify the origin of one installed plugin (DuckDuckGo). Not
  investigated here.

## qwen3.5:9b at full context

`qwen3.5:9b-vram-fit` is a locally derived Ollama tag (`num_ctx 262144`, `num_batch 1024`) of
`qwen3.5:9b`, whose native context is 262144 tokens. An override entry sets OpenClaw's `contextWindow`
and `contextTokens` to 262144, `maxTokens` to 8192 and `reasoning` off, and the model is the primary.
Observed: an agent turn that used the shell tool succeeded, and `ollama ps` showed 100% GPU at context
262144 (about 16 GB loaded). Reasoning is off because earlier testing of this model family found
reasoning-only stalls with thinking enabled; that comes from separate prior testing, not from this
migration. See [`diagrams/07_qwen35_context`](diagrams/07_qwen35_context.svg).

## Neon lobster splash

OpenClaw's own banner only draws an ASCII lobster on a pseudo-random day (about 1 in 16, by date hash)
and has no first-run splash. The host wrapper in `scripts/openclaw-wrapper.sh` (which forwards
`openclaw ...` into the container with `docker exec`) prints a neon lobster once per container start,
detected by comparing the container's start time with a stamp file. It prints only on an interactive
terminal and is suppressed by `NO_COLOR` or `OPENCLAW_HIDE_BANNER`.

## Verification

Observed on 2026-10-06:

| Check | Result |
|---|---|
| host to `127.0.0.1:18789` | HTTP 200 |
| container to host Ollama `/api/tags` | HTTP 200 |
| container to internet | HTTP 200 |
| container to LAN gateway, LAN camera, `169.254.169.254` | blocked |
| container to host Tika and Meilisearch ports | blocked |
| agent shell tool | runs as `node`; the host home directory does not exist in the container |
| `systemctl restart docker` | container and egress chain came back; LAN still blocked, Ollama still reachable |

See [`diagrams/08_verification_matrix`](diagrams/08_verification_matrix.svg).

## Rollback

Stop and remove the container (`docker rm -f openclaw`), restore the original wrapper, and the
untouched host install and its state directory are exactly as they were. The egress unit, network and
UFW rule can be removed with `systemctl disable --now openclaw-sandbox-egress`,
`docker network rm openclaw-sbx` and `ufw delete allow ...`.

## Not tested

- A full machine reboot (only a Docker daemon restart was exercised).
- IPv6 egress.
- Browser/desktop tools, which would need a heavier image.

## Reproducing

```bash
docker build -t openclaw-sandbox:latest scripts/
sudo install -m 755 scripts/openclaw-sandbox-egress.sh /usr/local/sbin/
sudo install -m 644 scripts/openclaw-sandbox-egress.service /etc/systemd/system/
sudo systemctl daemon-reload && sudo systemctl enable --now openclaw-sandbox-egress
sudo ufw allow from 172.31.0.0/24 to any port 11434 proto tcp
STATE=/path/to/state-copy scripts/run.sh   # state dir must be owned by uid 1000
```

## Diagrams

| # | Diagram | What it shows |
|---|---|---|
| 01 | [`before_after`](diagrams/01_before_after.svg) | Host on-demand gateway vs container |
| 02 | [`network_egress`](diagrams/02_network_egress.svg) | Egress chain, UFW and the host-gateway path |
| 03 | [`hardening_flags`](diagrams/03_hardening_flags.svg) | Each `docker run` flag and what it limits |
| 04 | [`dockerfile_layers`](diagrams/04_dockerfile_layers.svg) | Image layers |
| 05 | [`deployment_sequence`](diagrams/05_deployment_sequence.svg) | Steps, including the read-only rootfs failure |
| 06 | [`model_list_drift`](diagrams/06_model_list_drift.svg) | Frozen list vs runtime discovery |
| 07 | [`qwen35_context`](diagrams/07_qwen35_context.svg) | The 262144-token primary model setup |
| 08 | [`verification_matrix`](diagrams/08_verification_matrix.svg) | Allowed and blocked probes |
| 09 | [`netrepair_architecture`](diagrams/09_netrepair_architecture.svg) | The narrow socket door from sandbox to host networking |
| 10 | [`netrepair_request_flow`](diagrams/10_netrepair_request_flow.svg) | One request: verb check, health gate, cooldown, audit log |
| 11 | [`netrepair_verb_ladder`](diagrams/11_netrepair_verb_ladder.svg) | Repair verbs, least to most disruptive (not yet exercised in a real outage) |
| 12 | [`privilege_options`](diagrams/12_privilege_options.svg) | Rejected privilege grants vs the chosen socket helper |
| 13 | [`update_failure_chain`](diagrams/13_update_failure_chain.svg) | Why `/update` in the UI fails by design |
| 14 | [`upgrade_and_rollback`](diagrams/14_upgrade_and_rollback.svg) | Upgrade by image rebuild, with rollback |

Each diagram ships as `.dot`, `.png` and `.svg`. Re-render with:

```bash
dot -Tpng -Gdpi=160 diagrams/01_before_after.dot -o diagrams/01_before_after.png
dot -Tsvg diagrams/01_before_after.dot -o diagrams/01_before_after.svg
```

CI re-renders every `.dot` on push and fails if a committed SVG has drifted from its source.

## Optional: host network repair from inside the sandbox

See [`docs/netrepair.md`](docs/netrepair.md): a root helper behind a read-only unix socket with a fixed verb list, so the agent can repair host networking after an outage without any added container privileges.

## License

[MIT](LICENSE)
