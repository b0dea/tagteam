#!/bin/bash
# You run this, not an agent: it puts everything this repo installs on the Mac in place, or takes it
# out again.
#   bash bin/install.sh         install or update
#   bash bin/install.sh undo    remove it all
# First: cp etc/accounts.example.zsh etc/accounts.zsh, and fill it in.
# Safe to repeat: copies are replaced, everything else is added only if missing. It asks for sudo
# only when the machine-wide Claude settings need changing. Account folders and logins are never touched.
#
# It also pins this Mac to subscription logins: Claude Code through the machine-wide managed
# settings, Codex through its config. With the pin in place an API key or a cloud provider no longer
# works in Claude Code for any user of this Mac, and a Codex that runs on an API key is logged out.
# If you use either, set CC_PIN_LOGIN=off in etc/accounts.zsh first.
set -euo pipefail
R=$(cd "$(dirname "$0")/.." && pwd)
C=$HOME/.config/claude; H=$HOME/.claude/hooks; S=$HOME/.claude/settings.json; Z=$HOME/.zshrc
L=$HOME/.claude/statusline.sh; X=$HOME/.codex/config.toml
M='/Library/Application Support/ClaudeCode/managed-settings.json'
line='source ~/.config/claude/tagteam.zsh'
hooks=(account-alert cl-move shared-projects-allow codex-usage-alert)
K=$HOME/.codex/hooks.json; kc="$H/codex-usage-alert.sh"   # Codex runs that one, at the end of each turn
keep() { [ ! -e "$1" ] || [ -e "$1.pre-tagteam" ] || cp -p "$1" "$1.pre-tagteam"; }   # one backup, from before the first change
# root_install <jq filter>: the changed settings go from jq straight into a root-owned file beside the
# real one, never through a file of yours that something could swap while sudo waits for the password.
# A Mac with no managed settings yet starts from an empty set.
root_install() {
  sudo mkdir -p "$(dirname "$M")"
  { cat "$M" 2>/dev/null || echo '{}'; } | jq "$1" | sudo tee "$M.new" >/dev/null && jq empty "$M.new" \
    && sudo chown root:wheel "$M.new" && sudo chmod 644 "$M.new" && sudo mv "$M.new" "$M"
}
pinned() { jq -e '.forceLoginMethod == "claudeai" and .enforceAnthropicSignIn == true and .allowedProviders == ["anthropic"]' "$M" >/dev/null 2>&1; }
ours() { grep -q 'tagteam: etc/statusline.sh' "$1" 2>/dev/null; }   # the status line this repo installed
# put <file>: <file>.new becomes <file>. Written into it, not moved over it, so a file that is a link
# into a dotfiles folder stays one.
put() { cat "$1.new" > "$1" && rm -f "$1.new"; }

if [ "${1:-}" = undo ]; then
  [ -e "$Z" ] || : > "$Z"; [ -e "$S" ] || echo '{}' > "$S"
  grep -vxF "$line" "$Z" > "$Z.new" || true
  zsh -n "$Z.new" && put "$Z"
  # The status line goes only if it is this repo's and there was none before it.
  ours_sl=false; if ours "$L" && [ ! -e "$L.pre-tagteam" ]; then ours_sl=true; rm -f "$L"; fi
  if [ -e "$L.pre-tagteam" ]; then cp -p "$L.pre-tagteam" "$L"; fi
  jq --argjson sl "$ours_sl" 'def drop($c): if . == null then null else map(if (.hooks | type) == "array" then (.hooks |= map(select(.command != $c)) | select(.hooks | length > 0)) else . end) | if length == 0 then null else . end end;
      .hooks.StopFailure |= drop("~/.claude/hooks/account-alert.sh") | .hooks.UserPromptSubmit |= drop("~/.claude/hooks/cl-move.sh")
      | .hooks.PermissionRequest |= drop("~/.claude/hooks/shared-projects-allow.sh") | .hooks |= with_entries(select(.value != null))
      | if $sl and .statusLine.command? == "~/.claude/statusline.sh" then del(.statusLine) else . end' "$S" > "$S.new"
  jq empty "$S.new" && put "$S"
  if [ -f "$K" ]; then
    jq --arg c "$kc" '.hooks.Stop |= (if . == null then null else map(if (.hooks | type) == "array" then (.hooks |= map(select(.command != $c)) | select(.hooks | length > 0)) else . end) | if length == 0 then null else . end end)
      | .hooks |= with_entries(select(.value != null))' "$K" > "$K.new"
    jq empty "$K.new" && put "$K"
  fi
  for h in "${hooks[@]}"; do rm -f "$H/$h.sh"; done
  # A pin goes only if this script set it: one you or your company had before stays.
  if [ -e "$C/pinned-claude" ] && pinned; then root_install 'del(.forceLoginMethod, .enforceAnthropicSignIn, .allowedProviders)'; fi
  if [ -e "$C/pinned-codex" ] && [ -e "$X" ]; then perl -ni -e 'print unless /^forced_login_method = "chatgpt"$/' "$X"; fi
  rm -f "$C/tagteam.zsh" "$C/accounts.zsh" "$C/repo-path" "$C/pinned-claude" "$C/pinned-codex"
  echo "Removed. The account folders (~/.claude-<name>) and their logins are untouched."
  exit 0
fi

[ -f "$R/etc/accounts.zsh" ] || { echo "First: cp etc/accounts.example.zsh etc/accounts.zsh, and fill it in." >&2; exit 1; }
zsh -n "$R/etc/accounts.zsh"

