#!/bin/bash
# win.sh <secret.txt> <msi> <out dir> <N>: the released 1.5.5 controller on a Windows runner connects N times to the host
# behind the temporary server; the controller's log of each attempt is kept. Prints durations and transports only.
set -uo pipefail
S=$1; MSI=$2; OUT=$3; N=$4
mapfile -t L < <(tr -d '\r' < "$S")
RDV=${L[0]}; RELAY=${L[1]}; KEY=${L[2]}; ID=${L[3]}; PW=${L[4]}
mkdir -p "$OUT"
powershell -NoProfile -Command "\$p = Start-Process msiexec.exe -ArgumentList '/a', '\"$(cygpath -w "$MSI")\"', '/qn', 'TARGETDIR=C:\rd-old-msi' -Wait -PassThru; exit \$p.ExitCode"
EXE=$(find /c/rd-old-msi -iname rustdesk.exe | head -1)
test -n "$EXE" || { echo "unpack failed"; exit 1; }
# The public names are made unreachable, and every attempt is checked for the temporary server.
for h in rs-ny rs-sg rs-cn rs-ph api admin; do echo "127.0.0.1 $h.rustdesk.com" >> /c/Windows/System32/drivers/etc/hosts; done
A=$(cygpath -u "$APPDATA"); C=$A/RustDesk/config; LOGS=$A/RustDesk/log
mkdir -p "$C"
printf "rendezvous_server = ''\nnat_type = 0\nserial = 0\n\n[options]\ncustom-rendezvous-server = '%s'\nrelay-server = '%s'\nkey = '%s'\nenable-lan-discovery = 'N'\nenable-check-update = 'N'\n" "$RDV" "$RELAY" "$KEY" > "$C/RustDesk2.toml"
printf "[options]\nenable-webrtc = 'Y'\nenable-udp-punch = 'N'\nenable-ipv6-punch = 'N'\nenable-tcp-punch = 'N'\n" > "$C/RustDesk_local.toml"
export RUST_LOG="debug,webrtc_ice=trace,webrtc_dtls=trace,webrtc_sctp=debug,webrtc=debug,webrtc_data=debug,webrtc_mdns=warn,reqwest=warn,hyper_util=warn,rustls=warn"
for i in $(seq "$N"); do
  taskkill //F //IM rustdesk.exe > /dev/null 2>&1; rm -rf "$LOGS" "$C/peers"
  ("$EXE" --connect "$ID" --password "$PW" > /dev/null 2>&1 &)
  for _ in $(seq 120); do grep -a -q -E 'used to establish|Connection closed' "$LOGS"/flutter_ffi/*.log 2>/dev/null && break; sleep 0.25; done
  sleep 1.5
  cat "$LOGS"/flutter_ffi/*.log > "$OUT/win155-$i.log" 2>/dev/null
  if grep -a 'rendezvous server:' "$OUT/win155-$i.log" | grep -q 'rustdesk\.com' || ! grep -a -q 'rendezvous server:' "$OUT/win155-$i.log"; then
    taskkill //F //IM rustdesk.exe > /dev/null 2>&1; echo "configuration not in effect, stopping"; ls "$A/RustDesk" 2>/dev/null | head -5; exit 1
  fi
  taskkill //IM rustdesk.exe > /dev/null 2>&1; sleep 1.5; taskkill //F //IM rustdesk.exe > /dev/null 2>&1
  echo "win155 $i: $(grep -a -o -E '[0-9.]+(ms|s) used to establish [A-Za-z]+' "$OUT/win155-$i.log" | tail -1 || echo NONE)"
done
ls "$OUT" | wc -l
