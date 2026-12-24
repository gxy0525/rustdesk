#!/bin/bash
# Throwaway: the fork's SCTP unit tests on its base, with a probe patch, with a prototype test fix,
# and upstream's own tests; then the fork's loss simulator with normal and coarse timers.
set +e -uo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
BASE=4d90f48a4531dbb78a05709949c1377422c9b83f
UP17=9936bc783a422b7b86bc1afa9810b2c322c2966e
UP13=d35569938c9de1bdd5d08f2234f90de81b4540fc
OS=$1
Q=${QUICK:-0}
rounds() { if [ "$Q" = 1 ]; then echo 1; else seq 1 "$1" | tr '\n' ' '; fi; }
W=$PWD/w; mkdir -p "$W"; cd "$W"
git clone -q https://github.com/rustdesk-org/webrtc fork
git -C fork fetch -q origin "$BASE"
git -C fork fetch -q https://github.com/webrtc-rs/webrtc "$UP17"
for v in base probe fix; do git -C fork worktree add -q "$W/wt-$v" "$BASE"; done
git -C fork worktree add -q "$W/wt-up13" "$UP13"
git -C fork worktree add -q "$W/wt-up17" "$UP17"
( cd wt-probe && git apply "$HERE/probe.patch" ) && echo "probe patch applied"
( cd wt-fix && git apply "$HERE/fix.patch" ) && echo "fix patch applied"
NOCC='test_assoc_no_congestion_control_'
# One target directory per tree: a workspace member's file names do not depend on where the tree is.
tgt() { echo "$W/target-$(basename "$1")"; }
if ! command -v timeout > /dev/null; then
  timeout() { # timeout -k <n> <seconds> <command...>, for a system without the GNU tool
    shift 2; local t=$1; shift
    perl -e 'my $t = shift; my $pid = fork; if (!$pid) { setpgrp(0, 0); exec @ARGV; exit 127 }
      $SIG{ALRM} = sub { kill "KILL", -$pid; waitpid($pid, 0); exit 124 }; alarm $t; waitpid($pid, 0); exit($? >> 8)' "$t" "$@"
  }
  echo "timeout: perl stand-in"
fi

full() { # full <label> <dir> <locked|free> [env...]: one run of the whole sctp --lib suite
  local label=$1 dir=$2 lock=$3; shift 3
  local l=""; [ "$lock" = locked ] && l=--locked
  ( cd "$dir" && export CARGO_TARGET_DIR="$(tgt "$dir")" "$@" && timeout -k 5 300 cargo test $l -p webrtc-sctp --lib ) > out.txt 2>&1
  local rc=$?
  echo "RESULT $label exit=$rc $(grep -E '^test result' out.txt | head -n 1)"
  grep -E '^test .* FAILED' out.txt | sed "s/^/  $label: /"
  grep -A7 -E "panicked at" out.txt | grep -v -E '^(--|note: |stack backtrace)' | sed -E 's/\([0-9]+\) panicked/panicked/' >> "fail-$(echo "$label" | tr ' ' '_' | sed -E 's/_round_[0-9]+//').txt"
  if [ $rc = 124 ] || [ $rc = 137 ]; then
    grep -E '^test .* \.\.\. ' out.txt | awk '{print $2}' | sort > done.txt
    ( cd "$dir" && CARGO_TARGET_DIR="$(tgt "$dir")" cargo test $l -p webrtc-sctp --lib -- --list 2> /dev/null ) | sed -n 's/: test$//p' | sort > all.txt
    echo "HUNG $label: no result for: $(comm -23 all.txt done.txt | tr '\n' ' ')"
  fi
}
single() { # single <label> <dir> <n> <test> [env...]: one test alone, n times
  local label=$1 dir=$2 n=$3 t=$4; shift 4
  local pass=0 fail=0 hung=0 i rc
  for i in $(seq 1 "$n"); do
    ( cd "$dir" && export CARGO_TARGET_DIR="$(tgt "$dir")" "$@" && timeout -k 3 25 cargo test --locked -p webrtc-sctp --lib -- --exact "association::association_test::$t" ) > one.txt 2>&1
    rc=$?
    if [ $rc = 0 ]; then pass=$((pass+1)); elif [ $rc = 124 ] || [ $rc = 137 ]; then hung=$((hung+1)); else fail=$((fail+1)); grep -A6 "panicked at" one.txt | grep -E "left|right|assert|round|took" | head -4 | sed "s/^/  $label run $i: /"; fi
  done
  echo "SINGLE $label $t: pass=$pass fail=$fail hung=$hung of $n"
}

