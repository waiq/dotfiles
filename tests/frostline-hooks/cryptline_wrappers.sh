#!/bin/sh
# Behaviour tests for the frostline-hooks wrappers, dispatch and key helper.
# op, cryptline and keyctl are stubs; nothing here talks to 1Password or the
# real kernel keyring.
set -eu

caller_path=$PATH
repo=$(CDPATH= cd -- "$(dirname -- "$0")/../.." && pwd)
wrappers="$repo/stow/frostline-hooks/.local/libexec"
tmp=$(mktemp -d)
trap 'rm -rf "$tmp"' EXIT HUP INT TERM

# Scripts under test get their own TMPDIR so the leak scan covers it.
mkdir "$tmp/scratch"
export TMPDIR="$tmp/scratch"
export CALLS="$tmp/calls"
export KEYCTL_STATE="$tmp/keyring"
export OP_KEY_REF='op://example/vault/cryptline-key'
export OP_URI_REF='op://example/vault/mongodb-uri'
# The op stub recognises these fixed refs, whatever the scripts export.
export TEST_KEY_REF="$OP_KEY_REF" TEST_URI_REF="$OP_URI_REF"
# Valid Cryptline key shape: 44 characters of standard Base64, 32 bytes.
export TEST_KEY='ZnJvc3RsaW5lLXRlc3Qta2V5LTAxMjM0NTY3ODlhYmM='
# Same shape, different bytes: a key that was rotated in 1Password.
export ROTATED_KEY='cm90YXRlZC10ZXN0LWtleS0wMTIzNDU2Nzg5YWJjZGU='
export PROVIDER_SECRET='provider-secret-marker'
export KEY_SECRET='key-secret-marker'
user_ring=1

# --- sandboxed PATH: stubs plus the few system tools the scripts need -------
mkdir -p "$tmp/bin" "$tmp/keyctl-bin" "$tmp/sys"
for tool in sh env cat grep sed wc head tail tr cut dirname basename mktemp \
    rm mkdir touch chmod sha256sum base64 find sort dd date ln; do
    path=$(command -v "$tool") || { echo "missing test dependency: $tool" >&2; exit 1; }
    ln -s "$path" "$tmp/sys/$tool"
done

cat >"$tmp/bin/op" <<'STUB'
#!/bin/sh
printf 'op:%s\n' "$*" >>"$CALLS"
if [ "${FAIL_PROVIDER-}" = yes ]; then
  echo "provider leaked $PROVIDER_SECRET" >&2
  exit 41
fi
if [ "$*" = "read $TEST_KEY_REF" ]; then
  case "${OP_KEY_FAIL-}" in
    not-found)
      echo "[ERROR] 2026/12/29 12:00:00 could not read secret '$TEST_KEY_REF': \"cryptline-key\" isn't an item in the \"vault\" vault ($KEY_SECRET)" >&2
      exit 1 ;;
    auth)
      echo "[ERROR] 2026/12/29 12:00:00 authorization prompt dismissed, please try again ($KEY_SECRET)" >&2
      exit 1 ;;
    other)
      echo "key read leaked $KEY_SECRET" >&2
      exit 41 ;;
  esac
  printf '%s\n' "${OP_KEY_VALUE:-$TEST_KEY}"
  exit 0
fi
case "$*" in
  "read $TEST_URI_REF") printf 'mongodb://placeholder\n' ;;
  *) exit 41 ;;
esac
STUB

cat >"$tmp/bin/cryptline" <<'STUB'
#!/bin/sh
printf 'cryptline:%s\n' "$1" >>"$CALLS"
input=$(cat; printf x)
input=${input%x}
printf '%s' "$input" | sha256sum >>"$CALLS.inputs"
test "${CRYPTLINE_KEY-}" = "${CRYPTLINE_ACCEPTS:-$TEST_KEY}" || exit 42
if [ "${FAIL_ENCRYPT-}" = yes ] && [ "$1" = encrypt ]; then
  echo "encrypt leaked $CRYPTLINE_KEY $KEY_SECRET" >&2
  exit 43
fi
if [ "${FAIL_DECRYPT-}" = yes ] && [ "$1" = decrypt ]; then
  echo "decrypt leaked $CRYPTLINE_KEY $KEY_SECRET" >&2
  exit 44
fi
nl='
'
value=${input%%"$nl"*}
case "$1" in
  encrypt) printf 'cryptline:%s\n' "$value" ;;
  decrypt) case "$value" in cryptline:*) printf '%s\n' "${value#cryptline:}" ;; *) exit 43 ;; esac ;;
  *) exit 44 ;;
esac
STUB

