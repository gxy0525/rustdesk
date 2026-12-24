#!/bin/bash
# Throwaway: what the fork's own CI workflow (cargo.yml) would report on its patches branch today.
# The workflow's own commands, with --no-fail-fast added so that one failing crate does not hide the rest.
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
echo "== machine"; rustc --version
report() { # report <label> <exit code> <seconds>: one line per test binary, then failures and errors
  echo "STEP $1: exit=$2 in $3 s; binaries=$(grep -cE '^ +Running ' out.txt) passed=$(grep -E '^test result' out.txt | sed -E 's/.* ([0-9]+) passed.*/\1/' | awk '{s+=$1} END {print s+0}') failed=$(grep -E '^test result' out.txt | sed -E 's/.* ([0-9]+) failed.*/\1/' | awk '{s+=$1} END {print s+0}')"
  awk '/^ +Running / {b=$0; sub(/^ +Running /,"",b); sub(/ \(.*[\/\\]/," (",b); next} /^test result: FAILED/ {print "    FAILED binary: " b " -> " $0}' out.txt | cut -c1-200
  grep -E '^test .* FAILED' out.txt | sort -u | head -20 | sed 's/^/    /'
  grep -E '^error' -A4 out.txt | head -24 | cut -c1-200 | sed 's/^/    | /'
  if [ "$2" = 124 ] || [ "$2" = 137 ]; then echo "    HUNG (25 min limit); last binary started: $(grep -E '^ +Running ' out.txt | tail -n 1 | cut -c1-160)"; fi
}
t0=$SECONDS
if [ "$OS" = windows ]; then
  timeout -k 5 1500 cargo test --features metrics --no-fail-fast > out.txt 2>&1; report "cargo test --features metrics" $? $((SECONDS-t0))
else
  timeout -k 5 1500 cargo test --no-fail-fast > out.txt 2>&1; report "cargo test" $? $((SECONDS-t0))
  t0=$SECONDS
  timeout -k 5 1500 cargo test --all-features --no-fail-fast > out.txt 2>&1; report "cargo test --all-features" $? $((SECONDS-t0))
fi
if [ "$OS" = linux ]; then
  echo "== quality job"
  t0=$SECONDS
  cargo clippy --workspace --all-targets --all-features --all --keep-going -- -D warnings > clippy.txt 2>&1; echo "clippy -D warnings: exit=$? in $((SECONDS-t0)) s, $(grep -c '^error' clippy.txt) error lines"
  grep -E '^error' clippy.txt | sed -E 's/^error(\[[A-Z0-9]+\])?: //' | sort | uniq -c | sort -rn | head -14 | cut -c1-160
  cargo fmt --all -- --check > fmt.txt 2>&1; echo "fmt --check: exit=$? $(grep -c '^Diff in' fmt.txt) diffs in $(grep '^Diff in' fmt.txt | sed -E 's/^Diff in ([^:]+):.*/\1/' | sed -E 's/.*[\/\\]fork[\/\\]//' | sort -u | tr '\n' ' ' | cut -c1-300)"
fi
echo "== done"
