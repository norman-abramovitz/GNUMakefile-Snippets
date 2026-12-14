#!/bin/sh
# test-pinned-fetch.sh — pinned-fetch.sh installs a release binary only
# when the archive matches both the pin and the published checksums.
set -eu
. "$(dirname "$0")/helpers.sh"
. "$SNIP/snippets-lib.sh"

# Fixture release: tool_1.0_linux.tar.gz holding `tool`, plus a checksums
# file in the usual "<sha256>  <name>" form with an unrelated line first.
mkdir -p "$FIX/build" "$FIX/rel"
printf '#!/bin/sh\necho tool 1.0\n' > "$FIX/build/tool"
chmod +x "$FIX/build/tool"
tar -czf "$FIX/rel/tool_1.0_linux.tar.gz" -C "$FIX/build" tool
pin=$(sl_sha256 "$FIX/rel/tool_1.0_linux.tar.gz")
binsha=$(sl_sha256 "$FIX/build/tool")
printf '%s  other.tar.gz\n%s  tool_1.0_linux.tar.gz\n' \
    0000000000000000000000000000000000000000000000000000000000000000 "$pin" \
    > "$FIX/rel/tool_1.0_checksums.txt"

cache="$FIX/cache" dest="$FIX/bin"
pf() { sh "$SNIP/pinned-fetch.sh" -u "file://$FIX/rel" -a tool_1.0_linux.tar.gz \
    -s tool_1.0_checksums.txt -b tool -d "$dest" -c "$cache" "$@"; }

# Good pin: binary installed, its sha256 reported.
out=$(pf -p "$pin") || fail "good pin failed: $out"
[ -x "$dest/tool" ] || fail "binary not installed"
echo "$out" | grep -q "tool binary sha256 $binsha" || fail "report: $out"

# A cached archive that matches the pin needs no network.
mv "$FIX/rel" "$FIX/rel.away"
pf -p "$pin" > /dev/null || fail "cache hit must work offline"
mv "$FIX/rel.away" "$FIX/rel"

# An edited binary is replaced from the pinned archive on the next run.
echo tampered > "$dest/tool"
pf -p "$pin" > /dev/null
[ "$(sl_sha256 "$dest/tool")" = "$binsha" ] || fail "edited binary not replaced"

# An edited cache entry is fetched again.
echo junk > "$cache/tool_1.0_linux.tar.gz"
pf -p "$pin" > /dev/null || fail "edited cache entry not refetched"
[ "$(sl_sha256 "$cache/tool_1.0_linux.tar.gz")" = "$pin" ] || fail "cache not repaired"

# Pin differs from the published sum: refuse, drop the download, install nothing.
rm -rf "$dest" "$cache"
bad=1111111111111111111111111111111111111111111111111111111111111111
rc=0; out=$(pf -p "$bad" 2>&1) || rc=$?
[ "$rc" -eq 1 ] || fail "wrong pin must exit 1, got $rc: $out"
echo "$out" | grep -q 'checksum mismatch' || fail "wrong pin message: $out"
[ ! -e "$cache/tool_1.0_linux.tar.gz" ] || fail "mismatched download kept"
[ ! -e "$dest/tool" ] || fail "binary installed despite a wrong pin"

# Published sum differs from the archive (pin matches it): refuse too.
cp "$FIX/rel/tool_1.0_checksums.txt" "$FIX/sums.good"
printf '%s  tool_1.0_linux.tar.gz\n' "$bad" > "$FIX/rel/tool_1.0_checksums.txt"
rc=0; out=$(pf -p "$pin" 2>&1) || rc=$?
[ "$rc" -eq 1 ] || fail "wrong published sum must exit 1, got $rc: $out"
cp "$FIX/sums.good" "$FIX/rel/tool_1.0_checksums.txt"

# The archive missing from the checksums file: refuse.
printf '%s  other.tar.gz\n' "$pin" > "$FIX/rel/tool_1.0_checksums.txt"
rc=0; out=$(pf -p "$pin" 2>&1) || rc=$?
[ "$rc" -eq 1 ] || fail "unlisted archive must exit 1, got $rc: $out"

# Binary-mode lines ("<sha256> *<name>") are read as well.
printf '%s *tool_1.0_linux.tar.gz\n' "$pin" > "$FIX/rel/tool_1.0_checksums.txt"
pf -p "$pin" > /dev/null || fail "binary-mode checksums line not read"
cp "$FIX/sums.good" "$FIX/rel/tool_1.0_checksums.txt"

# No pin (a platform the consumer has no pin for): usage error, exit 2.
rc=0; out=$(pf -p '' 2>&1) || rc=$?
[ "$rc" -eq 2 ] || fail "empty pin must exit 2, got $rc: $out"
echo "$out" | grep -q 'no pin' || fail "empty pin message: $out"

# Through make: PINNED_FETCH runs the script beside the snippet, and the
# cache defaults to .cache/pinned-fetch under the including directory.
mkdir -p "$FIX/m"
cat > "$FIX/m/Makefile" <<EOF
include \$(SNIPPETS)/pinned-fetch.mk
tool:
	@\$(PINNED_FETCH) -u file://$FIX/rel -a tool_1.0_linux.tar.gz \\
		-s tool_1.0_checksums.txt -p $pin -b tool -d bin
EOF
(cd "$FIX/m" && make --no-print-directory -s tool SNIPPETS="$SNIP") > /dev/null \
    || fail "make target failed"
[ -x "$FIX/m/bin/tool" ] || fail "make: binary not installed"
[ -f "$FIX/m/.cache/pinned-fetch/tool_1.0_linux.tar.gz" ] || fail "make: default cache"
exit 0
