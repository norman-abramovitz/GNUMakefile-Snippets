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
      mkdir -p releases/demo .final_builds
      echo "version: $v" > "releases/demo/demo-$v.yml"
      echo "latest: $v" > releases/demo/index.yml
      echo "$v" > .final_builds/index ;;
    esac ;;
esac
EOF
cat > "$FIX/bin/gh" <<'EOF'
#!/bin/sh
echo "gh $*" >> "$CALLS"
case "$1 $2" in
  "release view") grep -qx "$3" "$PUBLISHED" || { echo "release not found" >&2; exit 1; } ;;
  "release create") echo "$3" >> "$PUBLISHED" ;;
esac
EOF
chmod +x "$FIX/bin/bosh" "$FIX/bin/gh"
PUBLISHED="$FIX/published"; : > "$PUBLISHED"
export CALLS PUBLISHED
PATH="$FIX/bin:$PATH"
GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
export GIT_AUTHOR_NAME GIT_AUTHOR_EMAIL GIT_COMMITTER_NAME GIT_COMMITTER_EMAIL

# ── fixture repo ─────────────────────────────────────────────
git init -q --bare "$FIX/origin.git"
git init -q -b main "$FIX/r"
R="$FIX/r"
mkdir -p "$R/config" "$R/manifests" "$R/changelog.d"
printf 'final_name: demo\n' > "$R/config/final.yml"
# A job and its properties share the release's name and keys; the
# release entry's name is quoted.
cat > "$R/manifests/demo.yml" <<'EOF'
name: demo
instance_groups:
- name: demo
  jobs:
  - name: demo
    release: demo
    properties:
      version: keep-me
      url: https://keep.me
releases:
  - name: "demo"
    version: 4.0.1
    url: https://example.invalid/demo-4.0.1.tgz
    sha1: 0000
EOF
# toolbelt's layout: list items at column 0, aligned values.
cat > "$R/manifests/lite.yml" <<'EOF'
name: lite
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
g() { git -C "$R" "$@"; }
g add -A && g commit -qm base && g tag -a v4.0.1 -m v4.0.1
g remote add origin "$FIX/origin.git" && g push -q origin HEAD:refs/heads/main v4.0.1

frag() { printf '[Features]\n- %s\n' "$2" > "$R/changelog.d/$1.md"; g add -A; g commit -qm "$2"; }
mk() { (cd "$R" && make --no-print-directory -s "$@" SNIPPETS="$SNIP") ; }
tags() { git -C "$R" tag -l "$1"; }
body() { git -C "$R" tag -l --format='%(contents)' "$1"; }
on_origin() { git -C "$FIX/origin.git" rev-parse -q --verify "refs/tags/$1" > /dev/null; }

# A stray non-semver tag is never a base. (Focus 4)
g tag v4.0.0.rc1 HEAD

# Nothing since the last release: refuse, build nothing. (Focus 3)
rc=0; out=$(mk release rc 2>&1) || rc=$?
[ "$rc" -ne 0 ] || fail "release with nothing new must fail"
echo "$out" | grep -q 'nothing to release since v4.0.1' || fail "refusal message: $out"
grep -q create-release "$CALLS" && fail "no build when refusing"

# make -n releases nothing.
frag 0001 "Frobnicator panel"
: > "$CALLS"
mk -n release rc > /dev/null 2>&1 || true
[ ! -s "$CALLS" ] || fail "make -n ran the release: $(cat "$CALLS")"
[ -z "$(tags 'v4.1*')" ] || fail "make -n tagged"

# DRYRUN names the version and creates nothing.
out=$(mk release rc DRYRUN=yes)
echo "$out" | grep -q 'v4.1.0-rc.1' || fail "dry run version: $out"
[ -z "$(tags 'v4.1*')" ] || fail "dry run must not tag"

