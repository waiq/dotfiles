# Frostline project environment profiles.
#
# Registers a precmd hook that exports the selected profile's values whenever
# the shell sits inside a trusted project with a `.frostline` file, and unsets
# them again on leaving. rc.d is sourced after oh-my-zsh loads direnv, so this
# hook runs last and wins on variables both tools set.
#
# Guarded because the binary comes from home-manager, which may not have run
# yet on a freshly bootstrapped machine.
if command -v frostline >/dev/null 2>&1; then
  eval "$(frostline env init zsh)"
fi
