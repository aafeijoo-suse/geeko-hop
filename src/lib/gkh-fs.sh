#!/bin/sh
# Copyright 2026 SUSE LLC
# SPDX-License-Identifier: Apache-2.0

GKH_OPENSUSE_BTRFS_SUBVOLS=" var usr/local tmp srv root opt .snapshots "
GKH_BTRFS_SUBVOLS=""
GKH_BTRFS_SNAPSHOTS=""
GKH_BTRFS_TOP_MNT=""
GKH_VFS=" /dev /dev/pts /proc /run /sys "
GKH_MOUNTS=""
GKH_SEPARATE_MOUNTS=""

gkh_is_nocow() {
    _f="$1"
    lsattr -d "$_f" 2> /dev/null | awk '{ print $1 }' | grep -q 'C'
}

gkh_cp() {
    _src="$1"
    _dest="${2:-"$_src"}"
    _opts="${3:--p}"
    [ -e "$_src" ] || return 1
    gkh_info "Copy $_src"
    # shellcheck disable=SC2086
    if ! cp $_opts "$_src" "${GKH_ROOT_DIR}${_dest}"; then
        gkh_error "Failed to copy $_src ($?)"
        return 1
    fi
    return 0
}

gkh_mkdir() {
    _dir="$1"
    [ -n "$_dir" ] || return 1
    if ! mkdir -p "${GKH_ROOT_DIR}${_dir}"; then
        gkh_error "Failed to create directory ${GKH_ROOT_DIR}${_dir} ($?)"
        return 1
    fi
    return 0
}

gkh_is_dir_empty() {
    _dir="$1"
    [ -d "$_dir" ] || return 0
    [ -z "$(ls -A "$_dir" 2> /dev/null)" ]
}

gkh_is_dir_in_dev() {
    _dir="$1"
    _dev="$2"
    [ -d "$_dir" ] || return 1
    [ -n "$_dev" ] || return 1
    _dir_dev="$(findmnt -n -o SOURCE -T "$_dir")"
    if [ -z "$_dir_dev" ]; then
        gkh_error "Failed to get $_dir device"
        return 1
    fi
    # strip snapshot suffix, e.g.: /dev/vda3[/root]]
    _dir_dev="${_dir_dev%%[*}"
    [ "$_dev" = "$_dir_dev" ]
}

gkh_umount() {
    _ret=0
    for _d in $GKH_MOUNTS; do
        if [ -e "$_d" ] && ! umount "$_d"; then
            gkh_error "Failed to umount $_d"
            _ret=1
        fi
    done
    return "$_ret"
}

gkh_remove_dir() {
    _dir="$1"
    [ -e "$_dir" ] || return 0
    gkh_info "Remove $_dir"
    if ! rm -rf "$_dir"; then
        gkh_error "Failed to remove $_dir ($?)"
        return 1
    fi
    return 0
}

gkh_remove_btrfs_top_mnt() {
    if ! rm -rf "$GKH_BTRFS_TOP_MNT"; then
        gkh_error "Failed to remove temporary directory ($?)"
        return 1
    fi
    return 0
}

gkh_create_subvolume() {
    _subvol="${1#/*}"
    if ! btrfs subvolume show "$GKH_ROOT_DIR/$_subvol" > /dev/null 2>&1; then
        gkh_info "Create btrfs subvolume in $GKH_ROOT_DIR/$_subvol"
        _parent_dir="${_subvol%/*}"
        if [ "$_parent_dir" != "$_subvol" ]; then
            gkh_mkdir "/$_parent_dir" || return 1
        fi
        if ! btrfs subvolume create "$GKH_ROOT_DIR/$_subvol" > /dev/null; then
            gkh_error "Failed to create btrfs subvolume in $GKH_ROOT_DIR/$_subvol ($?)"
            return 1
        fi
        GKH_BTRFS_SUBVOLS="$GKH_BTRFS_SUBVOLS $_subvol"
    fi
    return 0
}

