#!/bin/sh
#
# Minimal script to "hop" to an (open)SUSE distribution.
#
# Copyright 2026 SUSE LLC
#
# Licensed under the Apache License, Version 2.0 (the "License");
# you may not use this file except in compliance with the License.
# You may obtain a copy of the License at
#
#     http://www.apache.org/licenses/LICENSE-2.0
#
# Unless required by applicable law or agreed to in writing, software
# distributed under the License is distributed on an "AS IS" BASIS,
# WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
# See the License for the specific language governing permissions and
# limitations under the License.

export GKH_VERSION="0.0"
export GKH_SCRIPT="$0"
export GKH_LIB_DIR="${GKH_LIB_DIR:-/usr/lib/geeko-hop}"
export GKH_ROOT_DIR="${GKH_ROOT_DIR:-/geeko_root}"
export GKH_BACKUP_NAME="geeko_backup"
export GKH_CLEANUP_TASKS=
export GKH_COMMIT=
export GKH_BOOT=
export GKH_CLEAN=
export GKH_DELETE_BACKUP=
export GKH_DEBUG=
export GKH_NON_INTERACTIVE=

# source libraries
_i=0
# shellcheck disable=SC2231
for _f in $GKH_LIB_DIR/*.sh; do
    [ -e "$_f" ] || continue
    # shellcheck disable=SC1090
    . "$_f"
    _i=$((_i + 1))
done
if [ "$_i" -eq 0 ]; then
    printf '[E] Failed to load libraries from %s\n' "$GKH_LIB_DIR" >&2
    exit 1
fi
unset _f
unset _i

# clean everything before exit
trap gkh_cleanup_run EXIT INT TERM HUP

# check script's name, it might indicate what distribution to hop to
script_name="${GKH_SCRIPT##*/}"
case "$script_name" in
    *-to-leap)
        hop_to_from_name="leap"
        ;;
    *-to-tumbleweed)
        hop_to_from_name="tumbleweed"
        ;;
esac

# parse command arguments
while [ $# -gt 0 ]; do
    if [ -z "$hop_to_from_name" ] && [ -n "$hop_to" ]; then
        gkh_error "Too many arguments"
        exit 1
    fi
    case $1 in
        --commit)
            GKH_COMMIT=1
            ;;
        --boot)
            GKH_BOOT=1
            ;;
        --clean)
            GKH_CLEAN=1
            ;;
        --delete-backup)
            #TODO: implement --delete-backup option
            GKH_DELETE_BACKUP=1
            gkh_error "$1 option not yet implemented"
            exit 1
            ;;
        --non-interactive|-n)
            GKH_NON_INTERACTIVE=1
            ;;
        --debug)
            GKH_DEBUG=1
            ;;
        --help|-h)
            gkh_help
            exit 0
            ;;
        --version)
            gkh_printf "$GKH_VERSION"
            exit 0
            ;;
        -*)
            gkh_error "Unknown option: $1"
            exit 1
            ;;
        *)
            hop_to="$1"
            unset hop_to_from_name
            ;;
    esac
    shift
done

# debug mode
[ -n "$GKH_DEBUG" ] && set -x

# user must be root
if [ "$(id -u)" -ne 0 ]; then
    gkh_error "geeko-hop must be run as root"
    exit 1
fi

# incompatible options
_incompatible_opts=$((GKH_BOOT + GKH_CLEAN))
if [ "$_incompatible_opts" -eq 2 ] \
    || { [ -n "$GKH_COMMIT" ] && [ "$_incompatible_opts" -ne 0 ]; } \
    || { [ -n "$GKH_DELETE_BACKUP" ] && [ "$_incompatible_opts" -ne 0 ]; }; then
    gkh_error "Incompatible options"
    exit 1
fi

# check dependencies
gkh_check_deps || exit 1

# warn about non-default modes
[ -n "$GKH_NON_INTERACTIVE" ] && gkh_warn "Non-interactive mode"

