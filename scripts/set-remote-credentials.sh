#!/usr/bin/env bash
# Embed percent-encoded CodeCommit HTTPS Git credentials in a remote URL, so GUI git
# clients that cannot authenticate CodeCommit can still push. --clear strips them out.
# Usage: set-remote-credentials.sh [--clear] [repo-path] [remote-name]
set -euo pipefail

CLEAR=0
if [[ "${1:-}" == "--clear" ]]; then CLEAR=1; shift; fi
REPO="${1:-.}"
REMOTE="${2:-origin}"

fail() { printf '%s\n' "$*" >&2; exit 2; }

git -C "$REPO" rev-parse --git-dir >/dev/null 2>&1 || fail "not a git repository: $REPO"
URL=$(git -C "$REPO" remote get-url "$REMOTE" 2>/dev/null) || fail "no such remote: $REMOTE"
[[ "$URL" == https://*git-codecommit.*.amazonaws.com/* ]] \
  || fail "not a CodeCommit HTTPS remote: $URL"

# Strip any existing credentials so re-running is idempotent rather than nesting them.
REST="${URL#https://}"
BARE="https://${REST##*@}"

if (( CLEAR )); then
  git -C "$REPO" remote set-url "$REMOTE" "$BARE"
  echo "Credentials removed from the '$REMOTE' URL."
  echo "$BARE"
  echo "Note: pushes from GUI clients will fail until you set them again."
  exit 0
fi

command -v python3 >/dev/null 2>&1 || fail "python3 is required for URL encoding"

printf 'CodeCommit username (e.g. alice-at-123456789012): '
read -r CC_USER
[[ -n "$CC_USER" ]] || fail "username is required"
printf 'CodeCommit password (input hidden): '
read -rs CC_PASS
echo
[[ -n "$CC_PASS" ]] || fail "password is required"

if [[ "$CC_USER" != *-at-* ]]; then
  echo "Warning: username does not look like an IAM HTTPS Git credential (<user>-at-<account-id>)." >&2
fi

# safe="" is essential: the default leaves '/' unencoded, which silently breaks the URL.
encode() { CC_V="$1" python3 -c 'import os,urllib.parse
print(urllib.parse.quote(os.environ["CC_V"], safe=""))'; }

ENC_USER=$(encode "$CC_USER")
ENC_PASS=$(encode "$CC_PASS")
unset CC_PASS

git -C "$REPO" remote set-url "$REMOTE" "https://${ENC_USER}:${ENC_PASS}@${BARE#https://}"

echo "Remote '$REMOTE' updated. Verifying..."
if GIT_TERMINAL_PROMPT=0 GIT_ASKPASS=/usr/bin/false \
   git -C "$REPO" ls-remote --heads "$REMOTE" >/dev/null 2>&1; then
  echo "OK - authentication succeeded."
  echo "The password is now stored in plaintext in .git/config and 'git remote -v'"
  echo "will print it. Run with --clear to remove it."
else
  echo "FAILED - credentials were set but rejected." >&2
  echo "Run scripts/diagnose.sh for the verdict." >&2
  exit 1
fi
