#!/bin/bash
# StopFailure hook: log when an account hits its usage limit, loses its login or is blocked, and push
# to the phone through Pushover once bin/push-setup.sh has put its two keys in the login Keychain (not
# a settings env value, which every subprocess would see). Every account runs it through the shared
# hooks link and settings.json.
# The log stays on the Mac. The push carries the account's short name and, for a limit, the reset
# text; never a repo or path. Pushover sees that short name.
# At a usage limit it also hands the session to cl, which reopens it on the next account.
# Install and rollback: bin/install.sh; the keys with bin/push-setup.sh.
in=$(cat)
err=$(jq -r '.error // empty' <<<"$in")
case $err in rate_limit|authentication_failed|oauth_org_not_allowed|account_on_hold|billing_error) ;; *) exit 0 ;; esac
# Everything below that reaches the log comes from the session, so anything in it can shape it. Tabs
# and newlines would forge columns and whole lines, and escape codes would reach the owner's terminal
# when cl-doctor prints the log: control characters are dropped from every field.
acct=$(basename "${CLAUDE_CONFIG_DIR:-main}" | tr -cd 'A-Za-z0-9._-'); acct=${acct#.claude-}
# rate_limit also covers "usage credits are required for this model", which is not a usage window:
# there is nothing to wait for, and it means this account does not include the model (claude-code#98012).
det=$(jq -r '(.error_details // "-") | tostring | if test("credit"; "i") then "credits_required" else gsub("\\p{Cc}"; " ") | .[0:60] end' <<<"$in")
msg=$(jq -r '.last_assistant_message // ""' <<<"$in")
# "resets 5am (UTC). /model to switch models.": the reset, without the advice after it.
reset=$(sed -n 's/.*\(resets [^·]*\).*/\1/p' <<<"$msg" | head -1 | sed 's/)\..*/)/' | tr -d '[:cntrl:]' | cut -c1-40)
# "You've hit your Fable limit" is one model's share of the week: the account still has its other
# models. Logged as model:<name>, so cl skips the account for that model only. A name not listed here
# counts for the whole account, as every limit did before.
one=$(sed -n 's/.*hit your \([A-Za-z]*\) limit.*/\1/p' <<<"$msg" | head -1 | tr 'A-Z' 'a-z')
# With a reset it is a usage window whatever the details say about credits.
case $one in fable|opus|sonnet|haiku) [ -n "$reset" ] && det=model:$one ;; *) one= ;; esac
repo=$(basename "$(jq -r '.cwd // ""' <<<"$in")" | tr -d '[:cntrl:]' | cut -c1-60)
# The transcript's error line holds the exact reset time; cl reads it to skip this account until then.
# The hook often runs before that line is written, so the time is then worked out from the message.
# Words that fit neither are logged as five hours from now, the longest a session window lasts, so no
# reader has to work that out.
tp=$(jq -r '.transcript_path // empty' <<<"$in")
until=$([ -f "$tp" ] && tail -n 40 "$tp" | jq -rR 'fromjson? | select(.isApiErrorMessage == true) | .quotaLimits.resetsAt // empty' 2>/dev/null | tail -1)
# Prints the time (epoch seconds) of a reset worded "resets 1am (UTC)" or "resets Dec 17 at 5am (UTC)":
# the next time it is that hour there. Nothing when the words do not fit, or the time is not within
# the eight days ahead, which is longer than any usage window.
reset_epoch() (
  s=${1%"${1##*[! .]}"}
  re='^resets (([A-Z][a-z]{2}) ([0-9]{1,2}) at )?([0-9]{1,2})(:([0-9]{2}))?(am|pm)( \(([A-Za-z0-9_+-]+(/[A-Za-z0-9_+-]+)*)\))?$'
  [[ $s =~ $re ]] || exit 0
  mon=${BASH_REMATCH[2]} dom=${BASH_REMATCH[3]} clock="${BASH_REMATCH[4]}:${BASH_REMATCH[6]:-00}:00${BASH_REMATCH[7]}" tz=${BASH_REMATCH[9]}
  if [ -n "$tz" ]; then [ -f "/usr/share/zoneinfo/$tz" ] || exit 0; export TZ=$tz; fi
  export LC_ALL=C; now=$(date +%s); y=$(date +%Y)
  if [ -n "$mon" ]; then
    for y in "$y" $((y + 1)); do   # a date in January, named in December
      t=$(date -j -f '%b %d %Y %I:%M:%S%p' "$mon $dom $y $clock" +%s 2>/dev/null) || exit 0
      [ "$t" -gt "$now" ] && break
    done
  else
    t=$(date -j -f '%I:%M:%S%p' "$clock" +%s 2>/dev/null) || exit 0
    [ "$t" -gt "$now" ] || t=$(date -j -v+1d -f '%I:%M:%S%p' "$clock" +%s)
  fi
  [ "$t" -gt "$now" ] && [ "$t" -le $((now + 691200)) ] && echo "$t"
  exit 0
)
case $until in ''|*[!0-9]*)
  until=-
  if [ "$err" = rate_limit ] && [ -n "$reset" ] && [ "$det" != credits_required ]; then
    until=$(reset_epoch "$reset"); : "${until:=$(( $(date +%s) + 18000 ))}"
  fi ;;
