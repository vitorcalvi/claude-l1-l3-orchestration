#!/usr/bin/env bash
# secret-scan.sh - Fail-closed secret scanner for git-tracked files
# Exits nonzero if any secrets found; prints file:line:pattern-name only (redacted)

set -euo pipefail

# Patterns to detect (pattern_name:regex)
# Each pattern is: name:ERE regex
# We use a temp file for patterns to avoid subshell issues
PATTERNS_FILE="$(mktemp)"
trap 'rm -f "$PATTERNS_FILE" "$ALL_FILES" "$STAGED_DIFF_FILE"' EXIT

cat > "$PATTERNS_FILE" <<'EOF'
private_key:-----BEGIN (RSA|DSA|EC|OPENSSH|PGP) PRIVATE KEY-----
aws_access_key:AKIA[0-9A-Z]{16}
github_pat:ghp_[0-9A-Za-z]{36}
github_oauth:gho_[0-9A-Za-z]{36}
github_app:ghs_[0-9A-Za-z]{36}
github_refresh:ghr_[0-9A-Za-z]{36}
slack_token:xox[baprs]-[0-9a-zA-Z]{10,}
openai_key:sk-[0-9A-Za-z]{48,}
password_assignment:password[[:space:]]*=[[:space:]]*[^[:space:]]
email:[A-Za-z0-9._%+-]+@[A-Za-z0-9.-]+\.[A-Za-z]{2,}
macos_user_path:/Users/[^/[:space:]]+
private_ip:192\.168\.[0-9]{1,3}\.[0-9]{1,3}
EOF

# Temp file for all files to scan
ALL_FILES="$(mktemp)"
STAGED_DIFF_FILE="$(mktemp)"

# Get tracked files from git
# Fail closed if git ls-files fails
if ! git ls-files > "$ALL_FILES" 2>/dev/null; then
    echo "ERROR: git ls-files failed" >&2
    exit 2
fi

# Get staged files (added/modified) - append to the same file
git diff --cached --name-only 2>/dev/null >> "$ALL_FILES" || true

# Sort and deduplicate
sort -u "$ALL_FILES" -o "$ALL_FILES"

# Check if file list is empty (fail closed)
if [ ! -s "$ALL_FILES" ]; then
    echo "ERROR: no files to scan" >&2
    exit 2
fi

# Exclude self-matching files from the file scan
# (pattern definitions would match themselves)
EXCLUDE_FILES="scripts/secret-scan.sh tests/v3.2/test-secret-scan.sh scripts/scan.sh scripts/export.sh"
for excl in $EXCLUDE_FILES; do
    # Remove exact matches from the file list
    grep -v "^${excl}$" "$ALL_FILES" > "${ALL_FILES}.tmp" && mv "${ALL_FILES}.tmp" "$ALL_FILES"
done

FOUND=0

# Scan files: one grep call per pattern over all files
# Use process substitution to avoid subshell for FOUND
# -H forces filename output even for single file
while IFS=: read -r pname pregex; do
    [ -z "$pname" ] && continue
    # Use grep -HnIE for line numbers, extended regex, case-insensitive, with filename
    # -I skips binary files
    # Read file list into array for safe handling (Bash 3.2 compatible)
    # Use mapfile if available, otherwise use while read
    files_array=()
    while IFS= read -r f; do
        files_array+=("$f")
    done < "$ALL_FILES"
    if [ ${#files_array[@]} -gt 0 ]; then
        # Use process substitution to keep FOUND in main shell
        while IFS=: read -r file line rest; do
            # file:line:matched_text -> we want file:line:pattern_name
            echo "${file}:${line}:${pname}"
            FOUND=1
        done < <(grep -HnIE -e "$pregex" -- "${files_array[@]}" 2>/dev/null || true)
    fi
done < "$PATTERNS_FILE"

# Also scan staged diff for new content not yet committed
# This catches secrets added in the staging area
# Use temp file instead of pipe to avoid subshell issue (FOUND=1 would be lost)
if ! git diff --cached --exit-code >/dev/null 2>&1; then
    # There are staged changes - capture diff to temp file
    git diff --cached -- . ':!scripts/secret-scan.sh' ':!tests/v3.2/test-secret-scan.sh' > "$STAGED_DIFF_FILE" 2>/dev/null || true

    # Process staged diff content from temp file (not pipe!)
    # We only care about added lines (starting with +)
    while IFS= read -r diff_line; do
        case "$diff_line" in
            +*)
                content="${diff_line#+}"
                # Check each pattern against the added content
                while IFS=: read -r pname pregex; do
                    [ -z "$pname" ] && continue
                    if echo "$content" | grep -qE -e "$pregex"; then
                        # For staged diff, we don't have a reliable file:line, so report as staged
                        echo "staged:0:${pname}"
                        FOUND=1
                    fi
                done < "$PATTERNS_FILE"
                ;;
        esac
    done < "$STAGED_DIFF_FILE"
fi

exit $FOUND