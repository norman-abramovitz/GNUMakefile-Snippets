#!/bin/sh
# test-merge.sh — three-way merge: clean, conflicting, fallback, DRYRUN.
set -eu
. "$(dirname "$0")/helpers.sh"
. "$SNIP/snippets-lib.sh"
make_upstream
export SNIPPETS_REMOTE="$FIX/upstream"
F="$FIX/consumer/mk/snippets/demo.mk"
merge() { sh "$SNIP/snippets-merge.sh" "$@"; }

# stale, no local edits: fast-forwards to v-0.2.0, manifest advances
make_consumer
merge -m "$M" > "$FIX/out" || fail "clean merge exit"
grep -q 'demo.mk: merged to v-0.2.0' "$FIX/out" || fail "merge message"
git -C "$FIX/upstream" show v-0.2.0:snippets/demo.mk > "$FIX/expect"
cmp -s "$F" "$FIX/expect" || fail "content after clean merge"
row=$(sl_entry "$M" demo.mk)
[ "$(printf '%s' "$row" | cut -f4)" = "v-0.2.0" ] || fail "manifest tag not advanced"
[ "$(printf '%s' "$row" | cut -f2)" = "$(sl_sha256 "$F")" ] || fail "manifest sha not advanced"
sh "$SNIP/snippets-status.sh" -m "$M" > /dev/null || fail "not current after merge"

# diverged, non-overlapping: both sides' changes land, exit 0
make_consumer
edit_local "$F"
merge -m "$M" > "$FIX/out" || fail "diverged merge exit"
grep -q '^line1 demo v2$' "$F" || fail "upstream change missing"
grep -q '^line7 LOCAL$'  "$F" || fail "local change lost"

# same-line edits: conflict markers, exit 1, manifest still advances
make_consumer
sed 's/^line1 demo$/line1 CONFLICT/' "$F" > "$F.t" && mv "$F.t" "$F"
rc=0; merge -m "$M" > "$FIX/out" || rc=$?
[ "$rc" -eq 1 ] || fail "conflict exit $rc"
grep -q '<<<<<<<' "$F" || fail "no conflict markers"
grep -q 'conflict' "$FIX/out" || fail "conflict not reported"
[ "$(printf '%s' "$(sl_entry "$M" demo.mk)" | cut -f4)" = "v-0.2.0" ] \
    || fail "manifest should advance on conflicted merge"

# as-vendored checksum broken: named fallback, two-way diff, file untouched
make_consumer
rev=$(git -C "$FIX/upstream" rev-parse v-0.1.0)
zeros=$(printf '%064d' 0)
sl_update_entry "$M" demo.mk "$zeros" "$rev" v-0.1.0 2026-08-02
cp "$F" "$FIX/before"
rc=0; merge -m "$M" > "$FIX/out" 2> "$FIX/err" || rc=$?
[ "$rc" -eq 1 ] || fail "fallback exit $rc"
grep -q 'FALLBACK' "$FIX/err" || fail "fallback not named"
cmp -s "$F" "$FIX/before" || fail "fallback touched the file"

# DRYRUN previews, changes nothing
make_consumer
cp "$F" "$FIX/before"
# Subshell-scoped: /bin/sh on macOS (bash in POSIX mode) leaks a var
# prefix assigned on a shell FUNCTION call into the rest of the script,
# unlike a real dash - a bare `DRYRUN=yes merge ...` would leave DRYRUN
# set for every later test in this file.
(DRYRUN=yes merge -m "$M") > "$FIX/out" || fail "dryrun exit"
grep -q 'DRYRUN' "$FIX/out" || fail "no dryrun preview"
cmp -s "$F" "$FIX/before" || fail "dryrun touched the file"
[ "$(printf '%s' "$(sl_entry "$M" demo.mk)" | cut -f4)" = "v-0.1.0" ] \
    || fail "dryrun touched the manifest"

# target file is git-tracked with uncommitted local edits: merge warns
# (stderr) that pre-merge content won't be recoverable from history, but
# still completes the merge - warning only, never a block.
make_consumer
(cd "$FIX/consumer" && $GIT init -q . && $GIT add -A && $GIT commit -qm vendor)
edit_local "$F"
merge -m "$M" > "$FIX/out" 2> "$FIX/err" || true
grep -q 'uncommitted changes in git' "$FIX/err" || fail "no dirty-git warning: $(cat "$FIX/err")"
grep -q 'demo.mk: merged' "$FIX/out" || fail "dirty-git merge should still succeed: $(cat "$FIX/out")"
rm -rf "$FIX/consumer/.git"

# non-git consumer: identical edit, no repo present - no warning at all
make_consumer
edit_local "$F"
merge -m "$M" > "$FIX/out" 2> "$FIX/err" || true
grep -q 'uncommitted changes in git' "$FIX/err" && fail "warned for non-git consumer"

# upstream adds a file after the pin: merge vendors it and records it in
# the manifest; a file that existed upstream at the pin but was never
# vendored was left out on purpose and stays out
rm -rf "$FIX/upstream" "$FIX/consumer"
git init -q "$FIX/upstream"; U="$FIX/upstream/snippets"; mkdir -p "$U"
printf 'line1 demo\n' > "$U/demo.mk"; printf 'skip\n' > "$U/skipped.mk"
upstream_manifest() {
    (cd "$U" && for f in *.mk; do printf '%s  %s\n' "$(sl_sha256 "$f")" "$f"; done) > "$FIX/m"
    mv "$FIX/m" "$U/snippets.sha256"
}
upstream_manifest
(cd "$FIX/upstream" && git add -A && $GIT commit -qm one && git tag v-0.1.0)
printf 'new\n' > "$U/new.mk"; upstream_manifest
(cd "$FIX/upstream" && git add -A && $GIT commit -qm two && git tag v-0.2.0)
make_consumer
N="$FIX/consumer/mk/snippets/new.mk"
(DRYRUN=yes merge -m "$M") > "$FIX/out" || fail "new-file dryrun exit: $(cat "$FIX/out")"
grep -q 'DRYRUN: would add new.mk' "$FIX/out" || fail "dryrun did not preview the new file"
[ ! -e "$N" ] || fail "dryrun added the new file"
merge -m "$M" > "$FIX/out" || fail "new-file merge exit: $(cat "$FIX/out")"
grep -q 'new.mk: added from v-0.2.0' "$FIX/out" || fail "new file not reported: $(cat "$FIX/out")"
cmp -s "$N" "$U/new.mk" || fail "new file content"
[ "$(printf '%s' "$(sl_entry "$M" new.mk)" | cut -f4)" = v-0.2.0 ] || fail "new file not in manifest"
[ ! -e "$FIX/consumer/mk/snippets/skipped.mk" ] || fail "an unvendored older file was added"
merge -m "$M" > "$FIX/out" || fail "second merge exit"
grep -q 'added' "$FIX/out" && fail "second merge added again"

echo ok
