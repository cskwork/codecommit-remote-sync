# codecommit-remote-sync

Agent Skill for AWS CodeCommit HTTPS remotes: diagnose the real cause of an auth
failure, and make CodeCommit work in GUI git clients that cannot log into it.

Landing page (KO/EN): https://cskwork.github.io/codecommit-remote-sync/

## Why

Every git client reports CodeCommit auth failures with the same generic text, so
the actual cause gets guessed at. The classic waste of an afternoon:

- GitHub Desktop says *"You are not logged in to your account"* for a remote that
  has nothing to do with GitHub.
- It works in the terminal but not in the app — because the app's bundled git has
  no `git-credential-osxkeychain`, so it silently falls back to its own account
  store.
- The password is correct but rejected — because CodeCommit passwords contain
  `/`, which a URL parses as a path separator.

This skill replaces guessing with a read-only probe that prints one of six
verdicts, then applies the fix that matches.

## Install

```sh
git clone https://github.com/cskwork/codecommit-remote-sync.git \
  ~/.claude/skills/codecommit-remote-sync
```

Works with any harness that reads `SKILL.md` (Claude Code, Codex, Cursor,
Gemini CLI, OpenCode). The scripts are plain bash + python3 and run standalone.

## Use

```sh
scripts/diagnose.sh [repo-path] [remote-name]                  # read-only
scripts/set-remote-credentials.sh [repo-path] [remote-name]    # prompts, hidden input
scripts/set-remote-credentials.sh --clear [repo-path]          # strip credentials back out
```

`diagnose.sh` never prints secrets — it masks the password in the URL it echoes.
`set-remote-credentials.sh` reads the password with `read -s`, so it stays out of
the terminal scrollback and shell history.

### Verdicts

| Verdict | Meaning |
|---|---|
| `OK` | Read authentication succeeds; check push permissions, hooks, and branch policy separately |
| `NO_CREDENTIAL` | Nothing stored for the host |
| `GUI_HELPER_MISSING` | Terminal works, GUI client cannot reach the helper |
| `URL_ENCODING_SUSPECT` | Raw `/` in the embedded password |
| `AUTH_REJECTED` | Sent and refused — rotate or fix the IAM policy |
| `REPO_NOT_FOUND` | Auth accepted, repository or region wrong |
| `NOT_CODECOMMIT` | Remote is not a CodeCommit HTTPS URL |

## Know before you start

- **GUI clients require an IAM user.** With IAM Identity Center (SSO), HTTPS Git
  credentials do not exist and only `git-remote-codecommit` works — which no GUI
  client can use.
- **Embedding credentials in the URL stores them in plaintext** in `.git/config`.
  Not a tracked file, and the credential is scoped to CodeCommit only, but
  `git remote -v` will print it. Use `--clear` before screen sharing.
- **CodeCommit is closed to new customers** since July 2024. Existing repos keep
  working; new ones cannot be created in accounts that never used it.

Details, the auth path matrix, and IAM specifics: [REFERENCE.md](REFERENCE.md).

## License

MIT
