#!/bin/sh
# test-go-release.sh — release artifacts and their checksum files work
# where they are downloaded to: the checksum file names the bare
# artifact, so `shasum -c` succeeds beside it.
set -eu
. "$(dirname "$0")/helpers.sh"

# A stand-in go on PATH: writes the -o file, so no toolchain is needed.
mkdir -p "$FIX/path"
cat > "$FIX/path/go" <<'EOF'
#!/bin/sh
while [ $# -gt 0 ]; do [ "$1" = -o ] && { echo "built $GOOS/$GOARCH" > "$2"; }; shift; done
EOF
chmod +x "$FIX/path/go"

git init -q "$FIX/r"
(cd "$FIX/r" && $GIT commit -q --allow-empty -m one)
printf 'PROJECT := app\nTARGETS := linux/amd64\ninclude $(SNIPPETS)/version.mk\ninclude $(SNIPPETS)/go-release.mk\n' \
    > "$FIX/r/Makefile"
(cd "$FIX/r" && PATH="$FIX/path:$PATH" make --no-print-directory -s release-all VERSION=1.2.3 SNIPPETS="$SNIP") \
    > /dev/null || fail "release-all failed"

art="app-1.2.3+linux.amd64"
[ -f "$FIX/r/releases/$art" ] || fail "artifact missing: $(ls "$FIX/r/releases")"
sum=$(cat "$FIX/r/releases/$art.sha256")
case "$sum" in *" $art") ;; *) fail "checksum file must name the bare artifact: $sum" ;; esac
mkdir -p "$FIX/download"
cp "$FIX/r/releases/$art" "$FIX/r/releases/$art.sha256" "$FIX/download/"
(cd "$FIX/download" && shasum -a 256 -c "$art.sha256" > /dev/null) \
    || fail "shasum -c fails beside the downloaded artifact"
exit 0