esac
# The log is appended to, so a link planted at its path would send these lines into another file.
log=$HOME/.claude-limits.log
{ [ -L "$log" ] || [ "$(stat -f %l "$log" 2>/dev/null || echo 1)" -gt 1 ]; } && { echo "account-alert: $log is a link; not writing to it" >&2; exit 0; }   # soft or hard
# Three readers take a usage limit from these columns and must change with them: _cl_until and
# cl-doctor in shell/tagteam.zsh, and the out: segment of etc/statusline.sh.
printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' "$(date +%FT%T)" "$acct" "$err" "$det" "${reset:--}" "$repo" "$until" >> "$log"
[ "$det" = credits_required ] && exit 0   # logged, and that is all: nothing to wait for, move or push
# cl is waiting on this session if cl's shell (CL_RUN) is the parent of this session's claude, which
# is this hook's parent. Then leave the session id where cl looks and end the session: cl reopens it
# on the next account. Only for a real usage window, which names its reset.
# One step up and no further: a claude that an agent starts inside the session inherits CL_RUN, and
# its limit must not end the session above it.
rotate() {
  local sid m
  [ "$err" = rate_limit ] && [ -n "$reset" ] || return 0
  case ${CL_RUN:-x} in *[!0-9]*) return 0 ;; esac
  [ "$(ps -o ppid= -p "$PPID" 2>/dev/null | tr -d ' ')" = "$CL_RUN" ] || return 0
  sid=$(jq -r '.session_id // empty' <<<"$in"); [ -n "$sid" ] || return 0
  # Remove, then create without following: anything in the session can plant a link at this path.
  m="${TMPDIR:-/tmp}/cl-rotate-$CL_RUN"; rm -f "$m"
  ( set -C; printf '%s\n' "$sid" > "$m" ) 2>/dev/null || return 0
  kill -TERM "$PPID"
}
trap rotate EXIT   # after the push below, whichever way this script ends
case $err in
  rate_limit) title="Claude $acct hit its ${one:+$one }limit"; body="${reset:-limit reached}. Continue on another account if you need to." ;;
  # Logins are known to drop without warning when many sessions share one (claude-code#91009, #99314).
  authentication_failed) title="Claude $acct was signed out"; body="Log in again at the Mac, never over SSH." ;;
  *) title="Claude $acct is blocked"; body="$err. Check the account at claude.ai." ;;
esac
# Events come in bursts, and several sessions can hit the limit in the same second: one push per
# account and kind per 15 minutes. The flag is the claim. It is made new and only if absent, so one
# hook wins it, and never through a link someone left there.
flag="${TMPDIR:-/tmp}/cl-alert-$acct-$err"
[ -n "$(find "$flag" -mmin +15 2>/dev/null)" ] && rm -f "$flag"
( set -C; : > "$flag" ) 2>/dev/null || exit 0
failed() { rm -f "$flag"; printf '%s\t%s\tpush_failed\t-\t-\t-\t-\n' "$(date +%FT%T)" "$acct" >> "$log"; exit 0; }
# No keys at all means the push is switched off (security exits 44). Any other failure, a locked
# Keychain among them, is a push that should have gone out and did not.
tok=$(security find-generic-password -s claude-pushover -a token -w 2>/dev/null); rc=$?
[ $rc -eq 44 ] && { rm -f "$flag"; exit 0; }
usr=$(security find-generic-password -s claude-pushover -a user -w 2>/dev/null) || rc=$?
[ $rc -eq 0 ] && [ -n "$tok" ] && [ -n "$usr" ] || failed
# A push that does not go out (no network just then, a key that no longer works) must not vanish: note
# it in the log, where cl-doctor and the daily check find it, and let the next event of the burst try again.
# The keys go to curl on stdin, so they never show in the process list.
printf 'form-string = "token=%s"\nform-string = "user=%s"\n' "$tok" "$usr" |
  curl -sf -m 5 -K - --form-string "title=$title" --form-string "message=$body" \
    https://api.pushover.net/1/messages.json >/dev/null || failed
exit 0
