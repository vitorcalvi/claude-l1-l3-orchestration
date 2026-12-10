#!/usr/bin/env bash
# lab-ask slot locks: stale files never block; a kill -9 holder frees its slot; live holders are respected; exhaustion is bounded.
set -u
ROOT="$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
[ -f "$ROOT/bin/lab-ask" ] || { echo "NOT_APPLICABLE test-stale-locks"; exit 0; }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
LAB_LOCK_DIR="$T/locks" LAB_SLOTS_TESTPROV=2 python3 -I - "$ROOT/bin/lab-ask" "$T" <<'PY' || { echo "FAIL test-stale-locks"; exit 1; }
import sys, os, time, signal, subprocess, importlib.machinery, importlib.util
loader = importlib.machinery.SourceFileLoader("lab_ask", sys.argv[1])
spec = importlib.util.spec_from_loader("lab_ask", loader); m = importlib.util.module_from_spec(spec); loader.exec_module(m)
T = sys.argv[2]; d = m.lock_dir(); d.mkdir(parents=True, exist_ok=True)
# 1) stale lock files (garbage content, ancient mtime, no holder) must not block
for i in range(2):
    p = m.slot_path(d, "testprov", i); p.write_text("pid=999999 stale"); os.utime(p, (1, 1))
with m.Slots("testprov") as s: assert s.index == 0, "stale slot 0 not acquired"
# 2) live holder in another process: we must get the other slot, then be blocked when both held
code = "import sys,fcntl,time\nf=open(sys.argv[1],'a+');fcntl.flock(f,fcntl.LOCK_EX);print('held',flush=True);time.sleep(120)"
h = subprocess.Popen([sys.executable, "-I", "-c", code, str(m.slot_path(d, "testprov", 0))], stdout=subprocess.PIPE)
assert h.stdout.readline().strip() == b"held"
with m.Slots("testprov") as s: assert s.index == 1, "live holder not respected, got slot %s" % s.index
# 3) kill -9 the holder: slot 0 must become available at once
h.send_signal(signal.SIGKILL); h.wait(); time.sleep(0.2)
with m.Slots("testprov") as s: assert s.index == 0, "slot not freed after kill -9"
# 4) exhaustion is bounded (fake clock so the test is instant)
holders = []
for i in range(2):
    f = open(m.slot_path(d, "testprov", i), "a+"); import fcntl; fcntl.flock(f, fcntl.LOCK_EX); holders.append(f)
real = time.monotonic; t0 = real(); m.time.monotonic = lambda: real() + (600 if real() - t0 > 0.3 else 0)
try:
    with m.Slots("testprov"): raise SystemExit("acquired while all slots held")
except m.MCPError as e:
    assert "busy" in str(e)
print("ok")
PY
echo "PASS test-stale-locks"
