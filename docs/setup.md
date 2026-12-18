# Setting it up

What tagteam assumes, every setting, the steps in order with a check after each, and how to test and fix it. [how-it-works.md](how-it-works.md) explains each part.

## What it assumes

- macOS, zsh, `jq`, Claude Code logged in at `~/.claude`. Optional: Codex CLI, Tailscale, tmux, Cloudflare WARP, a Pushover account. The Codex login pin needs `python3` 3.11 or newer; with an older one the installer says how to add the line by hand.
- Checkouts two levels deep under one folder: `<CC_REPOS>/<Company>/<repo>`. `dev`, the per-repo MCP files and the memory folder go by that layout. `dev <part of a name>` leaves out company folders that start with `_`.
- If you use Tailscale, your own profile is nicknamed `home` (`bin/tn-setup.sh home=<account>` does it). `cl-doctor` treats any other profile as a company tailnet that should have shields up.
- Everything you can set is in `etc/accounts.example.zsh`, with a comment per line.
- `etc/statusline.sh` is a whole status line. `bin/install.sh` installs it only when you have none; with your own, copy the account segment and the `out:` segment from it.
- `bin/install.sh` writes machine-wide managed settings (with sudo) and adds one line to `~/.zshrc`. `bin/install.sh undo` takes it all out.

## Settings

All in `etc/accounts.zsh` (copied from `etc/accounts.example.zsh`, ignored by git). After a change, run `bin/install.sh` again and open a new terminal.

| Setting | Default | What it does |
|---|---|---|
| `CC_ACCOUNTS` | none, required | Short names of your accounts, in the order `cl` should use them |
| `CC_MAIN_IS` | none, required | Which of them is the login in `~/.claude`. Must be in `CC_ACCOUNTS` |
| `CC_EMAILS` | empty | The login you expect per account. `cl-doctor` warns when an account folder holds another one |
| `CC_MANUAL` | empty | Accounts used only by name: never started or moved onto automatically. For a company seat with usage credits on |
| `CC_MODEL` | empty | A model pin per account. Only for a seat whose `/usage` shows the shared model billing usage credits |
| `CC_FALLBACK` | `fable opus sonnet` | The models a session falls back through, best first. A model used up on one account is looked for on the others before the next one is taken |
| `CC_REPOS` | `~/dev` | The folder that holds `<Company>/<repo>` checkouts |
| `CC_TAILNETS` | empty | Names of Tailscale profiles that are not your own. `tn <name>` switches to one with shields up |
| `CC_ROTATE` | `auto` | `off` stops the automatic move at a usage limit; `cl --continue` still picks the next account |
| `CC_PIN_LOGIN` | `on` | The login pins, below |
| `CC_PHONE_SHELL` | `off` | `on` keeps a tmux session called `home` ready and puts a shell from the phone into it. Set it when you do the phone step |
| `CC_SCRATCH` | `~/.cache/tagteam` | Where `cl-usage` and `cl-check` run their one-word test sessions |

### The login pins (`CC_PIN_LOGIN`)

**Leave it on if every account is a subscription login** (Pro, Max, Ultra, Team seats), which is the setup this was built for. It is what guarantees nothing here ever bills per token.

With it on, `bin/install.sh` sets two things:
- **Claude Code**, in the machine-wide managed settings (`/Library/Application Support/ClaudeCode/managed-settings.json`, with sudo): `forceLoginMethod: "claudeai"`, `enforceAnthropicSignIn: true` and `allowedProviders: ["anthropic"]`. Claude then refuses to start on an API key, a key helper, a cloud provider or a custom endpoint, wherever the setting comes from. That matters because a repo's own `.claude/settings.json` can set a key or a provider once you trust the folder, and `cl` stripping the shell's variables can't stop that. Only the managed file outranks every repo and every account.
- **Codex**, in `~/.codex/config.toml`: `forced_login_method = "chatgpt"`, as a top-level key.

`cl-doctor` warns every day while either pin is missing, so a system update or another tool that drops one gets noticed.

**Set it to `off` before installing if** you use Claude Code with an API key, Bedrock, Vertex or a gateway anywhere on this Mac (the pin applies to every user and every repo), or Codex with an API key (pinned, Codex logs you out when it sees one). `cl` still strips those variables from the sessions it starts, so the accounts you run through `cl` stay on their subscription; the rest of the Mac is left alone, and `cl-doctor` stops asking for the pins.

