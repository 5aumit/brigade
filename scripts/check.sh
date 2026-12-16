#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd -P)
STACK_REPO=$(dirname -- "$SCRIPT_DIR")
mapfile -t OWNED_SKILLS < "$STACK_REPO/skills/owned.txt"

fail() {
  echo "FAIL: $*" >&2
  exit 1
}

for required in \
  AGENTS.md \
  README.md \
  bin/brigade \
  bin/5stack \
  lib/worker_control.py \
  lib/updater.py \
  references/trust-handoff.md \
  scripts/skill-copies.sh \
  scripts/worker.py \
  evals/scenarios.md; do
  [[ -f "$STACK_REPO/$required" ]] || fail "missing $required"
done

skill_names=()
for skill in "${OWNED_SKILLS[@]}"; do
  skill_file="$STACK_REPO/skills/$skill/SKILL.md"
  [[ -f "$skill_file" ]] || fail "missing skill $skill"
  [[ "$(sed -n '1p' "$skill_file")" == "---" ]] || fail "$skill has no opening frontmatter delimiter"
  closing_line=$(awk 'NR > 1 && $0 == "---" { print NR; exit }' "$skill_file")
  [[ -n "$closing_line" ]] || fail "$skill has no closing frontmatter delimiter"
  declared=$(sed -n 's/^name: *//p' "$skill_file" | head -n 1)
  [[ "$declared" == "$skill" ]] || fail "$skill declares name '$declared'"
  [[ "$(sed -n 's/^description: *//p' "$skill_file" | wc -l)" -eq 1 ]] || fail "$skill needs one description"
  skill_names+=("$declared")
done

duplicates=$(printf '%s\n' "${skill_names[@]}" | sort | uniq -d)
[[ -z "$duplicates" ]] || fail "duplicate skill names: $duplicates"

for skill in reflect-brigade review-brigade-feedback; do
  skill_file="$STACK_REPO/skills/$skill/SKILL.md"
  ui_file="$STACK_REPO/skills/$skill/agents/openai.yaml"
  grep -qx 'disable-model-invocation: true' "$skill_file" || fail "$skill must require explicit invocation"
  grep -qx '  allow_implicit_invocation: false' "$ui_file" || fail "$skill UI metadata must disable implicit invocation"
done

if command -v ruby >/dev/null; then
  ruby -ryaml -e '
    ARGV.each do |file|
      parts = File.read(file).split(/^---\s*$\n?/, 3)
      raise "invalid frontmatter: #{file}" unless parts.length == 3
      data = YAML.safe_load(parts[1])
      raise "invalid skill metadata: #{file}" unless data.is_a?(Hash) && data["name"] && data["description"]
    end
  ' "$STACK_REPO"/skills/*/SKILL.md || fail "skill YAML validation failed"
fi

if LC_ALL=C grep -RIl $'\342\200\224' \
  "$STACK_REPO/AGENTS.md" \
  "$STACK_REPO/README.md" \
  "$STACK_REPO/references" \
  "$STACK_REPO/skills" \
  "$STACK_REPO/evals" >/dev/null; then
  fail "em dash character found"
fi

bash -n "$STACK_REPO/scripts/install.sh"
bash -n "$STACK_REPO/scripts/uninstall.sh"
bash -n "$STACK_REPO/scripts/skill-copies.sh"
bash -n "$STACK_REPO/scripts/check.sh"
bash -n "$STACK_REPO/bin/brigade"
bash -n "$STACK_REPO/bin/5stack"
python3 -m py_compile "$STACK_REPO/lib/worker_control.py" "$STACK_REPO/lib/updater.py" "$STACK_REPO/scripts/worker.py" "$STACK_REPO/skills/walkthrough/scripts/walkthrough.py"
python3 -m unittest discover -s "$STACK_REPO/tests"

