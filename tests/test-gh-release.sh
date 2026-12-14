#!/bin/sh
# test-gh-release.sh — the GitHub release verbs live in gh-release.mk;
# go-release.mk pulls them in from beside itself.
set -eu
. "$(dirname "$0")/helpers.sh"

# A repo with one release tag. gh-release.mk alone, no Go fan-out.
git init -q "$FIX/r"
(cd "$FIX/r" && $GIT commit -q --allow-empty -m one && $GIT tag -a v1.2.3 -m r)
cat > "$FIX/r/Makefile" <<'EOF'
include $(SNIPPETS)/version.mk
include $(SNIPPETS)/gh-release.mk
EOF
mk() { (cd "$FIX/r" && make --no-print-directory -s "$@" SNIPPETS="$SNIP"); }

out=$(mk tag TAG=v1.3.0-rc.1 DRYRUN=yes)
echo "$out" | grep -q 'DRYRUN: git tag -a v1.3.0-rc.1 ' \
    || fail "tag dry run: $out"
echo "$out" | grep -q 'DRYRUN: git push origin refs/tags/v1.3.0-rc.1' \
    || fail "tag push dry run: $out"

mk publish TAG=v1.3.0-rc.1 DRYRUN=yes | grep -q -- '--prerelease' \
    || fail "an rc tag must publish as a prerelease"
mk publish TAG=v1.3.0 DRYRUN=yes | grep -q -- '--prerelease' \
    && fail "a final tag must not publish as a prerelease"

# No release tag yet: version.mk falls back to 0.0.0-unknown, and tag
# must refuse it rather than push v0.0.0-unknown.
git init -q "$FIX/new"
(cd "$FIX/new" && $GIT commit -q --allow-empty -m one)
cp "$FIX/r/Makefile" "$FIX/new/Makefile"
rc=0; out=$( (cd "$FIX/new" && make --no-print-directory -s tag DRYRUN=yes SNIPPETS="$SNIP") 2>&1) || rc=$?
[ "$rc" -ne 0 ] || fail "tag with no version must fail: $out"
echo "$out" | grep -q 'no release version' || fail "no-version message: $out"
echo "$out" | grep -q 'DRYRUN: git' && fail "no-version tag still ran git: $out"

# go-release.mk vendored without its sibling refuses with a clear message.
mkdir -p "$FIX/lone"
cp "$SNIP/version.mk" "$SNIP/go-release.mk" "$FIX/lone/"
printf 'include version.mk\ninclude go-release.mk\nt:\n\t@:\n' > "$FIX/lone/Makefile"
rc=0; out=$( (cd "$FIX/lone" && make --no-print-directory t) 2>&1) || rc=$?
[ "$rc" -ne 0 ] || fail "go-release.mk without gh-release.mk must fail"
echo "$out" | grep -q 'vendor both' || fail "missing-sibling message: $out"

# With the sibling present, go-release.mk still offers the verbs.
printf 'include $(SNIPPETS)/version.mk\ninclude $(SNIPPETS)/go-release.mk\n' \
    > "$FIX/r/Makefile"
mk -n tag TAG=v9.9.9 > /dev/null || fail "go-release.mk lost the tag verb"

# Included first, it must not make `tag` (which pushes) the default goal.
mkdir -p "$FIX/first"
printf 'include $(SNIPPETS)/gh-release.mk\nall:\n\t@echo default-ok\n' > "$FIX/first/Makefile"
out=$(cd "$FIX/first" && make --no-print-directory -s SNIPPETS="$SNIP" 2>&1) || true
[ "$out" = default-ok ] || fail "default goal after including gh-release.mk first: $out"
exit 0
