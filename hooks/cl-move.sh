#!/bin/bash
# UserPromptSubmit hook: typed as the whole prompt inside a session, `cl next`, `cl main` or
# `cl <account>` moves this conversation to that account. It leaves the session id and the name for
# cl and ends the session; cl, still running in that terminal, reopens it there (shell/tagteam.zsh).
# Nothing is sent to Claude, so it works at a usage limit too. Every other prompt passes untouched.
# Install and rollback: bin/install.sh.
in=$(cat)
case $in in *'"prompt"'*'cl '*) ;; *) exit 0 ;; esac
to=$(jq -r '.prompt // "" | select(test("^cl +[a-z0-9]+ *$")) | sub("^cl +"; "") | sub(" +$"; "")' <<<"$in")
# An account is a folder, or the name cl gives for ~/.claude (CL_MAIN). Any other word is not for us.
case $to in '') exit 0 ;; next|main|"${CL_MAIN:-main}") ;; *) [ -d "$HOME/.claude-$to" ] || exit 0 ;; esac
# Exit 2 stops the prompt and shows this line: better than sending "cl acme" to Claude as a question.
no() {
  local name=$to; [ "$to" = next ] && name='<account>'
  echo "cl: this session can't be moved from inside (it was started without cl, with a prompt on the command line, or CC_ROTATE is off). /exit, then: cl $name --continue" >&2; exit 2
}
# cl is waiting on this session only if cl's shell (CL_RUN) is the parent of this session's claude,
# which is this hook's parent. One step up and no further, as in account-alert.sh.
case ${CL_RUN:-x} in *[!0-9]*) no ;; esac
[ "$(ps -o ppid= -p "$PPID" 2>/dev/null | tr -d ' ')" = "$CL_RUN" ] || no
sid=$(jq -r '.session_id // empty' <<<"$in"); [ -n "$sid" ] || no
# Remove, then create without following: anything in the session can plant a link at this path.
m="${TMPDIR:-/tmp}/cl-rotate-$CL_RUN"; rm -f "$m"
( set -C; printf '%s\n%s\n' "$sid" "$to" > "$m" ) 2>/dev/null || no
kill -TERM "$PPID"
exit 2   # should Claude outlive the signal for a moment, the typed line still goes nowhere
