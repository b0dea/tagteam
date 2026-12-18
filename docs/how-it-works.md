# How it works

Each part of tagteam, why it is built this way, the security model and the traps. The research behind it, with sources, is in [design-notes.md](design-notes.md).

## Why this approach

**Claude Code's own config folders, and nothing else.** Claude Code documents one way to hold several accounts: a separate config folder per account, chosen with `CLAUDE_CONFIG_DIR`. Everything here is built on that. The account-switcher tools were checked and not used: most swap the one global login, so accounts can't run side by side, and several copy login tokens out of the Keychain into their own store. Third-party clients that run on subscription logins are the clearly risky part of the terms, so there are none here.

**Links, so the accounts are one setup.** Each account folder links back to the main `~/.claude` for instructions, settings, hooks, skills, agents and commands. One `settings.json` for everyone.

**A shared store, so a conversation can continue elsewhere.** History, memory, plugins and rewind checkpoints are linked too. That is what makes `cl other --continue` reopen the conversation another account just left. The cost: a bad memory note is read by every account, and undoing the sharing can't unmix the data.

**A small hook plus `cl` for the move at a limit.** Claude's own wait-for-reset doesn't start by itself in Remote Control sessions or for weekly limits. The existing rotation tools either act on the global login, or kill and relaunch Claude on a guess. One of them (`claude-ccd`) had the right idea, a StopFailure hook that reopens the same session on the next account, and that design is what was rebuilt here, with the security holes found in review closed.

**Native background sessions for Claude; tmux only for Codex and the phone shell.** Claude Code's own background sessions survive the editor closing and work with Remote Control, with nothing to install. tmux would add a layer Claude doesn't need.

**Herdr is the one to watch.** It is the only tool found that would give one view of Claude and Codex sessions across accounts, with a phone app. It was skipped for now: it was young (TUI 0.9.5), had open issues around resuming sessions, read session status off the screen, and its iOS app sent no background push. The bar set for trying it: a stable release after 0.9.5, its resume issue closed, and several accounts resuming correctly after a reboot. If it gets there, it could replace `dev`, the tmux part and maybe the push.

**SSH over Tailscale for the phone shell.** Nothing goes through a vendor, the key never leaves the phone, and the door can be held to one user, one key and one source address. Phone terminal apps were compared on one point: the key must live in the Secure Enclave. Termius and Blink document that; one popular alternative keeps keys that can be copied out, and its optional hook sends prompt snippets to its vendor.

