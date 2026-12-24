#!/bin/bash
# Throwaway: what the fork's own CI workflow (cargo.yml) would report on its patches branch today.
# Same commands as that workflow, one package at a time so that a hung test does not hide the rest.
set +e -uo pipefail
BASE=4d90f48a4531dbb78a05709949c1377422c9b83f
OS=$1
W=$PWD/w; mkdir -p "$W"; cd "$W"
git clone -q https://github.com/rustdesk-org/webrtc fork
git -C fork fetch -q origin "$BASE"
git -C fork checkout -q "$BASE"
cd fork
if ! command -v timeout > /dev/null; then
  timeout() { shift 2; local t=$1; shift
    perl -e 'my $t = shift; my $pid = fork; if (!$pid) { setpgrp(0, 0); exec @ARGV; exit 127 }
      $SIG{ALRM} = sub { kill "KILL", -$pid; waitpid($pid, 0); exit 124 }; alarm $t; waitpid($pid, 0); exit($? >> 8)' "$t" "$@"
  }
fi
echo "== machine"; rustc --version; cargo clippy --version
FEAT=""; [ "$OS" = windows ] && FEAT="--features metrics"
t0=$SECONDS
cargo test --workspace --no-run > build.txt 2>&1; echo "build (cargo test --workspace --no-run): exit=$? in $((SECONDS-t0)) s, $(grep -c '^warning' build.txt) warnings, $(grep -c '^error' build.txt) errors"
grep -E '^error' -A6 build.txt | head -20
for p in webrtc-util stun rtp rtcp sdp webrtc-mdns webrtc-srtp webrtc-dtls webrtc-sctp webrtc-data webrtc-ice turn interceptor webrtc-media webrtc; do
  f=""; [ "$p" = webrtc ] && f=$FEAT
  t0=$SECONDS
  timeout -k 5 900 cargo test -p "$p" $f --no-fail-fast > out.txt 2>&1; rc=$?
  pass=$(grep -E '^test result' out.txt | sed -E 's/.* ([0-9]+) passed.*/\1/' | awk '{s+=$1} END {print s+0}')
  fail=$(grep -E '^test result' out.txt | sed -E 's/.* ([0-9]+) failed.*/\1/' | awk '{s+=$1} END {print s+0}')
  echo "PKG $p exit=$rc passed=$pass failed=$fail in $((SECONDS-t0)) s"
  grep -E '^test .* FAILED' out.txt | sort -u | head -12 | sed 's/^/    /'
  if [ $rc = 124 ] || [ $rc = 137 ]; then echo "    HUNG (15 min limit)"; grep -E '^test .* has been running' out.txt | head -3 | sed 's/^/    /'; fi
done
if [ "$OS" = linux ]; then
  echo "== all features (the workflow's second test step), sctp only"
  timeout -k 5 900 cargo test -p webrtc-sctp --all-features > out.txt 2>&1; echo "PKG webrtc-sctp --all-features exit=$? $(grep -E '^test result' out.txt | head -n 1)"
  echo "== quality job"
  t0=$SECONDS
  cargo clippy --workspace --all-targets --all-features --all -- -D warnings > clippy.txt 2>&1; echo "clippy -D warnings: exit=$? in $((SECONDS-t0)) s, $(grep -c '^error' clippy.txt) error lines"
  grep -E '^error' clippy.txt | sed -E 's/^error(\[[A-Z0-9]+\])?: //' | sort | uniq -c | sort -rn | head -12
  cargo fmt --all -- --check > fmt.txt 2>&1; echo "fmt --check: exit=$? $(grep -c '^Diff in' fmt.txt) diffs"
fi
echo "== done"