# File-backed keyctl. Keys and keyrings share one id space:
#   $KEYCTL_STATE/keys/<id>/{desc,payload,perm,expiry}
#   $KEYCTL_STATE/rings/<id>/<key-id>   (membership)
# Ring 1 is the user keyring (@u); ring 2 is the caller's session (@s).
# KEYCTL_FAIL lists failing operations (e.g. "setperm timeout link ring");
# "ring" makes the user keyring unreachable; "readback" makes pipe fail once
# a key has been linked into the user keyring. A file named pipe-fail-once
# makes the next pipe fail. FAKE_NOW is the clock for expiry.
cat >"$tmp/keyctl-bin/keyctl" <<'STUB'
#!/bin/sh
set -eu
st=$KEYCTL_STATE
printf 'keyctl:%s\n' "$*" >>"$CALLS"
now=${FAKE_NOW:-1000}
fail() { echo "keyctl: $1" >&2; exit 1; }
knob() { case " ${KEYCTL_FAIL-} " in *" $1 "*) return 0 ;; esac; return 1; }
new_id() { n=$(cat "$st/next"); echo $((n + 1)) >"$st/next"; echo "$n"; }
resolve() {
  case $1 in
    @u) r=1 ;;
    @s) r=${FAKE_SESSION:-2} ;;
    *) r=$1 ;;
  esac
  if [ "$r" = 1 ] && knob ring; then fail "Permission denied"; fi
  [ -d "$st/rings/$r" ] || fail "Required key not available"
  echo "$r"
}
expired() {
  e=$(cat "$st/keys/$1/expiry")
  [ -n "$e" ] && [ "$now" -ge "$e" ]
}
link_into() {  # displaces a same-description key, like the kernel
  for m in "$st/rings/$2"/*; do
    [ -e "$m" ] || continue
    [ "$(cat "$st/keys/${m##*/}/desc")" = "$(cat "$st/keys/$1/desc")" ] && rm -f "$m"
  done
  touch "$st/rings/$2/$1"
}
gc() {
  for k in "$st/keys"/*; do
    [ -e "$k" ] || continue
    linked=no
    for m in "$st/rings"/*/"${k##*/}"; do [ -e "$m" ] && linked=yes; done
    [ "$linked" = yes ] || rm -rf "$k"
  done
}
cmd=$1
shift
case $cmd in
  add) touch "$st/add-used"; fail "fake keyctl refuses add: key material in argv" ;;
  describe) r=$(resolve "$1"); echo "$r: alswrv-----v------------  1000  1000 keyring: ring$r" ;;
  search)
    r=$(resolve "$1")
    for m in "$st/rings/$r"/*; do
      [ -e "$m" ] || continue
      k=${m##*/}
      if [ "$(cat "$st/keys/$k/desc")" = "$3" ]; then
        expired "$k" && fail "Key has expired"
        echo "$k"
        exit 0
      fi
    done
    fail "Required key not available" ;;
  pipe)
    if [ -e "$st/pipe-fail-once" ]; then rm -f "$st/pipe-fail-once"; fail "Key has expired"; fi
    if knob readback && [ -e "$st/rings/1/$1" ]; then fail "Permission denied"; fi
    [ -d "$st/keys/$1" ] || fail "Required key not available"
    expired "$1" && fail "Key has expired"
    cat "$st/keys/$1/payload" ;;
  padd)
    knob padd && fail "Disk quota exceeded"
    r=$(resolve "$3")
    k=$(new_id)
    mkdir "$st/keys/$k"
    cat >"$st/keys/$k/payload"
    printf '%s' "$2" >"$st/keys/$k/desc"
    echo 0x3f010000 >"$st/keys/$k/perm"
    : >"$st/keys/$k/expiry"
    link_into "$k" "$r"
    echo "$k" ;;
  timeout)
    knob timeout && fail "Permission denied"
    [ -d "$st/keys/$1" ] || fail "Required key not available"
    if [ "$2" = 0 ]; then : >"$st/keys/$1/expiry"; else echo $((now + $2)) >"$st/keys/$1/expiry"; fi ;;
  setperm)
    knob setperm && fail "Permission denied"
    [ -d "$st/keys/$1" ] || fail "Required key not available"
    echo "$2" >"$st/keys/$1/perm" ;;
  link)
    knob link && fail "Permission denied"
    r=$(resolve "$2")
    link_into "$1" "$r" ;;
  unlink)
    r=$(resolve "$2")
    [ -e "$st/rings/$r/$1" ] || fail "No such file or directory"
    rm -f "$st/rings/$r/$1"
    gc ;;
  session)
    [ "$1" = - ] || fail "fake keyctl supports only anonymous sessions"
    shift
    s=$(new_id)
    mkdir "$st/rings/$s"
    echo "Joined session keyring: $s"
    rc=0
    FAKE_SESSION=$s "$@" || rc=$?
    rm -rf "$st/rings/$s"
    gc
    exit "$rc" ;;
  *) fail "fake keyctl: unsupported command $cmd" ;;
esac
STUB
# mktemp is logged so tests can prove a wrapper never buffers input on disk.
real_mktemp=$(command -v mktemp)
rm "$tmp/sys/mktemp"
cat >"$tmp/sys/mktemp" <<STUB
#!/bin/sh
printf 'mktemp:%s\n' "\$*" >>"\$CALLS"
exec "$real_mktemp" "\$@"
STUB
chmod +x "$tmp/sys/mktemp"
chmod +x "$tmp/bin/op" "$tmp/bin/cryptline" "$tmp/keyctl-bin/keyctl"

path_with_keyctl="$tmp/bin:$tmp/keyctl-bin:$wrappers:$tmp/sys"
path_without_keyctl="$tmp/bin:$wrappers:$tmp/sys"
# No op at all: only keyctl, the scripts and system tools (no cryptline either).
path_without_op="$tmp/keyctl-bin:$wrappers:$tmp/sys"
export PATH="$path_with_keyctl"
# Never let the real 1Password CLI run from this test.
[ "$(command -v op)" = "$tmp/bin/op" ] || { echo "sandbox resolves the wrong op" >&2; exit 1; }
if PATH=$path_without_op command -v op >/dev/null 2>&1; then
  echo "sandbox without op still finds an op" >&2
  exit 1
fi