echo "== machine"; uname -a | cut -c1-80; rustc --version; nproc 2>/dev/null || sysctl -n hw.ncpu

echo "== build"
for v in base probe fix; do ( cd wt-$v && CARGO_TARGET_DIR="$(tgt wt-$v)" cargo test --locked -p webrtc-sctp --lib --no-run ) > build-$v.txt 2>&1; echo "built $v: $? $(grep -c '^warning' build-$v.txt) warnings"; grep -E "^(warning|error)" -A6 build-$v.txt | grep -E "association_test|timer|error" | head -5; done

echo "== probe: what the sleeps take here"
( cd wt-probe && CARGO_TARGET_DIR="$(tgt wt-probe)" cargo test --locked -p webrtc-sctp --lib zz_probe -- --nocapture 2>&1 | grep PROBE )
( cd wt-probe && CARGO_TARGET_DIR="$(tgt wt-probe)" WR_HIRES=1 cargo test --locked -p webrtc-sctp --lib zz_probe -- --nocapture 2>&1 | grep PROBE )

echo "== whole suite, base"
for i in $(rounds 6); do full "base round $i" wt-base locked; done
echo "== whole suite, base with a 1 ms timer asked for (WR_HIRES=1; changes nothing off Windows)"
for i in $(rounds 6); do full "base+hires round $i" wt-probe locked WR_HIRES=1; done
echo "== whole suite, prototype test fix"
for i in $(rounds 10); do full "fix round $i" wt-fix locked; done

echo "== each no-congestion-control test alone"
for t in fast_retransmits_a_lost_retransmission caps_fast_retransmissions recovers_a_tail_loss_fast fast_retransmit_restarts_t3rtx capped_chunk_reaches_t3rtx_under_fast_retransmissions fast_retransmit_restarts_t3rtx_while_shutting_down; do
  n=12; [ "$t" = caps_fast_retransmissions ] && n=80
  [ "$Q" = 1 ] && n=2
  single base wt-base $n "$NOCC$t"
  single base+hires wt-probe $n "$NOCC$t" WR_HIRES=1
  single fix wt-fix $n "$NOCC$t"
done

echo "== upstream's own sctp tests"
for v in up13 up17; do
  [ "$Q" = 1 ] && break
  ( cd wt-$v && CARGO_TARGET_DIR="$(tgt wt-$v)" cargo test -p webrtc-sctp --lib --no-run ) > build-$v.txt 2>&1; echo "built $v: $?"; grep -E "^error" -A5 build-$v.txt | head -8
  for i in $(rounds 4); do full "$v round $i" wt-$v free; done
done

echo "== failure messages, counted"
for f in fail-*.txt; do [ -s "$f" ] || continue; echo "-- $f"; grep -v "^$" "$f" | sed -E 's/^ +//' | sort | uniq -c | sort -rn | head -40; done

echo "== loss simulator (sctp/examples/lossprobe): frame latency in ms"
( cd wt-probe && CARGO_TARGET_DIR="$(tgt wt-probe)" cargo build --locked --release -p webrtc-sctp --example lossprobe ) > build-lp.txt 2>&1; echo "built lossprobe: $?"
LP=$(ls "$(tgt wt-probe)"/release/examples/lossprobe.exe "$(tgt wt-probe)"/release/examples/lossprobe 2>/dev/null | head -n 1)
for r in 1 2; do
  [ "$Q" = 1 ] && break
  bash "$HERE/lp.sh" "$OS-normal-r$r" "$LP"
  WR_COARSE_US=15625 bash "$HERE/lp.sh" "$OS-coarse-r$r" "$LP"
  if [ "$OS" = windows ]; then
    WR_HIRES=1 bash "$HERE/lp.sh" "$OS-hires-r$r" "$LP"
  fi
done
echo "== done"
