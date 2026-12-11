#!/bin/bash
# Set unused plugin skills to "name-only" in the user settings (owner-run).
# Usage: trim-skills-2026-11-16.sh [--settings PATH] [--dry-run] [--rollback]
set -u
SETTINGS="${HOME}/.claude/settings.json"
MODE=apply
while [ $# -gt 0 ]; do
  case "$1" in
    --settings) [ $# -ge 2 ] || { echo "--settings needs a path" >&2; exit 2; }
                SETTINGS="$2"; shift 2 ;;
    --dry-run) MODE=dry; shift ;;
    --rollback) MODE=rollback; shift ;;
    -h|--help) echo "Usage: $0 [--settings PATH] [--dry-run] [--rollback]"; exit 0 ;;
    *) echo "unknown arg: $1" >&2; exit 2 ;;
  esac
done

exec python3 -I - "${MODE}" "${SETTINGS}" <<'PYEOF'
import difflib, glob, json, os, shutil, sys, tempfile, time

mode, path = sys.argv[1], sys.argv[2]
KEYS = ["skills:fishjam", "skills:moq-kit", "skills:react-native-moq",
        "skills:typegpu", "skills:expo-horizon", "skills:react-native-executorch",
        "skills:rnrepo", "skills:radon-mcp", "skills:pulsar-haptics"]

def atomic_write_text(dest, text):
    d = os.path.dirname(os.path.abspath(dest))
    fd, tmp = tempfile.mkstemp(prefix=".trim-", dir=d)
    try:
        with os.fdopen(fd, "w") as f:
            f.write(text)
        try:
            os.chmod(tmp, os.stat(dest).st_mode & 0o7777)
        except OSError:
            pass
        os.replace(tmp, dest)
    except BaseException:
        if os.path.exists(tmp):
            os.unlink(tmp)
        raise

if mode == "rollback":
    baks = sorted(glob.glob(path + ".bak-trim-*"))
    if not baks:
        print("no backup found for " + path, file=sys.stderr)
        sys.exit(1)
    bak = baks[-1]
    with open(bak) as f:
        data = f.read()
    atomic_write_text(path, data)
    print("restored from " + bak)
    sys.exit(0)

try:
    with open(path) as f:
        raw = f.read()
    cfg = json.loads(raw)
except (OSError, ValueError) as e:
    print("error: cannot load %s: %s" % (path, e), file=sys.stderr)
    sys.exit(1)
if not isinstance(cfg, dict):
    print("error: top-level JSON is not an object", file=sys.stderr)
    sys.exit(1)

ov = cfg.get("skillOverrides")
if ov is None:
    ov = {}
elif not isinstance(ov, dict):
    print("error: skillOverrides is not an object", file=sys.stderr)
    sys.exit(1)
changed = []
for k in KEYS:
    cur = ov.get(k)
    if cur == "off" or cur == "name-only":
        continue
    ov[k] = "name-only"
    changed.append(k)
cfg["skillOverrides"] = ov
new = json.dumps(cfg, indent=2, ensure_ascii=False) + "\n"

if not changed:
    print("no changes needed")
    sys.exit(0)

if mode == "dry":
    sys.stdout.writelines(difflib.unified_diff(
        raw.splitlines(True), new.splitlines(True),
        fromfile=path, tofile=path + " (new)"))
    sys.exit(0)

bak = "%s.bak-trim-%s" % (path, time.strftime("%Y%m%dT%H%M%S"))
n = 0
while os.path.exists(bak):  # same-second collision: keep sort order
    n += 1
    bak = "%s.bak-trim-%s-%02d" % (path, time.strftime("%Y%m%dT%H%M%S"), n)
shutil.copy2(path, bak)
atomic_write_text(path, new)
print("backup: " + bak)
for k in changed:
    print("changed: " + k)
PYEOF