**Cloud sessions for lid-closed work, no hosted box.** A VM is one more host to harden, and it means logging in to Claude over SSH, which is the one thing never to do (see [Traps](#traps)).

[design-notes.md](design-notes.md) has the full table of alternatives, with versions and links, and the list of what was cut and why.

## The parts

### Accounts
- `~/.claude` stays the main account, untouched. Every other account is a folder `~/.claude-<name>` with its own login in the macOS Keychain.
- `bin/renew-logins.sh` logs in again every account whose sign-in ends within ten days, one browser login after the other. A stored sign-in ends about a month after the login; `cl-doctor` warns in the last days.
- `bin/new-account-dir.sh <name>` makes the folder and the links. With `--share` it also links `projects` (history and memory), `plugins`, `history.jsonl`, `file-history` and `session-env`.
- Not shared: `.claude.json` (login, trust answers, MCP state). Each account asks the trust question once per repo.
- `cl` is a zsh function in `shell/tagteam.zsh`. It picks the folder, adds the MCP files, removes API keys and cloud-provider switches from the environment, and refuses to run in `$HOME`.

### Shared memory
Claude asks for permission on every memory write when `projects` is reached through a link, and auto mode can't approve it (an open Claude Code bug). Two things fix it:
- `hooks/shared-projects-allow.sh`, a PermissionRequest hook that allows exactly this project's memory notes and this session's tool results, and nothing else.
- `cl` passes each sharing account the main account's real memory folder for the repo (`autoMemoryDirectory` through `--settings`), which covers background sessions.

### MCP servers
Servers in a repo's `.mcp.json` work for every account already. Servers added to the main account by hand live in its `.claude.json`, which the other accounts don't read. `bin/mcp-files.sh` copies them into files under `~/.config/claude/`, one shared file and one per repo, and `cl` passes them with `--mcp-config=<file>`.

### Moving at a limit
1. A StopFailure hook (`hooks/account-alert.sh`) fires when a session fails on a usage limit. It logs the account and the reset time to `~/.claude-limits.log`, and pushes to the phone.
2. If `cl` started the session, the hook leaves the session id in a small note file and ends the session.
3. `cl`, which was waiting, reads the note, picks the next free account that shares the store, and reopens the conversation with `--resume`.

`hooks/cl-move.sh` does the same when you type `cl next` or `cl <name>` as a prompt: it catches the line before anything is sent to Claude.

What it does not move: a headless or background run, a session started with a prompt on the command line, and an account that doesn't share the store. Those stop at the limit; `cl --continue` then picks the next account. `CC_ROTATE=off` turns the automatic move off.

### Alerts
Pushover, with its two keys in the login Keychain (`bin/push-setup.sh`). The push names the account and the reset time, never a repo or path. One push per account and kind per fifteen minutes. A push that fails is noted in the log, and `cl-doctor` reports it.

Codex has no event for a usage limit, but it writes its usage windows and credit balance into each session's record. A hook on Codex's `Stop` event reads them at the end of every turn and pushes once when a window passes 90% and once when it is used up; `bin/install.sh` adds that one entry to `~/.codex/hooks.json` when the file exists, and Codex may ask you to trust it under `/hooks`.

### The status line (the HUD)
`etc/statusline.sh` draws the line under the prompt in every session, refreshed every ten seconds:

```
solo ⇄ │ Opus 1M ·xhigh │ my-repo ⎇ main ●3 ↑1 │ ctx 34% │ 5h 41% ⟳2h12m · 7d 12% │ out: acme ⟳2h10m │ $2.14
```

| Segment | Meaning |
|---|---|
| `solo ⇄` | The account this session spends. `⇄` means `cl` started it and can move it to another account |
| `Opus 1M ·xhigh` | Model, reasoning effort, and `⚡` in fast mode |
| `my-repo ⎇ main ●3 ↑1` | Project folder, worktree if any, branch, changed files, commits ahead or behind, `⚠` for conflicts |
| `ctx 34%` | Context window used. Amber from 70%, red from 90% |
| `cache 4m` | Shown only while the prompt cache is warm: time until the next request re-pays the whole prefix |
| `5h 41% ⟳2h12m · 7d 12%` | The account's usage windows and time to reset. `▲` means on pace to run out before the reset. Individual plans only: company seats get no figures here |
| `out: acme ⟳2h10m` | Accounts at their usage limit and when each is back, from the limits log. Where not to move to |
| `$2.14` | Session cost as Claude reports it |

Every segment is optional and disappears rather than show a wrong number. Text from the session, the repo and the log is stripped of control characters before it is printed, and git runs with a repo's own hooks, filters and transports switched off, because a status line runs in every repo you open, trusted or not.

`bin/install.sh` installs it and adds the `statusLine` entry to `settings.json` only when you have no status line of your own. If you have one, copy the account segment and the `out:` segment into it.

### The check
`cl-check` runs `cl-doctor` and prints only warnings: a dropped login, a link replaced by a real file, an account on the wrong login method, a company tailnet that accepts connections, a phone door whose rules changed. (`cl-doctor` also says when the installed copies are behind the repo; the daily check leaves that out.) When the Claude version changes it also runs one small real session to confirm shared memory still works. Run it from a daily job of your own:

```sh
PATH=/opt/homebrew/bin:$HOME/.local/bin:$PATH zsh -c 'source ~/.config/claude/tagteam.zsh && cl-check'
```

A launchd or cron job starts with a bare `PATH`, so give it the folders `claude`, `jq` and `tailscale` live in, or every account reports no login. It exits 1 when it has something to say.

### The phone
- **Claude app:** with Remote Control on, running sessions show in the app of the account that runs them. Outbound only, no open port.
- **A shell:** a terminal app on the phone with a Secure Enclave key reaches the Mac's sshd over your own Tailscale network and lands in tmux. `bin/remote-setup.sh` installs the sshd rules and the key; `etc/010-remote-hardening.conf` is the rules file.
- tmux has to be started at the Mac, not over SSH: only a session started at the Mac can read the Keychain where the logins are. With `CC_PHONE_SHELL=on`, a terminal opened at the Mac makes the general `home` session if it is missing, and a shell from the phone goes straight into it.

## Decisions, and why

| Decision | Why |
|---|---|
| One-hop links only | Claude replaces two-hop link chains silently (open bug). The script stops if the main `settings.json` is itself a link |
| The move at a limit is slow and capped | The terms say nothing against it, but plan limits "assume ordinary, individual usage". An account left at a limit isn't gone back to within the hour |
| A seat whose company has usage credits on is used by name only (`CC_MANUAL`) | Past its plan such a seat doesn't stop, it bills the company at API rates. `cl` never starts it or moves onto it by itself; `cl-usage` shows which seats have credits on |
| No pay-as-you-go anywhere | `cl` drops API keys and provider switches; machine-wide managed settings pin the subscription login so a repo's own settings can't bring a key back; Codex is pinned to its ChatGPT login. **If you use an API key with Claude Code or Codex on this Mac, set `CC_PIN_LOGIN=off` before installing** |
| Every account runs the same model | One shared `settings.json`. `/model` and `/config` in one account change all of them |
| Remote Control server mode off | One more long-running process per account, and its spawned sessions are reported to ignore the account folder |
| Pushover for the push | ntfy came first; its iPhone app never showed a banner, with the server, topic, phone settings and firewall all ruled out |
| Plain SSH plus tmux for the phone, mosh optional | mosh needs its own firewall rules and falls back silently |
| The phone's key in a root-owned file, allowed from the phone's Tailscale address only | Nothing running as you (an agent included) can add a key. The whole Tailscale range isn't enough: some ISPs hand out those addresses, and so does every device on a company tailnet |
| Post-quantum key exchange only on the phone door, preferred for outgoing SSH | So a recorded session can't be decrypted later. macOS's own SSH config puts a classical exchange first; `bin/pq-setup.sh` fixes the outgoing side |
| Shields up on every company tailnet | On a network that isn't yours, nobody connects in to the Mac. Your own tailnet stays reachable, for the phone |
| Keep switching Tailscale profiles with `tn` | A device is on one tailnet at a time. The ways to avoid switching are in the design notes, for the day switching costs too much |
| You run the installers, not the agent | See the security model |

## Security model

Agents run with your privileges and are treated as possibly confused or misled. So:

- **Decide what agents may not write.** The strong form is a root-owned PreToolUse hook that refuses agent writes to `settings.json` and `hooks` in every account folder, to `~/.config/claude/`, `~/.zshrc` and `~/.codex/config.toml`, and stops agents running the installers. This repo includes no such guard. Without one, keep the same split by agreement: the agent edits the repo, you read the diff and run the installer.
- **Installed copies, not repo files.** Your shell sources `~/.config/claude/tagteam.zsh` and Claude runs the hooks in `~/.claude/hooks`, both copied there by `bin/install.sh`. Agents can edit the repo; that doesn't change what runs. `cl-doctor` says when the copies are behind.
- **Nothing a session writes is trusted.** The hand-off note, the limits log and the temp files can all be written from inside a session. So: a by-name account is never a target, only a conversation saved for the current folder is reopened, an account left at a limit isn't gone back to within the hour, control characters are stripped from everything logged, and files are never written through a link someone left at the path.
- **Secrets stay out of sight.** Logins are in the Keychain. The Pushover keys go to `curl` and `security` on stdin, never on a command line. Scripts print no tokens. The files `bin/mcp-files.sh` writes can hold tokens: mode 600, never commit them.
- **The SSH door** accepts one user, one key, one source address, public keys only, no forwarding, no root. After installing, `bin/remote-setup.sh` asks sshd what it will really apply and stops if any rule differs or if any sshd file holds a `Match` block.

## Traps

- **Never run `/login` or `claude auth login` over SSH.** With the Keychain locked, Claude falls back to a credentials file; the two stores drift and the login gets revoked. Every login happens at the Mac.
- **Don't `/login` or `/logout` one account while others are in use.** It is reported to disconnect Remote Control in the others.
- **`--mcp-config` takes several values**, so with a space it swallows the prompt. Always `--mcp-config=<file>`.
- **Never point `CLAUDE_CONFIG_DIR` at `~/.claude`.** It looks up a different Keychain item and reports you as logged out. The main account runs with the variable unset.
- **macOS sshd loads every file in `/etc/ssh/sshd_config.d`**, whatever its name, so a backup copy left there is live. Its check mode (`sshd -T`) prints setting names capitalised, and skips `Match` blocks it is given no value for.
- **A Mac that never had Remote Login on has no host keys**, and `sshd -t` then refuses to run. `ssh-keygen -A` first.
- **Termius's Autocomplete** types a multi-line script into the shell at every connect. Turn it off.
- **A tmux server started over SSH can't read the Keychain.** Start tmux at the Mac.
- **A standard Team seat pays for the top model from usage credits.** With credits on, a `-p` run bills without asking. Look at `/usage` once per seat.
- **Tell a reviewing agent "read-only", and commit first.** A second model asked to review this code rewrote half of it instead.
- **Check a test by breaking the code.** Several tests here first passed for the wrong reason. Every behaviour in `tests/run.zsh` was checked by breaking it and watching the test fail.
