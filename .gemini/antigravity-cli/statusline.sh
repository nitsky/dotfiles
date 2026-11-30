#!/usr/bin/env bash

shopt -s nocasematch

input=$(cat)

q() { jq -r "$1" <<<"$input"; }

color() { printf '\033[%sm%s\033[0m' "$1" "$2"; }

remaining_text() {
  local remaining=$1
  if (( remaining <= 20 )); then color 31 "$remaining% left"
  elif (( remaining <= 50 )); then color 33 "$remaining% left"
  else color 32 "$remaining% left"
  fi
}

reset_in() {
  local seconds=$1
  if (( seconds >= 86400 )); then printf '%dd%dh' "$((seconds / 86400))" "$((seconds % 86400 / 3600))"
  elif (( seconds >= 3600 )); then printf '%dh%dm' "$((seconds / 3600))" "$((seconds % 3600 / 60))"
  else printf '%dm' "$((seconds / 60))"
  fi
}

cwd=$(q '.workspace.current_dir // .cwd // empty')
cwd=${cwd:-$PWD}
dir=$cwd
if [[ $cwd == "$HOME" ]]; then dir='~'
elif [[ $cwd == "$HOME/"* ]]; then dir="~/${cwd#"$HOME/"}"
fi

parts=("$(color 36 "$dir")")
if [[ $(q '.vcs.type // empty') == git ]]; then
  branch=$(git --no-optional-locks -C "$cwd" branch --show-current 2>/dev/null)
  [[ -n $branch ]] && parts+=("$(color 35 "$branch")")
fi

model=$(q '.model.display_name // .model.id // empty')
effort=$(q '.model.effort // empty')
if [[ -n $model ]]; then
  if [[ -n $effort && $model != *"($effort)" ]]; then model="$model $effort"; fi
  parts+=("$(color 34 "$model")")
fi

size=$(q '.context_window.context_window_size // 0')
if (( size > 0 )); then
  window=$(awk -v size="$size" 'BEGIN {
    if (size >= 1000000) printf "%.1fM", size / 1000000
    else if (size >= 1000) printf "%.1fK", size / 1000
    else printf "%d", size
  }' | sed 's/\.0\([KM]\)/\1/')
  parts+=("$window window")
fi

remaining=$(q '.context_window.remaining_percentage | numbers | floor')
[[ -n $remaining ]] && parts+=("context $(remaining_text "$remaining")")

while IFS=$'\t' read -r bucket remaining seconds; do
  case $bucket in
    3p|3p-*) continue ;;
    *-weekly) bucket="${bucket%-weekly} weekly" ;;
    *-5h) bucket="${bucket%-5h} 5h" ;;
  esac
  part="$bucket $(remaining_text "$remaining")"
  [[ -n $seconds ]] && part="$part $(color 2 "$(reset_in "$seconds")")"
  parts+=("$part")
done < <(q '(.quota // {}) | to_entries |
  sort_by(.key | endswith("-5h") | not)[] |
  select(.value.disabled != true and (.value.remaining_fraction | type) == "number") |
  [.key, (.value.remaining_fraction * 100 | floor), (.value.reset_in_seconds | numbers | floor // "")] |
  @tsv')

printf '%s' "${parts[0]}"
for part in "${parts[@]:1}"; do
  printf ' %s %s' "$(color 2 '·')" "$part"
done
printf '\n'
