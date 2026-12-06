[Features]
- `bosh-release.mk`: testflight and tagged releases for BOSH release
  repos. `make testflight` deploys a dev build on each stemcell OS in
  `TESTFLIGHT_STEMCELLS` (uploading missing stemcells from bosh.io) and
  tears it down. `make release rc` publishes a tagged GitHub prerelease;
  `make release final` commits the final release, rewrites the release
  entry in the deployment manifests, and publishes. Notes come from
  `changelog.d` plus bot bump commits; `SKIP_TESTFLIGHT=yes` records in
  the notes that testflight was skipped.
