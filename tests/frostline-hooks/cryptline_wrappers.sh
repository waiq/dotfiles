#!/bin/sh
set -eu

repo=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
wrappers="$repo/stow/frostline-hooks/.local/libexec"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM
mkdir -p "$tmp/bin"
export CALLS="$tmp/calls"
export OP_KEY_REF='op://example/vault/cryptline-key'
export OP_URI_REF='op://example/vault/mongodb-uri'

cat >"$tmp/bin/op" <<'STUB'
#!/bin/sh
printf 'op:%s\n' "$*" >>"$CALLS"
if [ "${FAIL_PROVIDER-}" = yes ]; then
  echo "provider leaked $PROVIDER_SECRET" >&2
  exit 41
fi
if [ "${FAIL_KEY_READ-}" = yes ] && [ "$*" = "read $OP_KEY_REF" ]; then
  echo "key read leaked $KEY_SECRET" >&2
  exit 41
fi
case "$*" in
  "read $OP_KEY_REF") printf 'ZmFrZS1rZXk=\n' ;;
  "read $OP_URI_REF") printf 'mongodb://placeholder\n' ;;
  *) exit 41 ;;
esac
STUB
cat >"$tmp/bin/cryptline" <<'STUB'
#!/bin/sh
test "${CRYPTLINE_KEY-}" = 'ZmFrZS1rZXk=' || exit 42
if [ "${FAIL_ENCRYPT-}" = yes ] && [ "$1" = encrypt ]; then
  echo "encrypt leaked $CRYPTLINE_KEY $KEY_SECRET" >&2
  exit 43
fi
if [ "${FAIL_DECRYPT-}" = yes ] && [ "$1" = decrypt ]; then
  echo "decrypt leaked $CRYPTLINE_KEY $KEY_SECRET" >&2
  exit 44
fi
case "$1" in
  encrypt) IFS= read -r value || :; printf 'cryptline:%s\n' "$value" ;;
  decrypt) IFS= read -r value || :; case "$value" in cryptline:*) printf '%s\n' "${value#cryptline:}" ;; *) exit 43 ;; esac ;;
  *) exit 44 ;;
esac
STUB
chmod +x "$tmp/bin/op" "$tmp/bin/cryptline"
export PATH="$tmp/bin:$wrappers:$PATH"

before=$(printf 'mongodb://caller\n' | frostline-cryptline-get-before)
test "$before" = 'cryptline:mongodb://caller'
after=$(printf 'cryptline:cached\n' | frostline-cryptline-get-after)
test "$after" = cached
initial=$(printf 'cryptline:initial-fill\n' | frostline-cryptline-get-after)
test "$initial" = initial-fill
hit=$(printf 'cryptline:already-encrypted\n' | frostline-cryptline-get-before)
test "$hit" = 'cryptline:already-encrypted'
miss=$(frostline-cryptline-get-miss)
test "$miss" = 'mongodb://placeholder'
put=$(printf 'refresh-candidate\n' | frostline-cryptline-put-before)
test "$put" = 'cryptline:refresh-candidate'
test "$(grep -c "^op:read $OP_KEY_REF\$" "$CALLS")" -eq 4
test "$(grep -c "^op:read $OP_URI_REF\$" "$CALLS")" -eq 1

assert_failure_is_redacted() {
  label=$1
  shift
  stdout_file="$tmp/$label.stdout"
  stderr_file="$tmp/$label.stderr"
  "$@" >"$stdout_file" 2>"$stderr_file" && {
    echo "$label unexpectedly succeeded" >&2
    exit 1
  }
  test ! -s "$stdout_file" || {
    echo "$label produced fallback stdout" >&2
    exit 1
  }
  output=$(cat "$stderr_file")
  case "$output" in
    *"$PROVIDER_SECRET"*|*"$KEY_SECRET"*|*'ZmFrZS1rZXk='*)
      echo "$label leaked secret material in diagnostics" >&2
      exit 1
      ;;
  esac
}

export PROVIDER_SECRET='provider-secret-marker'
export KEY_SECRET='key-secret-marker'
FAIL_PROVIDER=yes
export FAIL_PROVIDER
assert_failure_is_redacted provider frostline-cryptline-get-miss
unset FAIL_PROVIDER
FAIL_KEY_READ=yes
export FAIL_KEY_READ
assert_failure_is_redacted key-read frostline-cryptline-get-after <<'INPUT'
cryptline:secret-plaintext-marker
INPUT
unset FAIL_KEY_READ
FAIL_ENCRYPT=yes
export FAIL_ENCRYPT
assert_failure_is_redacted encrypt frostline-cryptline-put-before <<'INPUT'
secret-plaintext-marker
INPUT
unset FAIL_ENCRYPT
FAIL_DECRYPT=yes
export FAIL_DECRYPT
assert_failure_is_redacted decrypt frostline-cryptline-get-after <<'INPUT'
cryptline:secret-plaintext-marker
INPUT
unset FAIL_DECRYPT

# Dispatch reads the refs from the local env file, not from the caller.
mkdir -p "$tmp/config/frostline"
cat >"$tmp/config/frostline/cryptline.env" <<ENV
OP_URI_REF='$OP_URI_REF'
OP_KEY_REF='$OP_KEY_REF'
ENV
dispatch() {
  env -u OP_KEY_REF -u OP_URI_REF XDG_CONFIG_HOME="$tmp/config" frostline-cryptline-dispatch "$@"
}
via_dispatch=$(dispatch get-miss)
test "$via_dispatch" = 'mongodb://placeholder'
via_dispatch=$(printf 'mongodb://caller\n' | dispatch get-before)
test "$via_dispatch" = 'cryptline:mongodb://caller'
via_dispatch=$(printf 'cryptline:cached\n' | dispatch get-after)
test "$via_dispatch" = cached
via_dispatch=$(printf 'candidate\n' | dispatch put-before)
test "$via_dispatch" = 'cryptline:candidate'

assert_dispatch_refused() {
  label=$1
  config=$2
  shift 2
  env -u OP_KEY_REF -u OP_URI_REF XDG_CONFIG_HOME="$config" \
    frostline-cryptline-dispatch "$@" </dev/null >"$tmp/$label.stdout" 2>"$tmp/$label.stderr" && {
    echo "$label: dispatch unexpectedly succeeded" >&2
    exit 1
  }
  test ! -s "$tmp/$label.stdout"
  grep -q 'frostline-cryptline-dispatch' "$tmp/$label.stderr" || {
    echo "$label: dispatch error does not name itself" >&2
    exit 1
  }
  if grep -q 'op://' "$tmp/$label.stderr"; then
    echo "$label: dispatch error leaked a reference" >&2
    exit 1
  fi
}
calls_before=$(wc -l <"$CALLS")
assert_dispatch_refused missing-env "$tmp/no-config" get-miss
grep -q 'cryptline.env' "$tmp/missing-env.stderr"
mkdir -p "$tmp/partial/frostline"
printf "OP_URI_REF='%s'\n" "$OP_URI_REF" >"$tmp/partial/frostline/cryptline.env"
assert_dispatch_refused incomplete-env "$tmp/partial" get-after
grep -q 'OP_KEY_REF' "$tmp/incomplete-env.stderr"
assert_dispatch_refused unknown-mode "$tmp/config" not-a-mode
test "$(wc -l <"$CALLS")" -eq "$calls_before"

printf 'wrapper success and redacted failure cases passed\n'
