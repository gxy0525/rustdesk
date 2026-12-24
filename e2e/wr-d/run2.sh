#!/bin/bash
# Throwaway: second round, the revised test fix only.
set +e -uo pipefail
HERE=$(cd "$(dirname "$0")" && pwd)
BASE=4d90f48a4531dbb78a05709949c1377422c9b83f
OS=$1
W=$PWD/w; mkdir -p "$W"; cd "$W"
git clone -q https://github.com/rustdesk-org/webrtc fork
git -C fork fetch -q origin "$BASE"
git -C fork worktree add -q "$W/wt-fix2" "$BASE"
( cd wt-fix2 && git apply "$HERE/fix2.patch" ) && echo "fix2 patch applied"
export CARGO_TARGET_DIR=$W/target
if ! command -v timeout > /dev/null; then
  timeout() { shift 2; local t=$1; shift
    perl -e 'my $t = shift; my $pid = fork; if (!$pid) { setpgrp(0, 0); exec @ARGV; exit 127 }
      $SIG{ALRM} = sub { kill "KILL", -$pid; waitpid($pid, 0); exit 124 }; alarm $t; waitpid($pid, 0); exit($? >> 8)' "$t" "$@"
  }
fi
cd wt-fix2
echo "== machine"; rustc --version
cargo test --locked -p webrtc-sctp --lib --no-run > ../build.txt 2>&1; echo "built fix2: $? $(grep -c '^warning' ../build.txt) warnings"
BIN=$(grep -E '^ +Executable' ../build.txt | sed -E 's/.*\((.*)\)$/\1/')
[ "$OS" = windows ] && BIN=$(cygpath -u "$BIN")
echo "test binary found: $([ -x "$BIN" ] && echo yes || echo no)"
cd sctp # where cargo runs the crate's tests; two of them read files by relative path
: > ../../fail.txt
echo "== whole suite, 20 rounds"
for i in $(seq 1 20); do
  timeout -k 5 300 "$BIN" > ../../out.txt 2>&1; rc=$?
  echo "RESULT fix2 round $i exit=$rc $(grep -E '^test result' ../../out.txt | head -n 1)"
  grep -E '^test .* FAILED' ../../out.txt | sed 's/^/  /'
  grep -A7 -E "panicked at" ../../out.txt | grep -v -E '^(--|note: |stack backtrace)' | sed -E 's/\([0-9]+\) panicked/panicked/' >> ../../fail.txt
  if [ $rc = 124 ] || [ $rc = 137 ]; then
    grep -E '^test .* \.\.\. ' ../../out.txt | awk '{print $2}' | sort > ../../done.txt
    "$BIN" --list 2> /dev/null | sed -n 's/: test$//p' | sort > ../../all.txt
    echo "HUNG fix2 round $i: no result for: $(comm -23 ../../all.txt ../../done.txt | tr '\n' ' ')"
  fi
done
echo "== each no-congestion-control test alone"
for t in fast_retransmits_a_lost_retransmission caps_fast_retransmissions recovers_a_tail_loss_fast fast_retransmit_restarts_t3rtx capped_chunk_reaches_t3rtx_under_fast_retransmissions fast_retransmit_restarts_t3rtx_while_shutting_down; do
  n=40; [ "$t" = caps_fast_retransmissions ] && n=100
  pass=0; fail=0; hung=0
  for i in $(seq 1 $n); do
    timeout -k 3 25 "$BIN" --exact "association::association_test::test_assoc_no_congestion_control_$t" > ../../one.txt 2>&1; rc=$?
    if [ $rc = 0 ]; then pass=$((pass+1)); elif [ $rc = 124 ] || [ $rc = 137 ]; then hung=$((hung+1)); else fail=$((fail+1)); grep -A7 -E "panicked at" ../../one.txt | grep -v -E '^(--|note: |stack backtrace)' | sed -E 's/\([0-9]+\) panicked/panicked/' >> ../../fail.txt; fi
  done
  echo "SINGLE fix2 $t: pass=$pass fail=$fail hung=$hung of $n"
done
echo "== failure messages, counted"
grep -v "^$" ../../fail.txt | sed -E 's/^ +//' | sort | uniq -c | sort -rn | head -40
echo "== done"