A pin that was already there before you installed (yours, or your company's device management) is kept by `bin/install.sh undo`; only a pin the installer set is removed.

Two things the pin does not cover, to check by hand once per account: usage credits on the account's own Usage page at claude.ai (off for personal accounts; a company decides for its seats, which is what `CC_MANUAL` is for), and your Codex credit balance with auto top-up off.

## Setting it up

Each step ends with a check. Stop at a failed check instead of going on.

1. **Decide the agent rule.** What may an agent not write on your Mac, and who runs the installers. See the [security model](how-it-works.md#security-model).
2. **Configure.** `cp etc/accounts.example.zsh etc/accounts.zsh` and fill it in (see Settings). Decide `CC_PIN_LOGIN` now: on for subscription-only use, off if anything on this Mac uses an API key. Run `zsh tests/run.zsh`: it uses a throwaway home folder and stand-ins for `claude`, `tailscale`, `curl`, the Keychain and tmux, so it is safe anywhere. It should end with `failed 0`.
3. **Install.** `bash bin/install.sh`, then open a new terminal. It ends by printing what `cl-check` finds. At this point lines about account folders that are missing, and about no account being free to test on, are expected: the next step makes them go away. Check: `cl-doctor` lists your main account with its login.
4. **One extra account.** `bash bin/new-account-dir.sh <name> --share`, then in a repo `cl <name>` and log in, at the Mac. Share before the first login: once the account has run, it has a real `projects` folder of its own, which the script keeps and warns about instead of linking, and you would have to move it aside. Check: `cl-doctor` shows the right login for it and no `!` line under it; after a `/config` change, `~/.claude-<name>/settings.json` is still a link.
5. **Prove the sharing.** In a repo, have the new account save a memory note: nothing should ask for permission. Then `/exit` and `cl main --continue`: it should reopen the same conversation. Everything after this depends on it. If you would rather not share history and memory, leave `--share` out; `cl` then works, but nothing moves between accounts.
6. **The other accounts**, then `bash bin/mcp-files.sh` if the main account has MCP servers of its own. On each company seat, look at `/usage` and `/model` once for a usage-credits row, and put a seat that has one in `CC_MANUAL`.
7. **The push.** `bash bin/push-setup.sh`. Check: the test alert arrives, and `cl-doctor` says `phone push: on`.
8. **The daily check.** Add the `cl-check` line from [The check](how-it-works.md#the-check) to a daily job.
9. **Tailscale**, if you use it: `bash bin/tn-setup.sh home=<account>`, plus `<name>=<account>` for each company tailnet. Put those names in `CC_TAILNETS` and install again. Check: `tn` lists the profiles under their names; after `tn <name>`, `cl-doctor` shows no "accepts incoming" warning.
10. **The phone shell, last.** `bash bin/remote-setup.sh`, set `CC_PHONE_SHELL=on` in `etc/accounts.zsh` and install again, switch Remote Login on (System Settings › General › Sharing), open a terminal at the Mac, connect once from the phone, and read `docs/lost-phone.md`. Check: `cl-doctor` says `phone shell: on (rules and one protected key in place)`, and the phone lands in tmux.

`bash bin/pq-setup.sh` is independent of the rest: it makes outgoing SSH prefer a post-quantum key exchange and shows what each of your hosts negotiates.

## Testing and fixing

- **The tests.** `zsh tests/run.zsh` prints `passed N, failed 0`, or one `FAIL:` line per broken behaviour. Each test is one `ok "<what should hold>" '<check>'` line, grouped by script. The stand-ins at the top of the file are driven by `STUB_*` variables (a limit, a refused push, a tailnet that won't shield), which is how a test sets up a situation. The accounts the tests use are in `tests/accounts.zsh`.
- **What the tests can't see:** real logins, the Keychain, Tailscale, WARP, a real SSH login, tmux, and `bin/install.sh` itself. Those are the checks in the steps above.
- **When something is off on the Mac,** start with `cl-doctor`: every line that begins with `!` is a problem and says what to run. Then:
  - `~/.claude-limits.log` is what the limit hook saw: time, account, kind, detail, reset text, repo, reset time.
  - `diff -u ~/.config/claude/tagteam.zsh shell/tagteam.zsh` shows whether what runs is what the repo holds.
  - `claude --debug` shows hook calls, if a hook seems not to fire.
- **After a Claude Code update breaks something,** check the release notes against `docs/design-notes.md`: it names the flags, hook events and settings keys this depends on, and the bugs it works around. Fix the script, add or change the test, break the fix once to see the test fail, then install.
- **Undo.** `bin/install.sh undo`, `bin/remote-setup.sh undo`, `bin/pq-setup.sh undo`, `bin/push-setup.sh off`. Sharing is undone by removing the links in the account folder, but notes written while shared stay in the main store.

## Not proven yet

- The move at a limit on anything but one Mac. There it has run at real limits; between a Team seat and an individual account it was proven against a simulated limit only, on short conversations.
- Moving a long conversation between organisations. Claude's saved reasoning is bound to the account and may be rejected; the fallback is a short handoff note into a fresh session.
- `bin/install.sh` and `bin/tn-setup.sh` in this generic form. The versions they come from ran on one Mac; the changes made for other Macs (no managed settings yet, no status line, no Codex, an old `python3`, a `~/.zshrc` that is a link, `CC_PIN_LOGIN=off`, `undo`) have been read and statically checked but not run. Read `bin/install.sh` before running it, and afterwards compare `~/.zshrc` and `~/.claude/settings.json` with the `.pre-tagteam` copies it leaves beside them.
- What comes back by itself after a restart. Expect to log in at the Mac and open a terminal before the phone can attach.

## For the agent doing this

- Read `README.md`, `docs/how-it-works.md`, this file and `AGENTS.md`, then the parts of `docs/design-notes.md` for the step you are on. Work one step at a time and report what each check showed.
- Look at the owner's current setup first (`ls ~/.claude`, `jq keys ~/.claude/settings.json`, `claude --version`, `claude --help`), without printing any value that could be a token. Say what in this repo fits their Mac, what you would change or leave out, and the order you would build it in, before changing anything.
- Steps that need sudo, a browser login, the phone, a GUI setting or a protected file are the owner's. Give them one script and one line to paste. If a guard refuses something, say so and hand the step over; don't look for another route.
- Never print or commit tokens, Keychain items, `.credentials.json`, `.env` contents or the files under `~/.config/claude/`.
- The owner's values go in `etc/accounts.zsh`, which git ignores. Don't put names, logins or addresses in tracked files.
- Keep the tests passing, add one for each behaviour you change, and confirm it fails when the behaviour is broken.
