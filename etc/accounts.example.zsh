# Your accounts, folders and tailnets. Copy this file to etc/accounts.zsh (ignored by git), fill it
# in, and run bin/install.sh, which copies it to ~/.config/claude/accounts.zsh. Change it later the
# same way: edit etc/accounts.zsh, run bin/install.sh again.

# Short names for your Claude accounts, lowercase letters and digits. `cl` with no name starts the
# first one in this list that is not at its usage limit, so put them in the order you want them used.
CC_ACCOUNTS=(prime solo acme)

# The one that ~/.claude is logged in to; it must be in the list above. It stays where it is; each other account gets its own
# folder, ~/.claude-<name> (bin/new-account-dir.sh <name> --share). `cl main` also means this one.
CC_MAIN_IS=prime

# Optional: the login you expect in each. cl-doctor then says when an account folder holds another.
typeset -gA CC_EMAILS=( prime you@example.com solo you2@example.com acme you@acme.example )

# Accounts cl uses only when you name them: it never starts one by itself and never moves a
# conversation onto one. For a seat whose company has usage credits on (cl-usage says which): past
# its plan such a seat does not stop, it bills the company at API rates.
CC_MANUAL=()

# Optional model pin per account, e.g. ( acme opus ). Empty: every account uses the model in the
# shared settings.json. Pin a seat only if its /usage shows that model billing usage credits.
typeset -gA CC_MODEL=()

# The folder that holds your checkouts, two levels deep: $CC_REPOS/<Company>/<repo>. `dev`, the
# per-repo MCP files and the memory folder all go by that layout.
CC_REPOS=$HOME/dev

# Tailscale profiles of tailnets that are not yours, as bin/tn-setup.sh named them. `tn <name>`
# switches to one and closes the Mac to incoming connections there. Your own profile is always
# called home. Leave empty if you use one tailnet.
CC_TAILNETS=()

# Set to off to stop cl moving a conversation to the next account at a usage limit.
# CC_ROTATE=off

# bin/install.sh pins this Mac to subscription logins: Claude Code through the machine-wide managed
# settings (no API key, no cloud provider, for every user of the Mac), and Codex to its ChatGPT login
# (a Codex that runs on an API key gets logged out). Set to off if you use either, before installing.
# CC_PIN_LOGIN=off

# Set to on once the phone's shell is set up (bin/remote-setup.sh): every terminal opened at the Mac
# then makes sure a tmux session called home exists, and a shell from the phone goes straight into it.
# CC_PHONE_SHELL=on

# Where cl-usage and cl-check run their one-word test sessions. Any folder that is not $HOME.
# CC_SCRATCH=$HOME/.cache/tagteam
