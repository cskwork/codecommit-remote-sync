#!/usr/bin/env bash
# Read-only diagnosis of a CodeCommit HTTPS remote. Prints a verdict; never prints secrets.
# Usage: diagnose.sh [repo-path] [remote-name]
set -uo pipefail

REPO="${1:-.}"
REMOTE="${2:-origin}"

fail() { printf '%s\n' "$*" >&2; exit 2; }

git -C "$REPO" rev-parse --git-dir >/dev/null 2>&1 || fail "not a git repository: $REPO"
URL=$(git -C "$REPO" remote get-url "$REMOTE" 2>/dev/null) || fail "no such remote: $REMOTE"

echo "repo:   $(cd "$REPO" && pwd)"
echo "remote: $REMOTE"

if [[ "$URL" != https://*git-codecommit.*.amazonaws.com/* ]]; then
  echo "url:    $URL"
  echo
  echo "VERDICT: NOT_CODECOMMIT"
  echo "This remote is not a CodeCommit HTTPS URL. This skill does not apply."
  exit 0
fi

# userinfo = everything between the scheme and the LAST '@' preceding the host.
REST="${URL#https://}"
USERINFO=""
HAS_CREDS=0
if [[ "$REST" == *@* ]]; then
  USERINFO="${REST%@*}"
  HAS_CREDS=1
fi

HOSTPART="${REST##*@}"
HOST="${HOSTPART%%/*}"
REGION="${HOST#git-codecommit.}"; REGION="${REGION%%.*}"

if (( HAS_CREDS )); then
  echo "url:    https://${USERINFO%%:*}:****@${HOST}/..."
else
  echo "url:    $URL"
fi
echo "region: $REGION"

# Raw '/' inside the userinfo means the password was not percent-encoded:
# git parses it as a path separator and the URL silently points elsewhere.
ENCODING_SUSPECT=0
if (( HAS_CREDS )) && [[ "$USERINFO" == */* ]]; then
  ENCODING_SUSPECT=1
fi

echo
echo "--- credential helpers ---"
git -C "$REPO" config --get-regexp '^credential\.' 2>/dev/null | sed 's/^/  /' || true
SYSTEM_HELPERS=$(git -C "$REPO" config --get-all credential.helper 2>/dev/null | tr '\n' ' ')
[[ -z "${SYSTEM_HELPERS// }" ]] && echo "  (none configured)"

# A configured helper that has no binary fails silently and looks like bad credentials.
for h in $SYSTEM_HELPERS; do
  [[ "$h" == !* || -z "$h" ]] && continue
  if ! command -v "git-credential-$h" >/dev/null 2>&1 \
     && [[ ! -x "$(git --exec-path)/git-credential-$h" ]]; then
    echo "  WARNING: helper '$h' is configured but no git-credential-$h binary was found"
  fi
done

# GUI clients ship their own git, often without the helper the global config names.
DESKTOP_CORE="/Applications/GitHub Desktop.app/Contents/Resources/app/git/libexec/git-core"
GUI_HELPER_GAP=0
if [[ -d "$DESKTOP_CORE" ]]; then
  echo
  echo "--- GitHub Desktop bundled git ---"
  ls "$DESKTOP_CORE" 2>/dev/null | grep -iE '^git-credential[a-z-]*$' | sed 's/^/  /'
  for h in $SYSTEM_HELPERS; do
    [[ "$h" == !* || -z "$h" ]] && continue
    [[ -e "$DESKTOP_CORE/git-credential-$h" ]] || GUI_HELPER_GAP=1
  done
fi

echo
echo "--- connectivity ---"
ERR=$(GIT_TERMINAL_PROMPT=0 GIT_ASKPASS=/usr/bin/false \
      git -C "$REPO" ls-remote --heads "$REMOTE" 2>&1 >/dev/null)
RC=$?

if (( RC == 0 )); then
  echo "  ls-remote: success"
  echo
  if (( HAS_CREDS == 0 && GUI_HELPER_GAP == 1 )); then
    echo "VERDICT: GUI_HELPER_MISSING"
    echo "Terminal auth works, but GitHub Desktop's bundled git lacks the configured"
    echo "helper, so it cannot retrieve these credentials. Embed them in the remote"
    echo "URL instead: scripts/set-remote-credentials.sh"
    exit 0
  fi
  echo "VERDICT: OK"
  echo "Authentication succeeds. A rejected push is a hook or branch policy, not auth."
  exit 0
fi

printf '%s\n' "$ERR" | sed 's/^/  /'
echo

# Checked first: a raw '/' corrupts the URL before auth is ever attempted, and the
# resulting error text varies wildly (URL rejected, bad port, no such host).
if (( ENCODING_SUSPECT )); then
  echo "VERDICT: URL_ENCODING_SUSPECT"
  echo "The embedded password contains a raw '/', so the URL is malformed and the"
  echo "error above is a parsing failure, not an authentication one."
  echo "Re-run scripts/set-remote-credentials.sh, which percent-encodes it."
  exit 0
fi

if [[ "$ERR" == *"could not read Username"* || "$ERR" == *"could not read Password"* ]]; then
  echo "VERDICT: NO_CREDENTIAL"
  echo "No credentials are stored for this host. Generate IAM HTTPS Git credentials,"
  echo "then run scripts/set-remote-credentials.sh."
  exit 0
fi

if [[ "$ERR" == *"not found"* || "$ERR" == *"404"* ]]; then
  echo "VERDICT: REPO_NOT_FOUND"
  echo "Authentication was accepted but the repository path does not resolve. Check the"
  echo "repository name and the region in the URL; CodeCommit is region-scoped."
  exit 0
fi

if [[ "$ERR" == *"403"* || "$ERR" == *"Authentication failed"* || "$ERR" == *"denied"* ]]; then
  echo "VERDICT: AUTH_REJECTED"
  echo "Credentials were sent and refused. Rotate the HTTPS Git credential in IAM, or"
  echo "check that the IAM user has CodeCommit access to this repository."
  exit 0
fi

echo "VERDICT: UNKNOWN"
echo "Unrecognized failure. Treat the ls-remote output above as the primary evidence."
