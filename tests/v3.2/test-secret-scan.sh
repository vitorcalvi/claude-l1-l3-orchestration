#!/usr/bin/env bash
# test-secret-scan.sh - Tests for secret-scan.sh
# Proves it catches synthetic planted secrets and passes a clean tree

set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT_DIR="$(cd "$SCRIPT_DIR/../.." && pwd)"
SECRET_SCAN="$ROOT_DIR/scripts/secret-scan.sh"
# Synthetic secrets are assembled at runtime so no token-shaped literal exists in the source.
AWS_FIX="AK""IAIOSFODNN7EXAMPLE"
GHP_FIX="gh""p_abcdefghijklmnopqrstuvwxyz1234567890"
GHO_FIX="gh""o_abcdefghijklmnopqrstuvwxyz1234567890"
SLACK_FIX="xo""xb-123456789012-abcdefghijklmnop"
OPENAI_FIX="s""k-abcdefghijklmnopqrstuvwxyz123456789012345678901234"
PK_HEAD="-----BEGIN RSA PRIV""ATE KEY-----"

PASS=0
FAIL=0

run_test() {
  local name="$1"
  shift
  echo "Test: $name"
  if "$@"; then
    echo "  PASS"
    PASS=$((PASS + 1))
  else
    echo "  FAIL"
    FAIL=$((FAIL + 1))
  fi
}

# Test 1: Clean temp repo should pass
test_clean_repo() {
  local tmpdir
  tmpdir="$(mktemp -d)"

  cd "$tmpdir"
  git init -q
  git config user.email "test@test.com"
  git config user.name "Test"

  echo "normal content" > file.txt
  echo "another file" > other.py
  git add .
  git commit -q -m "initial"

  # Run secret-scan from within the temp repo
  if bash "$SECRET_SCAN" >/dev/null 2>&1; then
    rm -rf "$tmpdir"
    return 0
  else
    rm -rf "$tmpdir"
    return 1
  fi
}

# Test 2: Private key should be caught
test_private_key() {
  local tmpdir
  tmpdir="$(mktemp -d)"

  cd "$tmpdir"
  git init -q
  git config user.email "test@test.com"
  git config user.name "Test"

  printf '%s\nMIIEowIBAAKCAQEA...\n' "$PK_HEAD" > secret.key

  git add .
  git commit -q -m "add key"

  # Run secret-scan from within the temp repo
  # Use || true to allow non-zero exit from secret-scan (expected when secrets found)
  output=$(bash "$SECRET_SCAN" 2>&1 || true)
  if echo "$output" | grep -q "private_key"; then
    rm -rf "$tmpdir"
    return 0
  else
    rm -rf "$tmpdir"
    return 1
  fi
}

# Test 3: AWS access key should be caught
test_aws_key() {
  local tmpdir
  tmpdir="$(mktemp -d)"

  cd "$tmpdir"
  git init -q
  git config user.email "test@test.com"
  git config user.name "Test"

  echo "$AWS_FIX" > aws.txt
  git add .
  git commit -q -m "add aws"

  output=$(bash "$SECRET_SCAN" 2>&1 || true)
  if echo "$output" | grep -q "aws_access_key"; then
    rm -rf "$tmpdir"
    return 0
  else
    rm -rf "$tmpdir"
    return 1
  fi
}

# Test 4: GitHub PAT should be caught
test_github_pat() {
  local tmpdir
  tmpdir="$(mktemp -d)"

  cd "$tmpdir"
  git init -q
  git config user.email "test@test.com"
  git config user.name "Test"

  echo "$GHP_FIX" > github.txt
  git add .
  git commit -q -m "add github pat"

  output=$(bash "$SECRET_SCAN" 2>&1 || true)
  if echo "$output" | grep -q "github_pat"; then
    rm -rf "$tmpdir"
    return 0
  else
    rm -rf "$tmpdir"
    return 1
  fi
}

# Test 5: GitHub OAuth token should be caught
test_github_oauth() {
  local tmpdir
  tmpdir="$(mktemp -d)"

  cd "$tmpdir"
  git init -q
  git config user.email "test@test.com"
  git config user.name "Test"

  echo "$GHO_FIX" > github.txt
  git add .
  git commit -q -m "add github oauth"

  output=$(bash "$SECRET_SCAN" 2>&1 || true)
  if echo "$output" | grep -q "github_oauth"; then
    rm -rf "$tmpdir"
    return 0
  else
    rm -rf "$tmpdir"
    return 1
  fi
}

