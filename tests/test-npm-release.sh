#!/bin/sh
# test-npm-release.sh — npm-release.mk packs with npm or Bun, writes a
# checksum beside the package, and hands both to publish. Stand-in npm and
# bun commands keep it toolchain-free.
set -eu
. "$(dirname "$0")/helpers.sh"

mkdir -p "$FIX/bin" "$FIX/r/pkg"
# Each stand-in writes the package where the real one would, and says who ran.
cat > "$FIX/bin/npm" <<'EOS'
#!/bin/sh
[ "$1 $2" = "pack --pack-destination" ] || { echo "npm got: $*" >&2; exit 1; }
[ -f package.json ] || { echo "npm ran in the wrong directory" >&2; exit 1; }
echo npm > "$3/demo-1.2.3-dev.1.tgz"
EOS
cat > "$FIX/bin/bun" <<'EOS'
#!/bin/sh
[ "$1 $2 $3" = "pm pack --destination" ] || { echo "bun got: $*" >&2; exit 1; }
[ -f package.json ] || { echo "bun ran in the wrong directory" >&2; exit 1; }
echo bun > "$4/demo-1.2.3-dev.1.tgz"
EOS
chmod +x "$FIX/bin/npm" "$FIX/bin/bun"

git init -q "$FIX/r"
echo '{"name":"demo","version":"1.2.3-dev.1"}' > "$FIX/r/pkg/package.json"
cat > "$FIX/r/Makefile" <<'EOS'
VERSION_CMD := echo 1.2.3-dev.1
PACKAGE_DIR := pkg
include $(SNIPPETS)/version.mk
include $(SNIPPETS)/npm-release.mk
EOS
(cd "$FIX/r" && git add -A && $GIT commit -qm one && $GIT tag -a v1.2.3-dev.1 -m r)
mk() { (cd "$FIX/r" && PATH="$FIX/bin:$PATH" make --no-print-directory -s "$@" SNIPPETS="$SNIP"); }
T=demo-1.2.3-dev.1.tgz

for with in npm bun; do
    mk release-all PACK_WITH=$with > /dev/null || fail "release-all with $with"
    [ "$(cat "$FIX/r/releases/$T")" = "$with" ] || fail "PACK_WITH=$with ran something else"
    (cd "$FIX/r/releases" && shasum -c "$T.sha256" > /dev/null) \
        || fail "the checksum does not verify beside the package ($with)"
done

# npm is the default, and an older package does not stay for publish to find.
echo old > "$FIX/r/releases/demo-1.2.2.tgz"
mk release-all > /dev/null
[ "$(cat "$FIX/r/releases/$T")" = npm ] || fail "npm must be the default"
[ ! -e "$FIX/r/releases/demo-1.2.2.tgz" ] || fail "release-all left an older package"

out=$(mk publish TAG=v1.2.3-dev.1 DRYRUN=yes)
echo "$out" | grep -q "releases/$T " || fail "publish misses the package: $out"
echo "$out" | grep -q "releases/$T.sha256" || fail "publish misses the checksum: $out"
echo "$out" | grep -q -- '--prerelease' && fail "a dev release is not a pre-release: $out"

# With nothing built, publish names the missing files, so that gh fails.
mk release-clean
mk publish TAG=v1.2.3-dev.1 DRYRUN=yes | grep -q 'releases/\*.tgz' \
    || fail "publish with nothing built must not drop the files"

rc=0; out=$(mk release-all PACK_WITH=yarn 2>&1) || rc=$?
[ "$rc" -ne 0 ] || fail "an unknown packer must fail"
echo "$out" | grep -q 'PACK_WITH' || fail "unknown packer message: $out"

# A packer that fails must not look like a release.
printf '#!/bin/sh\nexit 1\n' > "$FIX/bin/npm"
rc=0; mk release-all > /dev/null 2>&1 || rc=$?
[ "$rc" -ne 0 ] || fail "a failed pack must fail release-all"

# Vendored without its sibling it refuses with a clear message.
mkdir -p "$FIX/lone"
cp "$SNIP/version.mk" "$SNIP/npm-release.mk" "$FIX/lone/"
printf 'include version.mk\ninclude npm-release.mk\nt:\n\t@:\n' > "$FIX/lone/Makefile"
rc=0; out=$( (cd "$FIX/lone" && make --no-print-directory t) 2>&1) || rc=$?
[ "$rc" -ne 0 ] || fail "npm-release.mk without gh-release.mk must fail"
echo "$out" | grep -q 'vendor both' || fail "missing-sibling message: $out"
exit 0
