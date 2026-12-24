#!/bin/bash
# job.sh JOB SECRET WORK OUT: both peers in containers on this runner, the rendezvous server elsewhere, netem between them.
set -uo pipefail
JOB=$1; S=$2; W=$3; OUT=$4; HERE=$(cd "$(dirname "$0")" && pwd)
D=$HOME/rd-wr-replay; mkdir -p $D/e2e $D/run $D/data $OUT; chmod 777 $D/run
cp -r $HERE/. $D/e2e/; chmod +x $D/e2e/*.sh $D/e2e/loginctl
cp -f $HERE/p.sh $D/p.sh; chmod +x $D/p.sh
(umask 077; printf '%s:43116\n%s:43117\n' "$(sed -n 1p $S)" "$(sed -n 1p $S)" > $D/e2e/remote; sed -n 2p $S > $D/e2e/remote.key)
rm -rf $D/app-r155 $D/app-w; cp -a $W/app-r155 $D/app-r155; cp -a $W/app-w $D/app-w
. $D/e2e/env.sh
echo "::add-mask::$PW"
sudo modprobe sch_netem
docker build -q -t rdwra $D/e2e > /dev/null
docker network inspect $NET > /dev/null 2>&1 || docker network create --subnet $SUB.0/24 $NET > /dev/null
cd $D
MB=${MB:-32}; e2e/mkdata.sh $MB > /dev/null
export IDP=77${JOBN}0000
W8=RD_REPLAY_WINDOW=8192
P6="clean20=delay 20ms;jit2=delay 20ms 2ms;jit5=delay 20ms 5ms;re2ms5=delay 20ms + delay 2ms reorder 5%;re10ms1=delay 20ms + delay 10ms reorder 1%;heavy=delay 50ms 10ms loss 3%"
up() { local n; n=$(e2e/hosts.sh "$@" | tee /dev/stderr | grep -c registered); [ "$n" = "$#" ] || { echo "a host did not register"; exit 1; }; }
PA="clean20=delay 20ms;jit2=delay 20ms 2ms;jit5=delay 20ms 5ms"
PB="re2ms5=delay 20ms + delay 2ms reorder 5%;re10ms1=delay 20ms + delay 10ms reorder 1%;heavy=delay 50ms 10ms loss 3%"
PD="jit5=delay 20ms 5ms;re10ms1=delay 20ms + delay 10ms reorder 1%"
case $JOB in
core1|core2)
  # release pair, master pair (window 64), master pair with the window at 8192 on both sides
  up host-r:31:r155 host-w:32:w host-w8:33:w:$W8
  [ $JOB = core1 ] && PR=$PA || PR=$PB
  e2e/rw.sh results.jsonl "$PR" "r155:-:host-r w:-:host-w w:8192:host-w8" "down up" ${ROUNDS:-3} $MB
  ;;
sizes)
  # which window is enough, and which side needs it (the receiver: down = controller, up = host)
  up host-r:31:r155 host-w:32:w host-w8:33:w:$W8 host-w2:34:w:RD_REPLAY_WINDOW=256 host-w10:35:w:RD_REPLAY_WINDOW=1024
  e2e/rw.sh results.jsonl "$PD" "w:256:host-w2 w:1024:host-w10 w:8192:host-r r155:-:host-w8 w:-:host-w" "down up" ${ROUNDS:-3} $MB
  ;;
count)
  # records discarded at the receiver's replay window, per profile and build
  up host-r:31:r155 host-w:32:w host-w8:33:w:$W8 host-w2:34:w:RD_REPLAY_WINDOW=256 host-w10:35:w:RD_REPLAY_WINDOW=1024
  e2e/count.sh count.jsonl r155 host-r $MB "$P6"
  e2e/count.sh count.jsonl w host-w $MB "$P6"
  CTLENV=$W8 e2e/count.sh count.jsonl w host-w8 $MB "$P6"
  CTLENV=RD_REPLAY_WINDOW=256 e2e/count.sh count.jsonl w host-w2 $MB "$PD;heavy=delay 50ms 10ms loss 3%"
  CTLENV=RD_REPLAY_WINDOW=1024 e2e/count.sh count.jsonl w host-w10 $MB "$PD;heavy=delay 50ms 10ms loss 3%"
  ;;
sess)
  # a plain remote-desktop session: frames per second, video and key latency
  up host-r:31:r155 host-w:32:w host-w8:33:w:$W8
  e2e/rw.sh sess.jsonl "$P6" "r155:-:host-r w:-:host-w w:8192:host-w8" "-" ${ROUNDS:-3} $MB sess 25
  ;;
*) echo "unknown job"; exit 2;;
esac
cp -f $D/run/*.jsonl $OUT/ 2> /dev/null
mkdir -p $OUT/logs
for c in ctl host-r host-w host-w8 host-w2 host-w10; do e2e/clog.sh $c 'used to establish|SCRATCH dtls|panicked|ERROR' 2> /dev/null | tail -n 400 > $OUT/logs/$c.txt; done
echo "job done"