# Test 6: Slack token should be caught
test_slack_token() {
  local tmpdir
  tmpdir="$(mktemp -d)"

  cd "$tmpdir"
  git init -q
  git config user.email "test@test.com"
  git config user.name "Test"

  echo "$SLACK_FIX" > slack.txt
  git add .
  git commit -q -m "add slack"

  output=$(bash "$SECRET_SCAN" 2>&1 || true)
  if echo "$output" | grep -q "slack_token"; then
    rm -rf "$tmpdir"
    return 0
  else
    rm -rf "$tmpdir"
    return 1
  fi
}

# Test 7: OpenAI key should be caught
test_openai_key() {
  local tmpdir
  tmpdir="$(mktemp -d)"

  cd "$tmpdir"
  git init -q
  git config user.email "test@test.com"
  git config user.name "Test"

  echo "$OPENAI_FIX" > openai.txt
  git add .
  git commit -q -m "add openai"

  output=$(bash "$SECRET_SCAN" 2>&1 || true)
  if echo "$output" | grep -q "openai_key"; then
    rm -rf "$tmpdir"
    return 0
  else
    rm -rf "$tmpdir"
    return 1
  fi
}

# Test 8: Password assignment should be caught
test_password_assignment() {
  local tmpdir
  tmpdir="$(mktemp -d)"

  cd "$tmpdir"
  git init -q
  git config user.email "test@test.com"
  git config user.name "Test"

  echo 'password = "secret123"' > config.py
  git add .
  git commit -q -m "add password"

  output=$(bash "$SECRET_SCAN" 2>&1 || true)
  if echo "$output" | grep -q "password_assignment"; then
    rm -rf "$tmpdir"
    return 0
  else
    rm -rf "$tmpdir"
    return 1
  fi
}

# Test 9: Email should be caught
test_email() {
  local tmpdir
  tmpdir="$(mktemp -d)"

  cd "$tmpdir"
  git init -q
  git config user.email "test@test.com"
  git config user.name "Test"

  echo "user@example.com" > contact.txt
  git add .
  git commit -q -m "add email"

  output=$(bash "$SECRET_SCAN" 2>&1 || true)
  if echo "$output" | grep -q "email"; then
    rm -rf "$tmpdir"
    return 0
  else
    rm -rf "$tmpdir"
    return 1
  fi
}

# Test 10: macOS user path should be caught
test_macos_path() {
  local tmpdir
  tmpdir="$(mktemp -d)"

  cd "$tmpdir"
  git init -q
  git config user.email "test@test.com"
  git config user.name "Test"

  echo "/Users/john/documents/file.txt" > path.txt
  git add .
  git commit -q -m "add path"

  output=$(bash "$SECRET_SCAN" 2>&1 || true)
  if echo "$output" | grep -q "macos_user_path"; then
    rm -rf "$tmpdir"
    return 0
  else
    rm -rf "$tmpdir"
    return 1
  fi
}

# Test 11: Private IP (192.168.x.x) should be caught
test_private_ip() {
  local tmpdir
  tmpdir="$(mktemp -d)"

  cd "$tmpdir"
  git init -q
  git config user.email "test@test.com"
  git config user.name "Test"

  echo "192.168.1.100" > ip.txt
  git add .
  git commit -q -m "add ip"

  output=$(bash "$SECRET_SCAN" 2>&1 || true)
  if echo "$output" | grep -q "private_ip"; then
    rm -rf "$tmpdir"
    return 0
  else
    rm -rf "$tmpdir"
    return 1
  fi
}

# Test 12: Staged diff should be scanned
test_staged_diff() {
  local tmpdir
  tmpdir="$(mktemp -d)"

  cd "$tmpdir"
  git init -q
  git config user.email "test@test.com"
  git config user.name "Test"

  echo "normal content" > file.txt
  git add .
  git commit -q -m "initial"

  # Stage a new file with a secret
  echo "$AWS_FIX" > staged_secret.txt
  git add staged_secret.txt

  output=$(bash "$SECRET_SCAN" 2>&1 || true)
  if echo "$output" | grep -q "aws_access_key"; then
    rm -rf "$tmpdir"
    return 0
  else
    rm -rf "$tmpdir"
    return 1
  fi
}

