# pinned-fetch.mk — pinned release binaries, verified twice (vendorable)
#
# Gives recipes one command, $(PINNED_FETCH), that installs a binary from
# a release archive only when the archive matches both your pin and the
# project's published checksums file. Logic lives in pinned-fetch.sh
# beside this file (vendor both, plus snippets-lib.sh).
#
#   TRIVY_VERSION = 0.76.2
#   TRIVY_SHA256_linux-amd64 = <sha256 of the archive>
#   trivy:
#   	$(PINNED_FETCH) \
#   	  -u https://github.com/aquasecurity/trivy/releases/download/v$(TRIVY_VERSION) \
#   	  -a trivy_$(TRIVY_VERSION)_Linux-64bit.tar.gz \
#   	  -s trivy_$(TRIVY_VERSION)_checksums.txt \
#   	  -p $(TRIVY_SHA256_linux-amd64) -b trivy -d bin/linux-amd64
#
# Archive names differ per project, so the recipe spells them out; pick
# the pin per platform with platform.mk's HOST_OS/HOST_ARCH if needed. An
# empty pin (no entry for this platform) fails with exit 2.
#
# Settings:
#   PINNED_CACHE   Download cache. Default: $(CURDIR)/.cache/pinned-fetch
#                  (keep it out of git).
#
# The target is best left phony: each run checks the cached archive
# against the pin and extracts again, which is cheap and replaces an
# edited binary.

_HIDE ?= _
$(_HIDE)PINNED_FETCH_DIR := $(patsubst %/,%,$(dir $(lastword $(MAKEFILE_LIST))))
$(if $(wildcard $($(_HIDE)PINNED_FETCH_DIR)/pinned-fetch.sh),,$(error pinned-fetch.mk needs pinned-fetch.sh beside it ($($(_HIDE)PINNED_FETCH_DIR)) - vendor both))

PINNED_CACHE ?= $(CURDIR)/.cache/pinned-fetch
PINNED_FETCH  = sh $($(_HIDE)PINNED_FETCH_DIR)/pinned-fetch.sh -c $(PINNED_CACHE)
