#!/bin/bash
# count.sh RESULTS BUILD HOST MB "label=spec;..." : with DTLS debug logging on both peers, one download and one upload per
#   profile; prints time and the number of records the receiver discarded as outside its replay window or duplicated.
. $(dirname $0)/env.sh
RES=$1; B=$2; HOST=$3; MB=$4; PROFILES=$5
LOGSPEC="debug,reqwest=warn,hyper_util=warn,rustls=warn,webrtc=warn,webrtc_dtls=debug"
cd $D
echo "$(cat e2e/env-$HOST 2>/dev/null | sed 's/ *RUST_LOG=[^ ]*//') RUST_LOG=$LOGSPEC" > e2e/env-$HOST.new; mv e2e/env-$HOST.new e2e/env-$HOST
e2e/server.sh $HOST ${HOSTBUILD:-$B} > /dev/null
echo "${CTLENV:-} RUST_LOG=$LOGSPEC" > e2e/env-ctl
IFS=';' read -ra PL <<< "$PROFILES"
for p in "${PL[@]}"; do
  label=${p%%=*}; spec=${p#*=}
  e2e/netem.sh "$spec" ctl $HOST > /dev/null 2>&1
  for dir in down up; do
    [ $dir = down ] && RCV=ctl || RCV=$HOST
    S0=$(now)
    out=$(NETEM_LABEL=$label RESULTS=$RES MAXWAIT=${MAXWAIT:-240} e2e/xfer.sh c-$label-$B${CTLENV:+-${CTLENV#*=}}-$dir ctl $HOST $B $dir $MB 2>&1 | tail -1)
    n=$(since $RCV 'discarded duplicated packet' "$S0" | wc -l)
    echo "{\"tag\": \"c-$label-$B${CTLENV:+-${CTLENV#*=}}-$dir\", \"discards_at_receiver\": $n}" >> $D/run/${RES%.jsonl}-discards.jsonl
    echo "$out" | python3 -c "
import json,sys
l=sys.stdin.read().strip()
try:
    r=json.loads(l); print('$label', '$B${CTLENV:+-${CTLENV#*=}}', r['dir'], 'secs', r.get('secs'), 'mbps', r.get('mbps'), 'done', r['done'], 'sha', r['sha_ok'], r['transport'], 'discards_at_receiver', $n, 'load', r.get('load'))
except Exception as e: print('PARSE', l[:200])"
  done
done
e2e/netem.sh off ctl $HOST > /dev/null 2>&1
sed -i 's/ *RUST_LOG=[^ ]*//' e2e/env-$HOST; : > e2e/env-ctl
e2e/server.sh $HOST ${HOSTBUILD:-$B} > /dev/null
