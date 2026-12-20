#!/usr/bin/env bats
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
  echo stale > "$DST"
  chmod 0444 "$DST"
  run "$REPO_ROOT/tasks/fix-brew-certs"
  [ "$status" -eq 0 ] || { echo "$output"; return 1; }
  cmp "$SRC" "$DST"
  [ "$(file_mode "$DST")" = 644 ]
  [ "$(readlink "$PREFIX/etc/openssl@3/cert.pem")" = "../ca-certificates/cert.pem" ]
  [ "$(ls "$PREFIX/etc/ca-certificates")" = cert.pem ]
}

@test "a current bundle is left alone" {
  cp "$SRC" "$DST"
  run "$REPO_ROOT/tasks/fix-brew-certs"
  [ "$status" -eq 0 ]
  [[ "$output" != *"wrote"* ]] || false
}
