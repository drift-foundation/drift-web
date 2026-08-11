#!/usr/bin/env bash
# Repro: an application-set `Connection` response header produces two contradictory
# Connection headers on the wire, and the server ignores the application's close intent.
#
# Build + run against certified web-rest. Prints the raw response bytes and whether a
# second request survives on the same socket.
set -euo pipefail
cd "$(dirname "$0")"

DRIFTC="${DRIFT_TOOLCHAIN_ROOT:-$HOME/opt/drift/certified/current/toolchain}/bin/driftc"
PKG="${DRIFT_PKG_ROOT:-$HOME/opt/drift/certified/current/pkgs}"
TRUST="${TRUST_STORE:-$(git rev-parse --show-toplevel)/drift/trust.json}"

"$DRIFTC" --target-word-bits 64 --trust-store "$TRUST" --package-root "$PKG" \
  --dep web-rest@0.6.5 --dep web-jwt@0.5.4 --dep net-tls@0.6.4 \
  --entry connspike::main srv.drift -o srv

python3 - <<'PY'
import subprocess, socket, time, re
p = subprocess.Popen(["./srv"], stdout=subprocess.PIPE, text=True)
port = int(p.stdout.readline().split()[1])
s = socket.create_connection(("127.0.0.1", port), timeout=5)
s.sendall(b"GET /close HTTP/1.1\r\nHost: x\r\n\r\n")
time.sleep(0.4)
data = s.recv(65536)
print("=== raw response ===")
print(data.decode())
conns = re.findall(rb"(?im)^connection:.*$", data)
print("Connection headers on the wire:", conns)
assert len(conns) == 2, f"expected the defect (2 Connection headers), saw {len(conns)}"

s.settimeout(2.0)
s.sendall(b"GET /close HTTP/1.1\r\nHost: x\r\n\r\n")
try:
    d2 = s.recv(65536)
    served = b"HTTP/1.1" in d2
except Exception as e:
    served = False
    print("second request failed:", type(e).__name__, e)
print("server honored its own 'close'? ", "NO - socket still served" if served else "yes")
s.close(); p.kill()
PY
