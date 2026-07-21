#!/bin/sh
set -eu

umask 077

if [ ! -f "./shared/jwt.txt" ]; then
  echo "Creating shared JWT..."
  mkdir -p shared
  dd bs=1 count=32 if=/dev/urandom of=/dev/stdout | xxd -p -c 32 > ./shared/jwt.txt
fi
chmod 600 ./shared/jwt.txt

mkdir -p data proofs archive-data archive-proofs caddy/data caddy/config