# --- helpers -----------------------------------------------------------------
reset_state() {
  if [ -e "$KEYCTL_STATE/add-used" ]; then fail_test "keyctl add was used (key in argv)"; fi
  if [ -e "$CALLS" ]; then cat "$CALLS" >>"$tmp/all-calls"; fi
  rm -rf "$KEYCTL_STATE"
  mkdir -p "$KEYCTL_STATE/keys" "$KEYCTL_STATE/rings/1" "$KEYCTL_STATE/rings/2"
  echo 100 >"$KEYCTL_STATE/next"
  : >"$CALLS"
  : >"$CALLS.inputs"
  unset KEYCTL_FAIL FAKE_NOW OP_KEY_FAIL OP_KEY_VALUE FROSTLINE_CRYPTLINE_KEY_TTL \
    FAIL_ENCRYPT FAIL_DECRYPT FAIL_PROVIDER CRYPTLINE_ACCEPTS 2>/dev/null || :
  PATH="$path_with_keyctl"
}
fail_test() { echo "FAIL: $*" >&2; exit 1; }
count_calls() { grep -c -x -F "$1" "$CALLS" || :; }
key_reads() { count_calls "op:read $OP_KEY_REF"; }
cached_key_id() {  # the one key linked into the user keyring, if any
  for m in "$KEYCTL_STATE/rings/$user_ring"/*; do
    [ -e "$m" ] && { echo "${m##*/}"; return 0; }
  done
  return 1
}
key_count() { find "$KEYCTL_STATE/keys" -mindepth 1 -maxdepth 1 | wc -l | tr -d ' '; }
expect_eq() {  # label actual expected
  [ "$2" = "$3" ] || fail_test "$1: got '$2', want '$3'"
}

# --- cold miss fills the cache; warm hit skips 1Password ---------------------
reset_state
out=$(printf 'cryptline:cold\n' | frostline-cryptline-get-after)
expect_eq "cold get-after output" "$out" cold
expect_eq "cold miss key reads" "$(key_reads)" 1
id=$(cached_key_id) || fail_test "cold miss cached nothing in @u"
expect_eq "cached payload" "$(cat "$KEYCTL_STATE/keys/$id/payload")" "$TEST_KEY"
expect_eq "cached perm" "$(cat "$KEYCTL_STATE/keys/$id/perm")" 0x3f0b0000
expect_eq "cached expiry" "$(cat "$KEYCTL_STATE/keys/$id/expiry")" $((1000 + 28800))
grep -q '^keyctl:session - ' "$CALLS" || fail_test "key was not staged in an anonymous session"
out=$(printf 'cryptline:warm\n' | frostline-cryptline-get-after)
expect_eq "warm get-after output" "$out" warm
expect_eq "warm hit key reads" "$(key_reads)" 1

# --- TTL is configurable; an invalid TTL fails closed -------------------------
reset_state
FROSTLINE_CRYPTLINE_KEY_TTL=60 frostline-cryptline-key </dev/null >/dev/null
id=$(cached_key_id) || fail_test "TTL fill cached nothing"
expect_eq "configured expiry" "$(cat "$KEYCTL_STATE/keys/$id/expiry")" 1060
for bad_ttl in 0 -5 abc 1.5 '8h' ' 60'; do
  reset_state
  FROSTLINE_CRYPTLINE_KEY_TTL=$bad_ttl frostline-cryptline-key </dev/null \
    >"$tmp/ttl.stdout" 2>"$tmp/ttl.stderr" && fail_test "TTL '$bad_ttl' accepted"
  test ! -s "$tmp/ttl.stdout" || fail_test "TTL '$bad_ttl' printed output"
  grep -q 'FROSTLINE_CRYPTLINE_KEY_TTL' "$tmp/ttl.stderr" || fail_test "TTL '$bad_ttl' error unclear"
  expect_eq "TTL '$bad_ttl' key reads" "$(key_reads)" 0
  expect_eq "TTL '$bad_ttl' keys" "$(key_count)" 0
done

# --status and --purge don't need a TTL, so a bad one doesn't block them.
reset_state
frostline-cryptline-key </dev/null >/dev/null
: >"$tmp/proc-keys-ttl"
FROSTLINE_CRYPTLINE_PROC_KEYS="$tmp/proc-keys-ttl" FROSTLINE_CRYPTLINE_KEY_TTL=abc \
  frostline-cryptline-key --status </dev/null >/dev/null 2>&1 || fail_test "--status refused a bad TTL"
FROSTLINE_CRYPTLINE_KEY_TTL=abc frostline-cryptline-key --purge </dev/null >/dev/null 2>&1 ||
  fail_test "--purge refused a bad TTL"
expect_eq "purge with bad TTL keys" "$(key_count)" 0
FROSTLINE_CRYPTLINE_KEY_TTL=abc frostline-cryptline-key --warm </dev/null >/dev/null 2>&1 &&
  fail_test "--warm accepted a bad TTL"
expect_eq "warm with bad TTL key reads" "$(key_reads)" 1

