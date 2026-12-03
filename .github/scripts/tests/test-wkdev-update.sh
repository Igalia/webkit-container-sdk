#!/bin/bash
# Test harness for wkdev-update: runs the real updater and its helpers with
# recording podman/git/wkdev-create stubs. No containers or network needed;
# all fixtures and logs live in a temporary directory.
set -u

REPO_ROOT="$(cd "$(dirname "$0")/../../.." && pwd)"
T=$(mktemp -d)
trap 'rm -rf "$T"' EXIT
mkdir -p "$T/bin" "$T/sdk/scripts/host-only" "$T/sdk/scripts/helpers" "$T/sdk/images/wkdev_sdk" "$T/home"
cp -R "$REPO_ROOT/utilities" "$T/sdk/"
cp "$REPO_ROOT/scripts/host-only/wkdev-update" "$T/sdk/scripts/host-only/"
cp "$REPO_ROOT/scripts/helpers/print-sdk-version" "$T/sdk/scripts/helpers/"
touch "$T/sdk/.wkdev-sdk-root"
printf 'ARG WKDEV_SDK_VERSION=2.55-v6-abcdef0\n' > "$T/sdk/images/wkdev_sdk/Containerfile"

export TEST_REPO_ROOT="$REPO_ROOT" TEST_BIN="$T/bin" TEST_HOME="$T/home"
export TEST_CALLS="$T/calls" TEST_CREATE_ARGS="$T/create-args" TEST_UNEXPECTED="$T/unexpected"
export TEST_PINNED=2.55-v6-abcdef0 TEST_PUBLISHED=2.55-v5-abcdef0 TEST_CREATE_EXIT=0

# Keep the real podman helpers, replacing only their host dependency setup
# and hardcoded executable path with our recording stub.
cat > "$T/sdk/utilities/podman.sh" <<'STUB'
source "${WKDEV_SDK}/utilities/prerequisites.sh"
podman_executable="${TEST_BIN}/podman"
source <(sed -n '/^run_podman() /,$p' "${TEST_REPO_ROOT}/utilities/podman.sh")
STUB

cat > "$T/bin/podman" <<'STUB'
#!/bin/bash
printf '%s\n' "$*" >> "$TEST_CALLS"
case "$1" in
  search) printf '%s\n' "$TEST_PUBLISHED";;
  pull|stop|rm) :;;
  inspect)
    case "$*" in
      *'--type image'*) echo sha256:target;;
      *'.State.Status'*) echo running;;
      *'.ImageName'*) echo 'ghcr.io/igalia/wkdev-sdk:2.55-v4-abcdef0|sha256:old|2.55-v4-abcdef0';;
      *'wkdev.home-path'*) printf '%s\n' "$TEST_HOME";;
      *'wkdev.shared-dir-path'*) :;;
      *'.Args'*) echo '--shell /bin/bash --user developer --group developer --exit-when-done';;
      *) echo "unexpected podman arguments: $*" >> "$TEST_UNEXPECTED"; exit 99;;
    esac
    ;;
  ps|images) :;;
  *) echo "unexpected podman arguments: $*" >> "$TEST_UNEXPECTED"; exit 99;;
esac
STUB

cat > "$T/bin/git" <<'STUB'
#!/bin/bash
case "$*" in
  'rev-parse --abbrev-ref HEAD') echo test-branch;;
  *) echo "unexpected git arguments: $*" >> "$TEST_UNEXPECTED"; exit 99;;
esac
STUB

cat > "$T/bin/logger" <<'STUB'
#!/bin/bash
exit 0
STUB

cat > "$T/sdk/scripts/host-only/wkdev-create" <<'STUB'
#!/bin/bash
printf '%s\n' "$@" > "$TEST_CREATE_ARGS"
version="$TEST_PINNED"
while [ "$#" -gt 0 ]; do
  case "$1" in
    --version) version="$2"; shift 2;;
    *) shift;;
  esac
done
printf 'create %s\n' "$version" >> "$TEST_CALLS"
exit "$TEST_CREATE_EXIT"
STUB