# First rc: minor step from the final, published as a prerelease.
mk release rc
[ "$(tags 'v4.1.0-rc.1')" = v4.1.0-rc.1 ] || fail "rc.1 tag"
on_origin v4.1.0-rc.1 || fail "rc.1 pushed"
grep -q 'gh release create v4.1.0-rc.1 .*--prerelease' "$CALLS" || fail "rc published as prerelease"
grep -q 'gh release create v4.1.0-rc.1 .*demo-4.1.0-rc.1.tgz .*demo-4.1.0-rc.1.tgz.sha256' "$CALLS" \
    || fail "rc assets: $(grep 'release create' "$CALLS")"
grep -q 'bosh create-release --version 4.1.0-rc.1 --tarball=releases/demo/demo-4.1.0-rc.1.tgz' "$CALLS" \
    || fail "rc build: $(grep create-release "$CALLS")"
grep -q '4.0.1' "$R/manifests/lite.yml" || fail "rc must not touch manifests"
body v4.1.0-rc.1 | grep -q 'Frobnicator panel' || fail "rc notes"
body v4.1.0-rc.1 \
    | grep -q 'url:     https://github.com/example/demo-boshrelease/releases/download/v4.1.0-rc.1/demo-4.1.0-rc.1.tgz' \
    || fail "deployment block"

# Re-run: tag at HEAD, local only, not published, tarball still here:
# push the tag, publish, cut nothing new. (Focus 2)
g tag -a v4.1.0-rc.2 -m half-done HEAD
echo "tarball rc.2" > "$R/releases/demo/demo-4.1.0-rc.2.tgz"
: > "$CALLS"
mk release rc
[ -z "$(tags 'v4.1.0-rc.3')" ] || fail "re-run must not cut another rc"
on_origin v4.1.0-rc.2 || fail "re-run pushes the local tag"
grep -q 'gh release create v4.1.0-rc.2' "$CALLS" || fail "re-run publishes the existing tag: $(cat "$CALLS")"
grep -q create-release "$CALLS" && fail "re-run with the tarball present must not rebuild"

# Skip marker, exact text, first line of the notes body.
frag 0002 "Second change"
SKIP_TESTFLIGHT=yes mk release rc
sha=$(git -C "$R" rev-parse HEAD)
git -C "$R" tag -l --format='%(contents:body)' v4.1.0-rc.3 | sed -n 1p \
    | grep -qxF "**Testflight was skipped for this release.** It was cut from $sha without a passing testflight run." \
    || fail "skip marker"

# rc counter past 9. (Focus 1)
frag 0003 "Third change"
for n in 4 5 6 7 8 9; do g tag -a "v4.1.0-rc.$n" -m "rc.$n"; sleep 1; done
printf 'v4.1.0-rc.9\n' >> "$PUBLISHED"
frag 0004 "Fourth change"
mk release rc
[ "$(tags 'v4.1.0-rc.10')" = v4.1.0-rc.10 ] || fail "rc.10 after rc.9: $(tags 'v4.1.0-rc*' | tr '\n' ' ')"

# A final needs a branch: detached HEAD stops before building.
g checkout -q --detach
: > "$CALLS"
rc=0; out=$(mk release final 2>&1) || rc=$?
[ "$rc" -ne 0 ] && echo "$out" | grep -q 'HEAD is detached' || fail "detached final: $out"
grep -q create-release "$CALLS" && fail "detached final must not build"
g checkout -q main

# DRYRUN final.
out=$(mk release final DRYRUN=yes)
echo "$out" | grep -q 'would release v4.1.0 (final) .*pushing to origin/main' || fail "final dry run: $out"

