#!/bin/sh
# Copyright 2026 SUSE LLC
# SPDX-License-Identifier: Apache-2.0

GKH_DEPS=" awk blkid curl efibootmgr find findmnt getconf jq lsattr lsblk sed \
 tar tr "

# shellcheck disable=SC2034
GKH_leap_NAME="openSUSE Leap"
# shellcheck disable=SC2034
GKH_tumbleweed_NAME="openSUSE Tumbleweed"

gkh_print_version() {
    gkh_printf "$GKH_VERSION"
}

gkh_help() {
   cat << EOF
Usage: geeko-hop [OPTIONS] [DISTRIBUTION]

In-place installation of (open)SUSE, starting from a system running a
non-(open)SUSE distribution.

Available values for DISTRIBUTION: leap, tumbleweed.
Also, if a symlink points to this script, the distribution can be determined
from the name. E.g.: geeko-hop-to-leap

Options:
  --commit                Commit changes, make the new (open)SUSE distribution
                          the default.
  --boot                  Boot again to the new (open)SUSE distribution.
  --clean                 Clean all data from a previous run.
  --delete-backup         Delete backup of the previous distribution.
  --non-interactive, -n   Perform all actions without asking any questions.
  --debug                 Display additional debugging output.
  --help, -h              Display this help and exit.
  --version               Display version and exit.

EOF
}

gkh_cleanup_add_task() {
    _task="$1"
    [ -n "$_task" ] || return 1
    [ "${GKH_CLEANUP_TASKS#*"$_task"}" = "$GKH_CLEANUP_TASKS" ] \
        && GKH_CLEANUP_TASKS="$_task $GKH_CLEANUP_TASKS"
}

gkh_cleanup_run() {
    _ret=$?
    trap - EXIT INT TERM HUP
    if [ "$_ret" -ne 0 ]; then
        for _task in $GKH_CLEANUP_TASKS; do
            "$_task"
        done
    fi
    exit "$_ret"
}

gkh_check_deps() {
    _ret=0
    for _dep in $GKH_DEPS; do
        if ! command -v "$_dep" > /dev/null; then
            gkh_error "Required command not found: $_dep"
            _ret=1
        fi
    done
    return "$_ret"
}
