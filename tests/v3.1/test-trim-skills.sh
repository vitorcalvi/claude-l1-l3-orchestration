#!/bin/bash
# Acceptance test for run/owner-apply/trim-skills-2026-11-16.sh
HERE="$(cd "$(dirname "$0")" && pwd)"
SCRIPT="${HERE}/../../run/owner-apply/trim-skills-2026-11-16.sh"
T="$(mktemp -d)"
trap 'rm -rf "${T}"' EXIT
S="${T}/settings.json"
FAILS=0
fail() { echo "FAIL: $1"; FAILS=$((FAILS+1)); }
sha() { shasum -a 256 "$1" | awk '{print $1}'; }
nbak() { ls "${S}".bak-trim-* 2>/dev/null | wc -l | tr -d ' '; }

printf '%s' '{"model":"opus","env":{"A":"1"},"skillOverrides":{"skills:typegpu":"off","other:x":"on"}}' > "${S}"
H0="$(sha "${S}")"

# 1 dry-run
OUT="$(bash "${SCRIPT}" --settings "${S}" --dry-run 2>&1)"; RC=$?
[ ${RC} -eq 0 ] || fail "dry-run rc=${RC}"
[ "$(sha "${S}")" = "${H0}" ] || fail "dry-run changed file"
echo "${OUT}" | grep -q '^+.*"skills:fishjam": "name-only"' || fail "dry-run printed no diff"
[ "$(nbak)" = "0" ] || fail "dry-run made backup"

# 2 apply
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

# 3 idempotent
H1="$(sha "${S}")"
bash "${SCRIPT}" --settings "${S}" >/dev/null 2>&1 || fail "second apply rc"
[ "$(sha "${S}")" = "${H1}" ] || fail "second apply changed file"
[ "$(nbak)" = "1" ] || fail "second apply made backup"

# 4 rollback
bash "${SCRIPT}" --settings "${S}" --rollback >/dev/null 2>&1 || fail "rollback rc"
[ "$(sha "${S}")" = "${H0}" ] || fail "rollback sha mismatch"

# 5 invalid JSON
printf '{not json' > "${S}"; HB="$(sha "${S}")"
bash "${SCRIPT}" --settings "${S}" >/dev/null 2>&1; RC=$?
[ ${RC} -eq 1 ] || fail "invalid json rc=${RC}"
[ "$(sha "${S}")" = "${HB}" ] || fail "invalid json file touched"

if [ ${FAILS} -eq 0 ]; then echo "PASS: trim-skills (5 checks)"; exit 0; fi
echo "FAIL: trim-skills (${FAILS} failures)"; exit 1
