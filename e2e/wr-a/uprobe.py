#!/usr/bin/env python3
# uprobe.py HOST PORT TOKEN N SIZE RATE: path reordering in both directions against uecho.py.
#   up:   N numbered datagrams to the echo, which stamps its arrival index on each -> order of arrival at the far end
#   down: asks the echo for a numbered stream -> order of arrival here
# "late by k" = at arrival, the highest number already seen is k ahead (a DTLS replay window of W drops k >= W).
import json, socket, struct, sys, threading, time
host, port, tok, n, size, rate = sys.argv[1], int(sys.argv[2]), sys.argv[3].encode(), int(sys.argv[4]), int(sys.argv[5]), int(sys.argv[6])
def summary(order, sent):
    hi = -1; late = []
    for q in order:
        if q < hi: late.append(hi - q)
        else: hi = q
    b = lambda k: sum(1 for x in late if x >= k)
    return dict(sent=sent, got=len(order), lost=sent - len(set(order)), reordered=len(late), late_ge_8=b(8), late_ge_32=b(32),
                late_ge_64=b(64), late_ge_256=b(256), late_ge_1024=b(1024), max_late=max(late) if late else 0)
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, 8 << 20)
s.connect((host, port))
got = []
stop = False
def rx():
    s.settimeout(0.5)
    while not stop:
        try: d = s.recv(2048)
        except socket.timeout: continue
        except OSError: break
        got.append(d[:28] if d[:4] == b'RWP1' else d[:8])
t = threading.Thread(target=rx, daemon=True); t.start()
pad = b'\0' * max(0, size - 24)
t0 = time.perf_counter()
for i in range(n):
    s.send(b'RWP1' + tok + struct.pack('!I', i) + pad)
    dt = t0 + (i + 1) / rate - time.perf_counter()
    if dt > 0: time.sleep(dt)
time.sleep(2)
echo = [(struct.unpack('!I', d[24:28])[0], struct.unpack('!I', d[20:24])[0]) for d in got if d[:4] == b'RWP1' and len(d) >= 28]
up = summary([q for _, q in sorted(echo)], n)
got.clear()
s.send(b'RWP2' + tok + struct.pack('!III', n, size, rate))
time.sleep(n / rate + 3)
stop = True; t.join()
down = summary([struct.unpack('!I', d[4:8])[0] for d in got if d[:4] == b'RWP3'], n)
print(json.dumps(dict(n=n, size=size, rate=rate, up=up, down=down)))