# get system info: OS, arch, fw...
# shellcheck disable=SC2034
os_id=
# shellcheck disable=SC2034
os_version=
# shellcheck disable=SC2034
os_name=
# shellcheck disable=SC2034
system_arch=
# shellcheck disable=SC2034
system_bare_metal=
# shellcheck disable=SC2034
system_fw=
# shellcheck disable=SC2034
secure_boot=
# shellcheck disable=SC2034
bootloader=
# shellcheck disable=SC2034
esp_dev=
# shellcheck disable=SC2034
esp_uuid=
# shellcheck disable=SC2034
esp_partuuid=
# shellcheck disable=SC2034
esp_fstype=
# shellcheck disable=SC2034
esp_dir=
# shellcheck disable=SC2034
xbootldr_dev=
# shellcheck disable=SC2034
xbootldr_uuid=
# shellcheck disable=SC2034
xbootldr_fstype=
# shellcheck disable=SC2034
xbootldr_dir=
# shellcheck disable=SC2034
rootfs_dev=
# shellcheck disable=SC2034
rootfs_uuid=
# shellcheck disable=SC2034
rootfs_fstype=

# get (and print) system info
if [ -n "$GKH_COMMIT" ] || [ -n "$GKH_BOOT" ] || [ -n "$GKH_CLEAN" ]; then
    gkh_get_system_info > /dev/null || exit 1
else
    gkh_get_system_info || exit 1
fi

# commit changes
if [ -n "$GKH_COMMIT" ]; then
    # unset the chroot directory, we're running in the new distro
    unset GKH_ROOT_DIR

    gkh_confirm "This action will set $os_name $os_version as the new default \
OS. Confirm to continue" \
        || exit 0

    # generate a bootloader entry to boot the previous distribution
    # shellcheck disable=SC1090,SC1091
    backup_id="$(. /etc/$GKH_BACKUP_NAME/os-release 2> /dev/null && printf '%s' "${ID:-}")"
    # shellcheck disable=SC1090,SC1091
    backup_pretty_name="$(. /etc/$GKH_BACKUP_NAME/os-release 2> /dev/null && printf '%s' "${PRETTY_NAME:-}")"
    if [ -z "$backup_id" ]; then
        gkh_error "Failed to identify previous OS"
        exit 1
    fi
    gkh_generate_backup_bootloader_entry \
        "$backup_id" "$backup_pretty_name" \
        "$system_arch" "$secure_boot" "$bootloader" "$esp_uuid" \
        || exit 1

    # set up snapper
    if [ "$rootfs_fstype" = "btrfs" ]; then
        gkh_snapper_setup \
            "${os_id#opensuse-}" "$system_arch" "$secure_boot" "$bootloader" \
            "$esp_dir" "$rootfs_dev" \
            || exit 1
    fi

    # set openSUSE first in EFI BootOrder
    gkh_boost_bootloader \
        "${os_id#opensuse-}" "$bootloader" "$esp_partuuid" \
        || exit 1

    # force SELinux relabel on first boot
    if [ -e "/etc/selinux/config" ] && ! echo "-F" > /.autorelabel; then
        gkh_error "Failed to create /.autorelabel ($?)"
        exit 1
    fi

    gkh_confirm "The system will now restart. Confirm to continue" \
        || exit 1

    reboot
    exit 0
fi

# get distribution to hop to by other means
[ -n "$hop_to_from_name" ] && hop_to="$hop_to_from_name"
if [ -z "$hop_to" ]; then
    if [ -n "$GKH_NON_INTERACTIVE" ]; then
        gkh_error "Missing DISTRIBUTION argument: leap, tumbleweed."
        exit 1
    elif ! gkh_option hop_to "Select distribution:" "leap" "tumbleweed"; then
        exit 1
    fi
elif [ "$hop_to" != "leap" ] && [ "$hop_to" != "tumbleweed" ]; then
    gkh_error "Hop to $hop_to not implemented"
    exit 1
fi

# usr-merged
for _d in /bin /sbin /lib /lib64; do
    if [ -e "$_d" ] && [ ! -L "$_d" ]; then
        gkh_error "Split-usr not supported"
        exit 1
    fi
done

# rootfs must be writable
if [ ! -w / ]; then
    gkh_error "Read-only rootfs"
    exit 1
fi

# boot again?
if [ -n "$GKH_BOOT" ]; then
    gkh_boot "$hop_to" "$system_fw" "$esp_partuuid" || exit 1
    reboot
    exit 0
fi

