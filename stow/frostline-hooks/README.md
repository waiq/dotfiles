# frostline-hooks

Frostline hooks that keep `svc-discovery-api/prod/mongodb-uri` encrypted with
Cryptline in the Frostline store. The Cryptline key comes from 1Password and
is cached in the Linux kernel keyring, so warm reads don't call `op`.

- **Audience:** the owner of this machine, at an interactive desktop session.
- **Outcome:** you can install the hooks, warm and inspect the key cache, and
  fix the usual failures.

## Contents

| File (under `~/.local/libexec/`) | Role |
| --- | --- |
| `frostline-cryptline-dispatch` | Hook entry point. Loads the local refs file and runs one wrapper. |
| `frostline-cryptline-get-miss` | `get.miss` / `refresh.fetch`: reads the URI with `op` (never cached). |
| `frostline-cryptline-get-before` | `get.before`: passes tokens through, encrypts anything else in memory. |
| `frostline-cryptline-get-after` | `get.after`: decrypts; a stale cached key is purged and retried once. |
| `frostline-cryptline-put-before` | `put.before`: encrypts. Never retries. |
| `frostline-cryptline-key` | Key cache helper: print, `--warm`, `--status`, `--purge`. Also linked as `~/.local/bin/frostline-cryptline-key`. |

`hooks.yaml.example` and this README stay in the repo; `.stow-local-ignore`
keeps them out of `$HOME`.

## Install

Run every step from the repo root:

```bash
cd ~/.my/dotfiles
```

