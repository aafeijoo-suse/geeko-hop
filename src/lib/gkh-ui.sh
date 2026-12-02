#!/bin/sh
# Copyright 2026 SUSE LLC
# SPDX-License-Identifier: Apache-2.0

GKH_BOLD=""
GKH_RED=""
GKH_YELLOW=""
GKH_RESET=""

if [ -t 1 ] && [ -z "${NO_COLOR:-}" ] && [ "${TERM:-dumb}" != "dumb" ]; then
    GKH_BOLD="$(printf '\033[1m')"
    GKH_RED="$(printf '\033[1;31m')"
    GKH_YELLOW="$(printf '\033[1;33m')"
    GKH_RESET="$(printf '\033[0m')"
fi

#TODO: log also to a file in /var/log by default?
gkh_printf() {
    [ -n "$1" ] || return 1
    if [ -n "$3" ] && [ -n "$GKH_BOLD" ]; then
        printf "%s[%s] %s%s\n" "$3" "$2" "$1" "$GKH_RESET"
    elif [ -n "$2" ]; then
        printf "[%s] %s\n" "$2" "$1"
    else
        printf "%s\n" "$1"
    fi
}

gkh_error() {
    gkh_printf "$1" "E" "$GKH_RED" >&2
}

gkh_warn() {
    gkh_printf "$1" "W" "$GKH_YELLOW" >&2
}

gkh_info() {
    gkh_printf "$1" "I" "$GKH_BOLD"
}

gkh_confirm() {
    [ -n "$GKH_NON_INTERACTIVE" ] && return 0
    _prompt="${1:-Confirm}"
    _input=""
    while :; do
        printf "%s [y/N]: " "$_prompt"

        if ! read -r _input; then
            printf '\n'
            return 1
        fi

        case "$_input" in
            [yY]|[yY][eE][sS])
                return 0
                ;;
            ""|[nN]|[nN][oO])
                return 1
                ;;
        esac
    done
}

gkh_option() {
    _var="$1"
    _prompt="$2"

    shift 2
    [ "$#" -eq 0 ] && return 1

    while :; do
        printf '%s\n' "$_prompt"

        # Print all positional parameters with numbers
        _i=1
        for _item in "$@"; do
            printf '%d) %s\n' "$_i" "$_item"
            _i=$((_i + 1))
        done

        printf 'Select option [1-%d]: ' "$#"

        if ! read -r _input; then
            printf '\n'
            return 1
        fi

        case "$_input" in
            ""|*[!0-9]*)
                printf 'Invalid input. Please enter a number between 1 and %d.\n' "$#" >&2
                ;;
            *)
                if [ "$_input" -ge 1 ] && [ "$_input" -le "$#" ]; then
                    _idx=1
                    for _item in "$@"; do
                        if [ "$_idx" -eq "$_input" ]; then
                            eval "$_var=\$_item"
                            return 0
                        fi
                        _idx=$((_idx + 1))
                    done
                else
                    printf 'Number out of range. Please choose between 1 and %d.\n' "$#" >&2
                fi
                ;;
        esac
    done
}
