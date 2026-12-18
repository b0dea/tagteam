#!/bin/zsh -f
# PermissionRequest hook, needed only when an account's projects/ is a link to ~/.claude/projects.
# Since 2.1.280 Claude Code then asks on every auto-memory write and on reads of its own saved tool
# output, and neither auto mode nor allow rules clear it (claude-code#98044, #112052). This hook does.
# Outside auto mode it asks on reads of the memory notes too (seen on 2.1.335).
# It allows exactly two things and stays silent (normal prompt) for everything else:
#   - Read, Edit or Write of a .md file in the memory folder of THIS session's project, or of the main
#     checkout when the session runs in a git worktree (worktrees can share the main checkout's memory)
#   - Read of THIS session's own tool-results
# It refuses links: a symlink or hard link planted in those folders would turn the allow into a write
# or read somewhere else. That stops static tricks only; an agent with a shell can still swap a file
# in after the allow, the same as it can write the file directly.
# Install and rollback: bin/install.sh.
in=$(cat)
tool=$(jq -r '.tool_name // empty' <<<"$in")
fp=$(jq -r '.tool_input.file_path // empty' <<<"$in")
tp=$(jq -r '.transcript_path // empty' <<<"$in")
sid=$(jq -r '.session_id // empty' <<<"$in")
cwd=$(jq -r '.cwd // empty' <<<"$in")
[[ -n $fp && -n $tp ]] || exit 0
# ":A" drops ".." before it resolves links, so memory/link/../x.md would look like memory/x.md.
[[ $fp == *..* || $sid == */* ]] && exit 0
store=${${:-$HOME/.claude/projects}:A}; proj=${${tp:h}:A}; f=${fp:A}
[[ ${proj:h} == $store ]] || exit 0                      # the transcript sits in <shared store>/<project>/
[[ -L $f ]] && exit 0                                    # still a link after :A means its target does not exist yet
[[ -e $f ]] && (( $(stat -f %l -- $f) > 1 )) && exit 0   # hard link to a file somewhere else
ok=
if [[ $tool == (Read|Edit|Write) && $f == *.md ]]; then
  typeset -a memory=($proj/memory)
  if [[ -n $cwd ]] && common=$(git -C $cwd rev-parse --path-format=absolute --git-common-dir 2>/dev/null) \
     && [[ ${common:t} == .git ]]; then
    memory+=($store/${${common:h}//[^A-Za-z0-9]/-}/memory)  # Claude names a project folder after its path, non-alphanumerics as "-"
  fi
  (( ${memory[(Ie)${f:h}]} )) && ok=1
fi
[[ $tool == Read && -n $sid && $f == $proj/$sid/tool-results/* ]] && ok=1
[[ -n $ok ]] || exit 0
print -r -- '{"hookSpecificOutput":{"hookEventName":"PermissionRequest","decision":{"behavior":"allow"}}}'