chmod +x "$T/bin/"* "$T/sdk/scripts/host-only/wkdev-create"
export PATH="$T/bin:$PATH"

PASS=0; FAIL=0
ok()  { PASS=$((PASS+1)); echo "PASS: $1"; }
bad() { FAIL=$((FAIL+1)); echo "FAIL: $1"; cat "$T/output"; }

run_update() {
  : > "$TEST_CALLS"
  : > "$TEST_CREATE_ARGS"
  : > "$TEST_UNEXPECTED"
  printf 'y\n' | WKDEV_SDK="$T/sdk" WKDEV_SDK_CONTAINER_REGISTRY=ghcr.io \
    WKDEV_SDK_CONTAINER_REGISTRY_USER_NAME=igalia \
    "$T/sdk/scripts/host-only/wkdev-update" audit > "$T/output" 2>&1
  RC=$?
}

check_recreation() {
  local version="$1"
  printf '%s\n' \
    "pull ghcr.io/igalia/wkdev-sdk:$version" \
    'stop audit' 'rm audit' "create $version" > "$T/expected-calls"
  grep -E '^(pull|stop|rm|create) ' "$TEST_CALLS" > "$T/actual-calls"
  if diff -u "$T/expected-calls" "$T/actual-calls"; then
    ok "pull and recreation use $version in order"
  else
    bad "pull and recreation must use $version in order"
  fi

  printf '%s\n' --verbose --name audit --version "$version" --home "$TEST_HOME" \
    --shell /bin/bash --user developer --group developer > "$T/expected-args"
  if diff -u "$T/expected-args" "$TEST_CREATE_ARGS"; then
    ok "recreation forwards the exact version and saved settings"
  else
    bad "incorrect recreation arguments"
  fi
  if [ ! -s "$TEST_UNEXPECTED" ]; then ok "only expected stub commands ran"
  else cat "$TEST_UNEXPECTED"; bad "unexpected command"; fi
}

echo "=== unpublished pinned version falls back to the published version ==="
run_update
if [ "$RC" -eq 0 ]; then ok "fallback update succeeds"
else bad "fallback update failed with exit $RC"; fi
if grep -qF 'Falling back to the latest published version:' "$T/output"; then ok "fallback is selected"
else bad "fallback was not selected"; fi
check_recreation "$TEST_PUBLISHED"
if grep -qxF -- '-> Finished.' "$T/output"; then ok "successful update reports completion"
else bad "successful update did not report completion"; fi

echo "=== failed recreation aborts the update ==="
export TEST_CREATE_EXIT=42
run_update
if [ "$RC" -ne 0 ]; then ok "recreation failure propagates"
else bad "recreation failure returned success"; fi
if grep -qF "Cannot recreate container 'audit'" "$T/output"; then ok "recreation failure is diagnosed"
else bad "missing recreation failure diagnostic"; fi
if ! grep -qxF -- '-> Finished.' "$T/output"; then ok "failed update does not report completion"
else bad "failed update reported completion"; fi
if ! grep -qE '^(ps|images|rmi)( |$)' "$TEST_CALLS"; then ok "failed update does not proceed to image pruning"
else bad "failed update proceeded to image pruning"; fi
check_recreation "$TEST_PUBLISHED"

echo "=== pinned and published versions match ==="
export TEST_CREATE_EXIT=0 TEST_PUBLISHED="$TEST_PINNED"
run_update
if [ "$RC" -eq 0 ]; then ok "pinned-version update succeeds"
else bad "pinned-version update failed with exit $RC"; fi
if ! grep -qF 'Falling back to the latest published version:' "$T/output"; then ok "no fallback is needed"
else bad "unexpected fallback"; fi
check_recreation "$TEST_PINNED"
if grep -qxF -- '-> Finished.' "$T/output"; then ok "pinned-version update reports completion"
else bad "pinned-version update did not report completion"; fi

echo
echo "================================"
echo "RESULT: $PASS passed, $FAIL failed"
[ "$FAIL" -eq 0 ]
