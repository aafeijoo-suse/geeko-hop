#!/bin/sh
# Copyright 2026 SUSE LLC
# SPDX-License-Identifier: Apache-2.0

GKH_SNAPPER_PACKAGES=" btrfsmaintenance snapper snapper-zypp-plugin "
GKH_SNAPPER_GRUB_PACKAGES=" grub2-snapper-plugin "
GKH_SNAPPER_FSTAB_TMP_FILE=
GKH_SNAPPER_GRUB_CONF_TMP_FILE=
GKH_SNAPPER_SNAPSHOT_MNT=

gkh_snapper_install_packages() {
    _bootloader="$1"

    _pkgs="$GKH_SNAPPER_PACKAGES"
    case "$_bootloader" in
        grub)
            _pkgs="$_pkgs $GKH_SNAPPER_GRUB_PACKAGES"
            ;;
        systemd-boot)
            #TODO: install sdbootutil-snapper for systemd-boot?
            return 1
            ;;
    esac

    gkh_info "Install packages required for Snapper"

    if ! zypper -n ref > /dev/null 2>&1; then
        gkh_error "Failed to refresh repositories ($?)"
        return 1
    fi
    # shellcheck disable=SC2086
    if ! zypper -n in $_pkgs; then
        gkh_error "Failed to install packages ($?)"
        return 1
    fi

    return 0
}

gkh_snapper_restore_fstab() {
    if [ -e "$GKH_SNAPPER_FSTAB_TMP_FILE" ]; then
        gkh_cp "$GKH_SNAPPER_FSTAB_TMP_FILE" "/etc/fstab" "-a" \
            || return 1
        rm -f "$GKH_SNAPPER_FSTAB_TMP_FILE"
    fi
    return 0
}

gkh_snapper_restore_grub_conf() {
    if [ -e "$GKH_SNAPPER_GRUB_CONF_TMP_FILE" ]; then
        gkh_cp "$GKH_SNAPPER_GRUB_CONF_TMP_FILE" "/etc/default/grub" "-a" \
            || return 1
        rm -f "$GKH_SNAPPER_GRUB_CONF_TMP_FILE"
    fi
    return 0
}

gkh_snapper_configure_system() {
    _bootloader="$1"

    # configure fstab
    gkh_info "Configure /etc/fstab"
    if ! GKH_SNAPPER_FSTAB_TMP_FILE="$(mktemp)"; then
        gkh_error "Failed to create temporary file ($?)"
        return 1
    fi
    gkh_cp "/etc/fstab" "$GKH_SNAPPER_FSTAB_TMP_FILE" "-a" || return 1
    if ! awk '$2 == "/" { gsub(/,?subvol=\/geeko_root/, ""); gsub(/^,/, "", $4); if ($4 == "") $4 = "defaults" } { print }' \
        "$GKH_SNAPPER_FSTAB_TMP_FILE" > /etc/fstab; then
        gkh_error "Failed to remove subvol=/geeko_root from / in /etc/fstab ($?)"
        return 1
    fi
    gkh_cleanup_add_task gkh_snapper_restore_fstab
    if findmnt --verify --fstab --tab-file /etc/fstab > /dev/null 2>&1; then
        gkh_info "Verified syntax of /etc/fstab"
    else
        gkh_error "Verification of /etc/fstab failed"
        return 1
    fi

    # configure bootloader
    case "$_bootloader" in
        grub)
            gkh_info "Configure SUSE_BTRFS_SNAPSHOT_BOOTING in /etc/default/grub"
            if ! GKH_SNAPPER_GRUB_CONF_TMP_FILE=$(mktemp); then
                gkh_error "Failed to create temporary file ($?)"
                return 1
            fi
            gkh_cp "/etc/default/grub" "$GKH_SNAPPER_GRUB_CONF_TMP_FILE" "-a" || return 1
            if ! printf 'SUSE_BTRFS_SNAPSHOT_BOOTING="true"\n' >> /etc/default/grub; then
                gkh_error "Failed to configure SUSE_BTRFS_SNAPSHOT_BOOTING in /etc/default/grub ($?)"
                return 1
            fi
            gkh_cleanup_add_task gkh_snapper_restore_grub_conf
            ;;
        systemd-boot)
            #TODO: configure systemd-boot for snapper?
            return 1
            ;;
    esac

    return 0
}

gkh_snapper_restore_default_btrfs_subvolume() {
    gkh_info "Restore default btrfs top-level subvolume"
    if ! btrfs subvolume set-default 5 /; then
        gkh_error "Failed to restore default btrfs top-level subvolume ($?)"
        return 1
    fi
    return 0
}

