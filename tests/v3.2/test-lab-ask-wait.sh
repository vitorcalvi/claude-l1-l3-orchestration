#!/usr/bin/env bash
# lab-ask wait_chatgpt_reply: conversation-id rotation rebinds, same-id unmatched polls never abort early,
# leaving the conversation is tolerated only up to LAB_AWAY_GRACE_SECS, and a hard failure prints the last chat URL.
set -u
ROOT="$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")/../.." && pwd)"
[ -f "$ROOT/bin/lab-ask" ] || { echo "NOT_APPLICABLE test-lab-ask-wait: bin/lab-ask not in this checkout"; exit 0; }
python3 -I - "$ROOT/bin/lab-ask" <<'PY' || { echo "FAIL test-lab-ask-wait"; exit 1; }
import sys, io, types, contextlib, importlib.machinery, importlib.util
loader = importlib.machinery.SourceFileLoader("lab_ask_wait", sys.argv[1])
spec = importlib.util.spec_from_loader("lab_ask_wait", loader); m = importlib.util.module_from_spec(spec); loader.exec_module(m)
m.time.sleep = lambda s: None

def shot(i, matched=True, generating=False):
    return dict(id=i, matched=matched, generating=generating, text="reply text that is long enough", replyKey="k",
                state="done", completed=True, mediaCount=0, mediaPending=False, media=[])

def run(polls, grace=None):
    if grace is not None:
        m.AWAY_GRACE_SECS = grace
    it = iter(polls)
    class MCP:
        def page(self, expr, phase, arg=None):
            return next(it)
    turn = {"SNAPSHOT": "x", "ready": lambda s, st, allow_media=False: bool(s.get("matched") and not s.get("generating") and st >= 1)}
    args = types.SimpleNamespace(timeout=600, out="/dev/null")
    binds, out, err = [], io.StringIO(), io.StringIO()
    try:
        with contextlib.redirect_stdout(out), contextlib.redirect_stderr(err):
            rc = m.wait_chatgpt_reply(MCP(), args, turn, None, "p", "TAB1", "u", on_bind=binds.append)
        return ("rc", rc, err.getvalue(), binds)
    except m.MCPError as e:
        return ("err", str(e), err.getvalue(), binds)

done = [shot("A")] * 3

r = run([shot("A", generating=True), shot("B", generating=True)] + [shot("B")] * 3)
assert r[0] == "rc" and r[1] == 0 and "TAB1 https://chatgpt.com/c/B" in r[2] and r[3] == ["A", "B"], r
r = run([shot("A", generating=True)] + [shot(None, matched=False)] * 5 + done)
assert r[:2] == ("rc", 0), r
r = run([shot("A", generating=True)] + [shot("A", matched=False)] * 300 + done)  # old behaviour: wait, never abort on the same id
assert r[:2] == ("rc", 0), r
r = run([shot("A", generating=True)] + [shot(None, matched=False)] * 4, grace=0.0)  # away past the grace period
assert r[0] == "err" and "conversation changed" in r[1] and "TAB1 https://chatgpt.com/c/A" in r[2], r
r = run([shot("A", generating=True), shot("C", matched=False), shot("A", matched=True)] + done, grace=120.0)  # comes back in time
assert r[:2] == ("rc", 0), r
print("ok")
PY
echo "PASS test-lab-ask-wait"