# --- expiry and a pipe failure after search are a miss, once -----------------
reset_state
FROSTLINE_CRYPTLINE_KEY_TTL=60 FAKE_NOW=1000 frostline-cryptline-key </dev/null >/dev/null
out=$(FROSTLINE_CRYPTLINE_KEY_TTL=60 FAKE_NOW=1059 frostline-cryptline-key </dev/null)
expect_eq "before expiry key reads" "$(key_reads)" 1
out=$(FROSTLINE_CRYPTLINE_KEY_TTL=60 FAKE_NOW=1060 frostline-cryptline-key </dev/null)
expect_eq "after expiry output" "$out" "$TEST_KEY"
expect_eq "after expiry key reads" "$(key_reads)" 2
id=$(cached_key_id) || fail_test "refill after expiry cached nothing"
expect_eq "refilled expiry" "$(cat "$KEYCTL_STATE/keys/$id/expiry")" 1120
touch "$KEYCTL_STATE/pipe-fail-once"
out=$(FAKE_NOW=1061 frostline-cryptline-key </dev/null)
expect_eq "pipe failure output" "$out" "$TEST_KEY"
expect_eq "pipe failure key reads" "$(key_reads)" 3

# --- op failure: nonzero, redacted, distinct, nothing cached -----------------
assert_key_failure() {  # label expected-stderr-pattern
  frostline-cryptline-key </dev/null >"$tmp/$1.stdout" 2>"$tmp/$1.stderr" &&
    fail_test "$1: helper unexpectedly succeeded"
  test ! -s "$tmp/$1.stdout" || fail_test "$1: helper printed output"
  grep -q "$2" "$tmp/$1.stderr" || fail_test "$1: stderr does not match '$2'"
  expect_eq "$1 stderr lines" "$(wc -l <"$tmp/$1.stderr" | tr -d ' ')" 1
  case "$(cat "$tmp/$1.stderr")" in
    *"$KEY_SECRET"*|*"$TEST_KEY"*|*'op://'*|*'[ERROR]'*) fail_test "$1: stderr leaked op output" ;;
  esac
  expect_eq "$1 keys" "$(key_count)" 0
}
reset_state
OP_KEY_FAIL=not-found assert_key_failure op-not-found 'not found in 1Password'
grep -q -F "check OP_KEY_REF in ${XDG_CONFIG_HOME:-$HOME/.config}/frostline/cryptline.env" "$tmp/op-not-found.stderr" ||
  fail_test "not-found error does not name the env file"
OP_KEY_FAIL=auth assert_key_failure op-auth '1Password authorization failed'
OP_KEY_FAIL=other assert_key_failure op-other '1Password read failed'
grep -q -- '--warm' "$tmp/op-auth.stderr" || fail_test "auth failure does not point to --warm"

# Missing op CLI is its own failure, not "reference not found".
reset_state
PATH="$path_without_op" assert_key_failure no-op '1Password CLI (op) not found'
grep -q 'install' "$tmp/no-op.stderr" || fail_test "no-op error does not name the next step"
if grep -q 'not found in 1Password' "$tmp/no-op.stderr"; then fail_test "missing op reported as missing reference"; fi

# --- a key of the wrong shape is never cached --------------------------------
for bad_key in 'ZmFrZS1rZXk=' 'ZnJvc3RsaW5lLXRlc3Qta2V5LTAxMjM0NTY3ODlhYmM' \
    'ZnJvc3RsaW5lLXRlc3Qta2V5LTAxMjM0NTY3ODlhYm!=' 'ZnJvc3RsaW5lLXRlc3Qta2V5LTAxMjM0NTY3ODlhY==='; do
  reset_state
  OP_KEY_VALUE=$bad_key assert_key_failure "bad-key" 'not a valid Cryptline key'
done

# --- cache unavailable: uncached op fallback, one warning, no partial key ----
assert_fallback() {  # label
  out=$(frostline-cryptline-key </dev/null 2>"$tmp/$1.stderr") || fail_test "$1: fallback failed"
  expect_eq "$1 output" "$out" "$TEST_KEY"
  expect_eq "$1 stderr lines" "$(wc -l <"$tmp/$1.stderr" | tr -d ' ')" 1
  grep -q 'warning: key cache unavailable' "$tmp/$1.stderr" || fail_test "$1: no fallback warning"
  grep -q 'check with frostline-cryptline-key --status' "$tmp/$1.stderr" || fail_test "$1: warning lacks next step"
  case "$(cat "$tmp/$1.stderr")" in
    *"$TEST_KEY"*|*'op://'*) fail_test "$1: warning leaked secret material" ;;
  esac
  expect_eq "$1 keys left" "$(key_count)" 0
}
for knob in setperm timeout link padd readback; do
  reset_state
  KEYCTL_FAIL=$knob assert_fallback "store-$knob"
  expect_eq "store-$knob key reads" "$(key_reads)" 1
done
reset_state
KEYCTL_FAIL=ring assert_fallback unreachable-ring
reset_state
PATH="$path_without_keyctl" assert_fallback no-keyctl
grep -q 'keyctl not found' "$tmp/no-keyctl.stderr" || fail_test "no-keyctl warning lacks cause"
PATH="$path_without_keyctl" assert_fallback no-keyctl-again
expect_eq "no-keyctl key reads" "$(key_reads)" 2
reset_state
PATH="$path_without_keyctl" OP_KEY_FAIL=auth assert_key_failure fallback-op-auth '1Password authorization failed'
reset_state
KEYCTL_FAIL=setperm OP_KEY_FAIL=not-found assert_key_failure fallback-op-missing 'not found in 1Password'
# A fallback key still decrypts through the wrapper.
reset_state
out=$(printf 'cryptline:degraded\n' | PATH="$path_without_keyctl" frostline-cryptline-get-after 2>/dev/null)
expect_eq "degraded get-after" "$out" degraded

