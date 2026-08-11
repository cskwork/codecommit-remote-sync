# CodeCommit Remote Sync — Reference

## Why the obvious fix usually fails

Git clients report every authentication problem with the same generic text, so
the failure mode has to be established by evidence, not by the message. The
decisive probe is:

```sh
GIT_TERMINAL_PROMPT=0 git ls-remote --heads origin
```

- `could not read Username` — nothing is stored. The client never had anything
  to send. Any "wrong password" theory is already disproved.
- `403` / `Authentication failed` — something was sent and refused. Now the
  credential or the IAM policy is genuinely at fault.

## Credential helpers are the usual culprit for GUI clients

A GUI client ships its own git build. It reads your global `~/.gitconfig`, so
it sees `credential.helper=osxkeychain` — but if its bundled git has no
`git-credential-osxkeychain` binary, the helper call fails and the client falls
back to its own account store. GitHub Desktop then reports
*"You are not logged in to your account"* for a remote that has nothing to do
with GitHub.

Check what a bundled git actually has:

```sh
ls "/Applications/GitHub Desktop.app/Contents/Resources/app/git/libexec/git-core/" | grep credential
```

Typical GitHub Desktop result: `git-credential-desktop`, `git-credential-manager`,
`git-credential-store`, `git-credential-cache` — and **no** `osxkeychain`.

This is why "it works in my terminal but not in the app" is the signature
symptom, and why embedding credentials in the remote URL is the reliable fix:
a URL with userinfo bypasses the helper chain entirely.

## Auth path matrix

| Path | Works in terminal | Works in GUI clients | Requires |
|---|---|---|---|
| HTTPS Git credentials | yes | yes | IAM **user** (not SSO) |
| `git-remote-codecommit` (`codecommit::`) | yes | **no** | AWS CLI credentials or SSO |
| SSH | yes | with `ssh-agent` | Public key uploaded to the IAM user |

`git-remote-codecommit` signs each request with SigV4, so there is no
username/password for a GUI client to store. If the user authenticates through
IAM Identity Center, HTTPS Git credentials cannot be generated at all — the
section does not appear in the IAM console. In that case a GUI client is not an
option; say so instead of attempting workarounds.

## HTTPS Git credentials: operational facts

- IAM > Users > *user* > Security credentials > "HTTPS Git credentials for AWS
  CodeCommit" > Generate.
- The password is displayed **once**. There is no way to retrieve it later.
- A maximum of **two** credentials may exist per IAM user; the generate button
  is disabled at two, so an old one must be deleted first.
- The username has the form `<iam-user>-at-<account-id>`. Seeing that pattern in
  `git config user.name` or in an old URL means a credential existed before.
- Generating requires `iam:CreateServiceSpecificCredential` on the user, plus
  CodeCommit access such as `AWSCodeCommitPowerUser`.
- These credentials are scoped to CodeCommit only. A leak does not expose other
  AWS permissions, which is what makes URL embedding a contained risk.

## The percent-encoding trap

CodeCommit passwords are base64-derived and routinely contain `/`, `+`, and `=`.
Placed raw into a URL, `/` is parsed as a path separator, so the remote silently
points somewhere else and the failure looks like a rejected credential.

Required encoding: `/` → `%2F`, `+` → `%2B`, `=` → `%3D`.

`scripts/set-remote-credentials.sh` handles this with
`urllib.parse.quote(value, safe="")`. The `safe=""` argument is the whole point —
the default leaves `/` untouched and reintroduces the bug.

## Storing credentials: the three options

1. **Embedded in the remote URL** — plaintext in `.git/config`. Bypasses all
   helpers, so it works everywhere including bundled gits. `git remote -v`
   prints it.
2. **`credential.helper=store`** — plaintext in `~/.git-credentials`. Bundled
   gits usually include this helper. May still be overridden by a GUI client
   that forces its own helper.
3. **`credential.helper=osxkeychain`** — encrypted at rest, but terminal-only in
   practice, for the reason described above.

`.git/config` is not a tracked file, so option 1 does not risk a commit. The
exposure is local: screen sharing, screenshots, and backups.

### When plaintext is acceptable

Allow URL-embedded credentials on a single-user machine the developer controls.
That is the case this skill is built for, and the credential is scoped to
CodeCommit alone.

Do not use them on a shared machine, a CI runner, a build agent, or any host
where another account can read the working tree. There, use a role-based path
(`git-remote-codecommit` with instance or SSO credentials) instead.

Run `scripts/set-remote-credentials.sh --clear` before screen sharing, recording,
or handing the machine to someone else.

## After auth is fixed

Once `diagnose.sh` reports `OK`, authentication is no longer a candidate
explanation. A push that still fails is one of:

- a local hook (`.git/hooks/pre-push`) rejecting it — GUI clients often hide
  hook output, so re-run `git push` in a terminal to see the real reason;
- a CodeCommit approval rule or branch-level IAM policy;
- a non-fast-forward rejection.

## Service status

AWS closed CodeCommit to new customers in July 2024. Existing repositories keep
working, but new repositories cannot be created in accounts that were not
already using it. For a team hitting that wall, migrating the remote is a more
durable answer than tuning credentials.
