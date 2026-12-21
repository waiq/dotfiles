# Expose the active Frostline profile to the prompt.
#
#   FROSTLINE_PROFILE        selected profile name, whenever one is selected
#   FROSTLINE_PROFILE_STATE  "loaded" when its values are in the environment,
#                            "failed" when the selection could not be applied
#   FROSTLINE_SEVERITY       "danger" | "warn" | "safe", from the rules below
#
# Severity and state are independent: severity says how much damage a profile
# can do, state says whether it actually took effect. The prompt colours by
# severity and flags a failed activation with an icon, so a mistyped profile
# never quietly looks harmless.
#
# Classification lives here rather than in Frostline or the theme. Frostline
# stays unaware of prompts, and the theme only needs one rule per severity
# however many profiles exist.
#
# Rules are "pattern:severity", first match wins. Patterns are zsh globs
# matched against the profile name. Override by assigning the array before
# this file is sourced.
typeset -ga FROSTLINE_SEVERITY_RULES
(( ${#FROSTLINE_SEVERITY_RULES} )) || FROSTLINE_SEVERITY_RULES=(
    'prod*:danger'
    'live*:danger'
    'stag*:warn'
    'test*:safe'
    '*:safe'
)

_frostline_severity_for() {
    local profile=$1 rule pattern
    for rule in "${FROSTLINE_SEVERITY_RULES[@]}"; do
        pattern=${rule%:*}
        if [[ $profile == ${~pattern} ]]; then
            print -r -- "${rule##*:}"
            return
        fi
    done
    print -r -- safe
}

typeset -g _frostline_profile_seen

_frostline_profile_prompt() {
    local dir=$PWD project= key line
    while :; do
        [[ -f "$dir/.frostline" ]] && { project=$dir; break; }
        [[ $dir == / ]] && break
        dir=${dir:h}
    done

    # The adapter clears its signature on a failed activation, so the project
    # path has to be part of the cache key; otherwise leaving a failing project
    # would look unchanged and the stale profile would linger in the prompt.
    key="$project|$_frostline_signature"
    [[ $key == $_frostline_profile_seen ]] && return
    _frostline_profile_seen=$key

    if [[ -n $project ]] && line=$(frostline env status 2>/dev/null); then
        export FROSTLINE_PROFILE=${line##*: }
        export FROSTLINE_SEVERITY=$(_frostline_severity_for "$FROSTLINE_PROFILE")
        if (( ${#_frostline_managed} )); then
            export FROSTLINE_PROFILE_STATE=loaded
        else
            export FROSTLINE_PROFILE_STATE=failed
        fi
    else
        unset FROSTLINE_PROFILE FROSTLINE_PROFILE_STATE FROSTLINE_SEVERITY
    fi
}

(( ${precmd_functions[(Ie)_frostline_profile_prompt]} )) ||
    precmd_functions+=(_frostline_profile_prompt)
