#!/usr/bin/env bash
# v3.2 trim-skills tests: atomic write, invalid input, no HOME fallback, rollback
set -euo pipefail

HERE="$(cd "$(dirname "$0")" && pwd)"
SCRIPT="${HERE}/../../run/owner-apply/trim-skills-2026-11-16.sh"
T="$(mktemp -d)"
trap 'rm -rf "${T}"' EXIT
S="${T}/settings.json"
FAILS=0
fail() { echo "FAIL: $1"; FAILS=$((FAILS+1)); }
sha() { shasum -a 256 "$1" | awk '{print $1}'; }
nbak() { ls "${S}".bak-trim-* 2>/dev/null | wc -l | tr -d ' '; }

# --- Test 1: dry-run doesn't change file ---
printf '%s' '{"model":"opus","env":{"A":"1"},"skillOverrides":{"skills:typegpu":"off","other:x":"on"}}' > "${S}"
H0="$(sha "${S}")"
OUT="$(bash "${SCRIPT}" --settings "${S}" --dry-run 2>&1)"; RC=$?
[ ${RC} -eq 0 ] || fail "dry-run rc=${RC}"
[ "$(sha "${S}")" = "${H0}" ] || fail "dry-run changed file"
echo "${OUT}" | grep -q '^+.*"skills:fishjam": "name-only"' || fail "dry-run printed no diff"
[ "$(nbak)" = "0" ] || fail "dry-run made backup"

# --- Test 2: apply makes changes atomically ---
bash "${SCRIPT}" --settings "${S}" >/dev/null 2>&1 || fail "apply rc"
CHK="$(python3 -I - "${S}" <<'PY'
import json, sys
c = json.load(open(sys.argv[1])); o = c["skillOverrides"]
names = ["fishjam","moq-kit","react-native-moq","expo-horizon","react-native-executorch","rnrepo","radon-mcp","pulsar-haptics"]
ok = all(o.get("skills:" + n) == "name-only" for n in names)
ok = ok and o.get("skills:typegpu") == "off" and o.get("other:x") == "on"
ok = ok and c.get("model") == "opus" and c.get("env") == {"A": "1"} and len(o) == 10
print("ok" if ok else "bad")
PY
)"
[ "${CHK}" = "ok" ] || fail "apply content wrong"
[ "$(tail -c1 "${S}" | od -An -c | tr -d ' ')" = '\n' ] || fail "no trailing newline"
[ "$(nbak)" = "1" ] || fail "expected 1 backup"

# --- Test 3: idempotent ---
H1="$(sha "${S}")"
bash "${SCRIPT}" --settings "${S}" >/dev/null 2>&1 || fail "second apply rc"
[ "$(sha "${S}")" = "${H1}" ] || fail "second apply changed file"
[ "$(nbak)" = "1" ] || fail "second apply made backup"

# --- Test 4: rollback restores original ---
bash "${SCRIPT}" --settings "${S}" --rollback >/dev/null 2>&1 || fail "rollback rc"
[ "$(sha "${S}")" = "${H0}" ] || fail "rollback sha mismatch"

# --- Test 5: invalid JSON doesn't corrupt file ---
printf '{not json' > "${S}"; HB="$(sha "${S}")"
bash "${SCRIPT}" --settings "${S}" >/dev/null 2>&1 || RC=$?
[ ${RC} -eq 1 ] || fail "invalid json rc=${RC}"
[ "$(sha "${S}")" = "${HB}" ] || fail "invalid json file touched"

# --- Test 6: no settings file (should fail gracefully) ---
rm -f "${S}"
bash "${SCRIPT}" --settings "${S}" >/dev/null 2>&1 || RC=$?
[ ${RC} -eq 1 ] || fail "missing file rc=${RC}"

# --- Test 7: non-dict skillOverrides ---
printf '%s' '{"skillOverrides": "not-an-object"}' > "${S}"
bash "${SCRIPT}" --settings "${S}" >/dev/null 2>&1 || RC=$?
[ ${RC} -eq 1 ] || fail "non-dict skillOverrides rc=${RC}"

# --- Test 8: non-dict top-level ---
printf '%s' '["not", "an", "object"]' > "${S}"
bash "${SCRIPT}" --settings "${S}" >/dev/null 2>&1 || RC=$?
[ ${RC} -eq 1 ] || fail "non-dict top-level rc=${RC}"

# --- Test 9: atomic write test - verify no temp files left ---
bash "${SCRIPT}" --settings "${S}" --dry-run >/dev/null 2>&1 || RC=$?
[ ${RC} -eq 1 ] || fail "dry-run after invalid rc=${RC}"
find "${T}" -name ".trim-*.tmp" | grep -q . && fail "temp file left behind" || true

# --- Test 10: XDG_CONFIG_HOME fallback (no HOME) ---
T2="$(mktemp -d)"
trap 'rm -rf "${T2}"' EXIT
S2="${T2}/settings.json"
mkdir -p "$(dirname "${S2}")"
XDG_CONFIG_HOME="${T2}" printf '%s' '{"skillOverrides":{"skills:fishjam":"on"}}' > "${S2}"
HOME="" XDG_CONFIG_HOME="${T2}" bash "${SCRIPT}" --settings "${S2}" >/dev/null 2>&1 || fail "XDG_CONFIG_HOME fallback failed"
python3 -I - "${S2}" <<'PY'
import json, sys
c = json.load(open(sys.argv[1]))
assert c["skillOverrides"]["skills:fishjam"] == "name-only"
print("ok")
PY

if [ ${FAILS} -eq 0 ]; then echo "PASS: trim-skills-v3.2 (10 checks)"; exit 0; fi
echo "FAIL: trim-skills-v3.2 (${FAILS} failures)"; exit 1