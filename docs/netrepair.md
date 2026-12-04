# netrepair: letting a sandboxed agent fix host networking without giving it the host

The gateway container is deliberately powerless: read-only root, `--cap-drop ALL`, `no-new-privileges`, LAN-blocked egress. That is the right default, but it raises a question: **if the host loses network connectivity and has to be repaired from the CLI, can the agent help?**

The tempting answer (`--net=host`, `--cap-add NET_ADMIN`, `--privileged`, sudo) throws away the hardening this repo exists to show. An agent with those can rewrite routes, firewall rules and DNS for the whole machine.

## Design: a narrow door, not a bigger room

```
 container (uid 1000, ro rootfs, no caps)            host
 ┌───────────────────────────────┐          ┌─────────────────────────────┐
 │ netrepair <verb>              │  unix    │ netrepaird (root, systemd)  │
 │   └─ /run/netrepair:ro ───────┼─socket──▶│  fixed verb table, no args  │
 └───────────────────────────────┘          │  health gate + cooldown     │
                                            │  journal log per request    │
                                            └─────────────────────────────┘
```

* **Transport**: a Unix socket (`/run/netrepair/netrepair.sock`, mode 0660, group = the container's uid/gid). Mounted `:ro` into the container. It works with the network completely down, because it never touches the network.
* **Fixed verbs, no arguments**: `diag` (read-only), `flush-dns`, `restart-resolved`, `dhcp-renew`, `nm-reconnect`, `restore-lan`, `restart-networkmanager`, `nic-bounce`. Anything else is rejected, so there is nothing to inject into.
* **Health gate**: repair verbs are refused while gateway + internet + DNS all work. The agent can only act when something is actually broken.
* **Rate limit**: one mutating action per 60 s, serialised under a lock, followed by an automatic `diag` so the agent sees the effect before choosing the next step.
* **Audit**: every request is logged with the caller's PID/uid (`journalctl -u netrepair`).
* **Out of scope on purpose**: the firewall, SSH and config files. If a fix needs those, the agent is told to stop and report.

## Install

```bash
sudo install -m 0755 scripts/netrepair/netrepaird /usr/local/sbin/netrepaird
sudo install -m 0644 scripts/netrepair/netrepair.service /etc/systemd/system/
sudo systemctl daemon-reload && sudo systemctl enable --now netrepair
```

`scripts/run.sh` already mounts `/run/netrepair` read-only. Put the client in the state folder where the agent can run it:

```bash
mkdir -p "$STATE/bin" && install -m 0755 scripts/netrepair/netrepair.js "$STATE/bin/netrepair"
# agent: node /home/node/.openclaw/bin/netrepair diag
```

Edit the constants at the top of `netrepaird` (`IFACE`, `CON`, `GW`) for your host, and adjust the socket group (`os.chown(SOCK, 0, 1000)`) if your container user is not uid/gid 1000. `restore-lan` calls a host-specific script (`/usr/local/sbin/lan_preferred_bootstrap.sh`); delete that verb if you do not have one.

## Verified

* Host client, a throwaway container with the exact hardening flags, the live container, and the agent itself running `netrepair diag` (the agent summarised the output correctly).
* Repair verbs are refused while the network is healthy; an unknown verb (`rm -rf /`) is rejected; every request shows in the journal.
* **Not verified:** a repair verb executing during a genuine outage. Only the refuse-when-healthy path has been exercised.

## Related: `/update` inside the container

OpenClaw's in-UI `/update` cannot work here (the install dir is read-only, `EACCES`), and the UI reports it as "couldn't produce or deliver a reply". That is expected, not a bug. Upgrade by bumping the version pinned in `scripts/Dockerfile`, rebuilding, and re-running `scripts/run.sh`. State is bind-mounted and survives, but a large version jump migrates the state databases in place (one-way), so back up the state folder first and keep the previous image tagged for rollback.
