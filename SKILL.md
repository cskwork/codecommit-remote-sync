---
name: codecommit-remote-sync
description: Diagnose and fix AWS CodeCommit HTTPS remote authentication so push/pull works from the terminal and from GUI clients that cannot log into CodeCommit (GitHub Desktop, Fork, Tower, SourceTree). Covers "could not read Username", GitHub Desktop's "You are not logged in to your account" on a non-GitHub remote, missing git-credential-osxkeychain in a bundled git, percent-encoding traps in CodeCommit passwords, IAM HTTPS Git credentials vs git-remote-codecommit vs SSH, and credential rotation. Use when a CodeCommit remote fails to authenticate, when wiring a CodeCommit repo into a GUI git client, or on requests like "codecommit push 안 됨", "GitHub Desktop에 codecommit 연결", "codecommit 자격증명 설정".
---

# CodeCommit Remote Sync

Fix CodeCommit HTTPS auth without guessing. Diagnose first — the same generic
client error covers six different root causes.

## Quick start

```sh
scripts/diagnose.sh                 # read-only; prints a verdict
scripts/set-remote-credentials.sh   # prompts, percent-encodes, sets URL, verifies
```

`diagnose.sh` never prints secrets. `set-remote-credentials.sh` reads the
password with `read -s`, so it stays out of the screen and shell history.

## Diagnose before changing anything

Run `scripts/diagnose.sh [repo-path] [remote-name]`. Map its verdict:

| Verdict | Root cause | Action |
|---|---|---|
| `NO_CREDENTIAL` | Nothing stored for the host | Get IAM HTTPS Git credentials, then set them |
| `GUI_HELPER_MISSING` | Bundled git lacks the configured helper | Embed credentials in the remote URL |
| `URL_ENCODING_SUSPECT` | Raw `/ + =` in the URL password | Re-run the set script (it encodes) |
| `AUTH_REJECTED` | Credentials present but refused | Rotate in IAM, or check the CodeCommit IAM policy |
| `NOT_CODECOMMIT` | Remote is not a CodeCommit HTTPS URL | Wrong remote; this skill does not apply |
| `OK` | Auth succeeds | A failing push is a hook or branch policy, not auth |

## Pick an auth path first

This choice is a hard constraint, not a preference:

- **IAM user + HTTPS Git credentials** — the only path that works with GUI
  clients. IAM > Users > Security credentials > "HTTPS Git credentials for AWS
  CodeCommit". Password is shown once; max 2 per user.
- **IAM Identity Center (SSO)** — HTTPS Git credentials do not exist. You must
  use `git-remote-codecommit` (`codecommit::` URLs), which signs every request
  with SigV4 and has no username/password. **GUI clients cannot use it.**
- **SSH** — works, but the key must be uploaded to the IAM user, and GUI
  clients need the key in `ssh-agent`.

If the user is on SSO and wants a GUI client, say so plainly rather than
attempting workarounds. See [REFERENCE.md](REFERENCE.md).

## Wiring a GUI client (GitHub Desktop et al.)

1. Confirm the client cannot authenticate CodeCommit itself. It will not — it
   only knows its own hosting service.
2. Run `scripts/set-remote-credentials.sh` to embed encoded credentials in the
   remote URL. This bypasses the credential-helper chain entirely, which is the
   part that breaks in bundled gits.
3. In the client, use **Add Local Repository**, never Clone or Sign in.
4. Tell the user the password now sits in plaintext in `.git/config`, and that
   `git remote -v` will print it.

## Rotation and cleanup

```sh
scripts/set-remote-credentials.sh --clear   # strip credentials back out of the URL
```

Run `--clear` before sharing a screen, archiving the repo, or handing the
machine over. Rotating means deleting the credential in IAM and re-running the
set script — the old URL keeps failing until you do.

## Do not

- Do not report a fixed auth problem until `diagnose.sh` prints `OK`.
- Do not blame auth for a rejected push once auth is `OK`; check hooks and
  branch policies.
- Do not paste the password into a chat, a command line, or a committed file.

Deeper failure modes, the GUI client matrix, and IAM policy notes are in
[REFERENCE.md](REFERENCE.md).
