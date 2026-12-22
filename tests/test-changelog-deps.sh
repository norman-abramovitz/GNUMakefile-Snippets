#!/bin/sh
# test-changelog-deps.sh — the dependency table and the fragment it goes in.
set -eu
. "$(dirname "$0")/helpers.sh"
mkdir "$FIX/work" && cd "$FIX/work"
git init -q .
git config user.email test@test && git config user.name test
c() { git commit -q --allow-empty "$@"; }
head='| Artifact | Old version | New version | Notes |
|----------|-------------|-------------|-------|'
want() {   # <what>, expected rows on stdin
    { echo "$head"; cat; } > "$FIX/want"
    sh "$SNIP/changelog-deps.sh" > "$FIX/got"
    cmp -s "$FIX/got" "$FIX/want" || { diff -u "$FIX/want" "$FIX/got"; fail "$1"; }
}

# no bumps: empty output, success
c -m init; git tag -a v1.0.0 -m x
[ -z "$(sh "$SNIP/changelog-deps.sh")" ] || fail "no bumps should print nothing"

# PR numbers and group names do not split a dependency's row
c -m 'chore(deps): bump g from 1.44.0 to 1.45.0 (#71)'
c -m 'chore(deps): bump g from 1.45.0 to 1.46.0 in the libs group'
c -m 'chore(deps): bump g from 1.46.0 to 1.47.0 in the libs group across 1 directory (#74)'
want "one row per dependency" <<'W'
| g | 1.44.0 | 1.47.0 | in the libs group (#71, #74) |
W

# other trailing text still does: it says which copy was bumped
c -m 'chore(deps): bump libpcap from 1.10.5 to 1.11.1 for netsniff-ng (#75)'
c -m 'chore(deps): bump libpcap from 1.10.4 to 1.11.1 for tcpdump'
want "different notes keep their rows" <<'W'
| g | 1.44.0 | 1.47.0 | in the libs group (#71, #74) |
| libpcap | 1.10.5 | 1.11.1 | for netsniff-ng (#75) |
| libpcap | 1.10.4 | 1.11.1 | for tcpdump |
W

# a prerelease does not end the window; both final tag forms start one
git tag -a v1.1.0-dev.1 -m x
c -m 'chore(deps): bump h from 1.0.0 to 1.1.0'
want "bumps before a prerelease tag" <<'W'
| g | 1.44.0 | 1.47.0 | in the libs group (#71, #74) |
| libpcap | 1.10.5 | 1.11.1 | for netsniff-ng (#75) |
| libpcap | 1.10.4 | 1.11.1 | for tcpdump |
| h | 1.0.0 | 1.1.0 |  |
W
git tag -a v-1.1.0 -m x
git tag -a v-1.2.0-rc.1 -m x
[ -z "$(sh "$SNIP/changelog-deps.sh")" ] || fail "v-X.Y.Z should start the window"

# a grouped update lists its members in the body; each gets a row
c -m 'chore(deps): bump the actions group across 1 directory with 3 updates (#80)' -m 'Bumps the actions group with 3 updates in the / directory.' -m 'Updates `actions/checkout` from 6.0.1 to 7.0.1
- [Release notes](https://example.com)' -m 'Updates `org.foo:bar` from 1.0 to 1.1' -m 'Updates `h` from 1.1.0 to 1.2.0'
c -m 'chore(deps): bump actions/checkout from 7.0.1 to 7.1.0'
want "grouped update" <<'W'
| actions/checkout | 6.0.1 | 7.1.0 | in the actions group (#80) |
| org.foo:bar | 1.0 | 1.1 | in the actions group (#80) |
| h | 1.1.0 | 1.2.0 | in the actions group (#80) |
W

# a body without the list keeps the subject's row
git tag -a v1.3.0 -m x
c -m 'chore(deps): bump the actions group with 2 updates'
want "group without a list" <<'W'
| the actions group with 2 updates | — | — |  |
W

# an old version still comes from earlier notes, with or without a PR number
git tag -a v1.4.0 -m 'Release v1.4.0

| Artifact | Old version | New version | Notes |
|----------|-------------|-------------|-------|
| k | 1.0 | 2.0 | in the libs group (#90) |'
c -m 'chore(deps): bump k to 3.0 (#91)'
want "old version from earlier notes" <<'W'
| k | 2.0 | 3.0 | (#91) |
W

# make changelog-deps: a second run must not add a second fragment
echo "include $SNIP/changelog.mk" > Makefile
make -s changelog-deps > "$FIX/out" 2>&1 || { cat "$FIX/out"; fail "first run"; }
f=changelog.d/0001-dependency-updates.md
echo '- hand edit' >> "$f"; cp "$f" "$FIX/before"
c -m 'chore(deps): bump late from 1.0 to 1.1'
rc=0; make -s changelog-deps > "$FIX/out" 2>&1 || rc=$?
[ "$rc" -ne 0 ] || fail "second run should fail"
[ "$(ls changelog.d | wc -l | tr -d ' ')" = 1 ] || fail "second fragment written"
cmp -s "$f" "$FIX/before" || fail "hand edit lost"
grep -q "$f" "$FIX/out" || fail "error should name the fragment"
grep -q '^| late | 1.0 | 1.1 |' "$FIX/out" || fail "error should show the current table"

echo ok