# --- operator modes: --warm, --status, --purge never print the key ----------
# /proc/keys lists the cached key with the kernel's coarse remaining time.
fake_proc_keys() {  # remaining-time column for the cached key
  id=$(cached_key_id) || fail_test "fake_proc_keys: nothing cached"
  printf '%08x I--Q---     1 %-5s 3f0b0000  1000  1000 user      %s: 44\n' \
    "$id" "$1" "$(cat "$KEYCTL_STATE/keys/$id/desc")" >"$tmp/proc-keys"
}
export FROSTLINE_CRYPTLINE_PROC_KEYS="$tmp/proc-keys"
run_mode() {  # label mode... ; captures stdout/stderr/status, checks for leaks
  label=$1
  shift
  rc=0
  frostline-cryptline-key "$@" </dev/null >"$tmp/$label.stdout" 2>"$tmp/$label.stderr" || rc=$?
  case "$(cat "$tmp/$label.stdout" "$tmp/$label.stderr")" in
    *"$TEST_KEY"*|*"$ROTATED_KEY"*|*'op://'*|*"$KEY_SECRET"*) fail_test "$label printed secret material" ;;
  esac
  echo "$rc" >"$tmp/$label.rc"
}
mode_rc() { cat "$tmp/$1.rc"; }
mode_out() { cat "$tmp/$1.stdout"; }

reset_state
: >"$tmp/proc-keys"
run_mode status-cold --status
expect_eq "status cold rc" "$(mode_rc status-cold)" 1
expect_eq "status cold" "$(mode_out status-cold)" "not cached; run frostline-cryptline-key --warm"
run_mode warm --warm
expect_eq "warm rc" "$(mode_rc warm)" 0
expect_eq "warm key reads" "$(key_reads)" 1
grep -q 'cached for 28800s' "$tmp/warm.stdout" || fail_test "warm confirmation lacks expiry"
expect_eq "warm lines" "$(wc -l <"$tmp/warm.stdout" | tr -d ' ')" 1
id=$(cached_key_id) || fail_test "warm cached nothing"
expect_eq "warm perm" "$(cat "$KEYCTL_STATE/keys/$id/perm")" 0x3f0b0000
fake_proc_keys 7h
run_mode status-warm --status
expect_eq "status warm rc" "$(mode_rc status-warm)" 0
expect_eq "status warm" "$(mode_out status-warm)" "cached, expires in 7h"
fake_proc_keys 42s
run_mode status-soon --status
expect_eq "status soon" "$(mode_out status-soon)" "cached, expires in 42s"
expect_eq "status key reads" "$(key_reads)" 1
# --warm refetches and restarts the TTL even when a key is cached.
FAKE_NOW=2000 run_mode warm-again --warm
expect_eq "warm again key reads" "$(key_reads)" 2
id=$(cached_key_id) || fail_test "warm again cached nothing"
expect_eq "warm again expiry" "$(cat "$KEYCTL_STATE/keys/$id/expiry")" $((2000 + 28800))
run_mode purge --purge
expect_eq "purge rc" "$(mode_rc purge)" 0
expect_eq "purge keys" "$(key_count)" 0
run_mode purge-again --purge
expect_eq "purge again rc" "$(mode_rc purge-again)" 0
run_mode status-purged --status
expect_eq "status purged rc" "$(mode_rc status-purged)" 1
expect_eq "status purged" "$(mode_out status-purged)" "not cached; run frostline-cryptline-key --warm"

# Degraded mode is visible in --status, with its cause.
reset_state
PATH="$path_without_keyctl" run_mode status-no-keyctl --status
expect_eq "status no keyctl rc" "$(mode_rc status-no-keyctl)" 2
expect_eq "status no keyctl" "$(mode_out status-no-keyctl)" \
  "keyring unavailable (uncached): keyctl not found; install keyutils (home-manager base.nix) and re-apply Home Manager"
KEYCTL_FAIL=ring run_mode status-unreachable --status
expect_eq "status unreachable rc" "$(mode_rc status-unreachable)" 2
grep -q -x -F 'keyring unavailable (uncached): cannot reach keyring @u; run from a normal terminal (see README "Where it works")' \
  "$tmp/status-unreachable.stdout" ||
  fail_test "unreachable status lacks cause"
# --purge cannot promise anything without a usable keyring.
PATH="$path_without_keyctl" run_mode purge-no-keyctl --purge
expect_eq "purge without keyctl rc" "$(mode_rc purge-no-keyctl)" 2
expect_eq "purge without keyctl" "$(mode_out purge-no-keyctl)" \
  "keyring unavailable here (keyctl not found); nothing purged"
KEYCTL_FAIL=ring run_mode purge-unreachable --purge
expect_eq "purge unreachable rc" "$(mode_rc purge-unreachable)" 2
grep -q -x -F 'keyring unavailable here (cannot reach keyring @u); nothing purged' "$tmp/purge-unreachable.stdout" ||
  fail_test "unreachable purge does not say nothing was purged"
# --warm fails when it cannot cache, and on op failure.
KEYCTL_FAIL=setperm run_mode warm-store-fails --warm
[ "$(mode_rc warm-store-fails)" -ne 0 ] || fail_test "warm succeeded without caching"
grep -q 'keyring unavailable' "$tmp/warm-store-fails.stderr" || fail_test "warm store failure unclear"
expect_eq "warm store failure keys" "$(key_count)" 0
reset_state
PATH="$path_without_keyctl" run_mode warm-no-keyctl --warm
[ "$(mode_rc warm-no-keyctl)" -ne 0 ] || fail_test "warm succeeded without keyctl"
grep -q 'install keyutils (home-manager base.nix) and re-apply Home Manager' "$tmp/warm-no-keyctl.stderr" ||
  fail_test "warm without keyctl does not name the fix"
