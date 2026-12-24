#!/usr/bin/env python3
# ufetch.py HOST PORT TOKEN OUT: fetch the file the far end's UDP helper hands out, chunk by chunk (each request names one chunk).
import socket, struct, sys, time
host, port, tok, out = sys.argv[1], int(sys.argv[2]), sys.argv[3].encode(), sys.argv[4]
s = socket.socket(socket.AF_INET, socket.SOCK_DGRAM)
s.setsockopt(socket.SOL_SOCKET, socket.SO_RCVBUF, 8 << 20)
s.connect((host, port)); s.settimeout(0.05)
chunks = {}; total = None; t0 = time.time(); batch = 64
def drain(limit):
    global total
    end = time.time() + limit; n = 0
    while time.time() < end:
        try: d = s.recv(2048)
        except socket.timeout: break
        except OSError: break
        if d[:4] == b'RWG2' and len(d) >= 12:
            i, total = struct.unpack('!II', d[4:12]); chunks.setdefault(i, d[12:]); n += 1
    return n
while time.time() - t0 < 900:
    if total is None:
        s.send(b'RWG1' + tok + struct.pack('!I', 0)); drain(0.5); continue
    missing = [i for i in range(total) if i not in chunks]
    if not missing: break
    got = 0
    for k in range(0, min(len(missing), batch * 8), batch):
        for i in missing[k:k + batch]: s.send(b'RWG1' + tok + struct.pack('!I', i))
        got += drain(0.2)
    # the helper answers one request at a time: ask for less when little comes back
    batch = max(16, min(512, batch * 2 if got >= batch * 6 else batch // 2 if got < batch * 3 else batch))
if total is None or len(chunks) < total: sys.exit('incomplete')
open(out, 'wb').write(b''.join(chunks[i] for i in range(total)))
print('fetched %d chunks in %.0f s' % (total, time.time() - t0))
