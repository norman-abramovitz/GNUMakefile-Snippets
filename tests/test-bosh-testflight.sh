#!/bin/sh
# test-bosh-testflight.sh — testflight's generated ops file: per-director
# values, one stemcell per OS, the primary group cloned onto each extra OS.
set -eu
. "$(dirname "$0")/helpers.sh"
command -v bosh > /dev/null || { echo "SKIP: bosh CLI not installed"; exit 0; }

TF="$SNIP/bosh-release-testflight.sh"
M="$FIX/manifest.yml"
cat > "$M" <<'EOF'
name: demo-ci
instance_groups:
  - name: all
    instances: 1
    azs: [z1]
    vm_type: default
    stemcell: default
    persistent_disk_type: small
    networks: [{name: default}]
    jobs: [{name: demo, release: demo}]
  - name: quick
    instances: 1
    azs: [z1]
    vm_type: default
    stemcell: default
    networks: [{name: default}]
    jobs: [{name: demo, release: demo}]
stemcells:
  - {alias: default, os: ubuntu-jammy, version: latest}
releases:
  - {name: demo, version: latest}
update: {canaries: 0, max_in_flight: 1, canary_watch_time: 1000, update_watch_time: 1000}
EOF

ops() { sh "$TF" overrides "$M" demo latest vm1 net1 disk1 "$@"; }
get() { bosh int "$M" -o "$FIX/ops.yml" --path "$1"; }

ops ubuntu-jammy ubuntu-noble ubuntu-resolute > "$FIX/ops.yml"
[ "$(get /name)" = demo-testflight ] || fail "deployment name"
[ "$(get /instance_groups/name=all/stemcell)" = ubuntu-jammy ] || fail "all on jammy"
[ "$(get /instance_groups/name=quick/stemcell)" = ubuntu-jammy ] || fail "quick on jammy"
[ "$(get /instance_groups/name=all-noble/stemcell)" = ubuntu-noble ] || fail "all-noble"
[ "$(get /instance_groups/name=all-resolute/stemcell)" = ubuntu-resolute ] || fail "all-resolute"
[ "$(get /instance_groups/name=all-noble/vm_type)" = vm1 ] || fail "clone keeps vm_type override"
[ "$(get /instance_groups/name=all-resolute/persistent_disk_type)" = disk1 ] || fail "clone keeps disk override"
[ "$(get /instance_groups/name=quick/networks/0/name)" = net1 ] || fail "network override"
[ "$(get /stemcells/alias=ubuntu-resolute/os)" = ubuntu-resolute ] || fail "resolute stemcell entry"
get /instance_groups/name=quick-noble > /dev/null 2>&1 && fail "only the primary group is cloned"
[ "$(get /releases/name=demo/version)" = latest ] || fail "release version"

# One stemcell: no clones.
ops ubuntu-noble > "$FIX/ops.yml"
[ "$(get /instance_groups/name=all/stemcell)" = ubuntu-noble ] || fail "single OS"
get /instance_groups/name=all-noble > /dev/null 2>&1 && fail "no clone for the first OS"

# An unknown OS fails before printing anything.
rc=0; out=$(ops ubuntu-jammy ubuntu-bogus 2>&1) || rc=$?
[ "$rc" -ne 0 ] || fail "unknown OS must fail"
echo "$out" | grep -q 'unknown stemcell OS: ubuntu-bogus' || fail "message: $out"
echo "$out" | grep -q 'type: replace' && fail "no ops printed on error"

# TESTFLIGHT_PRIMARY_GROUP picks which group is cloned.
TESTFLIGHT_PRIMARY_GROUP=quick ops ubuntu-jammy ubuntu-noble > "$FIX/ops.yml"
[ "$(get /instance_groups/name=quick-noble/stemcell)" = ubuntu-noble ] || fail "primary group setting"
# make testflight hands the settings to the script by environment.
mkdir -p "$FIX/c"
printf 'include $(SNIPPETS)/bosh-release.mk\n' > "$FIX/c/Makefile"
out=$(cd "$FIX/c" && make --no-print-directory -n testflight SNIPPETS="$SNIP" TESTFLIGHT_STEMCELLS=ubuntu-noble)
echo "$out" | grep -q "TESTFLIGHT_STEMCELLS='ubuntu-noble'" || fail "make testflight settings: $out"
echo "$out" | grep -q 'bosh-release-testflight.sh. run' || fail "make testflight runs the script: $out"
exit 0