expect_eq "warm without keyctl key reads" "$(key_reads)" 0
reset_state
OP_KEY_FAIL=auth run_mode warm-auth --warm
[ "$(mode_rc warm-auth)" -ne 0 ] || fail_test "warm succeeded on op failure"
grep -q '1Password authorization failed' "$tmp/warm-auth.stderr" || fail_test "warm auth failure unclear"
run_mode bad-mode --bogus
expect_eq "bad mode rc" "$(mode_rc bad-mode)" 2

# On a terminal the default mode refuses: it prints the raw key for hooks only.
script_bin=$(PATH=$caller_path command -v script || :)
if [ -z "$script_bin" ]; then
  printf 'skipped terminal refusal test: script(1) not installed\n'
else
  reset_state
  rc=0
  SHELL=/bin/sh "$script_bin" -q -e -c 'frostline-cryptline-key' /dev/null \
    </dev/null >"$tmp/tty.out" 2>&1 || rc=$?
  expect_eq "terminal refusal rc" "$rc" 2
  grep -q 'prints the raw key for hooks only; use --status or --warm' "$tmp/tty.out" ||
    fail_test "terminal refusal message missing"
  if grep -q -F -- "$TEST_KEY" "$tmp/tty.out"; then fail_test "terminal refusal printed the key"; fi
  expect_eq "terminal refusal key reads" "$(key_reads)" 0
  rm -f "$tmp/tty.out"
fi

# Run by hand, the helper loads the refs from the local env file.
reset_state
mkdir -p "$tmp/config/frostline"
cat >"$tmp/config/frostline/cryptline.env" <<ENV
OP_URI_REF='$OP_URI_REF'
OP_KEY_REF='$OP_KEY_REF'
ENV
env -u OP_KEY_REF XDG_CONFIG_HOME="$tmp/config" frostline-cryptline-key --warm </dev/null >/dev/null
expect_eq "env-file warm key reads" "$(key_reads)" 1
reset_state
env -u OP_KEY_REF XDG_CONFIG_HOME="$tmp/no-config" frostline-cryptline-key --status </dev/null \
  >/dev/null 2>"$tmp/no-ref.stderr" && fail_test "status without refs succeeded"
grep -q 'OP_KEY_REF' "$tmp/no-ref.stderr" || fail_test "missing-ref error unclear"

# --- legacy wrapper behaviour -------------------------------------------------
reset_state
before=$(printf 'mongodb://caller\n' | frostline-cryptline-get-before)
expect_eq "get-before miss" "$before" 'cryptline:mongodb://caller'
after=$(printf 'cryptline:cached\n' | frostline-cryptline-get-after)
expect_eq "get-after" "$after" cached
hit=$(printf 'cryptline:already-encrypted\n' | frostline-cryptline-get-before)
expect_eq "get-before hit" "$hit" 'cryptline:already-encrypted'
miss=$(frostline-cryptline-get-miss)
expect_eq "get-miss" "$miss" 'mongodb://placeholder'
put=$(printf 'refresh-candidate\n' | frostline-cryptline-put-before)
expect_eq "put-before" "$put" 'cryptline:refresh-candidate'
expect_eq "key reads across wrappers" "$(key_reads)" 1
expect_eq "uri reads" "$(count_calls "op:read $OP_URI_REF")" 1

assert_failure_is_redacted() {
  label=$1
  shift
  stdout_file="$tmp/$label.stdout"
  stderr_file="$tmp/$label.stderr"
  "$@" >"$stdout_file" 2>"$stderr_file" && fail_test "$label unexpectedly succeeded"
  test ! -s "$stdout_file" || fail_test "$label produced fallback stdout"
  case "$(cat "$stderr_file")" in
    *"$PROVIDER_SECRET"*|*"$KEY_SECRET"*|*"$TEST_KEY"*|*'op://'*)
      fail_test "$label leaked secret material in diagnostics" ;;
  esac
}

reset_state
FAIL_PROVIDER=yes
export FAIL_PROVIDER
assert_failure_is_redacted provider frostline-cryptline-get-miss
grep -q '^frostline-cryptline-get-miss: ' "$tmp/provider.stderr" || fail_test "get-miss error lacks its name"
reset_state
OP_KEY_FAIL=other
export OP_KEY_FAIL
assert_failure_is_redacted key-read frostline-cryptline-get-after <<'INPUT'
cryptline:secret-plaintext-marker
INPUT
reset_state
FAIL_ENCRYPT=yes
export FAIL_ENCRYPT
assert_failure_is_redacted encrypt frostline-cryptline-put-before <<'INPUT'
secret-plaintext-marker
INPUT
reset_state
FAIL_DECRYPT=yes
export FAIL_DECRYPT
assert_failure_is_redacted decrypt frostline-cryptline-get-after <<'INPUT'
cryptline:secret-plaintext-marker
INPUT
reset_state

# --- a stale cached key is purged and refetched exactly once ---------------
reset_state
frostline-cryptline-key </dev/null >/dev/null             # cache TEST_KEY
export OP_KEY_VALUE="$ROTATED_KEY" CRYPTLINE_ACCEPTS="$ROTATED_KEY"
out=$(printf 'cryptline:rotated\n' | frostline-cryptline-get-after)
expect_eq "stale retry output" "$out" rotated
expect_eq "stale retry key reads" "$(key_reads)" 2
expect_eq "stale retry decrypt attempts" "$(count_calls cryptline:decrypt)" 2
id=$(cached_key_id) || fail_test "stale retry left no cached key"
expect_eq "stale retry recached" "$(cat "$KEYCTL_STATE/keys/$id/payload")" "$ROTATED_KEY"
out=$(printf 'cryptline:warm-again\n' | frostline-cryptline-get-after)
expect_eq "after stale retry key reads" "$(key_reads)" 2

