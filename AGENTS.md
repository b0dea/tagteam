# AGENTS.md

Scripts for running several Claude Code accounts side by side on one Mac, plus the phone and network setup around them. `docs/how-it-works.md` says what each part does, `docs/setup.md` the order to set it up in, and `docs/design-notes.md` holds the research behind it.

- The owner runs `bin/install.sh`, `bin/mcp-files.sh`, `bin/new-account-dir.sh` and the `bin/*-setup.sh` scripts, not you: they write agent settings, hooks, shell startup files and, with sudo, system files. You may edit them. Say so when you do, because the owner reads the diff before running them. If a guard on this Mac refuses a write or a command, hand the step to the owner; do not look for another route.
- Never run `claude auth login` or `/login` over SSH, and never print tokens. The files `bin/mcp-files.sh` writes under `~/.config/claude/` can hold tokens.
- The owner's shell and Claude run installed copies of `shell/tagteam.zsh`, `etc/accounts.zsh`, `hooks/*.sh` and `etc/statusline.sh`, never the repo files. After changing one, say that an install is due.
- The owner's accounts, folders and tailnets go in `etc/accounts.zsh`, which git ignores. Keep names, logins and addresses out of tracked files.
- Test with `zsh tests/run.zsh`. It runs against a throwaway home built from `tests/fixture-home/`, with stand-ins for `claude`, `codex`, `tailscale`, `curl`, the Keychain and tmux. Add a test for each behaviour you change, and check it fails when the behaviour is broken.
