#!/bin/sh
set -eu

repo_url="https://github.com/waiq/dotfiles.git"
repo_dir="${HOME:?HOME must be set}/.my/dotfiles"

if ! command -v git >/dev/null 2>&1; then
  printf '%s\n' "Error: git is required to install dotfiles." >&2
  exit 1
fi

if [ -e "$repo_dir" ]; then
  if ! git -C "$repo_dir" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    printf 'Error: %s exists but is not a Git checkout; leaving it untouched.\n' "$repo_dir" >&2
    exit 1
  fi

  origin="$(git -C "$repo_dir" remote get-url origin 2>/dev/null || true)"
  case "$origin" in
    https://github.com/waiq/dotfiles.git|git@github.com:waiq/dotfiles.git|ssh://git@github.com/waiq/dotfiles.git)
      ;;
    *)
      printf 'Error: %s is a Git checkout, but its origin is not waiq/dotfiles; leaving it untouched.\n' "$repo_dir" >&2
      exit 1
      ;;
  esac

  printf 'Using existing checkout at %s (not updating it).\n' "$repo_dir"
else
  mkdir -p "$(dirname "$repo_dir")"
  git clone "$repo_url" "$repo_dir"
fi

cd "$repo_dir"
sh ./bootstrap.sh

printf '\n%s\n' "Dotfiles are ready at $repo_dir"
printf '%s\n' "Next: read $repo_dir/README.md to apply Stow configs and optionally Home Manager."
