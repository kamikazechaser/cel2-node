# cel2-node

> For Celo before the L2 transition, refer to the `celo-old` branch.

This repository runs a Celo mainnet node only. The execution client is
[op-reth](https://github.com/celo-org/celo-kona) (`celo-reth`); op-geth is no
longer used.

## Celo Mainnet System Requirements

- At least 16 GB RAM
- Full node: at least 1 TB SSD
  - Snapshot: ~215 GB download / ~355 GB extracted, plus growth
- Archive node or challenger: at least 2 TB SSD
  - Snapshot: ~390 GB download / ~1.35 TB extracted, plus continuous growth

Snapshot sizes change over time. Confirm current sizes at
<https://snapshots.celo.org> before provisioning a server.

## Features

- Snapshot-based bootstrap by default (op-reth has no snap sync)
- Environment configuration plus `reth.toml` tuning
- Metrics enabled on dedicated loopback ports
- Optional VictoriaMetrics or OpenTelemetry collection
- Larger execution-layer peer set to prioritize liveness
- Caddy-managed HTTPS and WebSocket RPC endpoints
- Separate archive-node and challenger Compose overlays

## Firewall

Allow:

- `30303/tcp` and `30303/udp` for op-reth P2P
- `9222/tcp` and `9222/udp` for op-node P2P
- `80/tcp` and `443/tcp` when using Caddy

RPC, engine, and metrics ports are bound to loopback by default.

## Full Node Setup

These steps assume Ubuntu or Debian:

```bash
apt update && apt upgrade --yes
apt install curl chrony git xxd

curl -fsSL https://get.docker.com | bash

git clone https://github.com/grassrootseconomics/cel2-node.git
cd cel2-node

chmod +x bootstrap.sh
./bootstrap.sh
cp .env.example .env

# Set this node's public IP and RPC domains. Keep .env local to the node.
vi .env

# Review the shared mainnet configuration. For production, use reliable L1
# execution and beacon endpoints.
vi op-reth.env
vi op-node.env
vi eigenda-proxy.env
vi reth.toml

# The first start downloads and imports the full snapshot before op-reth binds
# its engine port. op-node is restarted automatically until the engine is ready.
docker compose up -d
docker compose logs -f op-reth
```

At startup, the tracked `reth.toml` template is copied into the writable data
directory. This lets celo-reth persist its `--full` pruning preset without
making the Git checkout dirty.

Check synchronization (`false` means synchronized to the current tip):

```bash
curl -X POST \
  -H 'Content-Type: application/json' \
  --data '{"jsonrpc":"2.0","method":"eth_syncing","params":[],"id":1}' \
  http://localhost:8545
```

The same Compose project manages op-reth, op-node, EigenDA, Caddy, and the
`cel2` network:

```bash
docker compose up -d
docker compose up -d --force-recreate
docker compose down
```

Caddy serves the HTTPS and WebSocket domains configured in the node-local
`.env`. Service logs use bounded rotation (three 50 MB files per container).
See `metrics/` for optional collectors; they are not part of the main Compose
project.

## Archive Node

The archive overlay uses `NODE_TYPE=archive`, `reth-archive.toml`, and a
separate `archive-data/` directory. This separation is required: a pruned full
datadir cannot be converted into a complete archive datadir.

```bash
docker compose \
  -f docker-compose.yaml \
  -f docker-compose.archive.yaml \
  up -d

docker compose \
  -f docker-compose.yaml \
  -f docker-compose.archive.yaml \
  logs -f op-reth
```

On an empty `archive-data/` directory, the first start downloads the archive
snapshot. Do not start this flavour without enough space for the extracted
snapshot and continued growth. Always include the archive overlay when running
`up`, `down`, or `--force-recreate` for an archive node.

## Challenger

The challenger must run against the locally derived archive node. Historical
proofs on a full node are not a replacement for archive history.

First edit `op-succinct-challenger.env`:

```bash
vi op-succinct-challenger.env
```

Set a funded, authorized `PRIVATE_KEY` and use trusted L1 RPC infrastructure.
The default keeps monitor-only mode enabled. Only set
`DISABLE_MONITOR_ONLY=true` after verifying the key, permissions, funding, and
archive synchronization.

Start the archive and challenger overlays together:

```bash
docker compose \
  -f docker-compose.yaml \
  -f docker-compose.archive.yaml \
  -f docker-compose.challenger.yaml \
  up -d

docker compose \
  -f docker-compose.yaml \
  -f docker-compose.archive.yaml \
  -f docker-compose.challenger.yaml \
  logs -f op-succinct-challenger
```

The challenger pairs `L2_RPC` with the local op-node (`L2_NODE_RPC`), which
runs with SafeDB at `shared/safedb`. SafeDB history must cover the whole
challenge window. It is not backfilled and an execution-layer sync can clear
it, so games older than the history go unchallenged until coverage builds up.

When upgrading, pull this repository before pulling images, then recreate
op-node and the challenger.

The challenger metrics endpoint is bound to `127.0.0.1:9093`.

## License

[LGPL-3.0](COPYING.LESSER)
