#!/usr/bin/env bash
# lab-ask send journal: second begin for the same job id must be refused (no resend), updates atomic, clear works.
set -u
ROOT="$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
[ -f "$ROOT/bin/lab-ask" ] || { echo "NOT_APPLICABLE test-send-journal: bin/lab-ask not in this checkout"; exit 0; }
T="$(mktemp -d)"; trap 'rm -rf "$T"' EXIT
LAB_JOURNAL_DIR="$T/j" python3 -I - "$ROOT/bin/lab-ask" <<'PY' || { echo "FAIL test-send-journal"; exit 1; }
import sys, importlib.machinery, importlib.util, json, os
loader = importlib.machinery.SourceFileLoader("lab_ask", sys.argv[1])
spec = importlib.util.spec_from_loader("lab_ask", loader); m = importlib.util.module_from_spec(spec); loader.exec_module(m)
p = m.journal_begin("job-1")
assert json.load(open(p))["state"] == "send_intent"
try:
    m.journal_begin("job-1"); raise SystemExit("duplicate begin was allowed")
except FileExistsError:
    pass
m.journal_state(p, "sent_observed"); assert json.load(open(p))["state"] == "sent_observed"
m.journal_state(p, "reply_complete"); assert json.load(open(p))["state"] == "reply_complete"
assert not [f for f in os.listdir(p.parent) if ".tmp." in f], "temp file left behind"
for bad in ("../x", "a/b", "", ".."):
    try:
        m.journal_begin(bad); raise SystemExit("bad id accepted: %r" % bad)
    except ValueError:
        pass
m.journal_clear(p); assert not p.exists()
m.journal_begin("job-1")  # after a proven pre-click failure the job is retryable
m.journal_clear(None)     # no-op for legacy runs
print("ok")
PY
echo "PASS test-send-journal"
