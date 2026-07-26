# Git hooks

These are **not installed**. Nothing in this repository installs a git hook for
you, and no script here will write to `.git/hooks/` unless you run it yourself.

That is a deliberate choice. A hook is code that runs on your machine every
time you commit; a repository that silently installs one has arranged to
execute arbitrary code on your behalf. You should read these two files before
you install them — they are short.

| Hook | What it does | Runtime |
|---|---|---|
| `pre-commit` | Runs `scripts/preflight.sh` over your **staged** files: privacy guard, workflow validation, whitespace/JSON, Python syntax | < 1s typically |
| `commit-msg` | Checks the subject line shape (`<type>[(scope)]: <summary>`, under 72 chars) | instant |

## Install

The one-liner, run from the repo root:

```sh
ln -sf ../../.github/hooks/pre-commit  .git/hooks/pre-commit
ln -sf ../../.github/hooks/commit-msg  .git/hooks/commit-msg
```

Symlinks, not copies, so the hooks stay current when someone improves them.
The `../../` is relative to `.git/hooks/`, which is where the symlink lives.

Alternatively, point git at this directory wholesale (git 2.9+):

```sh
git config core.hooksPath .github/hooks
```

That picks up every hook here automatically, including ones added later — which
is either the convenience or the drawback, depending on how much you trust
future commits. The symlink approach is the more conservative one.

## Verify it worked

```sh
bash scripts/preflight.sh        # same checks, run by hand
git commit --allow-empty -m "bad subject line"   # commit-msg should reject this
```

## Uninstall

```sh
rm -f .git/hooks/pre-commit .git/hooks/commit-msg
git config --unset core.hooksPath
```

## Bypassing

```sh
git commit --no-verify
```

This is fine for a work-in-progress commit on your own branch. CI runs the same
checks and is the real gate — the hook exists to save you a round trip, not to
be the enforcement.

**One exception.** If you bypass the hook and it was the **privacy guard** that
failed, say so in the PR description. Not because CI will miss it (it will not),
but because a reviewer needs to know the finding was seen and deliberately
carried, rather than never noticed. See `CONTRIBUTING.md`.
