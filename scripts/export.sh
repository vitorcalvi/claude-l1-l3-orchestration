#!/usr/bin/env bash
# Re-export the allowlisted parts of a private ~/.claude into this repo, with
# personal hosts, users and paths replaced by placeholders. Then run scan.sh.
set -euo pipefail
SRC="${CLAUDE_DIR:-$HOME/.claude}"; BIN="${BIN_DIR:-$HOME/.local/bin}"
OUT="$(cd "$(dirname "$0")/.." && pwd)"
copy() { [ -e "$1" ] || { echo "warn: missing $1, skipped" >&2; return 0; }; mkdir -p "$OUT/$(dirname "$2")"; cp "$1" "$OUT/$2"; }

copy "$SRC/CLAUDE.md"                     CLAUDE.md
# settings.example.json is maintained by hand: the private settings carry personal skill overrides, local commands and paths.
for f in l1-policy.py policy.toon post-compact-handoff.sh; do copy "$SRC/hooks/$f" "hooks/$f"; done
for f in statusline.sh statusline-p10k.sh signal-bar.py signal-bar.json news-fetcher.sh news-bar.json l3-lanes-fetcher.sh l3-lanes.json hud-bg.sh; do
  copy "$SRC/$f" "statusline/$f"; done
copy "$SRC/skills/dispatch/SKILL.md"      skills/dispatch/SKILL.md
# v3.2 harness: ChatGPT-over-BrowserMCP lab tools and the par helper (routing docs and check scripts stay private: they name owner workflows)
for f in par lab-ask lab-fan lab-route chatgpt-ask chatgpt-patch chatgpt-patch-edits code-lane; do copy "$SRC/bin/$f" "bin/$f"; done
copy "$SRC/tools/lab-fanout/providers.toon" tools/lab-fanout/providers.toon
for f in dispatch remote-worker dispatch-plan brief brief.py fleet-metrics; do copy "$BIN/$f" "bin/$f"; done

# Placeholders. Personal values come from env so they never live in this repo.
: "${PRIV_HOST:?set PRIV_HOST}" "${PRIV_USER:?set PRIV_USER}" "${PRIV_HOME_USER:?set PRIV_HOME_USER}"
find "$OUT" -type f ! -path '*/.git/*' ! -path '*/scripts/*' ! -name README.md ! -name LICENSE -print0 |
  xargs -0 perl -pi -e "
    s#/Users/\Q$PRIV_HOME_USER\E#\\\$HOME#g;
    s#/home/\Q$PRIV_USER\E#/home/worker#g;
    s#\Q$PRIV_USER\E@\Q$PRIV_HOST\E#worker\@zeroclaw-host#g;
    s#\Q$PRIV_HOST\E#zeroclaw-host#g;
    s#\b\Q$PRIV_HOME_USER\E\b#you#g;
    s#v\\x63alvi#you#g;
    s#\b\Q$PRIV_USER\E\b#worker#g;
    s#\b192\.168\.\d+\.\d+\b#192.0.2.10#g;
  "
find "$OUT" -type f ! -path '*/.git/*' ! -path '*/scripts/*' ! -name README.md ! -name LICENSE -print0 |
  xargs -0 perl -pi -e 's/(Recorded verbatim from run\s+)\b\d{8}T\d{6}Z\b/$1<run-id>/g'
# PRIV_MAP: extra "private=placeholder" pairs (host aliases, container names, git remotes).
for pair in ${PRIV_MAP:-}; do
  from="${pair%%=*}" to="${pair#*=}"
  find "$OUT" -type f ! -path '*/.git/*' ! -path '*/scripts/*' ! -name README.md ! -name LICENSE -print0 |
    xargs -0 perl -pi -e "s#\\Q$from\\E#$to#g"
done
# lab-ask selftest uses fake credential strings to test its secret guard; split the literals so they do not trip secret scanners.
perl -pi -e 's/AKIA(ABCDEFGHIJKLMNOP)/AKIA\" \"$1/g; s/Bearer( abcdefghijklmnopqrstuvwxyz0123)/Bear\" \"er$1/g' "$OUT/bin/lab-ask" 2>/dev/null || true
# The kernel names the builder by its last octet; mask it (regex, so this script does not repeat the number).
perl -pi -e 's/the \.\d+ builder/the remote builder/g' "$OUT/CLAUDE.md" 2>/dev/null || true
# Browser tab ids are machine-specific hints: blank them in the provider registry and the lab-route fixture.
perl -pi -e 's/,10\d{8},/,,/g' "$OUT/tools/lab-fanout/providers.toon" "$OUT/bin/lab-route" 2>/dev/null || true
# lab-ask loads a private companion module (ChatGPT turn matcher); keep the dependency generic.
perl -pi -e "s#'\\.claude/tools/[^']*turn_state\\.py'#'.claude/tools/chatgpt-turn-state/turn_state.py'#g" "$OUT/bin/lab-ask" 2>/dev/null || true
python3 - "$OUT/settings.example.json" <<'PY'
import json,sys
p=sys.argv[1]; s=json.load(open(p))
for k in ("voice","voiceEnabled","pluginConfigs","extraKnownMarketplaces","enabledPlugins","skipDangerousModePermissionPrompt"):
    s.pop(k,None)
s.get("env",{}).pop("CLAUDE_CODE_PLUGIN_DIRS",None)
def strip(o,inplug=False):
    if isinstance(o,dict):
        for k in list(o):
            kl=k.lower(); ip=inplug or "plugin" in kl or "marketplace" in kl
            if k=="path" and ip and isinstance(o[k],str) and o[k].startswith(("/","$HOME","~")): del o[k]
            else: strip(o[k],ip)
    elif isinstance(o,list):
        for i in o: strip(i,inplug)
strip(s)
def drop(o):
    if isinstance(o,dict):
        for v in o.values(): drop(v)
    elif isinstance(o,list):
        o[:]=[x for x in o if not (isinstance(x,str) and "postspread" in x.lower())]
        for x in o: drop(x)
drop(s)
json.dump(s,open(p,"w"),indent=2); open(p,"a").write("\n")
PY
echo "exported to $OUT"