1. Install `keyutils` (it's in `home-manager/modules/base.nix`) and apply Home
   Manager as you normally do.
2. Create the local refs file. It's gitignored; never commit refs.

   ```bash
   mkdir -p stow/local/.config/frostline
   cp stow/local.example/.config/frostline/cryptline.env stow/local/.config/frostline/
   chmod 600 stow/local/.config/frostline/cryptline.env
   $EDITOR stow/local/.config/frostline/cryptline.env   # set OP_URI_REF and OP_KEY_REF
   ```

   No key in 1Password yet? Set `OP_URI_REF` now and leave `OP_KEY_REF`
   empty; [First-time setup](#first-time-setup--warm-start) step 2 fills it.

3. Stow both packages. Stow refuses to replace real files, so move
   hand-installed copies to a backup first.

   ```bash
   stow --dir stow --target "$HOME" --simulate -v frostline-hooks local
   stow --dir stow --target "$HOME" -v frostline-hooks local
   ```

4. Merge the rule from `hooks.yaml.example` into
   `~/.frostline.store/hooks.yaml`. Back the live file up first, keep any
   other rules in it, and make sure every hook has `timeout_ms: 120000`.

   ```bash
   cp -p ~/.frostline.store/hooks.yaml ~/.frostline.store/hooks.yaml.bak-$(date +%Y%m%d-%H%M%S)
   diff ~/.frostline.store/hooks.yaml stow/frostline-hooks/hooks.yaml.example
   $EDITOR ~/.frostline.store/hooks.yaml
   ```

5. Verify.

   ```bash
   frostline-cryptline-key --warm && frostline-cryptline-key --status
   # cached for 28800s (until …)
   # cached, expires in 7h
   ```

   `keyring unavailable (uncached): keyctl not found` means `keyutils` isn't
   installed yet (step 1). On a new machine without a key in 1Password yet,
   follow [First-time setup / warm start](#first-time-setup--warm-start)
   instead of this step.

## First-time setup / warm start

Do this once, after [Install](#install) steps 1–4, to create the key and
write the first encrypted record. No step prints the key or the URI. The
refs file is stowed as a symlink, so editing it later needs no restow, and
no hook runs before step 5.

1. **Generate the key straight to the clipboard.** A Cryptline key is 32
   random bytes as standard Base64: 44 characters ending in `=`. The
   installed Cryptline (flake input v0.1.0) has no `keygen` yet, so use:

   ```bash
   head -c 32 /dev/urandom | base64 | tr -d '\n' | wl-copy                     # Wayland
   head -c 32 /dev/urandom | base64 | tr -d '\n' | xclip -selection clipboard  # X11
   head -c 32 /dev/urandom | base64 | tr -d '\n' | pbcopy                      # macOS
   ```

   Once a Cryptline release with `keygen` reaches the flake, the equivalent is
   `cryptline keygen | tr -d '\n' | wl-copy` (same `xclip`/`pbcopy` variants).

   In 1Password, create a dedicated item for the key (for example a Secure
   Note), add a **concealed** (Password type) field, and paste into it. Don't
   press Generate. Avoid the Password and Login item types: they fill in a
   generated value when you create the item, and that value is a password,
   not a key; it fails with `not a valid Cryptline key`. Then clear the
   clipboard:

   ```bash
   wl-copy --clear                             # Wayland
   xclip -selection clipboard < /dev/null      # X11
   pbcopy < /dev/null                          # macOS
   ```

   A clipboard history manager may still hold the key; delete that entry too.
   Replacing the key later makes every stored token undecryptable.

2. **Point the hooks at it.** Set `OP_KEY_REF` to the new field's reference
   (`op://<vault>/<item>/<field>`) and `OP_URI_REF` to the MongoDB URI's
   reference in the refs file from [Install](#install) step 2
   (`stow/local/.config/frostline/cryptline.env`, stowed to
   `~/.config/frostline/cryptline.env`). Check what the hooks will read; this
   prints the reference and never calls `op`:

   ```bash
   ( . ~/.config/frostline/cryptline.env; echo "$OP_KEY_REF" )
   ```

3. **Check the stored shape without printing it.** This may open the
   1Password approval window:

   ```bash
   ( . ~/.config/frostline/cryptline.env
     op read "$OP_KEY_REF" | awk '{n=length($0); b=$0; gsub(/[A-Za-z0-9+\/=]/,"",b); print n" chars, "length(b)" non-Base64"}' )
   # 44 chars, 0 non-Base64
   ```

   No output means `op read` failed; read its error above. Anything else
   (for example `76 chars, 10 non-Base64`) means the field holds a password,
   not a key: go back to step 1.

4. **Warm the cache.** This reads the key from 1Password (approve if asked);
   after that, hooks get the key from the cache for the TTL:

   ```bash
   frostline-cryptline-key --warm     # cached for 28800s (until 2026-12-29 20:30)
   frostline-cryptline-key --status   # cached, expires in 7h
   ```

5. **Write the first encrypted record.** An existing plaintext record stays
   plaintext until the next write. Refresh it from 1Password through the
   hooks, then check that the newest record is a Cryptline token. The
   refresh reads the URI with `op` (the URI is never cached), so it may open
   the approval window again; the key comes from the warm cache:

   ```bash
   frostline refresh --key svc-discovery-api/prod/mongodb-uri
   # rev=… appended=true
   frostline history --key svc-discovery-api/prod/mongodb-uri --limit 1 | grep -o 'value=cryptline:v1:'
   # value=cryptline:v1:
   ```

   `history` prints the stored bytes without running hooks, so this shows
   what is on disk. `grep -o` shows only the prefix, so a record that is
   still plaintext prints nothing instead of the URI. Earlier plaintext
   records remain in the history.

6. **Daily use.** Run `frostline-cryptline-key --warm` once at the start of a
   session, and `frostline-cryptline-key --purge` when you step away. See
   [Use the key cache](#use-the-key-cache).

## Use the key cache

`frostline-cryptline-key` is on `PATH` through `~/.local/bin`. Run by hand,
it reads `OP_KEY_REF` from `~/.config/frostline/cryptline.env`.

```bash
frostline-cryptline-key --warm     # cached for 28800s (until 2026-12-29 20:30)
frostline-cryptline-key --status   # cached, expires in 7h
frostline-cryptline-key --purge    # no cached key
frostline-cryptline-key --status   # not cached; run frostline-cryptline-key --warm
```

`--status` exit codes: 0 cached, 1 not cached, 2 keyring unavailable.

- `--warm` always reads the key from 1Password and restarts the TTL. Run it
  at the start of the day so hooks never have to open the approval window.
- `--status` reports `keyring unavailable (uncached): <cause>; <next step>`
  when the cache can't be used. The remaining time is the kernel's rounded
  value from `/proc/keys` (seconds, minutes, hours or days).
- `--purge` is the "stepping away" button. Nothing else removes the key
  before the TTL runs out. When the keyring can't be used it says
  `keyring unavailable here (<cause>); nothing purged` and exits 2.
- Without an option the helper prints the raw key, for the hooks only. On a
  terminal it refuses (`prints the raw key for hooks only; use --status or
  --warm`, exit 2). No other mode prints the key.

### TTL

Set `FROSTLINE_CRYPTLINE_KEY_TTL` in `~/.config/frostline/cryptline.env` to
change the cache lifetime in seconds. The default is `28800` (8 hours). Expiry is absolute from the fill; reads don't extend it.
A value that isn't a positive integer is a configuration error, and the
helper fails without calling `op`.

## What the cache costs

- **Same-uid access without a prompt.** For the TTL, any process running as
  your user can read the key without 1Password asking. That's wider than
  `op`'s own authorization (per terminal, 10 minutes idle, 12 hours max,
  revoked when 1Password locks): the cached key is visible in every terminal
  and tmux pane and **stays readable after you lock 1Password**. Root can
  always read it.
- **Survives logout.** Since Linux 5.3 the user keyring lives as long as your
  user namespace, so the key stays until the TTL, `--purge` or a reboot. The
  `user-keyring(7)` text saying it's destroyed at logout is outdated.
- **Why the keyring anyway:** kernel-enforced expiry, unswappable kernel
  memory, and no file on disk. It doesn't isolate the key from other
  processes of the same user any better than a tmpfs file would.
- The plaintext URI and the key still pass through shell variables and
  Cryptline's `CRYPTLINE_KEY` environment variable while a hook runs.

## How the cache works

- The key is a `user` key in `@u` named
  `frostline:cryptline:<first 16 hex of sha256(OP_KEY_REF)>`, so the ref
  itself never shows in `/proc/keys`.
- On a miss the helper runs `op read "$OP_KEY_REF"`, checks the value is 44
  characters of Base64 (32 bytes), and stages it in a throw-away session
  keyring: `padd` (key on stdin, never in argv), `timeout`, `setperm
  0x3f0b0000`, then `link` into `@u`. If a hook is killed half-way, the
  unfinished key is garbage-collected with the session keyring.
- `0x3f0b0000` gives the possessor everything and your user only
  view/read/search, so a process that doesn't possess the key can read it
  but can't rewrite it or change its TTL.
- If the keyring can't be used (no `keyctl`, unreachable keyring, store
  failure) the helper still returns the key from a direct `op read` and
  prints one warning. Frostline only shows hook stderr when a hook fails, so
  use `--status` to spot this degraded mode.
- If `op read` fails, the hook fails. There is no ciphertext fallback.

## Hook timeout and the approval window

A cold cache, the uncached fallback and every URI read may open the
1Password approval window inside a hook. Frostline kills a hook when its
`timeout_ms` expires and uses 30000 ms when the field is omitted, so
`hooks.yaml.example` sets an explicit `120000` (2 minutes) on all five hooks
that may call `op`. Don't remove the field to "disable" the timeout; that
gives you 30 seconds. `timeout_ms: 0` (no timeout) needs a Frostline release
that supports it.

## Where it works

These hooks are for an interactive user at a desktop session. Cron, systemd
units, CI and other non-interactive callers are out of scope; they need their
own wrapper and credential path.

| Context | Result |
| --- | --- |
| Desktop terminal, ssh with `pam_keyinit`, tmux | Works. The key's user permissions make reads work without possession. |
| `sudo` / another uid | Different user keyring: cache miss, then the fallback. |
| systemd unit with `KeyringMode=private` | Session not linked to `@u`; reads still work through the user permissions, but this is an unsupported caller. |
| Containers, Flatpak, rootless podman | Different user namespace, so a different `@u`: always a miss. Docker's default seccomp profile blocks keyctl. |

## Troubleshooting

| Symptom | Likely cause | Fix |
| --- | --- | --- |
| `frostline-cryptline-dispatch: missing local refs file …` | `cryptline.env` not created or not stowed | Follow [Install](#install) step 2, then restow `local`. |
| `frostline-cryptline-dispatch: OP_KEY_REF is not set …` | Refs file incomplete | Set both `OP_URI_REF` and `OP_KEY_REF`. |
| `key reference not found in 1Password` | Wrong `OP_KEY_REF` | Fix the ref in `cryptline.env`. |
| `1Password authorization failed` | Approval window dismissed or timed out, or 1Password locked | Unlock 1Password, run `--warm`. |
| `1Password read failed` | Any other `op` failure | Run `--warm` in a terminal to see what `op` asks for. |
| From the hooks or `--warm`: `1Password returned a value that is not a valid Cryptline key …`. From `cryptline` run by hand: `key must be exactly 32 bytes` (v0.1.0) or `CRYPTLINE_KEY must be 32 bytes encoded as standard Base64 (44 characters); generate one with: cryptline keygen` (releases with `keygen`) | The 1Password field holds a password (often a 1Password-generated one), not a 44-character Base64 key | Generate a new key and replace the field ([First-time setup](#first-time-setup--warm-start) step 1, or `cryptline keygen` once available), then `--warm`. |
| `--status` says `keyring unavailable (uncached): keyctl not found` | `keyutils` not installed | Apply Home Manager with `keyutils`. |
| `prints the raw key for hooks only` | Ran the helper without an option in a terminal | Use `--status` or `--warm`. |
| `--status` says `cannot reach keyring @u` | Unusual launch context (see the table above) | Run from a normal terminal; check `keyctl describe @u`. |
| Every `get` is slow | Cache expired, purged or unavailable | `--status`, then `--warm`. |
| 1Password asks for approval on every `get` | The cache isn't being used | `frostline-cryptline-key --status`: `keyctl not found` → install `keyutils`; `cannot reach keyring` → run from a normal terminal. |
| `get` hangs about 2 minutes, then the hook is killed | Nobody answered the 1Password approval window before `timeout_ms` | Run `frostline-cryptline-key --warm` first, then retry. |
| `1Password CLI (op) not found` | The 1Password CLI isn't installed or not on `PATH` | Install it, then `--warm`. |
| `Cryptline decryption failed (also with a freshly fetched key)` | The stored token was encrypted with a different key | Re-put the value; check the 1Password key wasn't replaced. |
| `FROSTLINE_CRYPTLINE_KEY_TTL must be a positive integer …` | Bad TTL in the environment | Unset it or use whole seconds. |

## Tests

```bash
sh tests/frostline-hooks/cryptline_wrappers.sh
```

The test stubs `op`, `cryptline` and `keyctl` and never contacts 1Password.
When `keyctl` is installed it also runs a round trip against the real kernel
keyring inside a throw-away session. `FROSTLINE_CRYPTLINE_KEYRING` and
`FROSTLINE_CRYPTLINE_PROC_KEYS` exist for these tests only.

## See also

- `hooks.yaml.example` in this package.
- `keyrings(7)`, `keyctl(1)`.
- Spec: `agents/dotfiles/issues/frostline-keyring-key-cache/spec.md` in the vault.
