#!/bin/sh
# test-bosh-release.sh — make release rc|final on a BOSH-release-shaped
# repo, with bosh and gh stubbed on PATH and a bare repo as origin.
set -eu
. "$(dirname "$0")/helpers.sh"

# ── stubs ────────────────────────────────────────────────────
mkdir -p "$FIX/bin"
CALLS="$FIX/calls"; : > "$CALLS"
cat > "$FIX/bin/bosh" <<'EOF'
#!/bin/sh
echo "bosh $*" >> "$CALLS"
case "$*" in
  "int config/final.yml --path /final_name") echo demo ;;
  *create-release*)
    for a in "$@"; do case "$a" in --tarball=*) t=${a#--tarball=};; esac; done
    mkdir -p "$(dirname "$t")"; echo "tarball $*" > "$t"
    case "$*" in *--final*)
      v=; prev=; for a in "$@"; do [ "$prev" = --version ] && v=$a; prev=$a; done
      mkdir -p releases/demo .final_builds; echo "version: $v" > "releases/demo/demo-$v.yml"
      echo "$v" > .final_builds/index ;;
    esac ;;
esac
EOF
cat > "$FIX/bin/gh" <<'EOF'
#!/bin/sh
echo "gh $*" >> "$CALLS"
case "$1 $2" in
  "release view") grep -qx "$3" "$PUBLISHED" ;;
  "release create") echo "$3" >> "$PUBLISHED" ;;
esac
EOF
chmod +x "$FIX/bin/bosh" "$FIX/bin/gh"
PUBLISHED="$FIX/published"; : > "$PUBLISHED"
export CALLS PUBLISHED
PATH="$FIX/bin:$PATH"

# ── fixture repo ─────────────────────────────────────────────
git init -q --bare "$FIX/origin.git"
git init -q -b main "$FIX/r"
GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
export GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL
R="$FIX/r"
mkdir -p "$R/config" "$R/manifests" "$R/changelog.d"
printf 'final_name: demo\n' > "$R/config/final.yml"
cat > "$R/manifests/demo.yml" <<'EOF'
name: demo
releases:
- name:    demo
  version: 4.0.1
  url:     https://example.invalid/demo-4.0.1.tgz
  sha1:    0000
EOF
cat > "$R/Makefile" <<'EOF'
GITHUB_OWNER := example
GITHUB_REPO  := demo-boshrelease
include $(SNIPPETS)/version.mk
include $(SNIPPETS)/bump.mk
include $(SNIPPETS)/changelog.mk
include $(SNIPPETS)/bosh-release.mk
EOF
printf 'releases/**/*.tgz\ndev_releases\n' > "$R/.gitignore"
g() { git -C "$R" -c user.email=t@t -c user.name=t "$@"; }
g add -A && g commit -qm base && g tag -a v4.0.1 -m v4.0.1
g remote add origin "$FIX/origin.git" && g push -q origin HEAD:refs/heads/main v4.0.1

frag() { printf '[Features]\n- %s\n' "$2" > "$R/changelog.d/$1.md"; g add -A; g commit -qm "$2"; }
mk() { (cd "$R" && make --no-print-directory -s "$@" SNIPPETS="$SNIP") ; }
tags() { git -C "$R" tag -l "$1"; }

# A stray non-semver tag on an older commit is never a base. (Focus 4)
g tag v4.0.0.rc1 HEAD

# Nothing since the last release: refuse, build nothing. (Focus 3)
rc=0; out=$(mk release rc 2>&1) || rc=$?
[ "$rc" -ne 0 ] || fail "release with nothing new must fail"
echo "$out" | grep -q 'nothing to release since v4.0.1' || fail "refusal message: $out"
grep -q create-release "$CALLS" && fail "no build when refusing"

# DRYRUN names the version and creates nothing.
frag 0001 "Frobnicator panel"
out=$(mk release rc DRYRUN=yes)
echo "$out" | grep -q 'v4.1.0-rc.1' || fail "dry run version: $out"
[ -z "$(tags 'v4.1*')" ] || fail "dry run must not tag"

