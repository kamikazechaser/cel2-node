if [ ! -f "./shared/jwt.txt" ]; then
  echo "Creating shared JWT..."
  mkdir -p shared
  dd bs=1 count=32 if=/dev/urandom of=/dev/stdout | xxd -p -c 32 > ./shared/jwt.txt
fi

mkdir -p data proofs archive-data archive-proofs caddy/data caddy/config