gkh_snapper_setup() {
    _distro="$1"
    _arch="$2"
    _secure_boot="$3"
    _bootloader="$4"
    _esp_dir="$5"
    _rootfs_dev="$6"

    # install packages
    gkh_snapper_install_packages "$_bootloader" || return 1

    # umount and remove /.snapshots, this will be handled by snapper
    if mountpoint -q /.snapshots && ! umount /.snapshots; then
        gkh_error "Failed to umount /.snapshots ($?)"
        return 1
    fi
    if btrfs subvolume show /.snapshots > /dev/null 2>&1; then
        gkh_info "Remove btrfs subvolume in /.snapshots"
        if ! btrfs subvolume delete /.snapshots > /dev/null; then
            gkh_error "Failed to remove btrfs subvolume /.snapshots ($?)"
            return 1
        fi
    else
        rm -rf /.snapshots
    fi

    # now create snapper config
    gkh_info "Create Snapper configuration"
    if ! snapper -c root create-config /; then
        gkh_error "Failed to create Snapper configuration ($?)"
        return 1
    fi

    # update system configuration
    gkh_snapper_configure_system "$_bootloader" || return 1

    # create a ro base snapshot, a rw root snapshot to work, and set default
    # btrfs subvolume to it
    gkh_info "Create read-only base snapshot"
    if ! _base_snapshot_num="$(snapper -c root create -t single --read-only -p -d 'geeko-hop base' -c number)"; then
        gkh_error "Failed to create read-only base snapshot ($?)"
        return 1
    fi
    gkh_info "Create read-write root snapshot"
    if ! _root_snapshot_num="$(snapper -c root create -t single --read-write --from "$_base_snapshot_num" -p -d 'geeko-hop root' -u 'important=yes')"; then
        gkh_error "Failed to create read-write root snapshot ($?)"
        return 1
    fi
    _root_snapshot="/.snapshots/${_root_snapshot_num}/snapshot"
    gkh_info "Get btrfs id of root snapshot $_root_snapshot"
    if ! _btrfs_id="$(btrfs inspect-internal rootid "$_root_snapshot")"; then
        gkh_error "Failed to get btrfs id of root snapshot $_root_snapshot ($?)"
        return 1
    fi
    gkh_info "Set $_root_snapshot with id $_btrfs_id as default btrfs subvolume"
    if ! btrfs subvolume set-default "$_btrfs_id" /; then
        gkh_error "Failed to set $_root_snapshot with id $_btrfs_id as default \
btrfs subvolume ($?)"
        return 1
    fi
    gkh_cleanup_add_task gkh_snapper_restore_default_btrfs_subvolume

    # copy updated system configuration into root snapshot
    gkh_cp "/etc/fstab" "$_root_snapshot/etc/fstab" "-f -a" || return 1
    gkh_cp "/etc/default/grub" "$_root_snapshot/etc/default/grub" "-f -a" || return 1

    # install bootloader from root snapshot, via chroot
    if ! GKH_SNAPPER_SNAPSHOT_MNT="$(mktemp -d)"; then
        gkh_error "Failed to create temporary directory ($?)"
        return 1
    fi

    gkh_info "Mount $_rootfs_dev on the $GKH_SNAPPER_SNAPSHOT_MNT directory"
    if ! mount -t btrfs "$_rootfs_dev" "$GKH_SNAPPER_SNAPSHOT_MNT"; then
        gkh_error "Failed to mount $_rootfs_dev on the \
$GKH_SNAPPER_SNAPSHOT_MNT directory ($?)"
        return 1
    fi
    GKH_MOUNTS="$GKH_SNAPPER_SNAPSHOT_MNT $GKH_MOUNTS"
    gkh_cleanup_add_task gkh_umount
    if ! mount --make-private "$GKH_SNAPPER_SNAPSHOT_MNT"; then
        gkh_error "Failed to make private mount $GKH_SNAPPER_SNAPSHOT_MNT"
        return 1
    fi

    for _d in .snapshots var; do
        gkh_info "Mount btrfs subvolume /geeko_root/$_d on the \
$GKH_SNAPPER_SNAPSHOT_MNT directory"
        gkh_mkdir "$GKH_SNAPPER_SNAPSHOT_MNT/$_d" || return 1
        if ! mount -t btrfs -o subvol="/geeko_root/$_d" "$_rootfs_dev" "$GKH_SNAPPER_SNAPSHOT_MNT/$_d"; then
            gkh_error "Failed to mount btrfs subvolume /geeko_root/$_d on the \
$GKH_SNAPPER_SNAPSHOT_MNT directory ($?)"
            return 1
        fi
        GKH_MOUNTS="$GKH_SNAPPER_SNAPSHOT_MNT/$_d $GKH_MOUNTS"
    done

    export GKH_ROOT_DIR="$GKH_SNAPPER_SNAPSHOT_MNT"
    gkh_bind_mount_vfs "$_esp_dir" || return 1
    case "$_bootloader" in
        grub)
            _distro_id=$(gkh_get_esp_distro_id "$_distro") || return 1
            gkh_grub_install_in_esp "$_arch" "$_distro_id" "$_secure_boot" \
                || return 1
            ;;
        systemd-boot)
            #TODO: implement systemd-boot installation
            return 1
            ;;
    esac
    unset GKH_ROOT_DIR

    if ! mount --make-rslave "$GKH_SNAPPER_SNAPSHOT_MNT"; then
        gkh_error "Failed to make rslave mount $GKH_SNAPPER_SNAPSHOT_MNT ($?)"
        return 1
    fi
    if ! umount -R "$GKH_SNAPPER_SNAPSHOT_MNT"; then
        gkh_error "Failed to umount $GKH_SNAPPER_SNAPSHOT_MNT ($?)"
        return 1
    fi
    if ! rm -rf "$GKH_SNAPPER_SNAPSHOT_MNT"; then
        gkh_warn "Failed to remove temporary directory \
$GKH_SNAPPER_SNAPSHOT_MNT ($?)"
    fi

    # enable cleanup timer
    gkh_info "Enable snapper-cleanup.timer"
    if ! systemctl enable snapper-cleanup.timer > /dev/null 2>&1; then
        gkh_warn "Failed to enable snapper-cleanup.timer"
    fi

    return 0
}
