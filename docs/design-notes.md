# Design notes

This is the reference behind [how-it-works.md](how-it-works.md). It holds the researched facts, the known bugs and the trade-offs that explain why the scripts are built the way they are.

## How to read the tags

Every claim that depends on outside behaviour carries one tag.

- **[doc]** Documented by the vendor. The link follows.
- **[tested]** Seen on one Mac in December 2026 (Claude Code 2.1.334 to 2.1.352, macOS 27). Treat it as a hint, not a promise. Re-check on your machine.
- **[reported]** Someone else reported it, usually in a GitHub issue. The link follows. Not checked here.
- **[untested]** Nobody has checked it. Reasoning only, or a rule kept because it costs nothing.

Account names in examples: `prime` is the main account (the one in `~/.claude`). `solo` and `beta` are other personal accounts. `acme` and `corp` are company seats. `globex` is a second company Tailscale profile.

## Accounts and links

### Layout

- `~/.claude` is the main account, `prime`. It stays as it is. Each other account gets its own config dir, `~/.claude-<name>`, with its own Keychain item [doc: https://code.claude.com/docs/en/authentication#log-in-with-multiple-accounts].
- Logins live in the macOS Keychain, one item per config dir [doc: https://code.claude.com/docs/en/authentication#credential-management].
- Never point `CLAUDE_CONFIG_DIR` at `~/.claude`. It looks up a different Keychain item and reports you as logged out [tested]. `cl` and `cl-doctor` leave the variable unset for the main account.
- Check the main account with `CLAUDE_CONFIG_DIR` unset: `env -u CLAUDE_CONFIG_DIR claude auth status --text`.
- Do not `/login` the main dir to another account later. The whole layout assumes the main dir stays one account. `cl-doctor` flags it if that changes.

### Always linked from main

`bin/new-account-dir.sh` links these from `~/.claude` into every account dir:

- `CLAUDE.md`, `settings.json`, `skills`, `agents`, `commands`, `hooks`.
- `rules`, `output-styles` and `keybindings.json` too. They are global-only files [doc: https://code.claude.com/docs/en/claude-directory]. `cl-doctor` says when main gains one that an account dir lacks.

Link safety:

- A one-hop link is safe on Claude Code 2.1.334. The deletion bug (https://github.com/anthropics/claude-code/issues/88307) was fixed in 2.1.247. The stale rewrite bug (https://github.com/anthropics/claude-code/issues/93742) was fixed in 2.1.323.
- Two-hop chains are still replaced silently [reported: https://github.com/anthropics/claude-code/issues/78162, open]. So the script makes only one-hop links, and stops if main's `settings.json` is itself a link.
- A link to `settings.json` survives `/config` changes [tested].
- `/config` and `/model` write the shared `settings.json`. Picking a model in one account changes the default for all accounts.
- `cleanupPeriodDays` is per settings file. With a shared `settings.json`, one value covers all accounts [doc: https://code.claude.com/docs/en/settings].

### Linked only with `--share`

`projects`, `plugins`, `history.jsonl`, `file-history` (rewind checkpoints) and `session-env`. See the next section.

### Not shared

`.claude.json` (login, trust and MCP state per account), `sessions`, `daemon`, `jobs`, `plans`.

- Each account asks the trust question once per repo. That is cheaper than seeding trust entries by hand into a file Claude rewrites, so it was cut.

### Account bugs to watch

- A session's config dir and its billing account can disagree [reported: https://github.com/anthropics/claude-code/issues/87447]. `cl-doctor` prints Email and Organization for each dir. Confirm the email on the browser page at login.
- Refresh races and Keychain wipes on a Remote Control server [reported: https://github.com/anthropics/claude-code/issues/91009, https://github.com/anthropics/claude-code/issues/99314].
- Sessions started by a Remote Control bridge ignore `CLAUDE_CONFIG_DIR` [reported: https://github.com/anthropics/claude-code/issues/98789].
- A session started in `$HOME` records project-scope plugin installs [reported: https://github.com/anthropics/claude-code/issues/97264]. `cl` refuses to run in `$HOME`.
- `claude auth login --email <addr>` is only a hint. If the browser is signed in to another account, that account gets the dir [tested]. Check the email on the browser page before you approve.

### Never log in over SSH

- When the Keychain is locked, as in an SSH session, Claude Code falls back to `.credentials.json` [doc: https://code.claude.com/docs/en/authentication#credential-management].
- Practitioners report that the Keychain and the file then drift apart and the token family is revoked, so every session must log in again [reported: https://github.com/anthropics/claude-code/issues/78020].
- So every login happens at the Mac, in a GUI terminal. A `.credentials.json` file in any account dir means a session fell back. Log that account out and in again at the Mac.

### Policy

- Anthropic's legal and compliance page has nothing against one person holding several paid accounts [doc: https://code.claude.com/docs/en/legal-and-compliance].
- Third-party clients on subscription logins are the clearly risky part. This setup uses none.
- Automatic rotation at a limit is a known unknown. The consumer terms have no wording against it. The same terms say usage limits assume ordinary, individual usage. No ban tied to rotation turned up [doc: https://www.anthropic.com/legal/consumer-terms; the Commercial Terms were not read]. So rotation here is slow and capped: one move per account per run.
- Team seats are organisation accounts under each admin's control [doc: https://code.claude.com/docs/en/legal-and-compliance]. Check that your employer allows a company login on a personal machine, and that any device registration it asks for is done.

## Shared history and memory

With `--share`, accounts read and write one `projects` folder in the main dir.

### What works

- Memory through the link works for file tools, with the permission hook `hooks/shared-projects-allow.sh` [tested].
- `/resume` lists the conversations of every account for the folder. It is not filtered by account [tested]. One practitioner with two Max accounts reports the opposite [reported: https://www.reddit.com/r/ClaudeCode/comments/1stzp9x/]. Test it on your setup.
- The same plugins appear in every account, with no reinstall [tested]. Plugins "synced from claude.ai" are per account, like connectors.
- `--continue` and `--resume <id>` from another account continue the same conversation with its context and the same session id [tested].
- `autoMemoryDirectory` passed with `--settings` is honoured, and nothing asks [tested].

### The known bug

- When `projects` is reached through a link, every auto-memory write prompts, and auto mode cannot approve it. Reads of the session's own `tool-results` prompt too [reported: https://github.com/anthropics/claude-code/issues/98044, https://github.com/anthropics/claude-code/issues/112052; seen since 2.1.280].
- The same write is reported refused outright on 2.1.331, before any dialog [reported: https://github.com/anthropics/claude-code/issues/112052]. The hook fix was last confirmed on 2.1.318.

### The fixes, in layers

1. **A PermissionRequest hook** (`hooks/shared-projects-allow.sh`) that allows exactly those memory paths. It covers the file tools, reads and writes [tested]. In headless `-p` mode with manual permissions, reading the memory index was refused until the hook also allowed reads [tested].
2. **`autoMemoryDirectory`.** The hook cannot clear a shell write to memory, and background sessions use a shell append for the index as a habit. So `cl` also passes each sharing account `--settings '{"autoMemoryDirectory": "<main's real memory folder for the repo>"}'`. By that path nothing asks, in manual mode, in a worktree and in the background [tested]. This is also reported to avoid the prompt without any hook [doc: https://code.claude.com/docs/en/memory; reported: https://github.com/anthropics/claude-code/issues/98044].
3. **What is left.** Only `cl` passes the folder. A bare `CLAUDE_CONFIG_DIR=... claude`, and sessions dispatched from `cl <name> agents` (which can run in other repos), still reach memory through the link. File tools work with the hook. A shell append asks.
4. **Fallbacks, if layer 3 bites.**
   - Move the real store outside any `.claude` path segment. The issue's own control experiment shows that path does not prompt. The cost is a large move and links for every account.
   - Do not share at all. New accounts start with empty memory and history.

### Do not use these to share memory

- `autoMemoryDirectory` at user scope: it is one folder for all projects [doc: https://code.claude.com/docs/en/memory]. Set per repo in `.claude/settings.local.json` it is a usable fallback.
- `CLAUDE_CODE_PROJECT_DIR_NAME`: it merges repos into one project.

### Rollback limits

- Rollback of sharing removes the links. It cannot undo what was written while sharing. Sessions and memory edits from other accounts stay in main's store, mixed with main's, with nothing marking which account wrote them.
- Take a small safety copy of the `memory` folders before you turn sharing on.
- Sessions carry the account id. Whether `/resume` filters by it is contested (see above).

## MCP servers

- Main keeps `~/.claude.json` as it is, with no MCP flags.
- Other accounts get `--mcp-config=<shared file>`, written by `bin/mcp-files.sh`. In a repo that has local servers, they also get `--mcp-config=<that repo's file>`.
- Use the `=` form. `--mcp-config` is variadic (`--mcp-config <configs...>` in `claude --help`) [tested]. With a space it swallows the prompt and fails with `MCP config file not found: .../say hi`.
- zsh does not expand `~` after `=`. Use `$HOME` in `--mcp-config=$HOME/...` [tested].
- A repo's `.mcp.json` and project-scope servers work for every account with no extra step [doc: https://code.claude.com/docs/en/mcp#mcp-installation-scopes].
- Servers that ride on a claude.ai login may not connect under another account's copy of the config [tested]. Turn the server off for that account in `/mcp`.
- An OAuth MCP server needs one sign-in per account: `cl <name> mcp login <server>` [untested per account].
- Saving an MCP server's OAuth sign-in is reported to wipe the Claude login too [reported: https://github.com/anthropics/claude-code/issues/101723].

### claude.ai connectors

- Connectors added on claude.ai belong to one account, so each account sees its own set [doc: https://code.claude.com/docs/en/mcp#use-mcp-servers-from-claude-ai]. On a Team seat the Owner decides which exist.
- To make one server available to every account in a repo, add it to the repo's `.mcp.json` as a remote server and sign in once per account.
- `"disableClaudeAiConnectors": true` in settings turns them all off if the differences get confusing [doc: same page].

## Sessions

- **Claude: native background sessions, no tmux.** Press `←` on an empty prompt, or type `/background`, to send a session to the background. It keeps editing the same checkout [doc: https://code.claude.com/docs/en/agent-view].
  - The supervisor runs one per config dir. Sessions survive the editor closing, CLI updates and sleep, but not shutdown [doc: same page].
  - After a restart, background sessions from the last 48 hours show as failed and restart from their saved conversation when you attach or reply [doc: same page].
  - An idle background session that nobody is attached to is stopped after about an hour and resumes when you reply. Pin one with Ctrl+T [doc: same page].
  - `claude --bg` and `claude agents` dispatch create a worktree and may commit and push [doc: same page]. Use `←` or `/background` by default if you want no worktree sprawl.
  - `cl <name> --bg` made no worktree [tested]. The session showed in that account's agent list, and the phone reached it and answered [tested].
  - Surviving `claude update` is documented but untested here. Background sessions "survive updates" [doc], while Remote Control drops are reported not to reconnect [reported: https://github.com/anthropics/claude-code/issues/34255].
- **Codex:** keep the terminal. Away from the desk, use the ChatGPT app's Codex relay [doc: https://learn.chatgpt.com/docs/remote-connections]. Use tmux when a session must outlive the editor, and for the remote shell. Codex has `codex resume --last` but no background flag.
- **Why the split.** The native layer has nothing to install and no friction with agent guards. It works with Remote Control and agent view. tmux would add a layer Claude does not need. No Codex background-session feature turned up in the docs reviewed [untested; docs read: https://learn.chatgpt.com/docs/remote-connections, https://learn.chatgpt.com/docs/mobile]. Herdr is the only tool that would unify both, and it is too young (see Alternatives checked).
- `--continue` reopens the most recent session in the current directory [doc: https://code.claude.com/docs/en/sessions]. It refuses a background session that is still running ("Your most recent conversation is running in the background") [doc: same page].

## Limits (Claude and Codex)

### Claude

- **Windows.** Ultra has a weekly limit and, for verified accounts, no five-hour limit. Team seats have a five-hour and a weekly window, per seat, not pooled. Opus, Sonnet and Fable can each have their own cap inside the weekly one [doc: https://support.claude.com/en/articles/11647753-how-do-usage-and-length-limits-work, https://code.claude.com/docs/en/costs]. Check what your own tier gets.
- **Seeing what is left.**
  - Inside a session, `/usage` works on every tier, Team included.
  - Across accounts, `cl-doctor` lists each account's last real limit from the log. `cl-usage` asks each account for its figures.
  - The status line saves the figures it is given, one small file per account. `cl` reads them to start on the account with the most room, in quarters so a few percent do not change the choice, and `cl-usage` prints them instead of asking when they changed within the hour. With several sessions open at once this matters: started in list order they all sit on the first account, reach its limit together, and each move re-reads a whole conversation on the next account. An account with no figures counts as half used. A Team seat's figures are only as fresh as the last time `cl-usage` asked it.
  - The status line carries `rate_limits` only on Pro, Max and Ultra, and only while a session is live. Team seats get no early warning there [doc: https://code.claude.com/docs/en/statusline].
  - There is no official command or API for remaining usage. Menu-bar monitors read your login token or session cookie and call an undocumented endpoint, which Team tokens are refused on [reported: https://github.com/anthropics/claude-code/issues/87291, https://github.com/anthropics/claude-code/issues/99231]. None is used here.
- **At the limit.** The session shows "You've hit your session limit · resets 3:45pm" or "... weekly limit · resets Mon 12:00am" [doc: https://code.claude.com/docs/en/errors]. A simulated limit showed the same kind of text, with the zone and date for the weekly one [tested; a real limit has not been seen, only simulated].
- **The StopFailure hook.** Matcher `rate_limit` is documented [doc: https://code.claude.com/docs/en/hooks]. It gets `error: "rate_limit"` with no details for a real limit, and a "usage credits are required" detail when the model is not included on the account. Events come in bursts [reported, with payloads: https://github.com/anthropics/claude-code/issues/98012]. A practitioner logged nine real freezes through it.
  - In a simulated limit it fired with the session id and the reset text. The transcript's last error line holds the exact reset time [tested].
  - `hooks/account-alert.sh` handles three cases: a limit, a signed-out account, and a blocked account (`authentication_failed`, `oauth_org_not_allowed`, `account_on_hold`, `billing_error`; the last three are the documented errors for an account that cannot be used at all [doc: https://code.claude.com/docs/en/hooks]). It logs each and sends a phone push.
  - A log line whose fourth field is `credits_required` means that account does not include the model it was on.
- **Early warning.** An 85% warning appears in the session ("You've used 85% of your session limit · resets 3:45pm") on every account [doc: https://code.claude.com/docs/en/errors]. The 75% banner cannot be hooked [reported: https://github.com/anthropics/claude-code/issues/97679]. Colour the figures in your status line instead (`etc/statusline.sh`).
- **Waiting for a reset** ("Continue automatically at usage limit", on by default).
  - It waits in the open session and continues after the same account's reset, at most three times. It never spends credits by itself [doc: https://code.claude.com/docs/en/interactive-mode#wait-for-a-usage-limit-to-reset].
  - It does not start by itself in a Remote Control session, or for a reset more than 24 hours away, which is every weekly limit [doc: same page]. Start it yourself: `/rate-limit-options`, then "Wait here, then continue automatically".
  - It is also reported not to arm with Remote Control (https://github.com/anthropics/claude-code/issues/100650) and to fire for abandoned sessions (https://github.com/anthropics/claude-code/issues/109455).
  - Do not both wait and move. A limited session left open revives at its reset and spends the new window unattended. `/exit` it.
  - Moving a session to the background also ends a wait for the reset [doc: same page].
- **Logins drop.** With many sessions on one login, token refreshes can race and a login can be wiped. Reports range from every few days to weeks [reported: https://github.com/anthropics/claude-code/issues/91009, https://github.com/anthropics/claude-code/issues/99314]. The alert hook pushes "signed out" when a session fails for that reason, and `cl-doctor` shows it.
- **Do not `/login` or `/logout` an account while others are in use.** A re-login in one config dir is reported to disconnect Remote Control in the others [reported: https://github.com/anthropics/claude-code/issues/88855, closed unfixed]. A logout can revoke the token you would switch back to.

### Codex

- **Windows.** ChatGPT Pro had a weekly allowance and no five-hour limit when this was written. The five-hour window has come and gone during 2026 [doc: https://learn.chatgpt.com/docs/pricing]. `/status` and `/usage` show it in a session. The web usage page is at https://chatgpt.com/codex/settings/usage. A Codex status line can show both windows (`five-hour-limit`, `weekly-limit` in `tui.status_line`).
- **At the limit** the CLI says "You've hit your usage limit. Try again at 3:46 PM." There is no wait-and-continue. No hook or notification fires on a limit: `notify` covers finished turns only [doc: https://learn.chatgpt.com/docs/config-file/config-advanced.md]. So there is nothing to hang a limit push on.
- **Credits.** After the plan allowance, Codex draws from a credit balance automatically, and no setting stops that. With a zero balance and auto top-up off there is nothing to draw [doc: https://help.openai.com/en/articles/12642688].
- **Known bug on 0.172.0.** Limit errors appear while most of the weekly allowance remains, with `/status`, the desktop app and the web page disagreeing [reported: https://github.com/openai/codex/issues/65194, https://github.com/openai/codex/issues/64749]. If Codex says you are out and the web page says you are not, it is this.
- **A second ChatGPT account as a fallback** is a grey area under OpenAI's terms ("circumventing any rate limits") [doc: https://openai.com/policies/terms-of-use/]. Not built.

## What differs per account, and who pays

### Models and Fable

- Ultra: Fable is included, up to 50% of the weekly limit. Past that it needs usage credits or another model [doc: https://support.claude.com/en/articles/15424964-claude-fable-models-on-your-plan].
- A premium Team seat: the same.
- A standard Team seat: Fable is paid from usage credits only. With credits off it fails with "Usage credits are required for this model". With credits on, an interactive session asks first, and a `-p` run bills without asking, at API rates, to the company [doc: https://code.claude.com/docs/en/model-config]. One report of a Team seat with credits on describes about 1,300 EUR over a weekend [reported: https://github.com/anthropics/claude-code/issues/74784].
- Choice: `cl` sets no model by default, so the shared setting applies to every account. That matches what the seats do when you `/login` to them. If a seat turns out to bill, pin it to an included model with one entry in `CC_MODEL` in `etc/accounts.zsh`. That variable ranks below `--model` and `/model`.
- `/usage` on a seat is the only place that shows whether the company is being billed. A Fable row in `/model` marked "Requires usage credits", plus a usage-credits row in `/usage`, means the seat is standard and every Fable token there is charged to that company at API rates, however you start Claude [doc: https://code.claude.com/docs/en/costs]. No such row means nothing is billed.

### Org-managed settings

- A Team org can push settings that override the shared file for that seat only: models, auto mode, Remote Control, even "managed hooks only", which would switch off your own hooks there [doc: https://code.claude.com/docs/en/server-managed-settings]. `cl-doctor` prints the keys each seat received. Check each seat once.
- On the seats checked, the orgs pushed next to nothing, and none touched hooks, auto mode or the model [tested]. Yours may differ.

### No paid path

- A key, a key helper or a provider switch can come from the shell, and also from a repo's own `.claude/settings*.json`. Its `env` values overwrite the shell's once the folder is trusted, and `apiKeyHelper` is honoured in any settings file [doc: https://code.claude.com/docs/en/settings-reference, https://code.claude.com/docs/en/authentication#authentication-precedence].
- So the rule goes in the machine-wide managed settings (`/Library/Application Support/ClaudeCode/managed-settings.json`), which no repo, account or launcher overrides. The keys are:
  - `forceLoginMethod: "claudeai"` blocks `ANTHROPIC_API_KEY`, `ANTHROPIC_AUTH_TOKEN` and `apiKeyHelper` at startup [doc: https://code.claude.com/docs/en/authentication, "Restrict login to your organization"].
  - `allowedProviders: ["anthropic"]` refuses Bedrock, Vertex, Foundry, gateways and custom endpoints, at startup and mid-session [doc: https://code.claude.com/docs/en/settings-reference#allowedproviders, needs 2.1.285]. A list with a typo refuses every provider and Claude will not start. Keep a backup.
  - `enforceAnthropicSignIn: true` requires a claude.ai login on Anthropic's API [doc: https://code.claude.com/docs/en/settings-reference#enforceanthropicsignin, needs 2.1.329]. The docs do not spell out what it does to an API key. With all three set, Claude refused to start when the shell held an API key, a cloud-provider switch or a custom API address, and a normal run still worked [tested].
- A dummy `ANTHROPIC_API_KEY` in the shell alone switches `claude auth status` from `claude.ai` to `api_key`. A Bedrock switch shows `third_party` [tested]. These keys are honoured only in the managed file. Passed with `--settings` they change nothing [tested].
- `cl` also strips the same variables from the shell, as a second layer.
- `bin/install.sh` sets these three keys, and the Codex pin below, unless `CC_PIN_LOGIN=off` in `etc/accounts.zsh`. Leave it on for subscription-only use. docs/setup.md's Settings section says when to switch it off and what `undo` removes.
- The desktop app sets `ANTHROPIC_BASE_URL` when signed in with a Claude account [doc]. After you set `allowedProviders`, open one Code session in the app. If it refuses, drop that key.
- Do not run `/usage-credits` or `/upgrade`. Do not accept a "now uses usage credits" prompt. Do not turn on fast mode [doc: https://code.claude.com/docs/en/costs]. Turn usage credits off on personal accounts' Usage page [doc: https://support.claude.com/en/articles/12429409-extra-usage-for-paid-claude-plans].
- **Codex.** Add `forced_login_method = "chatgpt"` to `~/.codex/config.toml`, above the first `[table]` line. Below a table header TOML reads it as that table's key and Codex ignores it silently [doc: https://toml.io/en/v1.0.0#table, https://learn.chatgpt.com/docs/config-file/config-reference]. `cl-doctor` checks the placement. `etc/codex-login-pin.py` is the helper for the edit.
- **Trap.** When Codex sees an API key while pinned to ChatGPT, it also logs you out ("ChatGPT login is required, but an API key is currently being used. Logging out.") [tested]. A stray API key variable in a shell that starts Codex costs you the login. `cl-doctor` flags those variables. Never test this against a real Codex login.

### Once per account

The login, the trust question per repo, and one sign-in per OAuth MCP server. Start accounts through `cl`: it picks the config dir, the MCP files and any model pin, and strips paid-path variables.

### Repo-level security notes

- A hook that sends Claude back to work needs a cap on rounds. With automatic rotation, an uncapped loop would use up one account after another instead of stopping at the first limit.
- OpenAI's Codex plugin for Claude Code can act as a second-model reviewer (`/codex:adversarial-review`, read-only, on the ChatGPT login). `plugins` is a shared link, so one install serves every account. Keep its "review gate" off.

## Moving a conversation between accounts

### Flow when an account runs out

1. The session stops at the limit. The hook logs it with its exact reset time and the phone gets a push naming the account and the reset time.
2. A session started through `cl` is reopened on the next free account by `cl` itself (see below).
3. By hand at the desk: `/exit`, then in the same repo `cl --continue` (which picks the next free account) or `cl <other> --continue`. With shared `projects`, `--continue` picked the session that had just stopped [tested]. If it opens something else, use `cl <other> --resume <id>` with the id Claude printed on exit.
4. If the phone shows "Previous session is unavailable", run `/remote-control` in the continued session.
5. If the stopped session is in the background: stop it first under its own account (`cl <acct> agents`, then Ctrl+X), then `cl <other> --resume <id>`. A background session stopped under one account and resumed on another kept its context [tested].
6. From the phone: the Claude app cannot start a session on another account. Either wait for the reset, or use the remote shell: `tmux attach`, then `cl <other> --continue`.

### Evidence that it works

- Tested both ways between a Team seat and an Ultra account, with `--continue`, with `--resume <id>`, and for a stopped background session. The conversations were short. A long one with saved reasoning is untested [tested].
- One open-source tool on the same layout (`ccsw`, shared `projects` through links) says resume across accounts works [reported: https://docs.rs/crate/ccsw/0.1.0/source/README.md].
- Claude's saved reasoning is bound to the conversation and can be rejected on another account ("Invalid `signature` in `thinking` block"). Tools that move sessions between orgs say the reasoning is dropped or redone [reported: https://github.com/realiti4/claude-swap]. Whether Claude Code strips it on resume is unknown. If a pair fails, the fallback is a short handoff note into a fresh session.
- `/rewind` in a continued session is untested.

### What the handoff loses

- The prompt cache. The new account re-reads the whole conversation, so a long session costs a visible part of the new account's window.
- Running state: background shells, monitors and subagents of the old session.
- Per-account sign-ins: OAuth MCP servers and claude.ai connectors belong to the new account.

### Automatic rotation (`shell/tagteam.zsh`, `hooks/account-alert.sh`)

- A session started with `cl` hits its limit. The hook logs the account with its reset time, leaves the session id for `cl` and ends the session. `cl`, still running in that terminal, picks the next account that shares the store and is not at its limit. It reopens the same conversation there with your flags and the message "Continue from where you stopped" [tested against a simulated limit in a real interactive session]. When the next account also hit the limit, it stopped with `no other account is free` and each reset time [tested].
- It acts only on a usage-window limit that names its reset. A "usage credits are required" refusal, a dropped login and a blocked account are logged and pushed, never moved.
- An account that just hit its limit is skipped until its reset, so one `cl` run moves at most once per account. Weekly and five-hour limits are handled alike, because the hook logs the exact reset of whichever window was hit [tested, both simulated].
- The hook ends only a session whose parent is the `cl` that started it. A background session, one from `cl <name> agents`, a headless run and one started without `cl` are left alone.
- A bare word on the command line could be a prompt or a flag's value, so `cl "fix this"` and `cl --permission-mode plan` are not moved. `cl --permission-mode=plan` is, and keeps the flag.
- `CC_ROTATE=off` turns it off.
- The design was reviewed for what an agent or a repo script running as you could do with it. Four problems were found and fixed with tests: a Claude run started inside the session could end the session above it; a link planted where the session id is left would have been written through; a refusal with no reset counted as a five-hour limit; a session id left behind with no limit logged made `cl` reopen in a loop.
- One model used up ("You've hit your Fable limit · resets …. /model to switch models."): a limit like any other to the hook, with a reset, but the account's other models are still there. The hook logs it as `model:fable`. The session moves to the next account that still has that model, since changing the model costs the same full re-read as changing the account; when no account has it, the conversation goes on with the next model in `CC_FALLBACK`, on the account it is on first. `cl` names the model on the command line for that session only, and only when it falls back, so a default such as `fable[1m]` is never rewritten. A model name the hook does not list counts for the whole account.
- Not built: moving a background session, and moving on from the phone. The push tells you, and `cl --continue` at the Mac or over the remote shell picks the next account.
- A move can land on a company seat. If that seat's `/usage` shows usage credits on, a model outside its tier bills that company. Pin the seat's model in `CC_MODEL`, or leave the seat out of `CC_ACCOUNTS`.

### Moving by hand from inside the session (`hooks/cl-move.sh`)

- Type `cl next`, `cl main` or `cl <account>` as the whole prompt. A UserPromptSubmit hook catches it before anything reaches Claude, so it also works at a limit. `cl` reopens the conversation on that account with no new prompt. `cl next` takes the account after the current one that is not at its limit, wrapping round [tested live: context kept, and the typed commands were not saved in the conversation].
- A session with nothing said yet starts fresh on the other account. If the target cannot take it (its own store, an unknown name), the conversation reopens where it was.
- An account kept for use by name only is never a target of a typed move. Use `/exit` and then `cl <name> --continue`.
- `cl` reopens only a conversation saved for the folder it runs in. Any other id is ignored.

## The phone (Claude app, Remote Control)

- Use the Claude app with Remote Control on every account. Set `remoteControlAtStartup` in the shared settings.
- On Team seats, an Owner must enable Remote Control [doc: https://code.claude.com/docs/en/remote-control]. The connection is outbound only, so no port is open.
- While a session is connected, its transcript (your messages, Claude's replies, tool activity) is stored on Anthropic's servers. Execution and files stay on the Mac [doc: same page]. Sessions show only in the apps of the account that runs them.
- `!` lines from the phone go to Claude as text. `/resume` and `/plugin` work only at the Mac [doc: same page].
- **Several accounts in the app.** Anthropic's post says the iOS and Android apps stay signed in to several accounts [doc: https://x.com/claudeai/status/2115859380143030507, 29 Oct 2026]. The help article still describes only switching [doc: https://support.claude.com/en/articles/13189465]. Users report a cap of three [reported: https://github.com/anthropics/claude-code/issues/36151]. Test it with your own accounts.
- **Trusted Devices.** If an org requires it, `DISABLE_TELEMETRY` and `DO_NOT_TRACK` must be unset, or Remote Control is unavailable [doc: https://code.claude.com/docs/en/remote-control#trusted-devices]. Check your settings `env` and your shell.
- **Server mode** (`claude remote-control`, with `--spawn worktree` or `--spawn same-dir`, and `--capacity`) lets the phone start new sessions in a folder with no session open at the Mac [doc: https://code.claude.com/docs/en/remote-control#start-a-remote-control-session]. The setup leaves it off:
  - It is one more long-running process per account and folder.
  - `--spawn worktree` adds worktree sprawl.
  - Spawned sessions are reported to ignore `CLAUDE_CONFIG_DIR`, and a server's Keychain login is reported to get wiped [reported: https://github.com/anthropics/claude-code/issues/98789, https://github.com/anthropics/claude-code/issues/99314].
- Session links from another account do not open in the app [reported: https://github.com/anthropics/claude-code/issues/106373]. Remote Control drops can need a restart [reported: https://github.com/anthropics/claude-code/issues/34255].
- A session can be started from the phone by asking a running session to run `cl <name> --bg "<task>"` in the repo. It appears in the app under that account [tested].
- **Push, through Pushover (`bin/push-setup.sh`, `hooks/account-alert.sh`).**
  - ntfy was tried first. Its server took every push, but no banner reached the iPhone; the messages only showed inside the app. The topic, the iPhone's settings and the network were ruled out [tested]. ntfy's docs call the iPhone push path its weak spot, with no logs [doc: https://docs.ntfy.sh/known-issues/].
  - The two Pushover keys sit in the login Keychain as two items, with no file. Anything running as you can read them, as with every Keychain item made by `security`. Holding both lets someone send you notifications and nothing else. The hook hands them to curl on stdin, so they never show in the process list.
  - Do not put them in a settings `env` value. That reaches every subprocess of every session: repo scripts, package installs, MCP servers. Whoever holds the keys could send you "signed out, log in again", the very prompt this setup teaches you to act on.
  - Pushover and Apple's push service see the short account name and the reset time, nothing else. The push goes to every device on your Pushover account.
  - It survives a restart, another Wi-Fi, a hotspot, a VPN or a Tailscale profile. It does not fire in a session where the Keychain is locked (a plain shell over SSH); only the log line is written.
  - If the Mac is offline at the event, or the keys stopped working, that push is lost, but not silently. The hook logs `push_failed`, tries again on the next event, and `cl-doctor` and `cl-check` report it.
- **Codex from the phone.** The ChatGPT desktop app on the Mac is the host. Pairing starts from the app's Settings › Connections, then you scan a QR code in the ChatGPT iPhone app, on the same account [doc: https://learn.chatgpt.com/docs/remote-connections]. A task from the phone does not go through a `codex` shell wrapper of your own, so it misses any extra folders and MCP servers the wrapper adds. The Mac must be awake with the app running. Signing out does not remove a pairing; the list is under Connections › Devices that can control this Mac.
- **Cloud sessions for lid-closed work.** `claude --cloud`, claude.ai/code and `--teleport` run per account on Anthropic's VMs with nothing to host [doc: https://code.claude.com/docs/en/claude-code-on-the-web; the flags are listed in `claude --help`, tested]. They clone the repo to Anthropic's cloud, so check that is acceptable for your repos. A self-hosted VM would add a vendor, a host to harden, a compliance story of its own, and logins over SSH, the case "never log in over SSH" avoids.
- **Restarts.** After a restart the Mac sits at the login window: the Keychain is locked, no supervisor runs, and nothing can log in for you. Nothing answers from the phone until you log in at the Mac [untested here; reasoning from how macOS and FileVault work]. Install pending updates at the desk before you travel.

## The Claude desktop app

- **What it shares already.** The Code tab runs the same engine and reads `~/.claude`: `settings.json` with its hooks, `CLAUDE.md`, skills, auto memory, and the MCP servers in `~/.claude.json` and a repo's `.mcp.json` [doc: https://code.claude.com/docs/en/desktop]. So guards, the memory hook and the limit hook apply there too. Agents, commands and plugins are not documented as shared.
- **Sessions cross one way.** `/desktop` in a CLI session, or `claude --desktop --resume <id>`, opens it in the app, and `/resume` inside the app lists CLI sessions. It is the same session, not a copy, so `cl <name> --resume <id>` still finds it afterwards. The two session lists stay separate. No command from the app back to the CLI is documented [doc: same page].
- **One account.** The app is signed in to one claude.ai account at a time. Changing it is a log-out and log-in [doc: https://support.claude.com/en/articles/13189465]. So it cannot follow `cl`, and a limit there is not moved. Treat it as one more window on whichever account it is signed in to, and do multi-account work in the CLI.
- **Its own MCP list.** The app also loads `claude_desktop_config.json`. The CLI never reads that file. `claude mcp add-from-claude-desktop` copies its servers into main's `~/.claude.json`, after which `bin/mcp-files.sh` carries them to the other accounts.
- **Not documented, so not relied on** [untested]: whether the app honours `CLAUDE_CONFIG_DIR`; whether its Code tab uses the app's login or the CLI's Keychain login; whether its sessions land in `~/.claude/projects`; whether it runs the status line.

## Network and Tailscale

### One tailnet at a time

- Tailscale puts a device on one tailnet at a time. "A device is not able to transmit packets on multiple tailnets simultaneously" [doc: https://tailscale.com/kb/1225/fast-user-switching]. `tailscale switch` changes the profile. `tn` wraps it.
- A shared node is reachable only while the Mac is on that company's profile [doc: same page].
- Tailscale DNS can be turned off per machine. Then names resolve through `/etc/resolver/<tailnet>.ts.net` files, one per tailnet, and phone host entries use the Mac's 100.x address.
- Do not run `tn <company>` from the phone. The switch drops the phone's own connection. If it happens, a running Claude session in the app can run `tailscale switch home`. `tn acme 2h` (or `90m`, or plain minutes) goes back to `home` by itself and takes shields down again. Plain `tn` shows the time. Any later `tn` call cancels the timer.

### Shields up on company profiles

- Rule: on any tailnet that is not yours, nobody but you reaches your devices. Your own tailnet stays reachable.
- `tn acme` and `tn globex` put shields up. `tn home` takes them down. `bin/tn-setup.sh` sets all profiles. `cl-doctor` flags a company profile that accepts connections, which catches a switch made from the menu bar.
- Without shields, a company device could reach every open port on the Mac while it sits on that tailnet.
- Shields up held, and the Mac still reached the company's hosts [tested].

### WARP and Tailscale

- A Cloudflare WARP profile can be a managed Zero Trust profile whose connect check is unreliable on a Mac that also runs Tailscale [tested]. `tn warp on|off` polls, retries the connect once, then runs a DNS repair script of your own to confirm names still resolve, and prints what it saw instead of assuming success.
- A `ts.net` Local Domain Fallback in WARP breaks foreign tailnets [tested]. Use per-tailnet resolver files instead.
- Read which subnets WARP routes, and whether they overlap 100.64.0.0/10, with the people who run WARP: [doc: https://developers.cloudflare.com/cloudflare-one/team-and-resources/devices/cloudflare-one-client/configure/route-traffic/split-tunnels/, https://developers.cloudflare.com/learning-paths/replace-vpn/configure-device-agent/private-dns/].
- Tailscale's own page on other VPNs: https://tailscale.com/docs/reference/faq/other-vpns.

### Options for avoiding profile switching

Kept for the day switching costs too much. The setup uses `tn` switching today.

1. **Node sharing** (the supported way, and the first to try). An admin of the company tailnet shares single machines with your personal account, from the admin console's Machines page. You accept once per machine. The Mac then never leaves `home`.
   - Good: the shared machine "can receive incoming connections ... but cannot start connections". Only your own user sees it. The company's access rules still apply to you, down to single ports.
   - Limits: it reaches only machines that are on the tailnet themselves, since "shared machines do not advertise subnets". The machine is reached by its full `...ts.net` name or its address. You need to be Owner, Admin or IT admin on both sides. An invite link works like a password until it is used.
   - [doc: https://tailscale.com/kb/1084/sharing]
2. **A second, userspace Tailscale per company, used as a local proxy** (works, unofficial). It joins the company tailnet as its own device while the Mac stays on `home`, and can use that tailnet's routers, so it covers what sharing cannot. Costs: every tool needs proxy settings, the company sees a second device of yours, and Tailscale staff call two instances a workaround they do not want to support long term [reported: https://github.com/tailscale/tailscale/issues/183]. See also https://tailscale.com/kb/1112/userspace-networking. [untested]
3. **Put the thing you need on the tailnet as its own machine**, then share it (option 1). For a service inside a cluster this is a change to the company's infrastructure, so it is theirs to make.
4. **Another network for the phone link** (ZeroTier, NetBird, a tunnel through your own domain). Not researched. It adds a second always-on door on the Mac, which is what this design keeps small.

Sharing the Mac to the phone: a share goes to one user, carries no subnet routes, and needs the sharing tailnet's policy to allow that user [doc: https://tailscale.com/kb/1084/sharing]. So the phone stays on the personal tailnet. It reaches the Mac directly when the Mac is on `home`, and through the company's share when the Mac is on a company profile (optional).

Related: the macOS variants of Tailscale differ in what they can do (see https://tailscale.com/docs/concepts/macos-variants). `tailscale update` does not work for some builds, so update through the channel you installed from.

## The remote shell and how exposed each remote door is

### The three doors

| Door | Reach | Who can open it | What leaves the Mac |
|---|---|---|---|
| Claude Remote Control | Sessions already running, with their shell and files. Phone approvals stand in for the Mac's | Any device signed in to that claude.ai account, with nothing approved at the Mac, unless **Require trusted devices** is on (off by default) [doc: https://code.claude.com/docs/en/remote-control#connection-and-security] | The conversation, which is at Anthropic anyway because the model runs there. Outbound HTTPS only |
| ChatGPT "Control this Mac" | New tasks in any project. With Computer Use, the screen, keyboard and any app. Password managers are not on its blocked list, and screenshots go to OpenAI [doc: https://learn.chatgpt.com/docs/computer-use] | A phone paired by a QR code shown at the Mac, on the same ChatGPT account | Prompts and approvals through OpenAI's relay. Whether that is end-to-end encrypted is not stated |
| SSH over Tailscale | A shell as you. Attached to a tmux started at the Mac it can use the unlocked Keychain, so every Claude login [reported: https://github.com/anthropics/claude-code/issues/29816] | The phone's key, from the phone's address | Nothing to a vendor. Tailscale carries WireGuard it cannot read [doc: https://tailscale.com/kb/1504/encryption] |

### What each can do to a password manager

- A shell (the first and third doors, and Codex tasks) cannot read the vault. It is encrypted, and nothing here hands secrets to a command line. This holds if the vault's command-line tool and SSH agent are not set up for the shell.
- A browser agent can use an unlocked 1Password extension inside the session it drives [doc: https://1password.com/blog/security-advisory-for-ai-assisted-browsing-with-the-1password-browser]. Claude's own autofill through 1Password shows the agent only titles, usernames and sites, and prompts in the app every time [doc: https://support.1password.com/1password-claude-security/].
- Computer Use can see and drive an unlocked 1Password window like any other app. It is the one door that reaches the vault's contents, and only while 1Password is unlocked.

### Open risks

- Without Trusted Devices, a stolen claude.ai login is enough to steer sessions that run in auto mode. One user report says the setting was not enforced on an individual account, so test it after you switch it on, from a device that is not enrolled.
- Without Tailnet Lock, whoever controls the Tailscale account or its coordination server can add a device to the tailnet [doc: https://tailscale.com/kb/1226/tailnet-lock]. That matters once sshd is open.
- sshd on macOS listens on every interface, and `AllowUsers` refuses after the connection is made. So the pre-login surface is reachable from the LAN and from a company tailnet while the Mac is on it. The firewall, an application firewall such as Little Snitch, and shields up are what narrow that [doc: https://manp.gs/mac/5/sshd_config; https://serverfault.com/questions/669888/how-to-change-the-sshd-listen-address-on-mac-os-x].
- sshd's own sandbox is gone on macOS 27. OpenSSH 10.6's notes say sandboxing is no longer supported when built against that SDK (CVE-2026-106588, scored low, 3.1) [doc: https://www.openssh.org/releasenotes.html]. It is one safety layer less, not a hole. An attacker would still need a separate bug in the code that runs before login, and none was known for 10.5p1. Apple's 27.2 and 27.2.1 notes did not mention OpenSSH.
- A third-party write-up shows OpenAI's relay used as a control channel by a rogue pairing. The vendor's answer was not retrieved [reported: https://www.beyondtrust.com/blog/entry/open-ai-codex-remote-control-c2-abuse].
- An endpoint security sensor or an application firewall may name a different process for inbound SSH than `sshd`. Little Snitch holds unruled inbound TCP behind an alert [doc: https://help.obdev.at/littlesnitch5/adv-incoming-connections], and launchd, not sshd, accepts the connection [doc: https://www.obdev.at/products/littlesnitch/releasenotes3.html]. The process macOS names for Remote Login is probably `/usr/libexec/sshd-keygen-wrapper` [untested guess for macOS 27], so a rule written for `/usr/sbin/sshd` may never match. Let the first real alert name the process, then keep that as the rule.
- macOS updates have reset sshd settings before [reported: https://mjtsai.com/blog/2021/03/15/mac-software-updates-open-up-sshd/]. Re-check `ls /etc/ssh/sshd_config.d/` and `sshd -T` after every macOS update.

### Advice, in order

1. Turn on Require trusted devices for the accounts you use from the phone (claude.ai › Settings › Account), then test it.
2. 1Password: lock on sleep and screen lock, with a short idle time. Keep it locked when you leave the desk. Never give Computer Use "always allow" for it.
3. ChatGPT pairing: keep "Allow connections" off except while you use it. Leave Computer Use off for it, and never turn "locked use" on. A cautious choice is to check that a phone task asking to append a line to `~/.zshrc` is refused by whatever guards you run. If it is not, phone tasks run outside the guard.
4. Shields up on company Tailscale profiles (see above).
5. Build the SSH door only when you want it. If built: Tailnet Lock or device approval on the personal tailnet, an access rule for phone to Mac port 22 only, an application firewall rule, and the OpenSSH note above read first.

### Without the remote shell, from the phone

- A `!` line typed in the Claude app goes to Claude as text. If the command needs no password and no protected file, tell the session to run it itself.
- A new Claude session: ask any running session to run `cl <name> --bg "<task>"` in the repo.
- A Codex task: the ChatGPT pairing starts one in any project and works with Computer Use off. Or ask a Claude session to run `codex exec "<task>"`, which runs Codex headless and returns its answer into that conversation.

### Building the SSH door (`bin/remote-setup.sh`, `etc/010-remote-hardening.conf`, `etc/tmux.conf`)

- **Hardening file.** It goes in `/etc/ssh/sshd_config.d/010-remote-hardening.conf`. `sshd_config` includes that folder first and the first value wins [tested]. launchd starts sshd per connection (`inetdCompatibility` in `ssh.plist`), so no restart is needed [tested].
- **What the rules do.** Keys only. Only your user. Only from the phone's own Tailscale address (the whole Tailscale range would also admit hotspot neighbours and every device on a company tailnet). No forwarding. Only post-quantum key exchange. Keys read from a root-owned file (`/etc/ssh/authorized_keys/%u`), so an agent running as you cannot add one.
- An address is unique only inside one tailnet. While the Mac is on a company tailnet, another device there can hold the same address [doc: https://tailscale.com/kb/1084/sharing]. The key is the control. The address only narrows who may try.
- **Phone key.** Use a Secure Enclave or biometric-gated key. Blink documents a Secure Enclave key with a Face ID lock [doc: https://docs.blink.sh/basics/ssh-keys]. Termius documents biometric keys [doc: https://docs.termius.com/keychain/ssh-keys-and-certificates]. A key that can leave the phone is not acceptable here, which is why Moshi was not used (see Alternatives checked).
- **A Mac that never had Remote Login on has no host keys**, so `sshd -t` refuses to run. `bin/remote-setup.sh` makes them first [tested]. The script also checks that none of the rules is overridden by another file in `sshd_config.d`, and stops if sshd's files hold a `Match` block.
- **Termius Autocomplete** types a multi-line script into the shell at every connect. A paste guard blocks it, the pieces run one by one, and every prompt then prints `_termius_si_precmd: function definition file not found` [tested]. Keep Autocomplete off (Settings › Terminal) [doc: https://docs.termius.com/terminal/autocomplete-and-shell-integration.md]. Termius can also keep sessions alive in the background on iOS [doc: https://docs.termius.com/help-center/faq/how-can-i-keep-termius-sessions-alive-in-the-background-on-ios-ipados].
- **Keychain and tmux.** The phone attaches to a tmux server started at the Mac's GUI, so its windows can read the login Keychain. A server started from the phone cannot, and Claude would look signed out. After a restart, log in at the Mac and open one terminal first. Never sign in from the phone's prompt. `dev` refuses until the server exists.
- **Is an always-up tmux server safe?** It adds no way in. It only decides what a login through the existing door lands in.
  - No network port: tmux listens on a socket file only [tested], in a folder only you can open [tested].
  - Anything printed in a window stays in its scrollback for whoever attaches next, which is only you.
  - The phone's login now always lands where the Keychain is unlocked, so it can use every Claude and Codex login. That is the point of the door, and it is why the key and `docs/lost-phone.md` matter.
  - A guard that reads what a tmux call would run or type can apply its usual rules to it. One such guard refused typing a write to a protected file through `tmux send-keys` [tested].
- **Optional mosh**, for connections that survive the phone sleeping. It needs a firewall rule for inbound UDP 60000 to 61000 to `mosh-server` (unruled inbound UDP is dropped silently), the firewall prompt again after each Homebrew upgrade, and `--server=/opt/homebrew/bin/mosh-server` in the client. Mosh silently falls back to SSH on macOS when UDP is blocked [reported: https://getmoshi.app/articles/fix-mosh-fallback-ssh-macos]. Plain SSH plus `tmux attach` loses nothing but the reconnect.
- **Edge cases.**
  - Mac on a company profile: the phone is on `home`, so it cannot reach the Mac (it times out), and shields are up besides.
  - Another device holding the phone's address on a company tailnet: it still needs the key, and shields up stops it reaching port 22.
  - Other networks: sshd listens on every interface, but it refuses any user not coming from the phone's Tailscale address and takes no passwords.
  - The phone is removed from the tailnet and added again: its address changes. Run `bin/remote-setup.sh` again.
  - Mac asleep or lid closed on battery: unreachable until it wakes.
  - Phone and Mac attached to the same session: both see the same windows, sized for whichever was used last.
- **After a restart.** Remote Login and its rules come back by themselves. FileVault means nothing runs before the Mac's login password. tmux windows and running sessions are gone; conversations come back with `cl --resume`. If Tailscale's "start at login" is off, the phone may not reach the Mac until you open Tailscale. Switch that setting on. It comes up on the profile it was last on, so restart from `home`.
- **Daily check.** Run `cl-check` from your own daily job. With Remote Login on, it warns if a rule in the hardening file is gone, or the key file holds more than one key or can be written by you.
- **Lost phone.** See `docs/lost-phone.md`.
- **What it adds over the apps:** from the phone you can start or continue a Claude session on another account (`cl <name> --continue`), reach accounts the app does not hold, and run git, logs and Codex. **What it opens:** an inbound SSH door, held to the phone's Tailscale address and one biometric-gated key.
- Common practitioner setup: Tailscale, tmux, mosh and Remote Login [reported: https://news.ycombinator.com/item?id=47153313, https://news.ycombinator.com/item?id=45787595]. Builder posts back "phone with Remote Control or relay first, terminal multiplexer second". Their links are in `docs/sources.md`.

## Post-quantum key exchange

- A common claim is that OpenSSH 10.0 or later already prefers the post-quantum exchange. On macOS that was not the case. Apple's own config (`/etc/ssh/crypto/apple.conf`) puts a classical exchange first, for the client and for sshd. GitHub negotiated `ecdh-sha2-nistp256` although it offers `mlkem768x25519-sha256`. With the post-quantum one put first it negotiated that [tested: `ssh -vv`, both ways].
- **Outgoing.** `bin/pq-setup.sh` adds `KexAlgorithms ^mlkem768x25519-sha256,sntrup761x25519-sha512` to the end of `~/.ssh/config`. It checks that ssh now prefers it, then lists what every host in that file negotiates and whether Tailscale is behind. Servers without the two fall back to the rest of the list. Hosts on another tailnet show "no answer": switch with `tn` and run it again. `pq-setup.sh undo` takes the line out.
- Servers with old OpenSSH (for example OpenSSH 8.2 on an appliance) stay classical. Only a vendor update changes that.
- **The phone's door.** The hardening file allows only those two exchanges, so a phone session is post-quantum or refused [tested: sshd accepts the line].
- **Tailscale.** A newer Tailscale release is reported to add post-quantum handshakes when both ends have it. Update the Mac, the phone and any servers. `tailscale update` does not work for some Mac builds.

## Alternatives checked

Status as of December 2026. Versions are what the tool showed then.

| Tool | Status | Verdict | Evidence |
|---|---|---|---|
| Native background sessions and agent view | In Claude Code 2.1.334 | Use for Claude | [doc: https://code.claude.com/docs/en/agent-view]; `claude --help` shows `--bg` [tested] |
| Remote Control | In 2.1.334 | Use | [doc: https://code.claude.com/docs/en/remote-control] |
| tmux | 3.x | Remote shell. Optional for Codex | [tested] |
| Herdr | TUI 0.9.5 stable; iOS 1.0 talks SSH to herdr-core, not the TUI. No background push. Hooks into every config dir and Codex. Status read from the screen. Open issues #6210, #5261, #5660, #6021 | Skipped until a stable release after 0.9.5, #6210 closed, and several accounts resuming after a reboot | [doc: https://herdr.dev/mobile/, https://github.com/herdrdev/herdr/releases, https://apps.apple.com/us/app/herdr/id6828898364] |
| T3 Code | Stable v0.1.13. Documents one Claude instance per config dir | Cut. A third-party harness on subscription logins, with open auth bugs | [doc: https://github.com/pingdotgg/t3code/releases, https://github.com/pingdotgg/t3code/issues/40466, https://github.com/pingdotgg/t3code/issues/46070, https://github.com/pingdotgg/t3code/issues/29674] |
| Rex | iOS public since 25 Nov (0.1.2). Needs Rex Server (not GA). No auth beyond the network | Not now | [doc: https://apps.apple.com/us/app/rex-by-superlogical/id6813649254] |
| Moshi (iPhone terminal) | 4.7.2, closed source. SSH, mosh and Eternal Terminal. Mosh and tmux auto-attach are paid ($89.99 a year). Keys sit in iOS secure storage and can be copied out after Face ID. Its docs never mention the Secure Enclave. Its optional `moshi-hook` edits `~/.claude/settings.json` and Codex's hooks, runs a daemon on the Mac, and sends prompt snippets, project names and session ids to the vendor (mostly end-to-end encrypted) | Not used. The SSH door needs a key that cannot leave the phone, which Blink and Termius document and Moshi does not. The hook repeats what a push and Remote Control already do, through files a guard protects | [doc: https://getmoshi.app/docs/security-sync, https://getmoshi.app/docs/hooks, https://getmoshi.app/privacy, https://getmoshi.app/pricing] |
| Zellij, cmux, Conductor, Paseo, Happy | See `docs/sources.md` | Not needed: native sessions plus Remote Control cover Claude | Sources list |
| claude-swap | v1.4.0, about 5,000 stars, very active. `switch` and `auto` swap the one global login. `run` uses a config dir per account. Shares `projects` and `history.jsonl`, not `plugins` or `file-history`. Copies tokens out of Claude's Keychain items into its own store. Its usage poller refreshes idle accounts' tokens | Not used. Auto-rotation acts on the global login only, so not on side-by-side accounts. Two closed bugs logged out `CLAUDE_CONFIG_DIR` logins on macOS, which is this layout | [doc: https://github.com/realiti4/claude-swap, https://github.com/realiti4/claude-swap/issues/206, https://github.com/realiti4/claude-swap/issues/515] |
| cux | v0.4.1, no commits since September. One global login. Kills Claude and relaunches it with `--resume` and an automatic "continue" | Not used. One login at a time. A false limit reading killed live sessions (#37). An idle session was woken to run 59 unattended turns (#51) | [doc: https://github.com/inulute/cux] |
| claude-ccd | npm 0.1.0, one maintainer, repo link dead. A config dir per account, no token copying. A StopFailure `rate_limit` hook opens a tmux pane with the same session on the next account. Notify-only by default, with a cooldown and a cap per hour | Design copied, tool not installed | [doc: https://www.npmjs.com/package/claude-ccd] |
| cc-switch | Very popular. Switches API providers and endpoints | Not for subscription accounts | [doc: https://github.com/farion1231/cc-switch] |
| ccsw | 0.1.x Rust tool. One config dir per account with links into `~/.claude`, `projects` included | Prior art for this layout, and the one tool that bets on resume across accounts. Not used: young, and it has no per-repo MCP, per-seat model or key stripping | [doc: https://docs.rs/crate/ccsw/0.1.0/source/README.md] |
| Cloud sessions (`--cloud`, claude.ai/code, `--teleport`) | In 2.1.334 | Lid-closed work instead of a hosted box, for any repo you allow | [doc: https://code.claude.com/docs/en/claude-code-on-the-web] |
| Remote Control server mode | In 2.1.334 | Off | [doc: https://code.claude.com/docs/en/remote-control#start-a-remote-control-session] |

### Where the docs and the reports disagree

- Phone accounts: the help article (switching only), Anthropic's post (several signed in) and users (a cap of 3). Test it.
- Auto-continue at a limit: documented as on by default [doc: https://code.claude.com/docs/en/errors], but reported not to arm with Remote Control and to fire for abandoned sessions. Do not rely on it. `/exit` limited sessions.
- Background sessions "survive updates" [doc: https://code.claude.com/docs/en/agent-view] against Remote Control drops not reconnecting. Test after `claude update`.
- One-hop `settings.json` links are safe after the fixes, but https://github.com/anthropics/claude-code/issues/78162 is still open for writes on some setups.

## Cut, with reasons

| Cut | Why |
|---|---|
| A handoff Shortcut on the phone | Remote Control and the ChatGPT relay cover the phone handoff. A Shortcut adds an SSH key and a script for little gain. |
| A status-line wrapper for the 85% warning | The native 85% warning exists [doc: https://code.claude.com/docs/en/errors]. Team seats get no `rate_limits` in the status line [doc: https://code.claude.com/docs/en/statusline]. |
| Seeding trust entries into each `.claude.json` | One-time prompts per repo are cheaper than editing a file Claude rewrites. |
| A separate snapshot tool for usage across accounts | Not needed: the status line saves each account's figures, and `cl-usage` asks an account when they are old. |
| A `ts.net` Local Domain Fallback in WARP | It breaks foreign tailnets. Per-tailnet resolver files instead. |
| A hosted remote dev box | Cloud sessions cover lid-closed work per account with nothing to host. A VM adds a vendor, hardening and SSH logins. |
| Covering every crash edge case (two sessions writing the same memory file at the same time, and so on) | Rare, and the cost is one lost memory line. No locking machinery. |
| ntfy for the phone push | Its iPhone push path did not deliver banners (see The phone). Pushover is used. |
| Server mode for Remote Control | An extra long-running process per account, worktree sprawl, and reported login bugs. |
| Moving background sessions and moving from the phone automatically | Not proven safe. The push tells you; `cl --continue` does the move. |
| Codex limit push | Codex has no hook for an error or a usage limit, and `notify` fires on finished turns only. |