gkh_create_snapshot() {
    _vol="$1"
    if ! btrfs subvolume snapshot -r "$GKH_BTRFS_TOP_MNT/$_vol" "$GKH_BTRFS_TOP_MNT/${GKH_BACKUP_NAME}_${_vol}" > /dev/null; then
        gkh_error "Failed to create btrfs subvolume in $GKH_ROOT_DIR/$_subvol ($?)"
        return 1
    fi
    GKH_BTRFS_SNAPSHOTS="$GKH_BTRFS_SNAPSHOTS $_subvol"
    return 0
}

gkh_btrfs_setup() {
    _dev="$1"

    # the last cleanup task should be the removal of GKH_ROOT_DIR
    gkh_cleanup_add_task gkh_remove_root_dir

    # mount subvolid=5 temporarily and create the btrfs subvolumes there
    gkh_info "Create temporary directory to mount $_dev btrfs top-level"
    if ! GKH_BTRFS_TOP_MNT="$(mktemp -d)"; then
        gkh_error "Failed to create temporary directory ($?)"
        return 1
    fi
    gkh_cleanup_add_task gkh_remove_btrfs_top_mnt
    gkh_info "Mount $_dev btrfs top-level in $GKH_BTRFS_TOP_MNT"
    if ! mount -t btrfs -o subvolid=5 "$_dev" "$GKH_BTRFS_TOP_MNT"; then
        gkh_error "Failed to mount $_dev btrfs top-level ($?)"
        return 1
    fi
    GKH_MOUNTS="$GKH_BTRFS_TOP_MNT $GKH_MOUNTS"
    gkh_cleanup_add_task gkh_umount

    _root_dir="$GKH_ROOT_DIR"
    GKH_ROOT_DIR="${GKH_BTRFS_TOP_MNT}${GKH_ROOT_DIR}"

    # add btfs cleanup task first
    gkh_cleanup_add_task gkh_btrfs_clean

    # create backup snapshots
    _subvols="$(btrfs subvolume list / | awk '$7 == 5 {print $9}')"
    for _subvol in $_subvols; do
        [ "${_subvol#geeko}" = "$_subvol" ] || continue
        gkh_info "Create snapshot to backup top-level subvolume $_subvol"
        gkh_create_snapshot "$_subvol" || return 1
    done

    # create new rootfs subvolume in GKH_ROOT_DIR
    gkh_info "Create btrfs subvolume in $GKH_ROOT_DIR"
    if ! btrfs subvolume create "$GKH_ROOT_DIR" > /dev/null; then
        gkh_error "Failed to create btrfs subvolume in $GKH_ROOT_DIR ($?)"
        return 1
    fi

    # create expected openSUSE btrfs subvolumes at this point
    for _subvol in $GKH_OPENSUSE_BTRFS_SUBVOLS; do
        gkh_create_subvolume "$_subvol" || return 1
    done

    # create also other btrfs subvolumes defined in fstab=
    while read -r _fs_spec _fs_file _fs_vfstype _fs_mntops _fs_freq _fs_pass; do
        case "$_fs_spec" in
            ""|\#*) continue ;;
        esac
        case "$_fs_file" in
            / | /boot* | /dev* | /proc* | /run* | /sys* | /tmp* | /usr | /var)
                continue
                ;;
            *)
                if [ "$_fs_vfstype" = "btrfs" ]; then
                    gkh_create_subvolume "$_fs_file" || return 1
                else
                    # separate mount points
                    GKH_SEPARATE_MOUNTS="${_fs_file#/*} $GKH_SEPARATE_MOUNTS"
                fi
                ;;
        esac
    done < /etc/fstab

    # umount temporary subvolid=5
    if ! umount "$GKH_BTRFS_TOP_MNT"; then
        gkh_error "Failed to umount $GKH_BTRFS_TOP_MNT ($?)"
        return 1
    fi
    if ! rm -rf "$GKH_BTRFS_TOP_MNT"; then
        gkh_warn "Failed to remove temporary directory $GKH_BTRFS_TOP_MNT ($?)"
    fi

    GKH_ROOT_DIR="$_root_dir"
    return 0
}

