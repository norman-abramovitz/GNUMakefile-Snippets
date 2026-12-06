# bosh-release.mk — BOSH release testflight and releases (vendorable)
#
# Thin wrapper over the bosh-release-*.sh components beside it.
#
#   make blobs          download the blobs config/blobs.yml lists
#   make testflight     deploy a dev build on every TESTFLIGHT_STEMCELLS
#                       OS, run TEST_ERRANDS, delete the deployment
#
# Settings:
#   RELEASE_NAME        Default: final_name from config/final.yml.
#   TESTFLIGHT_MANIFEST Deployment manifest. Default: ci/manifest.yml
#   TESTFLIGHT_STEMCELLS
#                       Stemcell OS list; the first hosts every instance
#                       group, each further OS gets a copy of
#                       TESTFLIGHT_PRIMARY_GROUP. Default:
#                       ubuntu-jammy ubuntu-noble ubuntu-resolute
#   TESTFLIGHT_PRIMARY_GROUP
#                       Instance group cloned per extra OS. Default: all
#   TESTFLIGHT_STEMCELL_FAMILY
#                       bosh.io stemcell name before the OS, used to
#                       upload a missing stemcell. Default:
#                       bosh-warden-boshlite
#   BOSH_DEPLOYMENT     Default: <RELEASE_NAME>-testflight
#   TEST_ERRANDS        Errands run after the deploy. Default: none
#
# The director comes from the bosh CLI environment (BOSH_ENVIRONMENT,
# BOSH_CLIENT, BOSH_CLIENT_SECRET, BOSH_CA_CERT) — never from a make
# variable, so credentials stay off the command line.

_HIDE ?= _

RELEASE_NAME               ?=
TESTFLIGHT_MANIFEST        ?= ci/manifest.yml
TESTFLIGHT_STEMCELLS       ?= ubuntu-jammy ubuntu-noble ubuntu-resolute
TESTFLIGHT_PRIMARY_GROUP   ?= all
TESTFLIGHT_STEMCELL_FAMILY ?= bosh-warden-boshlite
BOSH_DEPLOYMENT            ?=
TEST_ERRANDS               ?=

$(_HIDE)BOSH_RELEASE_DIR := $(patsubst %/,%,$(dir $(lastword $(MAKEFILE_LIST))))

.PHONY: blobs testflight

blobs: ## Download the release's blobs
	bosh sync-blobs

testflight: ## Deploy a dev build on each stemcell, run errands, tear down
	@RELEASE_NAME='$(RELEASE_NAME)' \
	TESTFLIGHT_MANIFEST='$(TESTFLIGHT_MANIFEST)' \
	TESTFLIGHT_STEMCELLS='$(TESTFLIGHT_STEMCELLS)' \
	TESTFLIGHT_PRIMARY_GROUP='$(TESTFLIGHT_PRIMARY_GROUP)' \
	TESTFLIGHT_STEMCELL_FAMILY='$(TESTFLIGHT_STEMCELL_FAMILY)' \
	BOSH_DEPLOYMENT='$(BOSH_DEPLOYMENT)' \
	TEST_ERRANDS='$(TEST_ERRANDS)' \
	sh '$($(_HIDE)BOSH_RELEASE_DIR)/bosh-release-testflight.sh' run
