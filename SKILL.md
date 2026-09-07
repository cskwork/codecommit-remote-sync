---
name: codecommit-remote-sync
description: Diagnose AWS CodeCommit HTTPS authentication failures in terminal and GUI Git clients, then configure or rotate the appropriate credential path.
---

# CodeCommit Remote Sync

Fix CodeCommit HTTPS auth without guessing. Every root cause surfaces as the same
generic client error, so the verdict comes from `diagnose.sh`, not from the message.

## Quick start

```sh
scripts/diagnose.sh [repo-path] [remote-name]                # read-only; prints a verdict
scripts/set-remote-credentials.sh [repo-path] [remote-name]  # prompts, percent-encodes, sets URL, verifies
```

Both default to `.` and `origin`.

`diagnose.sh` never prints secrets. `set-remote-credentials.sh` reads the
password with `read -s`, so it stays out of the screen and shell history.

## Diagnose before changing anything

Run `scripts/diagnose.sh` and map its verdict:

| Verdict | Root cause | Action |
|---|---|---|
| `NO_CREDENTIAL` | Nothing stored for the host | Get IAM HTTPS Git credentials, then set them |
| `GUI_HELPER_MISSING` | Bundled git lacks the configured helper | Embed credentials in the remote URL |
| `URL_ENCODING_SUSPECT` | Raw `/ + =` in the URL password | Re-run the set script (it encodes) |
| `AUTH_REJECTED` | Credentials present but refused | Rotate in IAM, or check the CodeCommit IAM policy |
| `REPO_NOT_FOUND` | Auth accepted, repository or region wrong | Fix the repository name or the region in the URL |
| `NOT_CODECOMMIT` | Remote is not a CodeCommit HTTPS URL | Wrong remote; this skill does not apply |
| `UNKNOWN` | Unrecognized failure | Read `REFERENCE.md`; the `ls-remote` output is the primary evidence |
| `OK` | The read probe authenticates | Investigate push permission, branch policy, hooks, and the actual failing command separately |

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
attempting workarounds.

## Wiring a GUI client (GitHub Desktop et al.)

A GUI client authenticates only its own hosting service, so it will never log into
CodeCommit. Embed the credentials instead:

1. Confirm the machine is single-user and controlled by this developer. On a shared
   machine, a CI runner, or a build agent, use `git-remote-codecommit` with the
   user's AWS or SSO credentials — terminal-only, and no plaintext password.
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

## Finish

Re-run `scripts/diagnose.sh` after credential or remote changes. An `OK` verdict proves the read-auth probe; a push/pull claim also needs evidence from that requested operation. Do not push merely to test a diagnosis-only request. The password
belongs only in the script's hidden prompt — never in a chat message, a command
line, or a committed file.

Read [REFERENCE.md](REFERENCE.md) before picking an auth path for an SSO account,
before embedding credentials, and on an `UNKNOWN` or `AUTH_REJECTED` verdict: it
holds the decisive `ls-remote` probe, the GUI client matrix, IAM policy and
rotation specifics, and the shared-machine rule.