gkh_btrfs_mount() {
    _dev="$1"

    gkh_info "Mount btrfs subvolume $GKH_ROOT_DIR on the $GKH_ROOT_DIR directory"
    if ! mount -t btrfs -o subvol="$GKH_ROOT_DIR" "$_dev" "$GKH_ROOT_DIR"; then
        gkh_error "Failed to mount btrfs subvolume $GKH_ROOT_DIR on the \
$GKH_ROOT_DIR directory ($?)"
        return 1
    fi
    GKH_MOUNTS="$GKH_ROOT_DIR $GKH_MOUNTS"
    if ! mount --make-private "$GKH_ROOT_DIR"; then
        gkh_error "Failed to make private mount $GKH_ROOT_DIR"
        return 1
    fi

    for _subvol in $GKH_BTRFS_SUBVOLS; do
        gkh_info "Mount btrfs subvolume $GKH_ROOT_DIR/$_subvol on the \
$GKH_ROOT_DIR/$_subvol directory"
        if ! mount -t btrfs -o "subvol=$GKH_ROOT_DIR/$_subvol" "$_dev" "$GKH_ROOT_DIR/$_subvol"; then
            gkh_error "Failed to mount subvolume $GKH_ROOT_DIR/$_subvol on the \
$GKH_ROOT_DIR/$_subvol directory ($?)"
            return 1
        fi
        GKH_MOUNTS="$GKH_ROOT_DIR/$_subvol $GKH_MOUNTS"
    done

    return 0
}

gkh_btrfs_clean() {
    # simply delete all subvolumes with --subvolid
    _subvolids="$(btrfs subvolume list / | grep geeko | awk '{ print $2 }' | sort -r)"
    for _subvolid in $_subvolids; do
        # double check
        if ! _subvolpath="$(btrfs inspect-internal subvolid-resolve "$_subvolid" / 2> /dev/null)"; then
            gkh_error "Failed to resolve btrfs subvolume with subvolid $_subvolid ($?)"
            continue
        fi
        gkh_info "Remove btrfs subvolume $_subvolpath with subvolid $_subvolid"
        if ! btrfs subvolume delete --subvolid "$_subvolid" / > /dev/null; then
            gkh_error "Failed to remove btrfs subvolume $_subvolpath with subvolid $_subvolid ($?)"
            return 1
        fi
    done
    return 0
}

gkh_remove_root_dir() {
    gkh_remove_dir "$GKH_ROOT_DIR"
}

gkh_create_root_dir() {
    gkh_info "Create $GKH_ROOT_DIR directory"
    gkh_mkdir "/" || return 1
    gkh_cleanup_add_task gkh_remove_root_dir

    # create directories of separate mount points
    for _d in $GKH_SEPARATE_MOUNTS; do
        gkh_info "Create $GKH_ROOT_DIR/$_d directory"
        gkh_mkdir "$_d" || return 1
    done

    return 0
}

gkh_bind_mount_vfs() {
    _esp_dir="$1"

    # shellcheck disable=SC2086
    for _d in $GKH_VFS ${_esp_dir:+"$GKH_EFIVARS_DIR" "$_esp_dir"}; do
        _target_dir="$_d"
        # in openSUSE the ESP is mounted in /boot/efi
        [ "$_d" = "$_esp_dir" ] && _target_dir="/boot/efi"
        gkh_mkdir "$_target_dir" || return 1
        if ! mount --rbind "$_d" "${GKH_ROOT_DIR}${_target_dir}"; then
            gkh_error "Failed to bind mount $_d to ${GKH_ROOT_DIR}${_target_dir} ($?)"
            return 1
        fi
        GKH_MOUNTS="${GKH_ROOT_DIR}/${_target_dir} $GKH_MOUNTS"
        if ! mount --make-rslave "${GKH_ROOT_DIR}${_target_dir}"; then
            gkh_error "Failed to make rslave mount ${GKH_ROOT_DIR}${_target_dir} ($?)"
            return 1
        fi
    done

    # the chicken-egg problem: mask selinux in GKH_ROOT_DIR
    if [ -e /sys/fs/selinux ]; then
        if ! mount -t tmpfs -o ro,size=1M tmpfs "$GKH_ROOT_DIR/sys/fs/selinux"; then
            gkh_error "Failed to mask $GKH_ROOT_DIR/sys/fs/selinux ($?)"
            return 1
        fi
        GKH_MOUNTS="${GKH_ROOT_DIR}/sys/fs/selinux $GKH_MOUNTS"
    fi

    return 0
}