# Test 13: Output should be redacted (no secret text in output)
test_redacted_output() {
  local tmpdir
  tmpdir="$(mktemp -d)"

  cd "$tmpdir"
  git init -q
  git config user.email "test@test.com"
  git config user.name "Test"

  echo "$AWS_FIX" > secret.txt
  git add .
  git commit -q -m "add secret"

  output=$(bash "$SECRET_SCAN" 2>&1 || true)
  # Check that the actual secret is NOT in output
  if echo "$output" | grep -q "$AWS_FIX"; then
    rm -rf "$tmpdir"
    return 1
  fi
  # Check that it shows only file:line:pattern
  if echo "$output" | grep -q "secret.txt:1:aws_access_key"; then
    rm -rf "$tmpdir"
    return 0
  else
    rm -rf "$tmpdir"
    return 1
  fi
}

# Test 14: Multiple secrets in one file should all be reported
test_multiple_secrets() {
  local tmpdir
  tmpdir="$(mktemp -d)"

  cd "$tmpdir"
  git init -q
  git config user.email "test@test.com"
  git config user.name "Test"

  printf '%s\n%s\n' "$AWS_FIX" "$GHP_FIX" > multi.txt
  git add .
  git commit -q -m "multi"

  output=$(bash "$SECRET_SCAN" 2>&1 || true)
  # Should find both
  if echo "$output" | grep -q "aws_access_key" && echo "$output" | grep -q "github_pat"; then
    rm -rf "$tmpdir"
    return 0
  else
    rm -rf "$tmpdir"
    return 1
  fi
}

# Test 15: Non-tracked file should not be scanned
test_untracked_ignored() {
  local tmpdir
  tmpdir="$(mktemp -d)"

  cd "$tmpdir"
  git init -q
  git config user.email "test@test.com"
  git config user.name "Test"

  echo "normal" > tracked.txt
  git add tracked.txt
  git commit -q -m "initial"

  # Create untracked file with secret
  echo "$AWS_FIX" > untracked_secret.txt
  # Do NOT add it

  if bash "$SECRET_SCAN" >/dev/null 2>&1; then
    rm -rf "$tmpdir"
    return 0
  else
    rm -rf "$tmpdir"
    return 1
  fi
}

# Test 16: Secret ONLY in staged diff (not committed) should be caught
# This tests the subshell fix - secret added to an already tracked file, staged but not committed
test_secret_only_in_staged_diff() {
  local tmpdir
  tmpdir="$(mktemp -d)"

  cd "$tmpdir"
  git init -q
  git config user.email "test@test.com"
  git config user.name "Test"

  # Create and commit a file with normal content
  echo "normal content" > config.txt
  git add config.txt
  git commit -q -m "initial"

  # Now modify the tracked file to add a secret, and STAGE it (but don't commit)
  echo "$AWS_FIX" >> config.txt
  git add config.txt

  # The secret is ONLY in the staged diff, not in HEAD
  # secret-scan should catch it via the staged diff scan
  output=$(bash "$SECRET_SCAN" 2>&1 || true)
  if echo "$output" | grep -q "aws_access_key"; then
    rm -rf "$tmpdir"
    return 0
  else
    rm -rf "$tmpdir"
    return 1
  fi
}

# Run all tests
run_test "Clean repo passes" test_clean_repo
run_test "Private key detected" test_private_key
run_test "AWS access key detected" test_aws_key
run_test "GitHub PAT detected" test_github_pat
run_test "GitHub OAuth detected" test_github_oauth
run_test "Slack token detected" test_slack_token
run_test "OpenAI key detected" test_openai_key
run_test "Password assignment detected" test_password_assignment
run_test "Email detected" test_email
run_test "macOS user path detected" test_macos_path
run_test "Private IP detected" test_private_ip
run_test "Staged diff scanned" test_staged_diff
run_test "Output redacted" test_redacted_output
run_test "Multiple secrets reported" test_multiple_secrets
run_test "Untracked files ignored" test_untracked_ignored
run_test "Secret only in staged diff" test_secret_only_in_staged_diff

echo ""
echo "Results: $PASS passed, $FAIL failed"
if [ "$FAIL" -gt 0 ]; then
  exit 1
fi
exit 0