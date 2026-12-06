#!/bin/sh
# bosh-release-release.sh — cut a tagged BOSH release: an rc (GitHub
# prerelease) or a final (release commit + GitHub release).
#
#   bosh-release-release.sh rc|final
#
# Run by `make release rc|final` (bosh-release.mk), from the repo root.
# It drives the sibling snippets through make: bump (DRYRUN, for the
# version), changelog-deps / changelog-assemble (notes), tag, publish.
#
# Environment (set by bosh-release.mk):
#   MAKE              make to call back into. Default: make
#   RELEASE_NAME      Default: final_name from config/final.yml
#   GITHUB_OWNER      Required. GITHUB_REPO default: <name>-boshrelease
#   TAG_PREFIX        Default: v
#   RELEASE_MANIFESTS Manifests whose release entry a final rewrites.
#                     Default: manifests/*.yml
#   RELEASE_BRANCH    Branch a final pushes its commit to. Default: the
#                     current branch.
#   RELEASE_DEPS_GREP Subjects of bot bump commits. Default: ^Bumped
#   SKIP_TESTFLIGHT   yes = say in the notes that testflight was skipped
#   DRYRUN            yes = print the version and notes, change nothing
set -eu

die() { echo "bosh-release: $*" >&2; exit 1; }

kind=${1:-}
case "$kind" in rc|final) ;; *) die "usage: $0 rc|final" ;; esac

M="${MAKE:-make} --no-print-directory -s"
prefix=${TAG_PREFIX:-v}
name=${RELEASE_NAME:-$(bosh int config/final.yml --path /final_name)}
owner=${GITHUB_OWNER:?GITHUB_OWNER must be set}
repo=${GITHUB_REPO:-$name-boshrelease}
manifests=${RELEASE_MANIFESTS:-manifests/*.yml}
deps_grep=${RELEASE_DEPS_GREP:-^Bumped }

tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT

# Is this tag a release of the kind being cut? Clean semver only, so a
# stray tag like v4.0.0.rc1 never counts.
is_kind() {
    v=${1#"$prefix"}
    case "$kind" in
        rc)    expr "$v" : '[0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*-rc\.[0-9][0-9]*$' > /dev/null ;;
        final) expr "$v" : '[0-9][0-9]*\.[0-9][0-9]*\.[0-9][0-9]*$' > /dev/null ;;
    esac
}

tarball() { echo "releases/$name/$name-$1.tgz"; }

build() {   # <version> — the tarball, rebuilt from the final manifest on a re-run
    tgz=$(tarball "$1")
    mkdir -p "$(dirname "$tgz")"
    if [ "$kind" = rc ]; then
        bosh create-release --version "$1" --tarball="$tgz"
    elif [ -f "releases/$name/$name-$1.yml" ] && [ "${2:-}" = rebuild ]; then
        bosh create-release "releases/$name/$name-$1.yml" --tarball="$tgz"
    else
        bosh create-release --final --version "$1" --tarball="$tgz"
    fi
    (cd "$(dirname "$tgz")" && shasum -a 256 "$(basename "$tgz")" > "$(basename "$tgz").sha256")
}

publish() { # <tag> <version>
    tgz=$(tarball "$2")
    $M publish TAG="$1" GH_ASSETS="$tgz $tgz.sha256" PROJECT="$name"
}

# ── Re-run: HEAD already carries a tag of this kind ──────────
released=
for t in $(git tag --points-at HEAD --list "${prefix}[0-9]*"); do
    is_kind "$t" || continue
    if gh release view "$t" > /dev/null 2>&1; then
        released=$t; continue
    fi
    echo "== $t is tagged but not published; publishing it"
    v=${t#"$prefix"}
    [ -f "$(tarball "$v")" ] || build "$v" rebuild
    publish "$t" "$v"
    exit 0
done
[ -z "$released" ] || die "HEAD is already released as $released"

# ── Notes: fragments + bot bumps since the last final ────────
since=$(git describe --tags --abbrev=0 --match "${prefix}[0-9]*" \
        --exclude "$prefix*-*" --exclude "$prefix*.*.*.*" 2>/dev/null || true)
mkdir -p "$tmp/cl"
[ ! -d changelog.d ] || cp changelog.d/*.md "$tmp/cl/" 2>/dev/null || true
$M changelog-deps CHANGELOG_DIR="$tmp/cl" CHANGELOG_DEPS_SINCE="$since" \
    CHANGELOG_DEPS_GREP="$deps_grep" > /dev/null 2>&1
body=$($M changelog-assemble CHANGELOG_DIR="$tmp/cl")
[ -n "$body" ] || die "nothing to release since ${since:-the first commit}: no changelog.d fragments and no '$deps_grep' commits"

# ── Version ──────────────────────────────────────────────────
out=$($M bump "$kind" DRYRUN=yes)
tag=${out##* -> }
version=${tag#"$prefix"}
is_kind "$tag" || die "bump produced '$tag', not a $kind version"
url="https://github.com/$owner/$repo/releases/download/$tag/$name-$version.tgz"

notes() {   # <sha1>
    if [ "${SKIP_TESTFLIGHT:-}" = yes ]; then
        echo "**Testflight was skipped for this release.** It was cut from $(git rev-parse HEAD) without a passing testflight run."
        echo
    fi
    printf '%s\n\n' "$body"
    cat <<EOF
### Deployment
\`\`\`yml
releases:
- name:    $name
  version: $version
  url:     $url
  sha1:    $1
\`\`\`
EOF
}

if [ "${DRYRUN:-}" = yes ]; then
    echo "DRYRUN: would release $tag ($kind) from $(git rev-parse --short HEAD)"
    notes "<sha1>"
    exit 0
fi

# ── Build, commit (final), tag, publish ──────────────────────
build "$version"
sha1=$(shasum -a 1 "$(tarball "$version")" | cut -d' ' -f1)
notes "$sha1" > "$tmp/notes.md"

if [ "$kind" = final ]; then
    for f in $manifests; do
        [ -f "$f" ] || continue
        awk -v n="$name" -v v="$version" -v u="$url" -v s="$sha1" '
            /^[^[:space:]-]/ { inb = 0 }
            /^[[:space:]]*-[[:space:]]/ { inb = ($0 ~ /^[[:space:]]*-[[:space:]]+name:/ && $NF == n) }
            inb && match($0, /^[[:space:]]+version:[[:space:]]*/) { print substr($0, 1, RLENGTH) v; next }
            inb && match($0, /^[[:space:]]+url:[[:space:]]*/)     { print substr($0, 1, RLENGTH) u; next }
            inb && match($0, /^[[:space:]]+sha1:[[:space:]]*/)    { print substr($0, 1, RLENGTH) s; next }
            { print }' "$f" > "$tmp/m" && cat "$tmp/m" > "$f"
        git add "$f"
    done
    git rm -q --ignore-unmatch 'changelog.d/*.md'
    git add releases .final_builds
    git commit -q -m "release $tag"
    branch=${RELEASE_BRANCH:-$(git symbolic-ref --short HEAD)}
    git push -q "${TAG_REMOTE:-origin}" "HEAD:refs/heads/$branch"
fi

$M tag TAG="$tag" TAG_NOTES_CMD="cat '$tmp/notes.md'"
publish "$tag" "$version"
echo "== Released $tag"
