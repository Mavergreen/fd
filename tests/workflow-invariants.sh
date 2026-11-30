#!/bin/sh
# platform: host-agnostic
set -eu
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
R="$ROOT/.github/workflows/release.yml"
fail() { echo "FAIL: $1"; exit 1; }
code="$(grep -v '^[[:space:]]*#' "$R")"
line_of() { printf '%s\n' "$code" | grep -n -e "$1" | sed -n '1s/:.*//p'; }
has() { printf '%s\n' "$code" | grep -q -e "$1"; }

printf '%s\n' "$code" | awk '/^  pull_request:/{f=1;next} f&&/branches:/{print;exit}' | grep -q '\[main\]' \
  || fail "release.yml must build pull requests to main: Renovate's automerge waits on that check"
has 'sh build/build.sh' || fail "release.yml must build fd"
build="$(printf '%s\n' "$code" | awk '/^  build:/{f=1;print;next} /^  [a-z][a-z-]*:$/{f=0} f')"
printf '%s\n' "$build" | grep -q 'runs-on: ubuntu-latest' || fail "the build job must run on ubuntu-latest: the pinned rust's Linux toolchain targets 10.9"
if has 'runs-on: macos'; then fail "release.yml must run no macOS job: fd builds on Linux and runs on 10.9 in vm-test"; fi
printf '%s\n' "$build" | grep -q 'cargo-env.sh" components/rust' || fail "the build job must take its cargo environment from shipyard's cargo-env.sh with the pinned rust"
if has 'products: rust'; then fail "release.yml must not install the rust pkg: cargo-env.sh fetches the pinned Linux toolchain"; fi
grep -q 'compat-gate.sh' "$ROOT/build/build.sh" || fail "build.sh must gate fd as 10.9-safe before staging it"
has 'sh build/package-pkg.sh' || fail "release.yml must package fd"
has 'run-repo-tests.sh' || fail "release.yml must run the repo's tests"
if has 'rosetta'; then fail "release.yml must not use Rosetta: the shipped x86_64 fd runs on 10.9, in the vm-test job"; fi
if grep -q '^- rosetta:' "$ROOT/INGREDIENTS.md"; then fail "nothing uses Rosetta any more, so INGREDIENTS.md declares no Rosetta use"; fi
vm="$(printf '%s\n' "$code" | awk '/^  vm-test:/{f=1;print;next} /^  [a-z][a-z-]*:$/{f=0} f')"
printf '%s\n' "$vm" | grep -q 'uses: Mavergreen/mavericks-vm@v1' || fail "a vm-test job must boot Mac OS X 10.9 with Mavergreen/mavericks-vm"
printf '%s\n' "$vm" | grep -q 'needs: \[version-check, build\]' || fail "vm-test must test the pkg the build job made"
printf '%s\n' "$vm" | grep -q 'build/check-release-on-10.9.sh' || fail "vm-test must install and use the pkg on 10.9 with build/check-release-on-10.9.sh"
printf '%s\n' "$vm" | grep -q 'packages: write' || fail "vm-test needs packages: write for mavericks-vm's shared guest cache"
printf '%s\n' "$code" | awk '/^  publish:/{f=1;next} /^  [a-z][a-z-]*:$/{f=0} f&&/needs:/' | grep -q 'vm-test' \
  || fail "publish must wait for vm-test: an fd that did not run on 10.9 must not ship"
has 'check-artifact-conformance.sh' || fail "release.yml must check artifact conformance"

notes="$(line_of 'release-notes.sh')"; state="$(line_of 'release-state-record.sh')"
sign="$(line_of 'sign_and_appcast.sh')"; publish="$(line_of 'publish-release.yml')"
[ -n "$notes" ] && [ -n "$state" ] && [ -n "$sign" ] && [ -n "$publish" ] \
  || fail "release.yml must generate notes, record the state, sign the appcast and publish"
[ "$notes" -lt "$state" ] && [ "$state" -lt "$sign" ] && [ "$sign" -lt "$publish" ] \
  || fail "notes, then the state marker, then signing, then publishing: the appcast and the Release must carry the same notes"
has 'sign_and_appcast.sh" --product fd --feed-dir dist' || fail "the appcast must be fd.xml, signed by sign_and_appcast.sh"
has 'scan-for-key.yml' || fail "a signing run must scan its logs for the key before publishing"
[ -x "$ROOT/build/check-release-on-10.9.sh" ] || fail "a release needs its real-10.9 check: build/check-release-on-10.9.sh"
echo "PASS: workflow invariants"
