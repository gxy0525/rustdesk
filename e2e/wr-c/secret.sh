#!/bin/bash
# The repository and its logs are public: the temporary server's address and key reach the runner encrypted,
# and results leave it encrypted.
#   secret.sh keygen <dir>        make <dir>/priv.pem and <dir>/pub.pem
#   secret.sh wait <dir>          wait for secret-<run>.b64 on the branch, decrypt to <dir>/secret.txt
#   secret.sh seal <in-dir> <out> tar <in-dir>, encrypt it to me.pub
set -euo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
OAEP=(-pkeyopt rsa_padding_mode:oaep -pkeyopt rsa_oaep_md:sha256 -pkeyopt rsa_mgf1_md:sha256)
case $1 in
keygen)
  mkdir -p "$2"
  openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:4096 -out "$2/priv.pem" 2>/dev/null
  openssl pkey -in "$2/priv.pem" -pubout -out "$2/pub.pem"
  ;;
wait)
  d=$2
  path="e2e/wr-c/secret-${GITHUB_RUN_ID}.b64"
  for _ in $(seq 360); do
    if gh api "repos/$GITHUB_REPOSITORY/contents/$path?ref=$GITHUB_REF_NAME" --jq .content \
        > "$d/content.b64" 2>/dev/null && test -s "$d/content.b64"; then
      break
    fi
    sleep 10
  done
  test -s "$d/content.b64"
  openssl base64 -d -in "$d/content.b64" -out "$d/secret.b64"
  openssl base64 -d -A -in "$d/secret.b64" -out "$d/secret.bin"
  openssl pkeyutl -decrypt -inkey "$d/priv.pem" "${OAEP[@]}" -in "$d/secret.bin" -out "$d/secret.txt"
  test "$(wc -l < "$d/secret.txt" | tr -d ' ')" -ge 5
  ;;
seal)
  in=$2; out=$3
  mkdir -p "$out"
  tar -czf "$out/r.tgz" -C "$in" .
  k=$(openssl rand -hex 32 | tr -d '\r\n'); iv=$(openssl rand -hex 16 | tr -d '\r\n')
  openssl enc -aes-256-cbc -K "$k" -iv "$iv" -in "$out/r.tgz" -out "$out/results.tgz.enc"
  printf '%s\n%s\n' "$k" "$iv" > "$out/k"
  openssl pkeyutl -encrypt -pubin -inkey "$HERE/me.pub" "${OAEP[@]}" -in "$out/k" -out "$out/key.enc"
  rm -f "$out/k" "$out/r.tgz"
  ;;
esac
