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
# ── run: the whole cycle against a stub director ─────────────
REAL_BOSH=$(command -v bosh)
mkdir -p "$FIX/bin" "$FIX/rel/config"
cat > "$FIX/bin/bosh" <<'STUB'
#!/bin/sh
echo "bosh[$BOSH_DEPLOYMENT] $*" >> "$CALLS"
case "$*" in
  int*) exec "$REAL_BOSH" "$@" ;;
  *create-release*)
    v=1+dev.7
    for a in "$@"; do case "$a" in --tarball=*) t=${a#--tarball=};; --version=*) v=${a#--version=};; esac; done
    d=$(mktemp -d); printf 'name: demo\nversion: %s\n' "$v" > "$d/release.MF"
    tar -czf "$t" -C "$d" ./release.MF; rm -rf "$d" ;;
  stemcells) echo "${STUB_STEMCELLS-bosh-warden-boshlite-ubuntu-jammy  1.1  ubuntu-jammy}" ;;
  cloud-config) [ -z "${STUB_NO_CLOUD_CONFIG:-}" ] || exit 1; printf 'vm_types: [{name: vm1}]\nnetworks: [{name: net1}]\ndisk_types: [{name: disk1}]\n' ;;
  *deploy\ *) for a in "$@"; do case "$a" in *overrides.yml) cp "$a" "$OPS_COPY";; esac; done ;;
esac
STUB
chmod +x "$FIX/bin/bosh"
printf 'final_name: demo\n' > "$FIX/rel/config/final.yml"
CALLS="$FIX/calls"; OPS_COPY="$FIX/deployed-ops.yml"; : > "$CALLS"
export CALLS OPS_COPY REAL_BOSH
(cd "$FIX/rel" && PATH="$FIX/bin:$PATH" BOSH_ENVIRONMENT=stub BOSH_DEPLOYMENT=prod-cf \
    TESTFLIGHT_MANIFEST="$M" TEST_ERRANDS="smoke" sh "$TF" run) > "$FIX/run.out" 2>&1 \
    || fail "run: $(cat "$FIX/run.out")"
grep -v '] int ' "$CALLS" | grep -q 'prod-cf' && fail "an exported BOSH_DEPLOYMENT must never be touched: $(grep prod-cf "$CALLS")"
[ "$(grep -c '^bosh\[demo-testflight\] -n delete-deployment --force' "$CALLS")" -ge 2 ] \
    || fail "deployment deleted before and after"
grep -q 'upload-stemcell https://bosh.io/d/stemcells/bosh-warden-boshlite-ubuntu-noble' "$CALLS" || fail "noble uploaded"
grep -q 'upload-stemcell https://bosh.io/d/stemcells/bosh-warden-boshlite-ubuntu-resolute' "$CALLS" || fail "resolute uploaded"
grep -q 'upload-stemcell .*ubuntu-jammy' "$CALLS" && fail "jammy is already there"
grep -q 'run-errand smoke' "$CALLS" || fail "errand run"
deployed=$(bosh int "$M" -o "$OPS_COPY" --path /releases/name=demo/version)
grep -q "create-release .*--version=$deployed" "$CALLS" || fail "deploys the version just built: $deployed"
# A rebased upload gets a new version on the director, so the deploy
# would pick up an older release that has the built version.
grep -q 'upload-release .*--rebase' "$CALLS" && fail "upload must not rebase"
[ "$(bosh int "$M" -o "$OPS_COPY" --path /instance_groups/0/vm_type)" = vm1 ] || fail "vm type from the default cloud config"
# Names from the environment: no default cloud config is read. A missing
# jammy is fetched under bosh.io's -go_agent name.
: > "$CALLS"
(cd "$FIX/rel" && PATH="$FIX/bin:$PATH" BOSH_ENVIRONMENT=stub STUB_NO_CLOUD_CONFIG=1 STUB_STEMCELLS='' \
    TESTFLIGHT_VM_TYPE=tf-vm TESTFLIGHT_NETWORK=tf-net TESTFLIGHT_DISK_TYPE=tf-disk \
    TESTFLIGHT_MANIFEST="$M" sh "$TF" run) > "$FIX/run.out" 2>&1 \
    || fail "run with named types: $(cat "$FIX/run.out")"
grep -q '] cloud-config' "$CALLS" && fail "cloud-config read although every name was set"
[ "$(bosh int "$M" -o "$OPS_COPY" --path /instance_groups/0/vm_type)" = tf-vm ] || fail "TESTFLIGHT_VM_TYPE"
[ "$(bosh int "$M" -o "$OPS_COPY" --path /instance_groups/0/networks/0/name)" = tf-net ] || fail "TESTFLIGHT_NETWORK"
grep -q 'upload-stemcell https://bosh.io/d/stemcells/bosh-warden-boshlite-ubuntu-jammy-go_agent$' "$CALLS" || fail "jammy fetched as -go_agent"
grep -q 'upload-stemcell https://bosh.io/d/stemcells/bosh-warden-boshlite-ubuntu-noble$' "$CALLS" || fail "noble fetched without a suffix"
exit 0
