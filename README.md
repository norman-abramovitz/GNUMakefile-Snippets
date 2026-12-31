# GNUMakefile-Snippets

GNU make snippets for building and maintaining other repositories.
Each snippet is a single self-contained `.mk` file: copy it into a repo
(or add this repo as a submodule) and `include` it. The comment header
of each file is its reference documentation; this README is the tour.

All snippets require GNU make. They share two conventions:

- Internal variable and target names are prefixed through `$(_HIDE)`
  (default `_`) to keep them out of tab completion. Set `_HIDE :=`
  (empty) before the includes if you prefer plain names, or run
  `make _HIDE= <target>` to expose everything while debugging.
- `DRYRUN=yes` previews instead of acting, in every snippet that
  mutates anything.

## Vendoring and staying current

Every vendorable file lives under `snippets/`, described by
`snippets/snippets.sha256` — checksums verifiable with stock tools
(`shasum -a 256 -c snippets.sha256`) plus per-file provenance the
tooling maintains. The manifest, not the single file, is the unit of
integrity: vendor the tree, mount it anywhere (e.g. `mk/snippets/`).

Bootstrap:

    mkdir -p mk/.tmp && cd mk/.tmp
    curl -fsSL https://github.com/norman-abramovitz/GNUMakefile-Snippets/archive/refs/tags/v-0.1.0.tar.gz \
        | tar -xz
    mv */snippets .. && cd .. && rm -rf .tmp
    printf 'include mk/snippets/snippets.mk\n' >> ../Makefile   # or your layout
    cd .. && make snippets-pin SNIPPETS_TAG=v-0.1.0             # stamp provenance

Afterwards:

| Target | Question it answers |
|---|---|
| `make snippets-status` | Is anything stale, edited, or diverged? (CI-friendly: exit 1 on drift) |
| `make snippets-report` | What exactly changed, both sides, in prose? |
| `make snippets-merge` | Bring upstream's changes in (three-way; conflicts get markers), and add files upstream added since your newest pin |
| `make snippets-patch` | Extract my local improvements for an upstream PR |
| `make snippets-pin` | Identify a copy of unknown origin |

`DRYRUN=yes` previews any mutation. `SNIPPETS_OFFLINE=yes` keeps status
off the network. If you use these snippets, consider adding your repo to
[CONSUMERS.md](CONSUMERS.md).

## Snippets

### version.mk — semver resolution and build metadata

Resolves a version string into overridable `SEMVER_*` parts plus VCS
and date metadata, for stamping into binaries and build info files.

```make
include snippets/version.mk

build:
	go build -ldflags "-X main.version=$($(_HIDE)SEMVER_VERSION)"
```

The version source is the `VERSION_CMD` hook. The default resolves the
nearest git tag, strips a leading `v`, and increments the patch number
— "the next release". Repos with their own source override it:

```make
VERSION_CMD := node -p "require('./package.json').version"
include snippets/version.mk
```

`VERSION=x.y.z` on the command line overrides everything. Unresolvable
or malformed versions soft-fail to `0.0.0-unknown` and leave
`SEMVER_VALID` empty; a repo that wants a hard failure adds:

```make
check-version:
	$(if $($(_HIDE)SEMVER_VALID),,$(error VERSION is unusable))
```

Dates come in three forms: `BUILD_DATE` (UTC zulu), `BUILD_DATE_SEMVER`
(the same instant, colon-free, legal inside semver build metadata), and
`BUILD_DATE_TZ` (builder-local, or a forced zone via `BUILD_TZ`).
`dump.version` prints the lot; define `dump.version.extra` to append
your own lines.

### actions.mk — verb + modifier target engine

Turns `make build frontend backend` into a grammar: verbs collect the
recipes registered for whichever modifiers are on the command line.
See `docs/verb-object-makefiles.md` for the full guide and
`examples/verb-object/` for a working Makefile.

### bump.mk — version maintenance

`make bump major|minor|patch` advances the persisted current version
(prerelease stripped); `make bump dev` (or any label in `BUMP_LABELS`)
starts or increments a `dev.N` prerelease; `make bump final` strips the
prerelease. The current version comes from `BUMP_BASE_CMD` (default:
most recently created reachable git tag) and the result is persisted by
`VERSION_WRITE_CMD` (default: annotated `git tag`). File-versioned
repos point both at their file:

```make
BUMP_BASE_CMD     := cat VERSION
VERSION_WRITE_CMD := ./scripts/write-version
include snippets/bump.mk
```

Note the division of labor with version.mk: version.mk *reads* ("what
version is this build"), bump.mk *writes* ("mint the next version").
With both on git-tag defaults, `make bump patch` creates exactly the
tag that version.mk's next-patch resolution already names.

### security.mk — security scanners

`make security` runs govulncheck, trivy, gosec, and gitleaks. The Go
tools install themselves on demand; trivy and gitleaks print install
instructions instead of installing behind your back. Non-Go repos trim
the set:

```make
SECURITY_SCANS := trivy gitleaks
include snippets/security.mk
```

Knobs: `GOSEC_EXCLUDE` (rule ids), `TRIVY_SEVERITY`, `TRIVY_SCANNERS`.

That "print instructions" default is right on a workstation and wrong in
CI, where a plain runner has neither tool and `make security` fails on a
missing scanner rather than on a finding. `make install-gitleaks` fetches
a pinned release and verifies it against the project's published
checksums, so a job can run `make install-gitleaks security` without
hand-rolling a download step:

```yaml
- uses: actions/checkout@v7
  with:
    fetch-depth: 0        # gitleaks scans history; depth 1 scans one commit
- run: make install-gitleaks security
  env:
    PATH: ${{ github.workspace }}/bin:${{ env.PATH }}
```

Pin with `GITLEAKS_VERSION`, relocate with `TOOLS_BIN` (default `./bin`).

`make codeql` runs CodeQL over Go code with the same
`go-code-scanning` suite `github/codeql-action` uses (`CODEQL_SUITE`),
prints any findings, and fails on them. It needs the CodeQL CLI
(`brew install --cask codeql`) and is not in the default
`SECURITY_SCANS`: a repo that already runs the CodeQL workflow gets
nothing from it in CI, so wire it into a local aggregate instead.

### changelog.mk — per-PR release-notes fragments

Each PR drops a fragment in `changelog.d/`; the fragments are assembled
in section order when a release is cut, then swept. This avoids the two
problems of a single shared changelog: it is a merge-conflict magnet,
and one file cannot be both a durable history and the payload for one
release — publishing it whole repeats every prior release in the new
release's notes.

```bash
make changelog-new                 # changelog.d/0007-my-branch.md
make changelog-check               # CI: reject stubs and malformed files
make changelog-assemble            # merged notes on stdout
make changelog-sweep               # after publishing
```

A fragment names its sections; one file can feed several:

```markdown
[Features]
- Added the frobnicator panel.

[BugFixes]
- Fixed the frobnicator crashing on empty input.
```

#### Dependency bumps

Dependabot and Renovate open PRs but never run `changelog-new`, so their
bumps reach a release only if someone writes them up by hand — and nothing
reports the omission until the notes come out thin. These read them out of
the commit log instead, keyed on the subject prefix the bot is configured
to use:

```bash
make changelog-deps-check          # how many have landed since the last tag
make changelog-deps                # write the fragment from them
```

`changelog-deps-check` prints the count whether or not anything is missing,
so it also answers "has enough piled up to be worth a build yet?" between
releases. It warns and never fails, and is deliberately not wired into
`changelog-check`: a hard error would fire on pipeline fixes, docs-only
changes, reverts and the bumps themselves, and a gate with that
false-positive rate gets routed around rather than obeyed.

`changelog-deps` writes the fragment as a table, ready to ship:

```markdown
| Artifact | Old version | New version | Notes |
|----------|-------------|-------------|-------|
| postgresql | v16.14 | v16.16 |  |
| postgresql | v18.4 | v18.7 |  |
| libpcap | v1.10.5 | v1.11.1 | for netsniff-ng |
```

Each bump subject reads `<artifact> [from <old>] to <new>[ and <new>...]
[<notes>]`. A bump of several versions gives a row per version, paired by
major version. Repeated bumps of one artifact give one row: the newest
version, and the old version from the first bump's `from`, else from the
newest earlier release notes that name it (the annotated release tags,
which `make release` writes), else from the newest bump commit before the
release, else `—`. A security bump usually wants its own line in
`[Security Updates]` as well.

The window starts at the last final release, so bumps made before a
prerelease tag are included. A PR number or Dependabot group name in a
subject goes in Notes without splitting the artifact's row; any other note
keeps its own row. A grouped Dependabot commit gets a row per update, read
from the commit body. If the fragment already exists, `changelog-deps`
leaves it alone, prints the current table and fails: update the fragment
from the table, or delete it and run again.

Pin the prefix in the bot's own config so the log grep keeps matching. For
Dependabot:

```yaml
    commit-message:
      prefix: "chore(deps)"
      prefix-development: "chore(deps-dev)"
```

Override `CHANGELOG_DEPS_GREP` if your bot uses something else, and
`CHANGELOG_DEPS_SINCE` when the window should not start at the last `v*`
tag. Both targets see only what has landed on the branch — a bump still in
an open PR is not counted.

Unknown section names and content above the first header are hard
errors — a malformed fragment must not silently vanish from a release.
Order and vocabulary come from `CHANGELOG_SECTIONS`.

Wired to go-release.mk, a release needs no hand-edited notes at all:

```make
TAG_NOTES_CMD := $(MAKE) --no-print-directory changelog-assemble
include snippets/go-release.mk
include snippets/changelog.mk
```

`make tag` puts the assembled notes in the annotated tag body and
`make publish` reads them back with `--notes-from-tag`. Tagging is
refused outright if there are no fragments, rather than publishing a
release with empty notes.

### platform.mk — host/target platform detection

Lowercased, normalized `HOST_OS`/`HOST_ARCH`, a `PLATFORM=os/arch`
override parsed into `TARGET_OS`/`TARGET_ARCH`/`CURRENT_PLATFORM`, and
`GO_ENV` carrying `GOOS=`/`GOARCH=` only for the dimensions that differ
from the host:

```make
include snippets/platform.mk

build:
	$($(_HIDE)GO_ENV) go build -o bin/app ./cmd/app
```

### pinned-fetch.mk — pinned release binaries

`$(PINNED_FETCH)` installs one binary from a release tar.gz only when
the archive's sha256 equals both your pin and the project's published
checksums file; a mismatch deletes the download and installs nothing. A
cached archive that matches the pin needs no network, and every run
extracts again, so an edited binary is replaced. Archive names differ
per project, so the recipe names them:

```make
include snippets/pinned-fetch.mk

TRIVY_VERSION            = 0.76.2
TRIVY_SHA256_linux-amd64 = <sha256 of the archive>

trivy:
	$(PINNED_FETCH) -u https://github.com/aquasecurity/trivy/releases/download/v$(TRIVY_VERSION) \
	  -a trivy_$(TRIVY_VERSION)_Linux-64bit.tar.gz -s trivy_$(TRIVY_VERSION)_checksums.txt \
	  -p $(TRIVY_SHA256_linux-amd64) -b trivy -d bin/linux-amd64
```

Logic is in `pinned-fetch.sh` (needs `snippets-lib.sh`); vendor the tree.

### go-release.mk — cross-compiled Go release fan-out

One release target per `TARGETS` os/arch pair, artifacts named
`<PROJECT>-<version>+<os>.<arch>[.exe]` with sibling checksum files,
plus `release-all` / `ci-release` / `show-releases` / `release-clean`.
The ldflags are a template expanded per target, so per-platform symbols
work:

```make
include snippets/version.mk
GO_LDFLAGS      = -X 'main.Version=$($(_HIDE)SEMVER_VERSION)'
RELEASE_LDFLAGS = $(GO_LDFLAGS) -X 'main.GoOs=$(1)' -X 'main.GoArch=$(2)'
include snippets/go-release.mk
```

`ci-release` refuses to run unless `VERSION=` was given explicitly on
the command line — a version resolved by version.mk doesn't count.

The `tag` / `publish` / `unpublish` / `untag` verbs come from
gh-release.mk, which go-release.mk includes from beside itself — vendor
both files.

### npm-release.mk — npm package for a GitHub release

`make release-all` packs a JavaScript package into the `.tgz` that
`npm install -g <file or URL>` takes, with a checksum file, for a release
on GitHub. Nothing goes to the npm registry. `PACK_WITH := bun` packs
with Bun instead of npm. The version is the one in `package.json`:

```make
VERSION_CMD := node -p "require('./package.json').version"
include snippets/version.mk
include snippets/npm-release.mk
```

The `tag` / `publish` / `unpublish` / `untag` verbs come from
gh-release.mk — vendor both files.

### gh-release.mk — GitHub release lifecycle

`make tag` creates and pushes the annotated release tag, `make publish`
creates the GitHub release and uploads `GH_ASSETS` (a prerelease when
the tag has an alpha, beta or rc part), and `make unpublish TAG=…` /
`make untag TAG=…` roll back. Build-agnostic: the snippet that builds the
artifacts sets `GH_ASSETS`.

Release notes come from `NOTES` (a file) when set; otherwise from the
annotated tag body via `--notes-from-tag` when the tag has one; otherwise
gh generates them from the commit log. `TAG_NOTES_CMD` is what puts a
body on the tag — see changelog.mk above.

### bosh-release.mk — BOSH release testflight and releases

For a BOSH release repo. Needs `version.mk`, `bump.mk` and
`changelog.mk` included, and `gh-release.mk` vendored beside it.

```make
GITHUB_OWNER := cloudfoundry-community
include mk/snippets/version.mk
include mk/snippets/bump.mk
include mk/snippets/changelog.mk
include mk/snippets/bosh-release.mk
```

- `make testflight` builds a dev release, deploys `TESTFLIGHT_MANIFEST`
  on every OS in `TESTFLIGHT_STEMCELLS` (default jammy, noble,
  resolute), uploading missing stemcells from bosh.io, runs
  `TEST_ERRANDS` and deletes the deployment. The first OS hosts every
  instance group; each further OS gets a copy of
  `TESTFLIGHT_PRIMARY_GROUP`. Every group gets the first vm type,
  network and disk type of the default cloud config, unless
  `TESTFLIGHT_VM_TYPE`, `TESTFLIGHT_NETWORK` or `TESTFLIGHT_DISK_TYPE`
  names one (needed on a director with only named cloud configs). The
  director comes from the bosh CLI environment variables.
- `make release rc` tags `vX.Y.Z-rc.N` and publishes a GitHub
  prerelease with the tarball.
- `make release final` commits the final release (`releases/`,
  `.final_builds/`, the release entry in `manifests/*.yml`, swept
  `changelog.d/`), pushes it, tags `vX.Y.Z` and publishes.

Release notes are the `changelog.d` fragments plus bot bump commits
(`^Bumped `) since the last final, ending with a Deployment block. With
neither, `make release` refuses. `SKIP_TESTFLIGHT=yes` puts a line at
the top of the notes saying testflight was skipped. `DRYRUN=yes`
prints the version and notes and changes nothing.

A final checks everything that can fail for ordinary reasons (tracked
changes, a detached HEAD without `RELEASE_BRANCH`, a branch behind its
remote) before building, and pushes its commit and tag in one atomic
push; if the push fails, the local commit and tag are undone. A re-run
on a commit that is tagged but not published only publishes, and
refuses if a rebuilt tarball's sha1 differs from the one in the notes.

### guards.mk — fail-fast recipe prerequisites

`require-%` as a prerequisite fails the build early when a variable is
missing: `deploy: require-TARGET_ENV`.

### help.mk — self-documenting help

`make help` lists every target annotated with a `## comment`, grouped
by `##@ Section` headers, scraped from all included makefiles. See
`examples/classical/` for the annotation style.

## Examples

- `examples/classical/` — one target per action, plain `make build`,
  in the style of a small CLI tool repo.
- `examples/verb-object/` — the verb + modifier grammar wired up end to
  end. Both run as-is from their directories.

## Used by

- [cloudfoundry/stratos](https://github.com/cloudfoundry/stratos) —
  version.mk ([#5656](https://github.com/cloudfoundry/stratos/pull/5656))

(Repos are added here as they adopt the snippets.)