# Push rejected: everything local is undone, and a re-run works.
pre=$(git -C "$R" rev-parse HEAD)
printf '#!/bin/sh\nexit 1\n' > "$FIX/origin.git/hooks/pre-receive"; chmod +x "$FIX/origin.git/hooks/pre-receive"
rc=0; out=$(mk release final 2>&1) || rc=$?
[ "$rc" -ne 0 ] || fail "rejected push must fail"
echo "$out" | grep -q 'nothing was released' || fail "rollback message: $out"
[ "$(git -C "$R" rev-parse HEAD)" = "$pre" ] || fail "release commit rolled back"
[ -z "$(tags v4.1.0)" ] || fail "local final tag removed"
[ -f "$R/changelog.d/0001.md" ] || fail "fragments restored"
grep -q '4.0.1' "$R/manifests/lite.yml" || fail "manifests restored"
rm "$FIX/origin.git/hooks/pre-receive"

# Final: version from the rc line, manifests rewritten (release entry
# only), fragments swept, one release commit pushed atomically with its tag.
mk release final
[ "$(tags v4.1.0)" = v4.1.0 ] || fail "final tag"
grep -q 'gh release create v4.1.0 ' "$CALLS" || fail "final published"
grep 'gh release create v4.1.0 ' "$CALLS" | grep -q -- --prerelease && fail "final is not a prerelease"
L="$R/manifests/lite.yml"; D="$R/manifests/demo.yml"
grep -qx '  version: 4.1.0' "$L" || fail "lite version: $(cat "$L")"
grep -qx '  url:     https://github.com/example/demo-boshrelease/releases/download/v4.1.0/demo-4.1.0.tgz' "$L" || fail "lite url"
grep -q '^  sha1:    [0-9a-f]\{40\}$' "$L" || fail "lite sha1"
grep -qx '    version: 4.1.0' "$D" || fail "quoted-name entry rewritten: $(cat "$D")"
grep -qx '      version: keep-me' "$D" || fail "job property version untouched"
grep -qx '      url: https://keep.me' "$D" || fail "job property url untouched"
[ "$(git -C "$R" log -1 --format=%s)" = "release v4.1.0" ] || fail "release commit"
files=$(git -C "$R" show --name-only --format= HEAD | sort | tr '\n' ' ')
[ "$files" = ".final_builds/index changelog.d/0001.md changelog.d/0002.md changelog.d/0003.md changelog.d/0004.md manifests/demo.yml manifests/lite.yml releases/demo/demo-4.1.0.yml releases/demo/index.yml " ] \
    || fail "release commit files: $files"
on_origin v4.1.0 || fail "final tag pushed"
[ "$(git -C "$FIX/origin.git" rev-parse main)" = "$(git -C "$R" rev-parse HEAD)" ] || fail "release commit pushed"

# A rebuilt tarball that differs from the recorded sha1 is not published.
g commit -q --allow-empty -m "Bumped spruce to v1.35.29"
g tag v9.0.0.1 HEAD   # a later stray tag is still not a base (Focus 4)
printf 'Release v4.2.0-rc.1\n\n  sha1:    deadbeef\n' | g tag -a v4.2.0-rc.1 -F - HEAD
rc=0; out=$(mk release rc 2>&1) || rc=$?
[ "$rc" -ne 0 ] && echo "$out" | grep -q 'records deadbeef' || fail "sha1 mismatch must stop: $out"
grep -q 'gh release create v4.2.0-rc.1' "$CALLS" && fail "mismatched tarball published"
g tag -d v4.2.0-rc.1 > /dev/null; git -C "$FIX/origin.git" tag -d v4.2.0-rc.1 > /dev/null
rm -f "$R/releases/demo/demo-4.2.0-rc.1.tgz"

# Only bot commits since the final: they make the notes on their own.
mk release rc
[ "$(tags 'v4.2.0-rc.1')" = v4.2.0-rc.1 ] || fail "rc after final: $(tags 'v4.2*')"
body v4.2.0-rc.1 | grep -q '^| spruce | .* | v1.35.29 |' || fail "bot bumps in notes"

