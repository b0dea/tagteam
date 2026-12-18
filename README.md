# tagteam

Run several Claude Code accounts side by side on one Mac: any account in any repo, one shared memory and history, and a conversation that carries on under the next account when one reaches its usage limit.

macOS and zsh only. Not affiliated with Anthropic or OpenAI.

## The problem

Changing account in Claude Code means `/login`, which ends sessions and loses the place. Each account has its own memory, history and settings. A usage limit stops the work until the reset. And from the phone, the Claude app can steer a running session but cannot start one on another account or run a shell command.

## What you get

| Command | What it does |
|---|---|
| `cl` | Starts Claude on the account that isn't at its usage limit and has the most room left (in your listed order when they are about equal) |
| `cl <name>` | Starts it on that account. Every Claude flag passes through: `cl acme --continue` |
| `cl next`, `cl <name>` typed as the whole prompt inside a session | Moves that conversation to another account, context kept |
| `cl-doctor` | Shows every account's login, links, last limit, and anything wrong |
| `cl-check` | The same as a quiet check for a daily job: prints only problems |
| `cl-usage` | Each account's usage windows and time to reset: as its own sessions saved them when that was within the hour, asked from the account otherwise. Adds Codex's from its own session record |
| `cl-ls` | Every running Claude session across the accounts: busy, idle or waiting (and for what), since when, the folder and its name. A session whose process is gone is shown as stopped, with the line that reopens it |
| `dev`, `dev <repo>`, `dev home` | A tmux session per repo (a shell window and a Codex window), or one general session |
| `tn home`, `tn <company>`, `tn <company> 2h` | Switches the Tailscale profile. A company one closes the Mac to incoming connections; with a time it switches back by itself |
| `tn warp on`, `tn warp off` | Cloudflare WARP, with a check that it really connected |

And with nothing to type:
- When an account hits its limit, the same conversation reopens on the next free account in the same terminal.
- The phone gets a push when an account hits its limit, is signed out or is blocked.
- The status line shows which account the session spends, and which accounts are out and for how long.
- A shell on the Mac from the phone (SSH over Tailscale into tmux), opened with a Face ID key.

You don't need all of it. The accounts and `cl` stand alone. The push, `tn`, `dev` and the phone shell are separate steps.

## Quick start

You need macOS, zsh, `jq`, and Claude Code logged in at `~/.claude`.

1. `cp etc/accounts.example.zsh etc/accounts.zsh` and name your accounts in it.
2. `zsh tests/run.zsh` should end with `failed 0`. It runs in a throwaway home folder, so it is safe anywhere.
3. Read `bin/install.sh`, run `bash bin/install.sh`, and open a new terminal.
4. `bash bin/new-account-dir.sh <name> --share`, then `cl <name>` in a repo and log in, at the Mac.
5. `cl-doctor` should list both accounts with no `!` line.

By default the installer pins this Mac to subscription logins, which logs out a Claude Code or Codex that runs on an API key. If you use one, set `CC_PIN_LOGIN=off` in `etc/accounts.zsh` first.

[docs/setup.md](docs/setup.md) has every step with its check, every setting, and the separate steps for the push, Tailscale and the phone shell.

## How it works, in short

- Each account is a folder `~/.claude-<name>` with its own login. That is the one way Claude Code documents for holding several accounts (`CLAUDE_CONFIG_DIR`). No login token is copied or moved.
- Links back to `~/.claude` give every account the same settings, hooks, skills and instructions. With `--share`, history and memory are linked too, which is what lets another account continue a conversation.
- A hook notes when a session stops at a usage limit, and `cl` reopens the same conversation under the account with the most room left. `CC_ROTATE=off` turns that off.
- What runs is an installed copy. An agent can edit this repo without changing anything until you read the diff and install again.

More:
- [docs/how-it-works.md](docs/how-it-works.md): each part, the decisions and their reasons, the security model, the traps.
- [docs/setup.md](docs/setup.md): setup, settings, testing and fixing, what is not proven yet.
- [docs/design-notes.md](docs/design-notes.md): the research, with a source for every claim, and every alternative that was checked. [docs/sources.md](docs/sources.md) lists the links.
- [docs/lost-phone.md](docs/lost-phone.md): what to revoke if the phone is lost.

## Before you use it

- **Your plans' terms are yours to read.** Use it with accounts that are yours to use: your own subscriptions, and seats an employer gave you for that work. Anthropic's consumer terms say usage limits assume ordinary, individual usage, and say nothing for or against continuing under another account. Read the terms of your own plans and decide; `CC_ROTATE=off` keeps the accounts side by side without the automatic move.
- **A company seat can cost the company money.** Past its plan, a seat whose company has usage credits on does not stop: it bills at API rates. List such a seat in `CC_MANUAL`, and `cl` only ever uses it by name.
- **It changes your Mac.** The installer adds one line to `~/.zshrc`, hooks and a status line under `~/.claude`, a hook and a login pin for Codex if you have it, and, with sudo, machine-wide managed settings. `bash bin/install.sh undo` takes it all out.
- **It is one person's setup, made generic.** The setup it comes from runs daily on one Mac (macOS 27, Claude Code 2.1.352, Codex CLI 0.178, Tailscale 1.106). The generic installer has not been run on another Mac yet, and Claude Code changes often: `cl-check` is how a breaking change gets noticed.

## Credits

- [claude-ccd](https://www.npmjs.com/package/claude-ccd): the idea of a StopFailure hook that reopens the same session on the next account.
- [ccsw](https://docs.rs/crate/ccsw/0.1.0/source/README.md): prior art for one config folder per account, linked into `~/.claude` with a shared `projects`.
- [Herdr](https://github.com/herdrdev/herdr): the idea of one list of sessions across accounts (`cl-ls`), and of reading Codex's usage from its own session records.

The tools that were looked at and not used are listed, with reasons, in [docs/design-notes.md](docs/design-notes.md).

## License

MIT. See [LICENSE](LICENSE).
