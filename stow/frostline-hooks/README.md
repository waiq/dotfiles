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
| `frostline-cryptline-key` | Key cache helper: print, `--warm`, `--status`, `--purge`. |

`hooks.yaml.example` and this README stay in the repo; `.stow-local-ignore`
keeps them out of `$HOME`.

## Install

1. Install `keyutils` (it's in `home-manager/modules/base.nix`) and apply Home
   Manager as you normally do.
2. Create the local refs file. It's gitignored; never commit refs.

   ```bash
   mkdir -p stow/local/.config/frostline
   cp stow/local.example/.config/frostline/cryptline.env stow/local/.config/frostline/
   chmod 600 stow/local/.config/frostline/cryptline.env
   $EDITOR stow/local/.config/frostline/cryptline.env   # set OP_URI_REF and OP_KEY_REF
   ```

3. Stow both packages from the repo root. Stow refuses to replace real
   files, so move hand-installed copies to a backup first.

   ```bash
   stow --dir stow --target "$HOME" --simulate -v frostline-hooks local
   stow --dir stow --target "$HOME" -v frostline-hooks local
   ```

4. Copy `hooks.yaml.example` to `~/.frostline.store/hooks.yaml` if your live
   file doesn't have the 120000 ms approval windows yet.

## Use the key cache

The helper lives in `~/.local/libexec`, which isn't on `PATH`. Run by hand,
it reads `OP_KEY_REF` from `~/.config/frostline/cryptline.env`.

```bash
~/.local/libexec/frostline-cryptline-key --warm     # cached for 28800s (until 2026-12-29 20:30)
~/.local/libexec/frostline-cryptline-key --status   # cached, expires in 7h   (exit 0)
~/.local/libexec/frostline-cryptline-key --purge    # no cached key           (always exit 0)
~/.local/libexec/frostline-cryptline-key --status   # not cached              (exit 1)
```

- `--warm` always reads the key from 1Password and restarts the TTL. Run it
  at the start of the day so hooks never have to open the approval window.
- `--status` exits 0 only when the key is cached. It exits 2 with
  `keyring unavailable (uncached): <cause>` when the cache can't be used.
  The remaining time is the kernel's rounded value from `/proc/keys`
  (seconds, minutes, hours or days).
- `--purge` is the "stepping away" button. Nothing else removes the key
  before the TTL runs out.
- No mode ever prints the key, except the default mode the wrappers use.

### TTL

`FROSTLINE_CRYPTLINE_KEY_TTL` sets the cache lifetime in seconds. The default
is `28800` (8 hours). Expiry is absolute from the fill; reads don't extend it.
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
| `not a valid Cryptline key` | The 1Password field isn't a 44-character Base64 key | Fix the field; Cryptline requires exactly 32 bytes. |
| `--status` says `keyring unavailable (uncached): keyctl not found` | `keyutils` not installed | Apply Home Manager with `keyutils`. |
| `--status` says `cannot reach keyring @u` | Unusual launch context (see the table above) | Run from a normal terminal; check `keyctl describe @u`. |
| Every `get` is slow | Cache expired, purged or unavailable | `--status`, then `--warm`. |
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