# clean everything from a previous run
if [ -n "$GKH_CLEAN" ]; then
    gkh_confirm "This action will remove all data from \
$(gkh_print_name "$hop_to"). Confirm to continue" \
        || exit 0
    # clean bootloader
    gkh_remove_bootloader \
        "$hop_to" \
        "$system_fw" \
        "$bootloader" "$esp_partuuid" "$esp_dir" || exit 1
    # clean btrfs snapshots and subvolumes
    if [ "$rootfs_fstype" = "btrfs" ]; then
        gkh_btrfs_clean || exit 1
    fi
    gkh_remove_dir "$GKH_ROOT_DIR"
    exit 0
fi

#TODO: enable more distros
if [ "$os_id" != "fedora" ]; then
    gkh_error "Hop in $os_name not yet implemented"
    exit 1
fi

#TODO: enable more archs
if [ "$system_arch" != "x86_64" ] && [ "$system_arch" != "aarch64" ]; then
    gkh_error "Hop in $system_arch not yet implemented"
    exit 1
fi

#TODO: enable legacy BIOS?
if [ "$system_fw" != "uefi" ]; then
    gkh_error "Hop in $(gkh_print_name "$system_fw") not yet implemented"
    exit 1
fi

#TODO: enable systemd-boot
if [ "$bootloader" = "systemd-boot" ]; then
    gkh_error "Hop in $(gkh_print_name "$bootloader") not yet implemented"
    exit 1
fi

#TODO: enable non-btrfs filesystems
if [ "$rootfs_fstype" != "btrfs" ]; then
    gkh_error "Hop in $rootfs_fstype not yet implemented"
    exit 1
fi

# confirm and log hop start
gkh_confirm "Start hop to $(gkh_print_name "$hop_to")?" || exit 0
gkh_info "Start hop to $(gkh_print_name "$hop_to")"

# check if there is already data from a previous run
if [ -e "$GKH_ROOT_DIR" ]; then
    #TODO: decide what to in this case
    gkh_error "There is already data from a previous run: boot using that data \
(--boot), or clean it (--clean)"
    exit 1
fi

# btrfs: mount rootfs_dev top-level, create snapshot to backup current rootfs,
# create snapshots for other btrfs subvolumes defined in fstab, and create new
# openSUSE subvolumes
if [ "$rootfs_fstype" = "btrfs" ]; then
    gkh_btrfs_setup "$rootfs_dev" || exit 1
fi

# create GKH_ROOT_DIR
gkh_create_root_dir "$rootfs_dev" "$rootfs_fstype" || exit 1

# btrfs: mount new openSUSE subvolumes
if [ "$rootfs_fstype" = "btrfs" ]; then
    gkh_btrfs_mount "$rootfs_dev" || exit 1
fi

# bind mount some required virtual filesystems
gkh_bind_mount_vfs "$esp_dir" || exit 1

# download and extract the new rootfs into GKH_ROOT_DIR
gkh_download_rootfs "$hop_to" "$system_arch" || exit 1

# migrate system configuration
gkh_migrate_system_conf \
    "$hop_to" \
    "$rootfs_uuid" "$rootfs_fstype" \
    "$esp_uuid" \
    "$xbootldr_uuid" "$xbootldr_fstype" \
    || exit 1

# find matching system packages and install them in GKH_ROOT_DIR
gkh_install_packages \
    "$os_id" "$os_name" \
    "$hop_to" \
    "$system_arch" "$system_bare_metal" "$bootloader" \
    || exit 1

# perform some required actions after packages are installed
gkh_post_install_actions "$os_id" || exit 1

# migrate system data
gkh_migrate_system_data "$hop_to" "$rootfs_dev" "$rootfs_fstype" || exit 1

# migrate applications
gkh_migrate_system_applications "$rootfs_dev" || exit 1

# install bootloader
gkh_install_bootloader \
    "$hop_to" \
    "$system_arch" "$system_fw" "$secure_boot" \
    "$bootloader" "$esp_partuuid" \
    || exit 1

# perform some final actions
gkh_final_actions || exit 1

gkh_confirm "The system will now restart and boot into \
$(gkh_print_name "$hop_to"). Confirm to continue" \
    || exit 1

reboot
exit 0
