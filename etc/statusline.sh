#!/usr/bin/env bash
# Claude Code status line. Session JSON arrives on stdin.
#
#   solo ⇄ │ Opus 1M ·xhigh │ acme-e2e ⎇ main ●3 ↑1 │ ctx 34% │ 5h 41% ⟳2h12m · 7d 12% │ out: acme ⟳2h10m │ $2.14
#   (weekly-only plans such as Ultra: … │ 7d 12% ⟳3d4h │ …; ▲ = on pace to run out)
# tagteam: etc/statusline.sh. bin/install.sh copies it to ~/.claude when you have no status line of your own.
#
# Every field is optional in the payload, so every segment degrades to nothing
# rather than to a wrong number.

set -uo pipefail
export LC_ALL=C   # keep printf's decimal separator a dot

DIM=$'\033[2m'; RED=$'\033[31m'; YEL=$'\033[33m'; CYN=$'\033[36m'; RST=$'\033[0m'

payload=$(cat)

# Payload text reaches the terminal, so strip controls (escape sequences start
# with ESC) and bidi overrides from every string that is printed.
fields=$(printf '%s' "$payload" | jq -r '
  def clean: gsub("[\\p{Cc}\\x{061C}\\x{200E}\\x{200F}\\x{202A}-\\x{202E}\\x{2066}-\\x{206F}]"; "");
  # A path with a control character would shift the fields below; blank it
  # rather than strip it, since a stripped path names a different directory.
  (.workspace.project_dir // .workspace.current_dir // "" | if test("\\p{Cc}") then "" else . end) as $dir
  | [ (.model.display_name // "?" | clean)
  , (.effort.level                             // "" | clean)
  , (.fast_mode // false | tostring)
  , $dir
  , ($dir | sub("/+$"; "") | split("/") | last // "" | clean)
  , (.worktree.name // .workspace.git_worktree // "" | clean)
  , (.context_window.used_percentage           // -1 | round)
  , (.context_window.context_window_size       // 0)
  , (.cost.total_cost_usd                      // 0)
  , (.rate_limits.five_hour.used_percentage    // -1 | round)
  , (.rate_limits.five_hour.resets_at          // 0 | floor)
  , (.rate_limits.seven_day.used_percentage    // -1 | round)
  , (.rate_limits.seven_day.resets_at          // 0 | floor)
  , (.rate_limits.spend_limit.used_percentage  // -1 | round)
  , (.rate_limits.spend_limit.resets_at        // 0 | floor)
  , (.rate_limits.spend_limit.used_usd         // -1 | round)
  , (.rate_limits.spend_limit.limit_usd        // -1 | round)
  , (.rate_limits.spend_limit.period           // "" | clean)
  , (if .prompt_cache.warm == true then .prompt_cache.expires_at // 0 | floor else 0 end)
  , (.output_style.name                        // "" | clean)
  ] | map(tostring) | join("\u001f")' 2>/dev/null) || fields=""

# Unit separator, not tab: bash read treats tab as IFS whitespace and would
# collapse the empty fields, shifting everything after them.
IFS=$'\037' read -r model effort fast dir dir_label wt ctx_pct ctx_size cost \
  h5 h5_reset d7 d7_reset sp sp_reset sp_used sp_limit sp_period cache_exp style <<<"$fields"

model=${model:-?}; effort=${effort:-}; fast=${fast:-false}
dir=${dir:-}; dir_label=${dir_label:-}; wt=${wt:-}; style=${style:-}; cache_exp=${cache_exp:-0}
ctx_pct=${ctx_pct:--1}; ctx_size=${ctx_size:-0}; cost=${cost:-0}
h5=${h5:--1}; h5_reset=${h5_reset:-0}; d7=${d7:--1}; d7_reset=${d7_reset:-0}
sp=${sp:--1}; sp_reset=${sp_reset:-0}; sp_used=${sp_used:--1}; sp_limit=${sp_limit:--1}; sp_period=${sp_period:-}

# Threshold colour for a 0-100 percentage.
hue() {
  if   [ "$1" -ge 90 ]; then printf '%s' "$RED"
  elif [ "$1" -ge 70 ]; then printf '%s' "$YEL"
  fi
}

segs=()

# Account: every account shares these files, so say whose usage this session spends. cl names it
# (CL_ACCT); without cl the config folder does. ⇄ = cl moves this session to the next account at a
# usage limit, or when `cl next` / `cl <account>` is typed in it. The environment is not trusted
# text either: anything but a plain name shows as "?".
acct=${CL_ACCT:-}
if [ -z "$acct" ]; then
  acct=${CLAUDE_CONFIG_DIR:-}; acct=${acct%/}
  case $acct in */.claude-*) acct=${acct##*/.claude-} ;; *) acct=main ;; esac
fi
case $acct in ''|*[!a-z0-9]*) acct='?' ;; esac
seg="${CYN}${acct}${RST}"
case ${CL_RUN:-x} in *[!0-9]*) ;; *) seg="$seg ${DIM}⇄${RST}" ;; esac
segs+=("$seg")

# Model, reasoning effort, fast mode.
seg="$model"
[ -n "$effort" ] && seg="$seg ${DIM}·${effort}${RST}"
[ "$fast" = "true" ] && seg="$seg ⚡"
segs+=("$seg")

# Project directory + git. project_dir, not current_dir, so the label does not
# jump around when Claude cds mid-session.
# A repository's own config is as untrusted as its files, and git runs commands
# it names: core.fsmonitor on every status, filter drivers when hashing changed
# files, transports when a partial clone lazily fetches. Shut each kind off.
# The transport block is per scheme because a repo's protocol.<scheme>.allow
# beats the default; GIT_NO_LAZY_FETCH alone covers git 2.44+.
# Filter drivers from global/system config (git-lfs) keep working. Git is not run
# at all when the repo sets a driver name that can't be safely named back in -c,
# or a git-lfs extension, which the kept global lfs filter would execute.
# GIT_OPTIONAL_LOCKS=0: otherwise status takes the index lock every refresh and
# fights Claude's own git commands.
git_status() {
  local args=(-c core.fsmonitor=false -c protocol.allow=never) scope key name p
  for p in file ext ssh git http https; do args+=(-c "protocol.$p.allow=never"); done
  while IFS= read -r -d '' scope && IFS= read -r -d '' key; do
    case "$scope" in global|system) continue ;; esac
    case "$key" in lfs.extension.*) return 1 ;; lfs.*) continue ;; esac
    name=${key#filter.}; name=${name%.*}
    [[ "$name" =~ ^[A-Za-z0-9_.-]+$ ]] || return 1
    args+=(-c "filter.$name.clean=" -c "filter.$name.process=" -c "filter.$name.required=false")
  done < <(GIT_NO_LAZY_FETCH=1 git -C "$1" config --show-scope --name-only -z --get-regexp '^(filter|lfs)\.' 2>/dev/null)

  GIT_OPTIONAL_LOCKS=0 GIT_TERMINAL_PROMPT=0 GIT_NO_LAZY_FETCH=1 \
    git -C "$1" "${args[@]}" status --porcelain=v2 --branch --ignore-submodules=dirty 2>/dev/null
}

if [ -n "$dir" ]; then
  seg="$dir_label"
  [ -n "$wt" ] && [ "$wt" != "$dir_label" ] && seg="$seg ${DIM}⑂$wt${RST}"

  gitout=$(git_status "$dir" | awk -v US=$'\037' '
    /^# branch\.head / { head = $3; next }
    /^# branch\.ab /   { ahead = $3; behind = $4; next }
    /^u /              { conf++; next }
    /^[12?] /          { chg++; next }
    END { if (head != "") printf "%s%s%s%s%s%s%d%s%d\n", head, US, ahead, US, behind, US, chg, US, conf }')

  if [ -n "$gitout" ]; then
    IFS=$'\037' read -r branch ahead behind chg conf <<<"$gitout"
    # Refnames can't hold ASCII controls, but can hold C1 controls and bidi
    # overrides (UTF-8 bytes; LC_ALL=C makes sed match them bytewise).
    branch=$(printf '%s' "$branch" | sed -E $'s/\xc2[\x80-\x9f]|\xd8\x9c|\xe2\x80[\x8e\x8f\xaa-\xae]|\xe2\x81[\xa6-\xaf]//g')
    # Branch names run long; a dozen tabs share one line.
    [ ${#branch} -gt 24 ] && branch="${branch:0:23}…"
    seg="$seg ${DIM}⎇${RST} $branch"
    [ "${ahead:-+0}"  != "+0" ] && seg="$seg ${YEL}↑${ahead#+}${RST}"
    [ "${behind:--0}" != "-0" ] && seg="$seg ${YEL}↓${behind#-}${RST}"
    [ "${chg:-0}"  -gt 0 ] && seg="$seg ${YEL}●${chg}${RST}"
    [ "${conf:-0}" -gt 0 ] && seg="$seg ${RED}⚠${conf}${RST}"
  fi
  segs+=("$seg")
fi

# Context. context_window goes all-zero after an interruption; a false 0% reads
# worse than no number at all.
if [ "$ctx_size" -gt 0 ] && [ "$ctx_pct" -ge 0 ]; then
  segs+=("ctx $(hue "$ctx_pct")${ctx_pct}%${RST}")
else
  segs+=("${DIM}ctx –${RST}")
fi

now=$(date +%s)

# Prompt cache: time until the cached prefix goes cold, only while it is warm.
# The next request after that re-pays the whole prefix.
if [ "$cache_exp" -gt "$now" ]; then
  left=$(( cache_exp - now ))
  if [ "$left" -lt 60 ]; then segs+=("${YEL}cache ${left}s${RST}")
  else segs+=("${DIM}cache $((left / 60))m${RST}"); fi
fi

# " ⟳2h12m" / " ⟳3d4h" until an epoch-seconds reset; nothing once it has passed.
countdown() {
  local left=$(( $1 - now ))
  [ "$1" -gt 0 ] && [ "$left" -gt 0 ] || return 0
  if [ "$left" -ge 86400 ]; then
    printf ' %s⟳%dd%dh%s' "$DIM" $((left / 86400)) $(((left % 86400) / 3600)) "$RST"
  else
    printf ' %s⟳%dh%dm%s' "$DIM" $((left / 3600)) $(((left % 3600) / 60)) "$RST"
  fi
}

# A subscriber window: label, percentage, pace mark, optional reset countdown.
# Pace projects usage linearly to the reset: ▲ amber when on track to end the
# window at 90%+ of the limit, ▲ red when on track to run out before it resets.
# Under 10% used the projection is noise (3% five minutes in "projects" 180%).
quota() { # label pct resets_at window_seconds show_reset
  local colour mark="" left=$(( $3 - now )) projected
  colour=$(hue "$2")
  if [ "$3" -gt 0 ] && [ "$left" -gt 0 ] && [ "$left" -lt "$4" ] && [ "$2" -ge 10 ]; then
    projected=$(( $2 * $4 / ($4 - left) ))
    if   [ "$projected" -gt 100 ]; then colour=$RED; mark="▲"
    elif [ "$projected" -ge 90 ];  then [ "$colour" = "$RED" ] || colour=$YEL; mark="▲"
    fi
  fi
  printf '%s %s%s%%%s%s' "$1" "$colour" "$2" "$mark" "$RST"
  [ "$5" = 1 ] && countdown "$3"
}

# Rate limits: subscriber windows (5h, 7d) and a gateway spend limit. Plans differ
# in which windows exist (Ultra has no 5h), so each renders on its own. Absent
# until the first API response of a session.
lim=()
[ "$h5" -ge 0 ] && lim+=("$(quota 5h "$h5" "$h5_reset" 18000 1)")
# With a 5h window beside it, the weekly reset is noise; alone, it is the one to watch.
[ "$d7" -ge 0 ] && lim+=("$(quota 7d "$d7" "$d7_reset" 604800 $(( h5 < 0 )))")
if [ "$sp" -ge 0 ]; then
  if [ "$sp_used" -ge 0 ] && [ "$sp_limit" -gt 0 ]; then
    seg="$(hue "$sp")\$${sp_used}/\$${sp_limit}${RST}"
  else
    seg="spend $(hue "$sp")${sp}%${RST}"
  fi
  [ -n "$sp_period" ] && seg="$seg ${DIM}${sp_period}${RST}"
  lim+=("$seg$(countdown "$sp_reset")")
fi
if [ ${#lim[@]} -gt 0 ]; then
  seg="${lim[0]}"
  for s in "${lim[@]:1}"; do seg="$seg ${DIM}·${RST} $s"; done
  segs+=("$seg")
fi

# Save this account's figures: cl starts a session on the account with the most room, and cl-usage
# prints them without asking. Sessions of one account report at different times and an idle one still
# holds old figures, so a saved figure gives way only to a later window, or a higher figure for the
# same one. The folder names the account, as in the limit log: CL_ACCT is only what cl says.
who=${CLAUDE_CONFIG_DIR:-}; who=${who%/}
case $who in */.claude-*) who=${who##*/.claude-} ;; *) who=main ;; esac
uf=$HOME/.local/var/tagteam/usage-$who
newer() { # pct reset saved_pct saved_reset: sets P and R to the pair to keep
  if [ "$1" -lt 0 ] || [ "$2" -lt "$4" ] || { [ "$2" -eq "$4" ] && [ "$1" -lt "$3" ]; }; then P=$3 R=$4; else P=$1 R=$2; fi
}
if [[ $who =~ ^[a-z0-9]+$ ]] && { [ "$h5" -ge 0 ] || [ "$d7" -ge 0 ]; } && [ ! -L "$uf" ]; then
  old=""; [ -f "$uf" ] && read -r -n 80 old < "$uf"   # a line of figures is shorter; nothing longer is read
  read -r ot oh ohr od odr <<<"$old"
  [[ "$ot $oh $ohr $od $odr" =~ ^[0-9]{1,11}\ -?[0-9]{1,3}\ [0-9]{1,11}\ -?[0-9]{1,3}\ [0-9]{1,11}$ ]] || { ot=0 oh=-1 ohr=0 od=-1 odr=0; }
  newer "$h5" "$h5_reset" "$oh" "$ohr"; nh=$P nhr=$R
  newer "$d7" "$d7_reset" "$od" "$odr"; nd=$P ndr=$R
  # Written only when a figure changed, so the time in front says when the account was last seen in
  # use: an idle session runs this too, and would otherwise keep old figures looking fresh.
  [ "$nh $nhr $nd $ndr" = "$oh $ohr $od $odr" ] \
    || { mkdir -p "${uf%/*}" && printf '%s %s %s %s %s\n' "$now" "$nh" "$nhr" "$nd" "$ndr" > "$uf"; }
fi

# Accounts at their usage limit and the time left, from the log hooks/account-alert.sh keeps: where
# not to move to. Names and times are checked, since anything can write that log.
gone=""
while read -r name until; do
  gone="$gone${gone:+ ${DIM}·${RST} }$name$(countdown "$until")"
done < <(awk -F'\t' -v now="$now" '
  $3 == "rate_limit" && $4 != "credits_required" && $5 != "-" && $2 ~ /^[a-z0-9]+$/ { u[$2 ($4 ~ /^model:[a-z]+$/ ? ":" substr($4, 7) : "")] = $7 }
  END { for (a in u) if (u[a] ~ /^[0-9]+$/ && length(u[a]) < 12 && u[a] + 0 > now) print a, u[a] }' "$HOME/.claude-limits.log" 2>/dev/null | sort)
[ -n "$gone" ] && segs+=("${DIM}out:${RST} $gone")

segs+=("$(printf '$%.2f' "$cost")")

case "$style" in
  ""|default) ;;
  *) segs+=("${DIM}${style}${RST}") ;;
esac

out=""
for s in "${segs[@]}"; do
  [ -z "$s" ] && continue
  [ -n "$out" ] && out="$out${DIM} │ ${RST}"
  out="$out$s"
done
printf '%s\n' "$out"