# First rc: minor step from the final, published as a prerelease.
mk release rc
[ "$(tags 'v4.1.0-rc.1')" = v4.1.0-rc.1 ] || fail "rc.1 tag"
grep -q 'gh release create v4.1.0-rc.1 .*--prerelease' "$CALLS" || fail "rc published as prerelease"
grep -q 'bosh create-release --version 4.1.0-rc.1 --tarball=releases/demo/demo-4.1.0-rc.1.tgz' "$CALLS" \
    || fail "rc build: $(grep create-release "$CALLS")"
grep -q 'version: 4.0.1' "$R/manifests/demo.yml" || fail "rc must not touch manifests"
git -C "$R" tag -l --format='%(contents)' v4.1.0-rc.1 | grep -q 'Frobnicator panel' || fail "rc notes"
git -C "$R" tag -l --format='%(contents)' v4.1.0-rc.1 \
    | grep -q 'url:     https://github.com/example/demo-boshrelease/releases/download/v4.1.0-rc.1/demo-4.1.0-rc.1.tgz' \
    || fail "deployment block"

# Re-run with the tag at HEAD but no GitHub release: publish only. (Focus 2)
g tag -a v4.1.0-rc.2 -m half-done HEAD 2>/dev/null || true
: > "$CALLS"
mk release rc
[ -z "$(tags 'v4.1.0-rc.3')" ] || fail "re-run must not cut another rc"
grep -q "gh release create v4.1.0-rc.2" "$CALLS" || fail "re-run publishes the existing tag: $(cat "$CALLS")"
grep -q 'create-release --final' "$CALLS" && fail "re-run must not finalize"

# Skip marker, exact text, first line of the notes body.
frag 0002 "Second change"
SKIP_TESTFLIGHT=yes mk release rc
sha=$(git -C "$R" rev-parse HEAD)
git -C "$R" tag -l --format='%(contents:body)' v4.1.0-rc.3 | sed -n 1p \
    | grep -qxF "**Testflight was skipped for this release.** It was cut from $sha without a passing testflight run." \
    || fail "skip marker: $(git -C "$R" tag -l --format='%(contents:body)' v4.1.0-rc.3 | sed -n 1p)"

# rc counter past 9. (Focus 1)
frag 0003 "Third change"
for n in 4 5 6 7 8 9; do g tag -a "v4.1.0-rc.$n" -m "rc.$n"; sleep 1; done
printf 'v4.1.0-rc.9\n' >> "$PUBLISHED"
frag 0004 "Fourth change"
mk release rc
[ "$(tags 'v4.1.0-rc.10')" = v4.1.0-rc.10 ] || fail "rc.10 after rc.9: $(tags 'v4.1.0-rc*' | tr '\n' ' ')"

# Final: version from the rc line, manifests rewritten, fragments swept,
# one release commit pushed with the tag.
mk release final
[ "$(tags v4.1.0)" = v4.1.0 ] || fail "final tag"
grep -q 'gh release create v4.1.0 ' "$CALLS" || fail "final published"
grep 'gh release create v4.1.0 ' "$CALLS" | grep -q -- --prerelease && fail "final is not a prerelease"
grep -q '^  version: 4.1.0$' "$R/manifests/demo.yml" || fail "manifest version: $(cat "$R/manifests/demo.yml")"
grep -q 'url:     https://github.com/example/demo-boshrelease/releases/download/v4.1.0/demo-4.1.0.tgz' "$R/manifests/demo.yml" || fail "manifest url"
grep -q '^  sha1:    [0-9a-f]\{40\}$' "$R/manifests/demo.yml" || fail "manifest sha1"
[ -z "$(find "$R/changelog.d" -name '*.md' 2>/dev/null)" ] || fail "fragments swept"
[ "$(git -C "$R" log -1 --format=%s)" = "release v4.1.0" ] || fail "release commit"
git -C "$R" show --stat HEAD | grep -q 'releases/demo/demo-4.1.0.yml' || fail "final release yml committed"
git -C "$FIX/origin.git" rev-parse -q --verify refs/tags/v4.1.0 > /dev/null || fail "final tag pushed"
[ "$(git -C "$FIX/origin.git" rev-parse main)" = "$(git -C "$R" rev-parse HEAD)" ] || fail "release commit pushed"

# Only bot commits since the final: they make the notes on their own.
g commit -q --allow-empty -m "Bumped spruce to v1.35.29"
mk release rc
git -C "$R" tag -l --format='%(contents)' v4.2.0-rc.1 | grep -q 'Bumped spruce to v1.35.29' || fail "bot bumps in notes"
exit 0
