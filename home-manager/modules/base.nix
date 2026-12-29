{ pkgs, lib, system, tuicr, herdr, frostline, cryptline, ... }:


{
  nixpkgs.config.allowUnfreePredicate = pkg:
    builtins.elem (lib.getName pkg) [
      "mongodb-compass"
      "obsidian"
      "dropbox"
      "firefox-bin"
      "firefox-bin-unwrapped"
      "slack"
      "spotify"
      "zoom"
      "zoom-us"
      "discord"
      "discord-unwrapped"
    ];

  home.username = "waiq";
  home.homeDirectory = "/home/waiq";

  home.sessionPath = [
    "$HOME/.local/npm-global/bin"
  ];

  home.packages = with pkgs; [
    oh-my-posh
    stow
    awscli2
    dbeaver-bin
    go
    go-mockery
    gotestsum
    duckdb
    dropbox
    grpcurl
    curl
    git
    lazygit
    difftastic
    terraform-local
    neovim
    neovim-remote
    tree-sitter # required by nvim-treesitter (main branch) to build parsers
    lua51Packages.luarocks
    tmux
    htop
    jq
    ripgrep
    fzf
    mitmproxy
    zoxide
    protoc-gen-go
    protobuf
    golangci-lint
    rust-analyzer
    rustc
    cargo
    rustfmt
    clippy
    lldb
    cargo-watch
    jira-cli-go
    whisper-cpp
    ffmpeg
    espeak-ng
    sox
    flatpak
    nerd-fonts.jetbrains-mono
    obsidian
    mongodb-compass
    slack
    discord
    spotify
    wezterm
    zoom-us
    nodejs
    yazi
    pv
    tuicr.packages.${system}.default
    herdr.packages.${system}.default
    frostline.packages.${system}.default
    cryptline.packages.${system}.default
    keyutils # keyctl for the frostline-hooks Cryptline key cache
  ];

  home.stateVersion = "25.05";

  programs.home-manager.enable = true;

  services.flatpak = {
    enable = true;
    packages = [
      "com.bambulab.BambuStudio"
      "org.freecad.FreeCAD"
    ];
  };

  services.gpg-agent = {
    enable = true;
    defaultCacheTtl = 1800;
    enableSshSupport = true;
  };

  # Local LLM server for OpenCode. The Arc iGPU in this Meteor Lake part is
  # reached through Vulkan, so use the vulkan build rather than the default
  # CPU one. `package` is set instead of `acceleration` because upstream is
  # removing the latter.
  services.ollama = {
    enable = true;
    package = pkgs.ollama-vulkan;
    environmentVariables = {
      # This is a Nix binary on a non-NixOS host, so it cannot load Ubuntu's
      # Mesa: the system driver links the system glibc and mixing the two
      # crashes the process. Point the Vulkan loader at Nix's own Mesa, whose
      # glibc matches. Without this, discovery silently falls back to CPU.
      VK_DRIVER_FILES = "${pkgs.mesa}/share/vulkan/icd.d/intel_icd.x86_64.json";
      # Vulkan defaulted to off in older builds; be explicit rather than rely
      # on the default flipping between versions.
      OLLAMA_VULKAN = "1";
      # Integrated GPUs are still opt-in; auto-detection has not landed.
      OLLAMA_IGPU_ENABLE = "1";
      # The 4K default is far too small for agent turns carrying file context.
      OLLAMA_CONTEXT_LENGTH = "32768";
      # Avoid re-loading a 19GB model between prompts.
      OLLAMA_KEEP_ALIVE = "30m";
      # ggml's Vulkan backend enqueues a whole graph before waiting on it, so
      # i915's ~20s per-request watchdog applies to the entire graph. A 30B MoE
      # on this iGPU exceeds that: the kernel cancels the request, preemption
      # times out, and the GPU hang bans the context, after which every submit
      # fails with ErrorDeviceLost until the runner restarts. Serializing
      # submissions keeps each one inside the watchdog budget.
      # See https://github.com/ggml-org/llama.cpp/issues/27634
      GGML_VK_SERIALIZE_SUBMISSIONS = "1";
      # Flash attention on Mesa/ANV is a separate, independently reported
      # device-lost path. Not sufficient on its own, but free to disable here.
      OLLAMA_FLASH_ATTENTION = "0";
    };
  };
}
