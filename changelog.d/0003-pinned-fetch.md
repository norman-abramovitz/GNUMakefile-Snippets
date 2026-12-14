[Features]
- New `pinned-fetch.mk` (with `pinned-fetch.sh`): `$(PINNED_FETCH)`
  installs a binary from a release tar.gz only when the archive matches
  both a pin in the Makefile and the project's published checksums
  file. A cached archive that matches the pin is used offline, and an
  edited binary is replaced on the next run.
