[Features]
- New `pinned-fetch.mk` (with `pinned-fetch.sh`): `$(PINNED_FETCH)`
  installs a binary from a release tar.gz only when the archive matches
  both a pin in the Makefile and the project's published checksums
  file. A cached archive that matches the pin is used offline, and an
  edited binary is replaced on the next run.

[BugFixes]
- `make tag` in a repo with no release tag yet tagged and pushed
  `v0.0.0-unknown`, version.mk's fallback, because the fallback passed
  the tag-shape check. It now refuses and asks for `TAG=` or `VERSION=`.
- go-release's checksum files named the artifact as
  `releases/<artifact>`, so `shasum -c` failed next to a downloaded
  release asset. They now name the bare artifact.
