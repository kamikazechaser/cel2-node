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
- Environment configuration plus writable `reth.toml` tuning
- Metrics enabled on dedicated loopback ports
- Optional VictoriaMetrics or OpenTelemetry collection
- Larger execution-layer peer set to prioritize liveness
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

docker network create cel2
chmod +x start-op-reth.sh bootstrap.sh
./bootstrap.sh

# Review the mainnet configuration. For production, use reliable L1 execution
# and beacon endpoints and set OP_RETH__NAT=extip:<public-ip>.
vi op-reth.env
vi op-node.env
vi eigenda-proxy.env
vi reth.toml

# The first start downloads and imports the full snapshot before op-reth binds
# its engine port. op-node is restarted automatically until the engine is ready.
docker compose up -d
docker compose logs -f op-reth
```

`reth.toml` is intentionally writable because celo-reth persists the selected
`--full` pruning preset into it during startup. It may normalize the file and
remove comments.

Check synchronization (`false` means synchronized to the current tip):

```bash
curl -X POST \
  -H 'Content-Type: application/json' \
  --data '{"jsonrpc":"2.0","method":"eth_syncing","params":[],"id":1}' \
  http://localhost:8545
```

To expose RPC through Caddy, update `caddy/Caddyfile`, then run:

```bash
cd caddy
docker compose up -d
```

See `metrics/` for the optional VictoriaMetrics and OpenTelemetry collectors.

## Archive Node

The archive overlay uses `NODE_TYPE=archive`, `reth-archive.toml`, and a
separate `archive-data/` directory. This separation is required: a pruned full
datadir cannot be converted into a complete archive datadir.

```bash
docker compose \
  -f docker-compose.yaml \
  -f docker-compose.archive.yaml \
  up -d

docker compose logs -f op-reth
```

On an empty `archive-data/` directory, the first start downloads the archive
snapshot. Do not start this flavour without enough space for the extracted
snapshot and continued growth.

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

The challenger metrics endpoint is bound to `127.0.0.1:9093`.

## License

[LGPL-3.0](COPYING.LESSER)
