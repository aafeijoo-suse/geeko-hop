#!/bin/sh
# Copyright 2026 SUSE LLC
# SPDX-License-Identifier: Apache-2.0

gkh_print_name() {
    _id="$(printf '%s' "$1" | tr '-' '_')"
    eval "printf '%s' \"\${GKH_${_id}_NAME}\""
}

gkh_print_enabled() {
    [ "$1" = "0" ] \
        && printf "disabled" \
        || printf "enabled"
}

gkh_print_yesno() {
    [ "$1" = "0" ] \
        && printf "no" \
        || printf "yes"
}
