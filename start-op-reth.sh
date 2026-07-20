#!/bin/sh
set -e

DATADIR=/reth
PROOFS_STORAGE_PATH=/proofs

if [ ! -s "/shared/jwt.txt" ]; then
  echo "Creating JWT..."
  mkdir -p /shared
  od -An -N32 -tx1 /dev/urandom | tr -d ' \n' > /shared/jwt.txt
fi

if [ -d "$DATADIR/geth" ]; then
  echo "The directory at DATADIR_PATH contains op-geth data, which op-reth cannot use."
  echo "Point DATADIR_PATH at an empty directory to sync from scratch."
  exit 1
fi

if [ "$OP_RETH__SNAPSHOT" = "true" ] && [ ! -d "$DATADIR/db" ]; then
  SNAPSHOT_PRESET="--${NODE_TYPE:-full}"
  echo "No data in $DATADIR; downloading ${SNAPSHOT_PRESET} snapshot for ${OP_RETH__CHAIN}..."
  celo-reth download --datadir="$DATADIR" --chain="$OP_RETH__CHAIN" "$SNAPSHOT_PRESET"
fi

if [ -n "$OP_RETH__HISTORICAL_RPC" ] || [ -n "$HISTORICAL_RPC_DATADIR_PATH" ] ; then
  export EXTENDED_ARG="${EXTENDED_ARG:-} --rollup.historicalrpc=${OP_RETH__HISTORICAL_RPC:-http://historical-rpc-node:8545}"
fi

if [ -n "$OP_RETH__TRUSTED_PEERS" ]; then
  export EXTENDED_ARG="${EXTENDED_ARG:-} --trusted-peers=$OP_RETH__TRUSTED_PEERS"
fi

# Archive mode is represented by the absence of a pruning preset.
if [ "$NODE_TYPE" != "archive" ]; then
  export EXTENDED_ARG="${EXTENDED_ARG:-} --${NODE_TYPE:-full}"
fi

# Anchoring proofs at genesis causes StateRootMismatch errors. The static-file
# header range gives the real head; static-file names may overshoot it.
if [ "$OP_RETH__PROOFS_HISTORY_ENABLED" = "true" ]; then
  PROOFS_READY=false
  RANGE="$(celo-reth db --datadir="$DATADIR" --chain="$OP_RETH__CHAIN" stats 2>/dev/null |
    grep -E '^\|[[:space:]]*Headers[[:space:]]*\|[[:space:]]*[0-9]+\.\.=[0-9]+' |
    grep -oE '[0-9]+\.\.=[0-9]+' | head -1 || true)"
  GENESIS_BLOCK="$(printf '%s' "$RANGE" | grep -oE '[0-9]+' | head -1)"
  HEAD_BLOCK="$(printf '%s' "$RANGE" | grep -oE '[0-9]+' | tail -1)"
  if [ -n "$HEAD_BLOCK" ] && [ -n "$GENESIS_BLOCK" ] && [ "$HEAD_BLOCK" -gt "$GENESIS_BLOCK" ]; then
    echo "Datadir synced past genesis (head ${HEAD_BLOCK} > genesis ${GENESIS_BLOCK}); ensuring proofs history is initialized (idempotent)..."
    if celo-reth proofs init --datadir="$DATADIR" --chain="$OP_RETH__CHAIN" --proofs-history.storage-path="$PROOFS_STORAGE_PATH" --proofs-history.storage-version=v2; then
      PROOFS_READY=true
    else
      echo "ERROR: 'celo-reth proofs init' failed; starting op-reth WITHOUT historical proofs. Investigate and restart to retry."
    fi
  else
    echo "WARNING: op-reth datadir is not synced past genesis yet (head=${HEAD_BLOCK:-unknown}); skipping proofs history."
    echo "WARNING: op-reth will start without it. Once it has synced, restart to initialize and enable proofs."
  fi
  if [ "$PROOFS_READY" = "true" ]; then
    export EXTENDED_ARG="${EXTENDED_ARG:-} --proofs-history --proofs-history.storage-path=$PROOFS_STORAGE_PATH --proofs-history.storage-version=v2 --proofs-history.window=${OP_RETH__PROOFS_HISTORY_WINDOW:-1296000}"
    echo "Historical proofs enabled (storage=$PROOFS_STORAGE_PATH, window=${OP_RETH__PROOFS_HISTORY_WINDOW:-1296000}); starting op-reth..."
  fi
fi

cp /config/reth.toml "$DATADIR/reth.toml"

exec celo-reth node \
  --config="$DATADIR/reth.toml" \
  --chain="$OP_RETH__CHAIN" \
  --datadir="$DATADIR" \
  --storage.v2=true \
  --http \
  --http.corsdomain="*" \
  --http.addr=0.0.0.0 \
  --http.port=8545 \
  --http.api=web3,debug,eth,txpool,net \
  --ws \
  --ws.addr=0.0.0.0 \
  --ws.port=8546 \
  --ws.origins="*" \
  --ws.api=debug,eth,txpool,net,web3 \
  --metrics=0.0.0.0:9090 \
  --authrpc.addr=0.0.0.0 \
  --authrpc.port=8551 \
  --authrpc.jwtsecret=/shared/jwt.txt \
  --rollup.sequencer="$OP_RETH__SEQUENCER_URL" \
  --rollup.disable-tx-pool-gossip \
  --bootnodes="$OP_RETH__BOOTNODES" \
  --port=30303 \
  --discovery.port=30303 \
  --discovery.v5.port=30303 \
  --nat="$OP_RETH__NAT" \
  --txpool.nolocals \
  --rpc.txfeecap=0 \
  -vvv \
  $EXTENDED_ARG $@
