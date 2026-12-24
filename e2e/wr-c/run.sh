#!/bin/bash
# run.sh <secret.txt> <deb> <sealed lib dir> <out dir> <N>: connect N times per variant to the host behind the temporary
# server and keep the controller's log of each attempt. Prints durations and transports only.
set -uo pipefail
S=$1; DEB=$2; LIB=$3; OUT=$4; N=$5
mapfile -t L < "$S"
RDV=${L[0]}; RELAY=${L[1]}; KEY=${L[2]}; ID=${L[3]}; PW=${L[4]}; LK=${L[5]:-}; LIV=${L[6]:-}
W=$RUNNER_TEMP/w; mkdir -p "$W/app-master" "$OUT" "$W/lib"
dpkg-deb -x "$DEB" "$W/app-master"
VARIANTS="master"
if [ -n "$LK" ] && [ -s "$LIB/results.tgz.enc" ]; then
  openssl enc -d -aes-256-cbc -K "$LK" -iv "$LIV" -in "$LIB/results.tgz.enc" -out "$W/lib.tgz" && tar -xzf "$W/lib.tgz" -C "$W/lib"
  so=$(ls "$W"/lib/*.so | head -1)
  cp -a "$W/app-master" "$W/app-fix" && cp -f "$so" "$W/app-fix/usr/share/rustdesk/lib/librustdesk.so"
  VARIANTS="master fix fix0"
fi
# The runner image sets XDG_CONFIG_HOME, which the application prefers over HOME: without this it runs on a default
# configuration and asks the public server. The public names are also made unreachable, and the first attempt is checked.
for h in rs-ny rs-sg rs-cn rs-ph api admin; do echo "127.0.0.1 $h.rustdesk.com" | sudo tee -a /etc/hosts > /dev/null; done
export HOME=$W/home DISPLAY=:99 LIBGL_ALWAYS_SOFTWARE=1
export XDG_CONFIG_HOME=$HOME/.config XDG_DATA_HOME=$HOME/.local/share XDG_CACHE_HOME=$HOME/.cache
C=$HOME/.config/rustdesk; mkdir -p "$C"
printf "rendezvous_server = ''\nnat_type = 0\nserial = 0\n\n[options]\ncustom-rendezvous-server = '%s'\nrelay-server = '%s'\nkey = '%s'\nenable-lan-discovery = 'N'\nenable-check-update = 'N'\n" "$RDV" "$RELAY" "$KEY" > "$C/RustDesk2.toml"
printf "[options]\nenable-webrtc = 'Y'\nenable-udp-punch = 'N'\nenable-ipv6-punch = 'N'\nenable-tcp-punch = 'N'\n" > "$C/RustDesk_local.toml"
(Xvfb :99 -screen 0 1280x800x24 -nolisten tcp > /dev/null 2>&1 &)
sleep 2
(openbox > /dev/null 2>&1 &)
sleep 1
LOGS=$HOME/.local/share/logs/RustDesk
RL="debug,reqwest=warn,hyper_util=warn,rustls=warn,webrtc-sctp=warn,webrtc=warn,webrtc_ice::agent::agent_internal=debug,webrtc::peer_connection=error,smithay_client_toolkit=warn"
for i in $(seq "$N"); do
  for v in $VARIANTS; do
    app=$W/app-master; extra=()
    case $v in fix) app=$W/app-fix;; fix0) app=$W/app-fix; extra=(RD_WR_SRFLX_MS=0 RD_WR_PRFLX_MS=0);; esac
    pkill -9 -x rustdesk 2>/dev/null; rm -rf "$LOGS" "$C/peers"
    (cd "$HOME" && env RUST_LOG="$RL" "${extra[@]}" "$app/usr/share/rustdesk/rustdesk" --connect "$ID" --password "$PW" > "$W/ctl.log" 2>&1 &)
    for _ in $(seq 120); do grep -a -q -E 'used to establish|Connection closed|Failed to' "$LOGS"/flutter_ffi/*.log 2>/dev/null && break; sleep 0.25; done
    sleep 0.8
    cat "$LOGS"/flutter_ffi/*.log > "$OUT/$v-$i.log" 2>/dev/null
    if grep -a 'rendezvous server:' "$OUT/$v-$i.log" | grep -q 'rustdesk\.com' || ! grep -a -q 'rendezvous server:' "$OUT/$v-$i.log"; then
      pkill -9 -x rustdesk; echo "configuration not in effect, stopping"; exit 1
    fi
    for w in $(xdotool search --onlyvisible --class rustdesk 2>/dev/null); do wmctrl -i -c "$w" 2>/dev/null; done
    sleep 1; pkill -x rustdesk; sleep 0.3; pkill -9 -x rustdesk
    echo "$v $i: $(grep -a -o -E '[0-9.]+(ms|s) used to establish [A-Za-z]+' "$OUT/$v-$i.log" | tail -1 || echo NONE)"
  done
done
ls "$OUT" | wc -l