mkdir -p "$C" "$H"; chmod 700 "$C"
install -m 644 "$R/shell/tagteam.zsh" "$C/tagteam.zsh"
install -m 644 "$R/etc/accounts.zsh" "$C/accounts.zsh"
printf '%s\n' "$R" > "$C/repo-path"   # cl-doctor compares the installed copies with this folder
echo "installed  $C/tagteam.zsh and accounts.zsh"

[ -e "$Z" ] || : > "$Z"
if grep -qxF "$line" "$Z"; then echo "kept       $Z (line already there)"
else
  keep "$Z"
  # On a line of its own, also when the file's last line has no line ending.
  if [ -n "$(tail -c1 "$Z")" ]; then echo >> "$Z"; fi
  echo "$line" >> "$Z"
  echo "added      the source line to $Z"
fi

for h in "${hooks[@]}"; do install -m 755 "$R/hooks/$h.sh" "$H/"; done
echo "installed  ${#hooks[@]} hooks"

[ -e "$S" ] || echo '{}' > "$S"
keep "$S"
# A status line of your own, as a file or as a setting, is left alone: the account and "out:"
# segments are in etc/statusline.sh to copy.
if ours "$L" || { [ ! -e "$L" ] && ! jq -e 'has("statusLine")' "$S" >/dev/null; }; then
  install -m 755 "$R/etc/statusline.sh" "$L"; statusline='{"type": "command", "command": "~/.claude/statusline.sh", "refreshInterval": 10}'
  echo "installed  the status line"
else statusline=null; echo "kept       your own status line (see etc/statusline.sh for the account segment)"; fi
jq --argjson sl "$statusline" '
  # Our command is taken out wherever it sits in an entry, not only when it is the first one, and an
  # entry of yours that held other commands beside it keeps them.
  def entry($c; $e): [.[]? | if (.hooks | type) == "array" then (.hooks |= map(select(.command != $c)) | select(.hooks | length > 0)) else . end]
    + [$e + {hooks: [{type: "command", command: $c}]}];
  .hooks.StopFailure |= entry("~/.claude/hooks/account-alert.sh";
      {matcher: "rate_limit|authentication_failed|oauth_org_not_allowed|account_on_hold|billing_error"})
  | .hooks.UserPromptSubmit |= entry("~/.claude/hooks/cl-move.sh"; {})
  | .hooks.PermissionRequest |= entry("~/.claude/hooks/shared-projects-allow.sh"; {matcher: "Edit|Write|Read"})
  | if $sl != null and (has("statusLine") | not) then .statusLine = $sl else . end
' "$S" > "$S.new"
jq empty "$S.new" && put "$S"
echo "set        the hook entries in $S"

# Codex's hooks file has the same shape. Our command is taken out wherever it sits and added once;
# every other hook in it stays as it is. Skipped when Codex has no hooks file.
if [ -f "$K" ]; then
  keep "$K"
  jq --arg c "$kc" '.hooks.Stop |= ([.[]? | if (.hooks | type) == "array" then (.hooks |= map(select(.command != $c)) | select(.hooks | length > 0)) else . end]
      + [{hooks: [{type: "command", command: $c, timeout: 30, statusMessage: "Usage check"}]}])' "$K" > "$K.new"
  jq empty "$K.new" && put "$K"
  echo "set        the Codex usage alert in $K (if Codex asks, trust it once under /hooks)"
else echo "skipped    the Codex usage alert: no $K"; fi

# The two login pins, unless etc/accounts.zsh says CC_PIN_LOGIN=off. Each one this script sets is
# noted, so that undo takes out only those.
pin=$(zsh -c 'source "$1" && print -r -- "${CC_PIN_LOGIN:-on}"' _ "$R/etc/accounts.zsh")
if [ "$pin" = off ]; then echo "skipped    the login pins (CC_PIN_LOGIN=off)"
else
  if pinned; then echo "kept       the machine-wide Claude settings (login already pinned)"
  else
    root_install '. + {forceLoginMethod: "claudeai", enforceAnthropicSignIn: true, allowedProviders: ["anthropic"]}'
    : > "$C/pinned-claude"
    echo "set        the subscription-login pin in the machine-wide Claude settings"
  fi
  # The pin must be a top-level key and the file must stay valid TOML, so a real TOML reader decides.
  byhand="add forced_login_method = \"chatgpt\" as the first line of $X by hand"
  if [ ! -e "$X" ]; then echo "skipped    the Codex login pin (no $X)"
  elif ! python3 -I -c 'import tomllib' 2>/dev/null; then echo "skipped    the Codex login pin (python3 is older than 3.11): $byhand"
  elif ! new=$(python3 -I "$R/etc/codex-login-pin.py" < "$X"); then echo "skipped    the Codex login pin (see the line above): $X was left as it is"
  elif [ "$new" = "$(cat "$X")" ]; then echo "kept       $X (login already pinned)"
  else
    keep "$X"; printf '%s\n' "$new" > "$X"; : > "$C/pinned-codex"
    echo "set        the ChatGPT-login pin in $X"
  fi
fi

echo; echo "Installed. New terminals pick it up; running sessions keep the old files until restarted."
echo "What cl-check finds now (no line below means all good):"
zsh -c 'source ~/.config/claude/tagteam.zsh && cl-check' 2>&1 | sed 's/^/  ! /' || true
