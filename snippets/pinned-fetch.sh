#!/bin/sh
# pinned-fetch.sh — install one binary from a pinned release archive.
#
#   pinned-fetch.sh -u URL_BASE -a ARCHIVE -s SUMS -p SHA256 -b BIN -d DIR [-c CACHE]
#
# Downloads URL_BASE/ARCHIVE and URL_BASE/SUMS (the project's published
# checksums file) into CACHE, and installs BIN from the tar.gz archive
# into DIR only when the archive's sha256 equals both the pin (-p) and the
# published sum. A mismatch deletes the download and installs nothing.
#
# A cached archive that matches the pin is used without network. Every
# run extracts BIN again, so a binary edited in DIR is replaced by the
# pinned one. Prints "<BIN> binary sha256 <sha>" — the extracted binary's
# own hash, for configs that check what they run.
#
# Exit codes: 0 installed, 1 checksum mismatch, 2 usage/environment,
# 3 download failed. CACHE defaults to ./.cache/pinned-fetch.
set -eu
# shellcheck source=/dev/null
. "$(dirname "$0")/snippets-lib.sh"

base='' archive='' sums='' pin='' bin='' dir='' cache=.cache/pinned-fetch
while getopts u:a:s:p:b:d:c: opt; do
    case $opt in
        u) base=$OPTARG ;; a) archive=$OPTARG ;; s) sums=$OPTARG ;;
        p) pin=$OPTARG ;; b) bin=$OPTARG ;; d) dir=$OPTARG ;; c) cache=$OPTARG ;;
        *) sl_die "usage: pinned-fetch.sh -u URL_BASE -a ARCHIVE -s SUMS -p SHA256 -b BIN -d DIR [-c CACHE]" ;;
    esac
done
for v in base archive sums bin dir cache; do
    eval "[ -n \"\$$v\" ]" || sl_die "pinned-fetch: missing $v"
done
[ -n "$pin" ] || sl_die "pinned-fetch: no pin for $archive"

mkdir -p "$dir" "$cache"
if [ ! -f "$cache/$archive" ] || [ "$(sl_sha256 "$cache/$archive")" != "$pin" ]; then
    curl -fsSL -o "$cache/$archive" "$base/$archive" \
        || { rm -f "$cache/$archive"; echo "ERROR: download failed: $base/$archive" >&2; exit 3; }
    curl -fsSL -o "$cache/$sums" "$base/$sums" \
        || { echo "ERROR: download failed: $base/$sums" >&2; exit 3; }
    got=$(sl_sha256 "$cache/$archive")
    # "<sha>  <name>" or binary-mode "<sha> *<name>".
    published=$(awk -v a="$archive" '$2 == a || $2 == "*" a { print $1; exit }' "$cache/$sums")
    if [ "$got" != "$pin" ] || [ "$got" != "$published" ]; then
        echo "ERROR: checksum mismatch for $archive" >&2
        echo "  downloaded $got" >&2
        echo "  pinned     $pin" >&2
        echo "  published  ${published:-(not listed in $sums)}" >&2
        rm -f "$cache/$archive"
        exit 1
    fi
fi
tar -xzf "$cache/$archive" -C "$dir" "$bin"
echo "$bin binary sha256 $(sl_sha256 "$dir/$bin")"