# TAG_PREFIX=v- picks its own family as the base.
g tag -a v-7.0.0 -m v-7.0.0 HEAD~1
g commit -q --allow-empty -m "Bumped graft to v1.49.1"
out=$(mk release rc DRYRUN=yes TAG_PREFIX=v-)
echo "$out" | grep -q 'would release v-7.1.0-rc.1' || fail "v- prefix base: $out"

# No release tag of the prefix: refuse, never release an unprefixed 0.1.0-rc.1.
rc=0; out=$(mk release rc DRYRUN=yes TAG_PREFIX=r 2>&1) || rc=$?
[ "$rc" -ne 0 ] && echo "$out" | grep -q "bump produced '0.1.0-rc.1'" || fail "no base must stop: $out"

# Dependency updates are a table: one row per artifact version, newest
# bump wins, no old version known before the first release.
g commit -q --allow-empty -m "Bumped graft to v1.50.0"
g commit -q --allow-empty -m "Bumped libpcap to v1.11.1 for netsniff-ng"
g commit -q --allow-empty -m "Bumped postgresql to v18.6 and v16.15"
g commit -q --allow-empty -m "Bumped postgresql to v18.7 and v16.16"
out=$(mk release rc DRYRUN=yes TAG_PREFIX=v-)
deps=$(echo "$out" | grep '^|' || true)
want='| Artifact | Old version | New version | Notes |
|----------|-------------|-------------|-------|
| spruce | — | v1.35.29 |  |
| graft | — | v1.50.0 |  |
| libpcap | — | v1.11.1 | for netsniff-ng |
| postgresql | — | v16.16 |  |
| postgresql | — | v18.7 |  |'
[ "$deps" = "$want" ] || fail "dependency table: $deps"
echo "$out" | grep -qx -- '- Dependency updates:' || fail "dependency list item: $out"

# After a release: the old version is the last bump before it, or the
# subject's own "from"; versions pair by major.
g tag -a v-7.1.0 -m v-7.1.0 HEAD
g commit -q --allow-empty -m "Bumped graft to v1.51.0"
g commit -q --allow-empty -m "Bumped redis from v7.2.7 to v7.2.17"
g commit -q --allow-empty -m "Bumped postgresql to v18.8 and v16.17"
g commit -q --allow-empty -m "Bumped nmap to v7.99"
g commit -q --allow-empty -m "Bumped nmap to v7.993"
out=$(mk release rc DRYRUN=yes TAG_PREFIX=v-)
deps=$(echo "$out" | grep '^|' | tail -n +3 || true)
want='| graft | v1.50.0 | v1.51.0 |  |
| redis | v7.2.7 | v7.2.17 |  |
| postgresql | v16.16 | v16.17 |  |
| postgresql | v18.7 | v18.8 |  |
| nmap | — | v7.993 |  |'
[ "$deps" = "$want" ] || fail "old versions: $deps"

# Old versions from earlier release notes: a table row, or the old
# "Dependency updates:" line.
printf '%s\n' 'Release v-7.2.0' '' '- Dependency updates: Bumped screen to v5.0.3.' '' \
    '| Artifact | Old version | New version | Notes |' '|---|---|---|---|' \
    '| valkey | v9.1.0 | v9.2.1 |  |' '| libpcap | v1.10.5 | v1.11.1 | for netsniff-ng |' \
    | g tag -a v-7.2.0 -F - HEAD
g commit -q --allow-empty -m "Bumped screen to v5.0.4"
g commit -q --allow-empty -m "Bumped valkey to v9.3.0"
g commit -q --allow-empty -m "Bumped libpcap to v1.11.2 for netsniff-ng"
out=$(mk release rc DRYRUN=yes TAG_PREFIX=v-)
deps=$(echo "$out" | grep '^|' | tail -n +3 || true)
want='| screen | v5.0.3 | v5.0.4 |  |
| valkey | v9.2.1 | v9.3.0 |  |
| libpcap | v1.11.1 | v1.11.2 | for netsniff-ng |'
[ "$deps" = "$want" ] || fail "old versions from release notes: $deps"
exit 0
