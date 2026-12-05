# Dotfiles

GNU Stow manages config links; Home Manager optionally manages packages and
services. This guide gets the repository onto a machine and shows how to apply
the configurations.

## Install

Requires `git`. The installer clones this public repository over HTTPS, then runs
`bootstrap.sh`. It does not install Nix, Home Manager, or Stow, and does not
apply config links.

```sh
curl -fsSL https://raw.githubusercontent.com/waiq/dotfiles/main/install.sh | sh
```

The repository is placed at `~/.my/dotfiles`. The bootstrap creates `~/.my`,
`~/.local/bin`, `~/.config`, and `~/.gitconfig.local`, and sets an anonymous
commit identity for this repository. Existing checkouts are used as-is and are
not updated; run `git -C ~/.my/dotfiles pull` yourself when you want to update.

## Apply dotfile configurations

Install GNU Stow, then preview and apply the config packages:

```sh
cd ~/.my/dotfiles
stow --dir stow --target "$HOME" --simulate zsh git tmux nvim wezterm bin opencode
stow --dir stow --target "$HOME" zsh git tmux nvim wezterm bin opencode
```

For machine-specific settings, copy the ignored local template, edit the values,
and include `local` when applying Stow:

```sh
cp -a stow/local.example stow/local
# Edit stow/local/.gitconfig.local and stow/local/.zshrc.local
stow --dir stow --target "$HOME" --restow zsh git tmux nvim wezterm bin opencode local
```

`stow/local` is untracked. Use it for your Git identity and local settings such
as `OP_ACCOUNT` or `JIRA_DEFAULT_EPIC`. Keep secrets out of the repository.

## Optional: Home Manager

Home Manager manages packages and services; Nix and Home Manager are not
installed by the bootstrap. With Nix installed, apply the default profile:

```sh
cd ~/.my/dotfiles
nix run github:nix-community/home-manager -- switch --flake ./home-manager#waiq
```

The flake's private GitHub input requires SSH access to `waiq/frostline`.
For details, see [`home-manager/README.md`](home-manager/README.md) and
[`stow/README.md`](stow/README.md).