# Still bad after the retry: hook error, no ciphertext fallback.
reset_state
CRYPTLINE_ACCEPTS="$ROTATED_KEY"
export CRYPTLINE_ACCEPTS
assert_failure_is_redacted still-bad frostline-cryptline-get-after <<'INPUT'
cryptline:secret-plaintext-marker
INPUT
expect_eq "still-bad decrypt attempts" "$(count_calls cryptline:decrypt)" 2
grep -q '^frostline-cryptline-get-after: ' "$tmp/still-bad.stderr" || fail_test "get-after error lacks its name"
expect_eq "still-bad key reads" "$(key_reads)" 2

# The retry decrypts exactly the bytes the first attempt saw.
reset_state
frostline-cryptline-key </dev/null >/dev/null
export OP_KEY_VALUE="$ROTATED_KEY" CRYPTLINE_ACCEPTS="$ROTATED_KEY"
original=$(printf 'cryptline:replay-me\n\n' | sha256sum)
out=$(printf 'cryptline:replay-me\n\n' | frostline-cryptline-get-after)
expect_eq "replay output" "$out" replay-me
expect_eq "replay inputs seen" "$(wc -l <"$CALLS.inputs" | tr -d ' ')" 2
expect_eq "replay distinct inputs" "$(sort -u "$CALLS.inputs" | wc -l | tr -d ' ')" 1
expect_eq "replay input bytes" "$(head -n 1 "$CALLS.inputs")" "$original"

# --- get-before keeps the miss candidate in memory --------------------------
reset_state
out=$(printf 'mongodb://caller\n' | frostline-cryptline-get-before)
expect_eq "in-memory get-before miss" "$out" 'cryptline:mongodb://caller'
out=$(printf 'cryptline:already\n' | frostline-cryptline-get-before)
expect_eq "in-memory get-before hit" "$out" 'cryptline:already'
if grep -q '^mktemp:' "$CALLS"; then fail_test "get-before created a temp file"; fi
[ -z "$(find "$TMPDIR" -mindepth 1)" ] || fail_test "get-before left files in TMPDIR"

# --- encrypt paths never retry -----------------------------------------------
for wrapper in frostline-cryptline-get-before frostline-cryptline-put-before; do
  reset_state
  FAIL_ENCRYPT=yes
  export FAIL_ENCRYPT
  assert_failure_is_redacted "no-retry-$wrapper" "$wrapper" <<'INPUT'
secret-plaintext-marker
INPUT
  expect_eq "$wrapper encrypt attempts" "$(count_calls cryptline:encrypt)" 1
  grep -q "^$wrapper: " "$tmp/no-retry-$wrapper.stderr" || fail_test "$wrapper error lacks its name"
  expect_eq "$wrapper key reads" "$(key_reads)" 1
done
reset_state

# --- dispatch reads the refs from the local env file, not from the caller ----
dispatch() {
  env -u OP_KEY_REF -u OP_URI_REF XDG_CONFIG_HOME="$tmp/config" frostline-cryptline-dispatch "$@"
}
via_dispatch=$(dispatch get-miss)
expect_eq "dispatch get-miss" "$via_dispatch" 'mongodb://placeholder'
via_dispatch=$(printf 'mongodb://caller\n' | dispatch get-before)
expect_eq "dispatch get-before" "$via_dispatch" 'cryptline:mongodb://caller'
via_dispatch=$(printf 'cryptline:cached\n' | dispatch get-after)
expect_eq "dispatch get-after" "$via_dispatch" cached
via_dispatch=$(printf 'candidate\n' | dispatch put-before)
expect_eq "dispatch put-before" "$via_dispatch" 'cryptline:candidate'

# A TTL set in the env file applies to hooks and to the helper run by hand.
reset_state
mkdir -p "$tmp/ttl-config/frostline"
cat >"$tmp/ttl-config/frostline/cryptline.env" <<ENV
OP_URI_REF='$OP_URI_REF'
OP_KEY_REF='$OP_KEY_REF'
FROSTLINE_CRYPTLINE_KEY_TTL=90
ENV
out=$(printf 'cryptline:ttl\n' | env -u OP_KEY_REF -u OP_URI_REF XDG_CONFIG_HOME="$tmp/ttl-config" \
  frostline-cryptline-dispatch get-after)
expect_eq "env-file TTL via dispatch output" "$out" ttl
id=$(cached_key_id) || fail_test "env-file TTL via dispatch cached nothing"
expect_eq "env-file TTL via dispatch" "$(cat "$KEYCTL_STATE/keys/$id/expiry")" 1090
reset_state
env -u OP_KEY_REF XDG_CONFIG_HOME="$tmp/ttl-config" frostline-cryptline-key --warm </dev/null >/dev/null
id=$(cached_key_id) || fail_test "env-file TTL by hand cached nothing"
expect_eq "env-file TTL by hand" "$(cat "$KEYCTL_STATE/keys/$id/expiry")" 1090

