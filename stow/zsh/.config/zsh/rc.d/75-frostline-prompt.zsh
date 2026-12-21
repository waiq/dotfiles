# Expose the active Frostline profile to the prompt as $FROSTLINE_PROFILE.
#
# Runs after 70-frostline.zsh has registered the adapter, so `_frostline_prompt`
# has already refreshed `_frostline_signature` and `_frostline_managed` by the
# time this hook sees them.
#
# `frostline env status` is only called when the adapter's signature changes,
# which happens on entering or leaving a project, editing `.frostline`, or
# selecting another profile. Ordinary prompts cost nothing.
typeset -g _frostline_profile_seen

_frostline_profile_prompt() {
    [[ $_frostline_signature == $_frostline_profile_seen ]] && return
    _frostline_profile_seen=$_frostline_signature

    if (( ${#_frostline_managed} )); then
        local status_line
        if status_line=$(frostline env status 2>/dev/null); then
            export FROSTLINE_PROFILE=${status_line##*: }
            return
        fi
    fi
    unset FROSTLINE_PROFILE
}

(( ${precmd_functions[(Ie)_frostline_profile_prompt]} )) ||
    precmd_functions+=(_frostline_profile_prompt)
