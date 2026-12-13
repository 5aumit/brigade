# Shared by install.sh and uninstall.sh. Source this file after DRY_RUN, STACK_REPO and OWNED_SKILLS are set.
#
# Brigade installs each skill as a folder copy. Some agent apps do not load a
# skill when its folder is a link to a location outside the open project.
# The marker shows that Brigade made the copy and records its original contents.
SKILL_MARKER=.brigade-copy

say_action() {
  if ((DRY_RUN)); then
    echo "DRY RUN: $*"
  else
    echo "$*"
  fi
}

same_path() {
  [[ "$(readlink -m -- "$1")" == "$(readlink -m -- "$2")" ]]
}

skill_contents() {
  (cd -- "$1" && find . \( -type f -o -type l \) ! -path "./$SKILL_MARKER" ! -path '*/__pycache__/*' -print0 | LC_ALL=C sort -z | xargs -0 sha256sum --)
}

is_skill_copy() {
  [[ ! -L "$1" && -f "$1/$SKILL_MARKER" ]]
}

# Stop before any change, so an edited copy is never deleted or overwritten.
stop_for_edited_copies() {
  local skills_dir skill contents edited=()
  for skills_dir in "$@"; do
    for skill in "${OWNED_SKILLS[@]}"; do
      is_skill_copy "$skills_dir/$skill" || continue
      contents=$(skill_contents "$skills_dir/$skill") || contents=unreadable
      [[ "$contents" == "$(<"$skills_dir/$skill/$SKILL_MARKER")" ]] || edited+=("$skills_dir/$skill")
    done
  done
  ((${#edited[@]})) || return 0
  {
    echo "These installed skill copies have edits. Nothing was changed."
    printf '  %s\n' "${edited[@]}"
    echo "Move the edits you want to keep into $STACK_REPO/skills. Then delete each folder above and run the command again."
  } >&2
  exit 1
}
