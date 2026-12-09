#!/usr/bin/env bats
# tasks/fix-brew-certs gives brewed TLS clients the CA bundle a bottle's post-install step would have
# made. Pure: a made-up Homebrew prefix under the test's folder, named through FIX_BREW_CERTS_PREFIXES.
load helpers

setup() {
  PREFIX="$BATS_TEST_TMPDIR/brew"
  SRC="$PREFIX/opt/ca-certificates/share/ca-certificates/cacert.pem"
  DST="$PREFIX/etc/ca-certificates/cert.pem"
  mkdir -p "$(dirname "$SRC")" "$(dirname "$DST")" "$PREFIX/opt/openssl@3"
  echo mozilla > "$SRC"
  export FIX_BREW_CERTS_PREFIXES="$PREFIX"
}

@test "a bundle the user may not write is replaced, readable by everyone, and OpenSSL is pointed at it" {
  # The macos-15 runner image of 2026-12-07 rewrites cert.pem as root at boot, in a folder the runner
  # owns; writing into that file was refused and stopped bootstrap. Read-only stands in for root's here.
  echo stale > "$DST"
  chmod 0444 "$DST"
  run "$REPO_ROOT/tasks/fix-brew-certs"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  cmp "$SRC" "$DST"
  [ "$(file_mode "$DST")" = 644 ]
  [ "$(readlink "$PREFIX/etc/openssl@3/cert.pem")" = "../ca-certificates/cert.pem" ]
  [ "$(ls "$PREFIX/etc/ca-certificates")" = cert.pem ]   # no temporary file left beside it
}

@test "a current bundle is left alone" {
  cp "$SRC" "$DST"
  run "$REPO_ROOT/tasks/fix-brew-certs"
  [ "$status" -eq 0 ]
  [[ "$output" != *"wrote"* ]] || false
}