assert_dispatch_refused() {
  label=$1
  config=$2
  shift 2
  env -u OP_KEY_REF -u OP_URI_REF XDG_CONFIG_HOME="$config" \
    frostline-cryptline-dispatch "$@" </dev/null >"$tmp/$label.stdout" 2>"$tmp/$label.stderr" &&
    fail_test "$label: dispatch unexpectedly succeeded"
  test ! -s "$tmp/$label.stdout" || fail_test "$label: dispatch wrote stdout"
  grep -q 'frostline-cryptline-dispatch' "$tmp/$label.stderr" ||
    fail_test "$label: dispatch error does not name itself"
  if grep -q 'op://' "$tmp/$label.stderr"; then
    fail_test "$label: dispatch error leaked a reference"
  fi
}
reset_state
assert_dispatch_refused missing-env "$tmp/no-config" get-miss
grep -q 'cryptline.env' "$tmp/missing-env.stderr" || fail_test "missing-env error does not name cryptline.env"
mkdir -p "$tmp/partial/frostline"
printf "OP_URI_REF='%s'\n" "$OP_URI_REF" >"$tmp/partial/frostline/cryptline.env"
assert_dispatch_refused incomplete-env "$tmp/partial" get-after
grep -q 'OP_KEY_REF' "$tmp/incomplete-env.stderr" || fail_test "incomplete-env error does not name OP_KEY_REF"
assert_dispatch_refused unknown-mode "$tmp/config" not-a-mode
expect_eq "refused dispatch calls" "$(wc -l <"$CALLS" | tr -d ' ')" 0

# --- leak checks --------------------------------------------------------------
reset_state
grep -q '^keyctl:' "$tmp/all-calls" || fail_test "leak check saw no keyctl calls"
if grep -q '^keyctl:add ' "$tmp/all-calls"; then fail_test "keyctl add was invoked"; fi
for secret in "$TEST_KEY" "$ROTATED_KEY" 'mongodb://placeholder' 'mongodb://caller' 'secret-plaintext-marker'; do
  if grep -q -F -- "$secret" "$tmp/all-calls"; then fail_test "argv log contains secret material"; fi
  leaked=$(grep -r -l -F --exclude-dir=keyring --exclude-dir=bin --exclude=all-calls -- "$secret" "$tmp" || :)
  [ -z "$leaked" ] || fail_test "secret material written to: $leaked"
done

# --- optional: real kernel keyring (runs only when keyctl is installed) -------
real_keyctl=$(PATH=$caller_path command -v keyctl || :)
if [ -z "$real_keyctl" ]; then
  printf 'skipped real-keyring test: keyctl not installed\n'
else
  reset_state
  unset FROSTLINE_CRYPTLINE_PROC_KEYS
  # Runs inside a fresh anonymous session; @s stands in for @u, so give it
  # the user permissions the kernel gives @u.
  cat >"$tmp/real-keyring.sh" <<'REAL'
set -eu
fail_test() { echo "FAIL (real keyring): $*" >&2; exit 1; }
keyctl setperm @s 0x3f3f0000
export FROSTLINE_CRYPTLINE_KEYRING=@s
helper=frostline-cryptline-key
frostline-cryptline-key --status >/dev/null 2>&1 && fail_test "cached before fill"
[ "$($helper </dev/null)" = "$TEST_KEY" ] || fail_test "cold read returned the wrong key"
[ "$($helper </dev/null)" = "$TEST_KEY" ] || fail_test "warm read returned the wrong key"
[ "$(grep -c -x -F "op:read $TEST_KEY_REF" "$CALLS")" = 1 ] || fail_test "warm read called op"
status=$($helper --status) || fail_test "status after fill: $status"
case $status in "cached, expires in "*) ;; *) fail_test "status after fill: $status" ;; esac
id=$(keyctl search @s user "frostline:cryptline:$(printf '%s' "$OP_KEY_REF" | sha256sum | cut -c1-16)")
line=$(grep "^$(printf '%08x' "$id") " /proc/keys) || fail_test "key not in /proc/keys"
set -- $line
[ "$5" = 3f0b0000 ] || fail_test "perm is $5"
[ "$4" != perm ] || fail_test "key has no timeout"
ring=$(keyctl describe @s | cut -d: -f1 | tr -d ' ')
# Not possessed from another session: readable, but its TTL is protected.
keyctl session - sh -c '
  [ "$(keyctl pipe "$1")" = "$TEST_KEY" ] || exit 11
  keyctl timeout "$1" 0 2>/dev/null && exit 12
  exit 0' check "$id" >/dev/null || fail_test "non-possessor access is wrong (rc=$?)"
$helper --purge >/dev/null
$helper --purge >/dev/null
$helper --status >/dev/null 2>&1 && fail_test "cached after purge"
keyctl search "$ring" user "frostline:cryptline:$(printf '%s' "$OP_KEY_REF" | sha256sum | cut -c1-16)" \
  >/dev/null 2>&1 && fail_test "key still linked after purge"
exit 0
REAL
  # Link only keyctl: its directory may also hold the real op.
  mkdir -p "$tmp/real-keyctl-bin"
  ln -s "$real_keyctl" "$tmp/real-keyctl-bin/keyctl"
  PATH="$tmp/bin:$wrappers:$tmp/real-keyctl-bin:$tmp/sys" \
    "$real_keyctl" session - sh "$tmp/real-keyring.sh" >/dev/null ||
    fail_test "real-keyring round trip failed"
  printf 'real-keyring round trip passed (%s)\n' "$real_keyctl"
fi

printf 'frostline-hooks wrapper tests passed\n'