CHECK_TMP=$(mktemp -d)
case "$CHECK_TMP" in
  /tmp/*) ;;
  *) fail "unexpected temporary path: $CHECK_TMP" ;;
esac
trap 'rm -rf -- "$CHECK_TMP"' EXIT

TEST_AGENTS_DIR="$CHECK_TMP/upgrade-agents"
TEST_CLAUDE_DIR="$CHECK_TMP/upgrade-claude"
TEST_CURSOR_DIR="$CHECK_TMP/upgrade-cursor"
TEST_ANTIGRAVITY_DIR="$CHECK_TMP/upgrade-antigravity"
TEST_T3_DIR="$CHECK_TMP/upgrade-t3"
TEST_T3_CONFIG="$TEST_T3_DIR/providers/antigravity/instance-a/config"
TEST_BIN_DIR="$CHECK_TMP/bin"

EMPTY_AGENTS_DIR="$CHECK_TMP/empty-agents"
EMPTY_CLAUDE_DIR="$CHECK_TMP/empty-claude"
EMPTY_CURSOR_DIR="$CHECK_TMP/empty-cursor"
EMPTY_ANTIGRAVITY_DIR="$CHECK_TMP/empty-antigravity"
EMPTY_T3_DIR="$CHECK_TMP/empty-t3"
EMPTY_T3_CONFIG="$EMPTY_T3_DIR/providers/antigravity/instance-a/config"
mkdir -p "$EMPTY_T3_CONFIG"
FRESH_BIN_DIR="$CHECK_TMP/fresh-bin"
if bash "$STACK_REPO/scripts/install.sh" --agents-dir "$EMPTY_AGENTS_DIR" --claude-dir "$EMPTY_CLAUDE_DIR" --cursor-dir "$EMPTY_CURSOR_DIR" --antigravity-dir "$EMPTY_ANTIGRAVITY_DIR" --t3-dir "$EMPTY_T3_DIR" --bin-dir "$FRESH_BIN_DIR" >/dev/null 2>&1; then
  fail "installer created AGENTS.md without confirmation"
fi
[[ ! -e "$EMPTY_AGENTS_DIR/AGENTS.md" && ! -L "$EMPTY_AGENTS_DIR/AGENTS.md" ]] || fail "installer changed empty agents directory without confirmation"
[[ ! -e "$EMPTY_CLAUDE_DIR/CLAUDE.md" && ! -L "$EMPTY_CLAUDE_DIR/CLAUDE.md" ]] || fail "installer changed empty Claude directory without confirmation"
[[ ! -e "$EMPTY_CURSOR_DIR/rules/brigade.mdc" && ! -L "$EMPTY_CURSOR_DIR/rules/brigade.mdc" ]] || fail "installer changed empty Cursor directory without confirmation"
[[ ! -e "$EMPTY_ANTIGRAVITY_DIR/AGENTS.md" && ! -L "$EMPTY_ANTIGRAVITY_DIR/AGENTS.md" ]] || fail "installer changed empty Antigravity directory without confirmation"
[[ ! -e "$EMPTY_T3_CONFIG/AGENTS.md" && ! -L "$EMPTY_T3_CONFIG/AGENTS.md" ]] || fail "installer changed T3 Antigravity config without confirmation"
bash "$STACK_REPO/scripts/install.sh" --yes --agents-dir "$EMPTY_AGENTS_DIR" --claude-dir "$EMPTY_CLAUDE_DIR" --cursor-dir "$EMPTY_CURSOR_DIR" --antigravity-dir "$EMPTY_ANTIGRAVITY_DIR" --t3-dir "$EMPTY_T3_DIR" --bin-dir "$FRESH_BIN_DIR" >/dev/null
[[ -L "$EMPTY_AGENTS_DIR/AGENTS.md" ]] || fail "installer did not create AGENTS.md with explicit approval"
[[ -L "$EMPTY_CLAUDE_DIR/CLAUDE.md" ]] || fail "installer did not create CLAUDE.md with explicit approval"
[[ -f "$EMPTY_CURSOR_DIR/rules/brigade.mdc" ]] || fail "installer did not create Cursor brigade.mdc with explicit approval"
grep -qx 'alwaysApply: true' "$EMPTY_CURSOR_DIR/rules/brigade.mdc" || fail "Cursor brigade.mdc is missing alwaysApply"
[[ -L "$EMPTY_ANTIGRAVITY_DIR/AGENTS.md" ]] || fail "installer did not create Antigravity AGENTS.md with explicit approval"
[[ -L "$EMPTY_T3_CONFIG/AGENTS.md" ]] || fail "installer did not create T3 Antigravity AGENTS.md with explicit approval"
[[ -L "$EMPTY_AGENTS_DIR/brigade" ]] || fail "installer did not link the Brigade repository"
[[ -L "$FRESH_BIN_DIR/brigade" ]] || fail "installer did not link the Brigade command"
[[ -L "$FRESH_BIN_DIR/5stack" ]] || fail "installer did not link the legacy 5stack command"
XDG_STATE_HOME="$CHECK_TMP/fresh-state" "$FRESH_BIN_DIR/brigade" worker list >/dev/null || fail "installed Brigade command did not run"
XDG_STATE_HOME="$CHECK_TMP/fresh-state" "$FRESH_BIN_DIR/5stack" worker list >/dev/null || fail "installed legacy 5stack command did not run"
mkdir -p "$CHECK_TMP/legacy-state/5stack"
printf '{"version": 1, "workers": [{"id": "w_legacy"}]}\n' > "$CHECK_TMP/legacy-state/5stack/workers.json"
XDG_STATE_HOME="$CHECK_TMP/legacy-state" "$FRESH_BIN_DIR/brigade" worker list --all --json | grep -q 'w_legacy' || fail "Brigade did not retain legacy worker history"

mkdir -p "$TEST_BIN_DIR" "$TEST_AGENTS_DIR/skills" "$TEST_AGENTS_DIR/5stack-backups/v1/skills" "$TEST_AGENTS_DIR/5stack-backups/v1/bin"
mkdir -p "$TEST_CLAUDE_DIR/skills" "$TEST_CURSOR_DIR/rules" "$TEST_ANTIGRAVITY_DIR/skills" "$TEST_T3_CONFIG"
printf 'original global instructions\n' > "$TEST_AGENTS_DIR/5stack-backups/v1/AGENTS.md"
printf 'original old root\n' > "$TEST_AGENTS_DIR/5stack-backups/v1/root"
printf 'original feedback skill\n' > "$TEST_AGENTS_DIR/5stack-backups/v1/skills/give-5stack-feedback"
printf 'original 5stack command\n' > "$TEST_AGENTS_DIR/5stack-backups/v1/bin/5stack"
ln -s "$STACK_REPO/AGENTS.md" "$TEST_AGENTS_DIR/AGENTS.md"
printf 'original Claude instructions\n' > "$TEST_CLAUDE_DIR/CLAUDE.md"
printf 'original Cursor rule\n' > "$TEST_CURSOR_DIR/rules/brigade.mdc"
printf 'original Antigravity instructions\n' > "$TEST_ANTIGRAVITY_DIR/AGENTS.md"
printf 'original T3 Antigravity instructions\n' > "$TEST_T3_CONFIG/AGENTS.md"
ln -s "$STACK_REPO" "$TEST_AGENTS_DIR/5stack"
ln -s "$STACK_REPO/skills/give-5stack-feedback" "$TEST_AGENTS_DIR/skills/give-5stack-feedback"
ln -s "$STACK_REPO/bin/5stack" "$TEST_BIN_DIR/5stack"
# An older Brigade version installed links. The installer must replace them without a backup.
for skills_dir in "$TEST_AGENTS_DIR/skills" "$TEST_CLAUDE_DIR/skills" "$TEST_ANTIGRAVITY_DIR/skills"; do
  ln -s "$STACK_REPO/skills/route" "$skills_dir/route"
done
mkdir "$TEST_AGENTS_DIR/skills/implement" "$TEST_AGENTS_DIR/skills/unrelated"
printf 'original implement skill\n' > "$TEST_AGENTS_DIR/skills/implement/SKILL.md"
# Backups of links: one is broken, and one relative link works only from its original location.
ln -s "$CHECK_TMP/missing/delegate" "$TEST_AGENTS_DIR/skills/delegate"
ln -s unrelated "$TEST_AGENTS_DIR/skills/code-review"
printf 'unrelated skill\n' > "$TEST_AGENTS_DIR/skills/unrelated/SKILL.md"

bash "$STACK_REPO/scripts/install.sh" --yes --agents-dir "$TEST_AGENTS_DIR" --claude-dir "$TEST_CLAUDE_DIR" --cursor-dir "$TEST_CURSOR_DIR" --antigravity-dir "$TEST_ANTIGRAVITY_DIR" --t3-dir "$TEST_T3_DIR" --bin-dir "$TEST_BIN_DIR" >/dev/null
[[ -L "$TEST_AGENTS_DIR/AGENTS.md" ]] || fail "installer did not link AGENTS.md"
[[ -L "$TEST_CLAUDE_DIR/CLAUDE.md" ]] || fail "installer did not link CLAUDE.md"
grep -q 'original Claude instructions' "$TEST_CLAUDE_DIR/brigade-backups/v1/CLAUDE.md" || fail "installer did not back up Claude instructions"
[[ -f "$TEST_CURSOR_DIR/rules/brigade.mdc" ]] || fail "installer did not write Cursor brigade.mdc"
grep -q 'original Cursor rule' "$TEST_CURSOR_DIR/brigade-backups/v1/rules/brigade.mdc" || fail "installer did not back up Cursor brigade.mdc"
[[ -L "$TEST_ANTIGRAVITY_DIR/AGENTS.md" ]] || fail "installer did not link Antigravity AGENTS.md"
grep -q 'original Antigravity instructions' "$TEST_ANTIGRAVITY_DIR/brigade-backups/v1/AGENTS.md" || fail "installer did not back up Antigravity instructions"
[[ -L "$TEST_T3_CONFIG/AGENTS.md" ]] || fail "installer did not link T3 Antigravity AGENTS.md"
grep -q 'original T3 Antigravity instructions' "$TEST_AGENTS_DIR/brigade-backups/v1/t3-antigravity/instance-a/AGENTS.md" || fail "installer did not back up T3 Antigravity instructions"
[[ -L "$TEST_AGENTS_DIR/brigade" ]] || fail "installer did not link the Brigade repository"
[[ -f "$TEST_AGENTS_DIR/5stack" ]] || fail "installer did not restore legacy root backup"
grep -q 'original old root' "$TEST_AGENTS_DIR/5stack" || fail "installer restored wrong legacy root backup"
[[ -f "$TEST_AGENTS_DIR/skills/give-5stack-feedback" ]] || fail "installer did not restore legacy feedback backup"
grep -q 'original feedback skill' "$TEST_AGENTS_DIR/skills/give-5stack-feedback" || fail "installer restored wrong legacy feedback backup"
[[ -L "$TEST_BIN_DIR/brigade" ]] || fail "installer did not link the Brigade command"
[[ -L "$TEST_BIN_DIR/5stack" ]] || fail "installer did not link the 5stack command"
for skill in "${OWNED_SKILLS[@]}"; do
  for copy in "$TEST_AGENTS_DIR/skills/$skill" "$TEST_ANTIGRAVITY_DIR/skills/$skill"; do
    [[ ! -L "$copy" && -f "$copy/.brigade-copy" ]] || fail "installer did not copy $copy"
    diff -r -x .brigade-copy -x __pycache__ "$STACK_REPO/skills/$skill" "$copy" >/dev/null || fail "wrong contents in $copy"
  done
  [[ "$(readlink -f "$TEST_CLAUDE_DIR/skills/$skill")" == "$TEST_AGENTS_DIR/skills/$skill" ]] || fail "Claude skill $skill does not use the shared copy"
done
[[ ! -e "$TEST_AGENTS_DIR/brigade-backups/v1/skills/route" && ! -L "$TEST_AGENTS_DIR/brigade-backups/v1/skills/route" ]] || fail "installer backed up its own skill link"
grep -q 'original implement skill' "$TEST_AGENTS_DIR/brigade-backups/v1/skills/implement/SKILL.md" || fail "installer did not back up the original skill"

TEST_PATHS=(--agents-dir "$TEST_AGENTS_DIR" --claude-dir "$TEST_CLAUDE_DIR" --cursor-dir "$TEST_CURSOR_DIR" --antigravity-dir "$TEST_ANTIGRAVITY_DIR" --t3-dir "$TEST_T3_DIR" --bin-dir "$TEST_BIN_DIR")
installed_state() {
  (cd "$CHECK_TMP" && find upgrade-* bin \( -type f -exec sha256sum {} + \) -o \( -type l -printf '%p -> %l\n' \) | sort)
}
before=$(installed_state)
bash "$STACK_REPO/scripts/install.sh" --yes "${TEST_PATHS[@]}" >/dev/null || fail "second installation failed"
bash "$STACK_REPO/scripts/uninstall.sh" --dry-run "${TEST_PATHS[@]}" >/dev/null || fail "uninstaller dry run failed"
[[ "$(installed_state)" == "$before" ]] || fail "a second installation or a dry run changed files"

printf 'my edit\n' >> "$TEST_AGENTS_DIR/skills/route/SKILL.md"
before=$(installed_state)
for script in "install.sh --yes" "uninstall.sh"; do
  # shellcheck disable=SC2086
  if output=$(bash "$STACK_REPO"/scripts/$script "${TEST_PATHS[@]}" 2>&1); then
    fail "$script did not stop for an edited skill copy"
  fi
  grep -qF "$TEST_AGENTS_DIR/skills/route" <<< "$output" || fail "$script did not name the edited skill copy"
  [[ "$(installed_state)" == "$before" ]] || fail "$script changed files after it found an edited skill copy"
done
rm -rf -- "$TEST_AGENTS_DIR/skills/route"
bash "$STACK_REPO/scripts/install.sh" --yes "${TEST_PATHS[@]}" >/dev/null || fail "installer did not replace a deleted skill copy"

bash "$STACK_REPO/scripts/uninstall.sh" --agents-dir "$TEST_AGENTS_DIR" --claude-dir "$TEST_CLAUDE_DIR" --cursor-dir "$TEST_CURSOR_DIR" --antigravity-dir "$TEST_ANTIGRAVITY_DIR" --t3-dir "$TEST_T3_DIR" --bin-dir "$TEST_BIN_DIR" >/dev/null
[[ -f "$TEST_AGENTS_DIR/AGENTS.md" ]] || fail "uninstaller did not restore AGENTS.md"
[[ -f "$TEST_CLAUDE_DIR/CLAUDE.md" ]] || fail "uninstaller did not restore CLAUDE.md"
grep -q 'original Cursor rule' "$TEST_CURSOR_DIR/rules/brigade.mdc" || fail "uninstaller did not restore Cursor brigade.mdc"
[[ -f "$TEST_ANTIGRAVITY_DIR/AGENTS.md" ]] || fail "uninstaller did not restore Antigravity AGENTS.md"
grep -q 'original T3 Antigravity instructions' "$TEST_T3_CONFIG/AGENTS.md" || fail "uninstaller did not restore T3 Antigravity AGENTS.md"
[[ ! -e "$TEST_AGENTS_DIR/brigade" && ! -L "$TEST_AGENTS_DIR/brigade" ]] || fail "uninstaller left the Brigade repository link"
[[ -f "$TEST_AGENTS_DIR/5stack" ]] || fail "uninstaller removed restored legacy root"
[[ ! -e "$TEST_BIN_DIR/brigade" && ! -L "$TEST_BIN_DIR/brigade" ]] || fail "uninstaller left the Brigade command"
[[ -f "$TEST_BIN_DIR/5stack" ]] || fail "uninstaller did not restore legacy 5stack command"
grep -q 'original implement skill' "$TEST_AGENTS_DIR/skills/implement/SKILL.md" || fail "uninstaller did not restore the original skill"
rm -rf -- "$TEST_AGENTS_DIR/skills/implement"
[[ -L "$TEST_AGENTS_DIR/brigade-backups/v1/skills/delegate" ]] || fail "uninstaller did not keep a broken link in the backups"
[[ "$(readlink "$TEST_AGENTS_DIR/skills/code-review")" == unrelated ]] || fail "uninstaller did not restore a working relative link"
rm -- "$TEST_AGENTS_DIR/skills/code-review"
grep -q 'unrelated skill' "$TEST_AGENTS_DIR/skills/unrelated/SKILL.md" || fail "uninstaller changed an unrelated skill"
for skill in "${OWNED_SKILLS[@]}"; do
  [[ ! -e "$TEST_AGENTS_DIR/skills/$skill" && ! -L "$TEST_AGENTS_DIR/skills/$skill" ]] || fail "uninstaller left $skill"
  [[ ! -e "$TEST_CLAUDE_DIR/skills/$skill" && ! -L "$TEST_CLAUDE_DIR/skills/$skill" ]] || fail "uninstaller left Claude skill $skill"
  [[ ! -e "$TEST_ANTIGRAVITY_DIR/skills/$skill" && ! -L "$TEST_ANTIGRAVITY_DIR/skills/$skill" ]] || fail "uninstaller left Antigravity skill $skill"
done
grep -q 'original global instructions' "$TEST_AGENTS_DIR/AGENTS.md" || fail "wrong AGENTS.md restored"
grep -q 'original Claude instructions' "$TEST_CLAUDE_DIR/CLAUDE.md" || fail "wrong CLAUDE.md restored"
grep -q 'original Antigravity instructions' "$TEST_ANTIGRAVITY_DIR/AGENTS.md" || fail "wrong Antigravity AGENTS.md restored"
grep -q 'original feedback skill' "$TEST_AGENTS_DIR/skills/give-5stack-feedback" || fail "uninstaller changed restored legacy feedback backup"
grep -q 'original 5stack command' "$TEST_BIN_DIR/5stack" || fail "uninstaller restored wrong 5stack command backup"

# Antigravity's skills folder can be a link to the shared skills folder.
SHARED_DIR="$CHECK_TMP/shared"
SHARED_PATHS=(--agents-dir "$SHARED_DIR/agents" --claude-dir "$SHARED_DIR/claude" --cursor-dir "$SHARED_DIR/cursor" --antigravity-dir "$SHARED_DIR/antigravity" --t3-dir "$SHARED_DIR/t3" --bin-dir "$SHARED_DIR/bin")
mkdir -p "$SHARED_DIR/agents/skills" "$SHARED_DIR/claude/skills" "$SHARED_DIR/antigravity"
ln -s "$SHARED_DIR/agents/skills" "$SHARED_DIR/antigravity/skills"
ln -s "$STACK_REPO/skills/route" "$SHARED_DIR/agents/skills/route"
ln -s ../../agents/skills/route "$SHARED_DIR/claude/skills/route"
bash "$STACK_REPO/scripts/install.sh" --yes "${SHARED_PATHS[@]}" >/dev/null || fail "installer failed with a shared skills folder"
[[ -f "$SHARED_DIR/antigravity/skills/route/.brigade-copy" ]] || fail "Antigravity does not see the shared skill copy"
[[ "$(readlink "$SHARED_DIR/claude/skills/route")" == ../../agents/skills/route ]] || fail "installer replaced a correct Claude link"
bash "$STACK_REPO/scripts/uninstall.sh" "${SHARED_PATHS[@]}" >/dev/null || fail "uninstaller failed with a shared skills folder"
[[ -z "$(ls -A "$SHARED_DIR/agents/skills" "$SHARED_DIR/claude/skills" | grep -v ':$' | grep . || true)" ]] || fail "uninstaller left shared skills"
[[ -L "$SHARED_DIR/antigravity/skills" ]] || fail "uninstaller removed Antigravity's skills folder link"

echo "Brigade static and installer checks passed."
