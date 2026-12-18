#!/bin/bash
# Codex Stop hook: Codex has no event for a usage limit, and at one a session just stops. It does
# write its usage windows and credit balance into the session's own record after every reply. So at
# the end of a turn this reads the latest figures and pushes to the phone once when a window passes
# 90%, and once when it is used up; a window that is used up is also logged where the Claude status
# line and cl-doctor show what is out. Pushover, with the keys hooks/account-alert.sh uses.
# It prints nothing and always exits 0: on a Stop hook any output would steer Codex.
# Install and rollback: bin/install.sh.
exec >/dev/null 2>&1
in=$(cat)
tp=$(jq -r '.transcript_path // empty' <<<"$in")
[ -f "$tp" ] || exit 0
# One line of the record, so jq never parses the tool output around it.
rl=$(tail -n 200 "$tp" | grep '"rate_limits":{' | tail -1 | jq -c '.payload.rate_limits // empty')
[ -n "$rl" ] || exit 0
log=$HOME/.claude-limits.log; dir=$HOME/.local/var/tagteam; now=$(date +%s)
# The log is appended to: a link planted at its path, soft or hard, would send the line into another
# file. Checked at each write, since a push can take seconds in between.
logline() { [ ! -L "$log" ] && [ "$(stat -f %l "$log" 2>/dev/null || echo 1)" -le 1 ] && printf '%s\n' "$1" >> "$log"; }
mkdir -p "$dir"
repo=$(basename "$(jq -r '.cwd // ""' <<<"$in")" | tr -d '[:cntrl:]' | cut -c1-60)
# Credits are drawn without asking once the plan's allowance is used, and no setting stops that.
credits=$(jq -r 'if .credits.has_credits == true then (.credits.balance | tonumber? // 0 | floor | select(. > 0)) else empty end' <<<"$rl")
push() {
  local tok usr rc
  tok=$(security find-generic-password -s claude-pushover -a token -w 2>/dev/null); rc=$?
  [ $rc -eq 44 ] && return 0   # no keys at all: the push is switched off
  usr=$(security find-generic-password -s claude-pushover -a user -w 2>/dev/null) || rc=$?
  if [ $rc -eq 0 ] && [ -n "$tok" ] && [ -n "$usr" ] &&
     printf 'form-string = "token=%s"\nform-string = "user=%s"\n' "$tok" "$usr" |
       curl -sf -m 5 -K - --form-string "title=$1" --form-string "message=$2" https://api.pushover.net/1/messages.json
  then return 0; fi
  logline "$(printf '%s\tcodex\tpush_failed\t-\t-\t-\t-' "$(date +%FT%T)")"   # cl-doctor reports it
}
# Every value below comes from Codex's file, which anything in a session can write: numbers only.
jq -r '[.primary, .secondary][] | select(. != null)
       | select((.used_percent | type) == "number" and (.resets_at | type) == "number" and (.window_minutes | type) == "number")
       | [(.window_minutes | floor), (.used_percent | floor), (.resets_at | floor)] | @tsv' <<<"$rl" |
while IFS=$'\t' read -r mins pct until; do
  [ "$pct" -ge 90 ] && [ "$until" -gt "$now" ] || continue
  level=90; [ "$pct" -ge 100 ] && level=100
  case $mins in 300) what="5-hour window" ;; 10080) what="week" ;; *) what="$mins-minute window" ;; esac
  # One push per window and level: the flag holds the reset it was sent for, and counts until then.
  # Removed, then made new without following a link: anything in a session can plant one here.
  flag=$dir/codex-alert-$mins-$level
  prev=$(cat "$flag" 2>/dev/null); case $prev in ''|*[!0-9]*) prev=0 ;; esac
  [ "$prev" -gt "$now" ] && continue
  rm -f "$flag"; ( set -C; printf '%s\n' "$until" > "$flag" ) 2>/dev/null || continue
  when=$(date -r "$until" '+%a %H:%M')
  if [ $level = 100 ]; then
    logline "$(printf '%s\tcodex\trate_limit\t-\tresets %s\t%s\t%s' "$(date +%FT%T)" "$when" "$repo" "$until")"
    push "Codex used up its $what" "Resets $when.${credits:+ It has $credits credits and goes on drawing from them.}"
  else
    push "Codex is at $pct% of its $what" "Resets $when.${credits:+ Past 100% it draws from its $credits credits.}"
  fi
done
exit 0
