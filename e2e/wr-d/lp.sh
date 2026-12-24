#!/bin/bash
# lp.sh <label> <lossprobe binary>: the fork's loss-simulator scenarios, all in parallel; prints one line per run.
label=$1; bin=$2; out=$(mktemp -d)
run() { # name seed env...
  local name=$1 seed=$2; shift 2
  ( env "$@" SEED=$seed "$bin" 2>/dev/null | grep '^RESULT' | sed -E "s/^RESULT.* delivered=/$label $name seed=$seed delivered=/; s/ offered_fwd.*//" > "$out/$name.$seed" ) &
}
for s in 1 2 3; do run sparse_rtt70 $s OWD=35 LOSS=5 BURST_MS=20 GAP_EVERY=3 GAP_MS=400; done
for s in 1 2 3; do run sparse_rtt150 $s OWD=75 LOSS=5 BURST_MS=20 GAP_EVERY=3 GAP_MS=400; done
for s in 1 2 3; do run sparse_rtt4 $s OWD=2 LOSS=5 BURST_MS=20 GAP_EVERY=3 GAP_MS=400; done
for s in 1 2 3; do run cont_random5 $s LOSS=5; done
for s in 1 2 3; do run tail4 $s FRAMES=60 GAP_EVERY=60 TAILDROP=4 DEADLINE=10; done
for s in 1 2 3; do run tail5 $s FRAMES=60 GAP_EVERY=60 TAILDROP=5 DEADLINE=10; done
wait
cat "$out"/* | sort; rm -rf "$out"
