#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
STACK_REPO=$(dirname -- "$SCRIPT_DIR")
AGENTS_DIR="${HOME}/.agents"
CLAUDE_DIR="${HOME}/.claude"
CURSOR_DIR="${HOME}/.cursor"
ANTIGRAVITY_DIR="${HOME}/.gemini/config"
T3_DIR="${HOME}/.t3/userdata"
BIN_DIR="${HOME}/.local/bin"
DRY_RUN=0
ASSUME_YES=0
SKILLS_ONLY=0

usage() {
  echo "Usage: $0 [--dry-run] [--yes] [--skills-only] [--agents-dir PATH] [--claude-dir PATH] [--cursor-dir PATH] [--antigravity-dir PATH] [--t3-dir PATH] [--bin-dir PATH]"
}

while (($#)); do
  case "$1" in
    --dry-run)
      DRY_RUN=1
      shift
      ;;
    -y|--yes)
      ASSUME_YES=1
      shift
      ;;
    --skills-only)
      SKILLS_ONLY=1
      shift
      ;;
    --agents-dir)
      [[ $# -ge 2 ]] || { usage >&2; exit 2; }
      AGENTS_DIR=$2
      shift 2
      ;;
    --claude-dir)
      [[ $# -ge 2 ]] || { usage >&2; exit 2; }
      CLAUDE_DIR=$2
      shift 2
      ;;
    --cursor-dir)
      [[ $# -ge 2 ]] || { usage >&2; exit 2; }
      CURSOR_DIR=$2
      shift 2
      ;;
    --antigravity-dir)
      [[ $# -ge 2 ]] || { usage >&2; exit 2; }
      ANTIGRAVITY_DIR=$2
      shift 2
      ;;
    --t3-dir)
      [[ $# -ge 2 ]] || { usage >&2; exit 2; }
      T3_DIR=$2
      shift 2
      ;;
    --bin-dir)
      [[ $# -ge 2 ]] || { usage >&2; exit 2; }
      BIN_DIR=$2
      shift 2
      ;;
    -h|--help)
      usage
      exit 0
      ;;
    *)
      usage >&2
      exit 2
      ;;
  esac
done

git -C "$STACK_REPO" rev-parse --is-inside-work-tree >/dev/null 2>&1 || { echo "Not a Git repository: $STACK_REPO" >&2; exit 1; }
[[ -f "$STACK_REPO/AGENTS.md" ]] || { echo "Missing $STACK_REPO/AGENTS.md" >&2; exit 1; }

BACKUP_DIR="$AGENTS_DIR/brigade-backups/v1"
CLAUDE_BACKUP_DIR="$CLAUDE_DIR/brigade-backups/v1"
CURSOR_BACKUP_DIR="$CURSOR_DIR/brigade-backups/v1"
ANTIGRAVITY_BACKUP_DIR="$ANTIGRAVITY_DIR/brigade-backups/v1"
LEGACY_BACKUP_DIR="$AGENTS_DIR/5stack-backups/v1"
SKILLS_DIR="$AGENTS_DIR/skills"
CLAUDE_SKILLS_DIR="$CLAUDE_DIR/skills"
ANTIGRAVITY_SKILLS_DIR="$ANTIGRAVITY_DIR/skills"
# T3 Code runs Antigravity with a private config folder per provider instance.
# T3 links skills there itself, but not global rules.
T3_ANTIGRAVITY_CONFIGS=()
for config in "$T3_DIR"/providers/antigravity/*/config; do
  [[ -d "$config" ]] && T3_ANTIGRAVITY_CONFIGS+=("$config")
done
ROOT_LINK="$AGENTS_DIR/brigade"
BIN_LINK="$BIN_DIR/brigade"
LEGACY_ROOT_LINK="$AGENTS_DIR/5stack"
LEGACY_BIN_LINK="$BIN_DIR/5stack"
mapfile -t OWNED_SKILLS < "$STACK_REPO/skills/owned.txt"
LEGACY_SKILLS=(5stack-setup feedback reflect give-5stack-feedback reflect-5stack review-5stack-feedback)
RETIRED_SKILLS=(brainstorming diagnosing-bugs domain-modeling give-brigade-feedback grill-with-docs grilling guide manual-review tdd to-spec to-tickets)

source "$SCRIPT_DIR/skill-copies.sh"

for skill in "${OWNED_SKILLS[@]}"; do
  [[ -f "$STACK_REPO/skills/$skill/SKILL.md" ]] || {
    echo "Missing owned skill: $skill" >&2
    exit 1
  }
done
stop_for_edited_copies "$SKILLS_DIR" "$CLAUDE_SKILLS_DIR" "$ANTIGRAVITY_SKILLS_DIR"

confirm_global_installation() {
  local target_path=$1 source_path=$2 backup_path=$3 resolved_source resolved_target response has_existing=0
  resolved_source=$(readlink -f -- "$source_path")

  if [[ -L "$target_path" ]]; then
    resolved_target=$(readlink -f -- "$target_path" 2>/dev/null || true)
    [[ "$resolved_target" == "$resolved_source" ]] && return
    has_existing=1
  elif [[ -e "$target_path" ]]; then
    has_existing=1
  fi

  if ((DRY_RUN || ASSUME_YES)); then
    return
  fi

  [[ -t 0 ]] || {
    echo "Refusing to install global instructions at $target_path without confirmation. Re-run interactively or pass --yes." >&2
    exit 1
  }

  if ((has_existing)); then
    echo "Brigade will replace $target_path with a symlink to $source_path."
    echo "The current path will be moved to $backup_path."
  else
    echo "Brigade will create $target_path as a symlink to $source_path."
  fi
  read -r -p "Continue? [y/N] " response
  [[ "$response" =~ ^[Yy]([Ee][Ss])?$ ]] || {
    echo "Installation cancelled."
    exit 1
  }
}

is_brigade_cursor_rule() {
  local target_path=$1
  [[ -f "$target_path" && ! -L "$target_path" ]] && grep -qx 'description: Brigade global agent instructions' "$target_path"
}

cursor_rule_content() {
  printf '%s\n\n' '---
description: Brigade global agent instructions
alwaysApply: true
---'
  cat -- "$STACK_REPO/AGENTS.md"
}

confirm_cursor_rule() {
  local target_path=$1 backup_path=$2 response has_existing=0
  if is_brigade_cursor_rule "$target_path"; then
    return
  fi
  if [[ -e "$target_path" || -L "$target_path" ]]; then
    has_existing=1
  fi
  if ((DRY_RUN || ASSUME_YES)); then
    return
  fi
  [[ -t 0 ]] || {
    echo "Refusing to install Cursor global instructions at $target_path without confirmation. Re-run interactively or pass --yes." >&2
    exit 1
  }
  if ((has_existing)); then
    echo "Brigade will replace $target_path with generated Cursor global instructions."
    echo "The current path will be moved to $backup_path."
  else
    echo "Brigade will create $target_path with generated Cursor global instructions."
  fi
  read -r -p "Continue? [y/N] " response
  [[ "$response" =~ ^[Yy]([Ee][Ss])?$ ]] || {
    echo "Installation cancelled."
    exit 1
  }
}

install_cursor_rule() {
  local target_path=$1 backup_path=$2 expected temporary
  expected=$(cursor_rule_content)
  if [[ -f "$target_path" && ! -L "$target_path" ]] && [[ "$(cat -- "$target_path")" == "$expected" ]]; then
    echo "Already installed: $target_path"
    return
  fi
  if [[ -e "$target_path" || -L "$target_path" ]] && ! is_brigade_cursor_rule "$target_path"; then
    back_up "$target_path" "$backup_path"
  fi
  say_action "Write Cursor global rule $target_path"
  if ((!DRY_RUN)); then
    mkdir -p -- "$(dirname -- "$target_path")"
    temporary="$(dirname -- "$target_path")/.brigade-rule.tmp"
    printf '%s\n' "$expected" > "$temporary"
    mv -- "$temporary" "$target_path"
  fi
}

install_link() {
  local source_path=$1 target_path=$2 backup_path=$3 expected_source actual_target
  expected_source=$(readlink -m -- "$source_path")

  if [[ -L "$target_path" ]]; then
    actual_target=$(readlink -m -- "$target_path")
    if [[ "$actual_target" == "$expected_source" ]]; then
      echo "Already installed: $target_path"
      return
    fi
  fi

  if [[ -e "$target_path" || -L "$target_path" ]]; then
    back_up "$target_path" "$backup_path"
  fi

  say_action "Link $target_path -> $source_path"
  if ((!DRY_RUN)); then
    mkdir -p -- "$(dirname -- "$target_path")"
    ln -s -- "$source_path" "$target_path"
  fi
}

back_up() {
  local target_path=$1 backup_path=$2
  if [[ -e "$backup_path" || -L "$backup_path" ]]; then
    echo "Refusing to overwrite existing backup: $backup_path" >&2
    exit 1
  fi
  say_action "Back up $target_path -> $backup_path"
  if ((!DRY_RUN)); then
    mkdir -p -- "$(dirname -- "$backup_path")"
    mv -- "$target_path" "$backup_path"
  fi
}

install_skill_copy() {
  local skill=$1 target_path=$2 backup_path=$3 contents temporary
  local source_path="$STACK_REPO/skills/$skill"
  contents=$(skill_contents "$source_path")

  if is_skill_copy "$target_path"; then
    if [[ "$contents" == "$(<"$target_path/$SKILL_MARKER")" ]]; then
      echo "Already installed: $target_path"
      return
    fi
    say_action "Update skill copy $target_path"
  elif [[ -L "$target_path" ]] && same_path "$target_path" "$source_path"; then
    say_action "Replace Brigade link with a copy: $target_path"
  else
    if [[ -e "$target_path" || -L "$target_path" ]]; then
      back_up "$target_path" "$backup_path"
    fi
    say_action "Copy $source_path -> $target_path"
  fi
  if ((DRY_RUN)); then
    return
  fi

  # Finish the copy first, so a failed copy does not remove the installed skill.
  temporary="$(dirname -- "$target_path")/.brigade-new-$skill"
  mkdir -p -- "$(dirname -- "$target_path")"
  rm -rf -- "$temporary"
  cp -R -- "$source_path" "$temporary"
  find "$temporary" -type d -name __pycache__ -prune -exec rm -rf -- {} +
  printf '%s\n' "$contents" > "$temporary/$SKILL_MARKER"
  rm -rf -- "$target_path"
  mv -- "$temporary" "$target_path"
}

# Claude Code uses a link to the copy in the shared skills folder.
install_shared_skill_link() {
  local skill=$1 target_path=$2 backup_path=$3 direct_target
  local shared_path="$SKILLS_DIR/$skill"

  if [[ -L "$target_path" ]]; then
    # Follow one link only. During a dry run the shared path can still be a link to the repository.
    direct_target=$(cd -- "$(dirname -- "$target_path")" && readlink -m -- "$(dirname -- "$(readlink -- "$target_path")")")/$(basename -- "$(readlink -- "$target_path")")
    if [[ "$direct_target" == "$(readlink -m -- "$SKILLS_DIR")/$skill" ]]; then
      echo "Already installed: $target_path"
      return
    fi
  fi
  if [[ -L "$target_path" ]] && same_path "$target_path" "$STACK_REPO/skills/$skill"; then
    say_action "Remove old Brigade link $target_path"
    ((DRY_RUN)) || rm -- "$target_path"
  elif [[ -e "$target_path" || -L "$target_path" ]]; then
    back_up "$target_path" "$backup_path"
  fi
  say_action "Link $target_path -> $shared_path"
  if ((!DRY_RUN)); then
    mkdir -p -- "$(dirname -- "$target_path")"
    ln -s -- "$(readlink -m -- "$SKILLS_DIR")/$skill" "$target_path"
  fi
}

remove_retired_skill() {
  local skill=$1 target_path=$2 expected_repo expected_shared actual
  expected_repo=$(readlink -m -- "$STACK_REPO/skills/$skill")
  expected_shared=$(readlink -m -- "$SKILLS_DIR/$skill")

  if is_skill_copy "$target_path"; then
    say_action "Remove retired Brigade skill copy $target_path"
    ((DRY_RUN)) || rm -rf -- "$target_path"
  elif [[ -L "$target_path" ]]; then
    actual=$(readlink -m -- "$target_path")
    if [[ "$actual" == "$expected_repo" || "$actual" == "$expected_shared" ]]; then
      say_action "Remove retired Brigade skill link $target_path"
      ((DRY_RUN)) || rm -- "$target_path"
    fi
  fi
}

install_skills() {
  local skill
  for skill in "${RETIRED_SKILLS[@]}"; do
    if ! same_path "$CLAUDE_SKILLS_DIR" "$SKILLS_DIR"; then
      remove_retired_skill "$skill" "$CLAUDE_SKILLS_DIR/$skill"
    fi
    if ! same_path "$ANTIGRAVITY_SKILLS_DIR" "$SKILLS_DIR"; then
      remove_retired_skill "$skill" "$ANTIGRAVITY_SKILLS_DIR/$skill"
    fi
    remove_retired_skill "$skill" "$SKILLS_DIR/$skill"
  done
  for skill in "${OWNED_SKILLS[@]}"; do
    install_skill_copy "$skill" "$SKILLS_DIR/$skill" "$BACKUP_DIR/skills/$skill"
    # These folders can be links to the shared skills folder.
    if ! same_path "$CLAUDE_SKILLS_DIR" "$SKILLS_DIR"; then
      install_shared_skill_link "$skill" "$CLAUDE_SKILLS_DIR/$skill" "$CLAUDE_BACKUP_DIR/skills/$skill"
    fi
    if ! same_path "$ANTIGRAVITY_SKILLS_DIR" "$SKILLS_DIR"; then
      install_skill_copy "$skill" "$ANTIGRAVITY_SKILLS_DIR/$skill" "$ANTIGRAVITY_BACKUP_DIR/skills/$skill"
    fi
  done
}

migrate_legacy_link() {
  local source_path=$1 target_path=$2 backup_path=$3 expected_target actual_target
  expected_target=$(readlink -m -- "$source_path")

  if [[ -L "$target_path" ]]; then
    actual_target=$(readlink -m -- "$target_path")
    if [[ "$actual_target" != "$expected_target" ]]; then
      echo "Leave non-Brigade legacy link unchanged: $target_path"
      return
    fi
    say_action "Remove legacy 5stack link $target_path"
    ((!DRY_RUN)) && rm -- "$target_path"
  elif [[ -e "$target_path" ]]; then
    echo "Leave non-link legacy path unchanged: $target_path"
    return
  fi

  if [[ -e "$backup_path" || -L "$backup_path" ]]; then
    say_action "Restore $backup_path -> $target_path"
    if ((!DRY_RUN)); then
      mkdir -p -- "$(dirname -- "$target_path")"
      mv -- "$backup_path" "$target_path"
    fi
  fi
}

if ((SKILLS_ONLY)); then
  install_skills
  exit 0
fi

confirm_global_installation "$AGENTS_DIR/AGENTS.md" "$STACK_REPO/AGENTS.md" "$BACKUP_DIR/AGENTS.md"
confirm_global_installation "$CLAUDE_DIR/CLAUDE.md" "$STACK_REPO/AGENTS.md" "$CLAUDE_BACKUP_DIR/CLAUDE.md"
confirm_cursor_rule "$CURSOR_DIR/rules/brigade.mdc" "$CURSOR_BACKUP_DIR/rules/brigade.mdc"
confirm_global_installation "$ANTIGRAVITY_DIR/AGENTS.md" "$STACK_REPO/AGENTS.md" "$ANTIGRAVITY_BACKUP_DIR/AGENTS.md"
for config in "${T3_ANTIGRAVITY_CONFIGS[@]}"; do
  confirm_global_installation "$config/AGENTS.md" "$STACK_REPO/AGENTS.md" "$BACKUP_DIR/t3-antigravity/$(basename -- "$(dirname -- "$config")")/AGENTS.md"
done

for skill in "${LEGACY_SKILLS[@]}"; do
  migrate_legacy_link \
    "$STACK_REPO/skills/$skill" \
    "$SKILLS_DIR/$skill" \
    "$LEGACY_BACKUP_DIR/skills/$skill"
done

install_link "$STACK_REPO" "$ROOT_LINK" "$BACKUP_DIR/root"
install_link "$STACK_REPO/AGENTS.md" "$AGENTS_DIR/AGENTS.md" "$BACKUP_DIR/AGENTS.md"
install_link "$STACK_REPO/AGENTS.md" "$CLAUDE_DIR/CLAUDE.md" "$CLAUDE_BACKUP_DIR/CLAUDE.md"
install_cursor_rule "$CURSOR_DIR/rules/brigade.mdc" "$CURSOR_BACKUP_DIR/rules/brigade.mdc"
install_link "$STACK_REPO/AGENTS.md" "$ANTIGRAVITY_DIR/AGENTS.md" "$ANTIGRAVITY_BACKUP_DIR/AGENTS.md"
for config in "${T3_ANTIGRAVITY_CONFIGS[@]}"; do
  install_link "$STACK_REPO/AGENTS.md" "$config/AGENTS.md" "$BACKUP_DIR/t3-antigravity/$(basename -- "$(dirname -- "$config")")/AGENTS.md"
done
install_link "$STACK_REPO/bin/brigade" "$BIN_LINK" "$BACKUP_DIR/bin/brigade"
install_link "$STACK_REPO/bin/5stack" "$LEGACY_BIN_LINK" "$BACKUP_DIR/bin/5stack"

install_skills

migrate_legacy_link "$STACK_REPO" "$LEGACY_ROOT_LINK" "$LEGACY_BACKUP_DIR/root"

if ((DRY_RUN)); then
  echo "Brigade installation dry run complete."
else
  echo "Brigade installation complete. Start a fresh agent session to load it."
fi
echo "Backups, when needed: $BACKUP_DIR"
if [[ -d "$LEGACY_BACKUP_DIR" ]]; then
  echo "Retained legacy backups: $LEGACY_BACKUP_DIR"
fi
