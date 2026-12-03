#!/bin/sh
# Copyright 2026 SUSE LLC
# SPDX-License-Identifier: Apache-2.0

GKH_BAK_EXT=".GEEKO_BAK"

# shellcheck disable=SC2034
GKH_bios_NAME="Legacy BIOS"
# shellcheck disable=SC2034
GKH_uefi_NAME="UEFI"

GKH_SYSTEMD_UNITS=" NetworkManager systemd-networkd dnsmasq systemd-resolved \
 openvpn@ sshd bluetooth "

gkh_get_system_info() {
    # identify OS
    # shellcheck disable=SC1091
    os_id="$(. /etc/os-release 2> /dev/null && printf '%s' "${ID:-}")"
    # shellcheck disable=SC1091
    os_version="$(. /etc/os-release 2> /dev/null && printf '%s' "${VERSION_ID:-}")"
    # shellcheck disable=SC1091
    os_name="$(. /etc/os-release 2> /dev/null && printf '%s' "${NAME:-}")"
    if [ -z "$os_id" ] || [ -z "$os_version" ] || [ -z "$os_name" ]; then
        gkh_error "Failed to identify OS"
        return 1
    fi
    gkh_info "OS name: $os_name"
    gkh_info "OS version: $os_version"
    #TODO: enable more distros
    if [ "$os_id" != "fedora" ]; then
        gkh_error "Hop in $os_name not yet implemented"
        return 1
    fi

    # get system architecture
    system_arch="$(uname -m)"
    if [ -z "$system_arch" ]; then
        gkh_error "Failed to get system architecture"
        return 1
    fi
    gkh_info "System architecture: $system_arch"
    #TODO: enable more archs
    if [ "$system_arch" != "x86_64" ] && [ "$system_arch" != "aarch64" ]; then
        gkh_error "Hop in $system_arch not yet implemented"
        return 1
    fi

    # get system firmware
    system_fw="bios"
    if [ -d /sys/firmware/efi ]; then
        system_fw="uefi"
    fi
    gkh_info "System firmware: $(gkh_print_name "$system_fw")"
    #TODO: enable legacy BIOS?
    if [ "$system_fw" != "uefi" ]; then
        gkh_error "Hop in $(gkh_print_name "$system_fw") not yet implemented"
        return 1
    fi

    # get Secure Boot
    secure_boot=0
    gkh_is_secure_boot_enabled && secure_boot=1
    gkh_info "Secure Boot: $(gkh_print_enabled "$secure_boot")"

    # get bootloader
    bootloader=
    if gkh_is_grub; then
        bootloader="grub"
    elif gkh_is_systemd_boot; then
        bootloader="systemd-boot"
    fi
    gkh_info "Bootloader: $(gkh_print_name "$bootloader")"
    if [ -z "$bootloader" ]; then
        gkh_error "Hop implemented only with the following bootloaders: \
$(GKH_grub_NAME), $(GKH_systemd_boot_NAME)."
        return 1
    fi
    #TODO: enable systemd-boot
    if [ "$bootloader" = "systemd-boot" ]; then
        gkh_error "Hop in $(gkh_print_name "$bootloader") not yet implemented"
        return 1
    fi

    # get ESP device
    esp_dev="$(gkh_get_esp_dev)"
    if [ -z "$esp_dev" ]; then
        gkh_error "Failed to get ESP device"
        return 1
    fi
    gkh_info "ESP device: $esp_dev"

    # get UUID of ESP device
    esp_uuid="$(blkid -s UUID -o value "$esp_dev")"
    if [ -z "$esp_uuid" ]; then
        gkh_error "Failed to get UUID of ESP device"
        return 1
    fi
    gkh_info "ESP device UUID: $esp_uuid"

    # get PARTUUID of ESP device
    esp_partuuid="$(blkid -s PARTUUID -o value "$esp_dev")"
    if [ -z "$esp_partuuid" ]; then
        gkh_error "Failed to get PARTUUID of ESP device"
        return 1
    fi
    gkh_info "ESP device PARTUUID: $esp_partuuid"

    # get ESP FSTYPE
    esp_fstype="$(findmnt -n -o FSTYPE "$esp_dev")"
    if [ -z "$esp_fstype" ]; then
        gkh_error "Failed to get ESP FSTYPE"
        return 1
    fi
    gkh_info "ESP FSTYPE: $esp_fstype"
    if [ "$esp_fstype" != "vfat" ]; then
        gkh_error "An ESP with an FSTYPE other than vfat is not supported"
        return 1
    fi

    # get directory where the ESP is mounted
    esp_dir="$(findmnt -n -o TARGET "$esp_dev")"
    if [ -z "$esp_dir" ]; then
        gkh_error "Failed to get directory where the ESP is mounted"
        return 1
    fi
    gkh_info "ESP directory: $esp_dir"

    # get XBOOTLDR device
    xbootldr_dev="$(gkh_get_xbootldr_dev)"
    gkh_info "XBOOTLDR device: ${xbootldr_dev:-no}"
    if [ -n "$xbootldr_dev" ]; then
        # get UUID of XBOOTLDR device
        xbootldr_dev_uuid="$(blkid -s UUID -o value "$xbootldr_dev")"
        if [ -z "$xbootldr_dev_uuid" ]; then
            gkh_error "Failed to get UUID of XBOOTLDR device"
            return 1
        fi
        gkh_info "XBOOTLDR device UUID: $xbootldr_dev_uuid"

        # get XBOOTLDR FSTYPE (it should be vfat, but Fedora likes ext4...)
        xbootldr_fstype="$(findmnt -n -o FSTYPE "$xbootldr_dev")"
        if [ -z "$xbootldr_fstype" ]; then
            gkh_error "Failed to get XBOOTLDR FSTYPE"
            return 1
        fi
        gkh_info "XBOOTLDR FSTYPE: $xbootldr_fstype"

        # get directory where the XBOOTLDR is mounted
        xbootldr_dir="$(findmnt -n -o TARGET "$xbootldr_dev")"
        if [ -z "$xbootldr_dir" ]; then
            gkh_error "Failed to get directory where the XBOOTLDR is mounted"
            return 1
        fi
        gkh_info "XBOOTLDR directory: $xbootldr_dir"
    fi

    # get rootfs device
    rootfs_dev="$(findmnt -n -o SOURCE /)"
    if [ -z "$rootfs_dev" ]; then
        gkh_error "Failed to get rootfs device"
        return 1
    fi
    # strip snapshot suffix, e.g.: /dev/vda3[/root]]
    rootfs_dev="${rootfs_dev%%[*}"
    gkh_info "rootfs device: $rootfs_dev"

    # get UUID of rootfs device
    rootfs_uuid="$(blkid -s UUID -o value "$rootfs_dev")"
    if [ -z "$rootfs_uuid" ]; then
        gkh_error "Failed to get UUID of rootfs device"
        return 1
    fi
    gkh_info "rootfs device UUID: $rootfs_uuid"

    # get rootfs FSTYPE
    rootfs_fstype="$(findmnt -n -o FSTYPE /)"
    if [ -z "$rootfs_fstype" ]; then
        gkh_error "Failed to get rootfs FSTYPE"
        return 1
    fi
    gkh_info "rootfs FSTYPE: $rootfs_fstype"
    #TODO: enable non-btrfs filesystems
    if [ "$rootfs_fstype" != "btrfs" ]; then
        gkh_error "Hop in $rootfs_fstype not yet implemented"
        return 1
    fi

    return 0
}

gkh_generate_fstab() {
    _distro="$1"
    _rootfs_uuid="$2"
    _rootfs_fstype="$3"
    _esp_uuid="$4"
    _xbootldr_uuid="$5"
    _xbootldr_fstype="$6"

    gkh_info "Generate /etc/fstab with btrfs subvolumes for $(gkh_print_name "$_distro")"
    _fstab_root_options="defaults"
    _fstab_subvol_root="/@"
    _vfat_options="utf8,dmask=0077,noexec,nodev,nosuid,nosymfollow"
    if [ "$_rootfs_fstype" = "btrfs" ]; then
        _fstab_root_options="$_fstab_root_options,subvol=$GKH_ROOT_DIR"
        _fstab_subvol_root="$GKH_ROOT_DIR"
    fi
    {
        printf '# Generated by geeko-hop\n'
        printf 'UUID=%s  /  btrfs  %s  0  0\n' \
            "$_rootfs_uuid" "$_fstab_root_options"
        for _subvol in $GKH_OPENSUSE_BTRFS_SUBVOLS; do
            printf 'UUID=%s  /%s  btrfs  subvol=%s/%s  0  0\n' \
                "$_rootfs_uuid" "$_subvol" "$_fstab_subvol_root" "$_subvol"
        done
        if [ -z "$_xbootldr_uuid" ]; then
            printf 'UUID=%s  /boot/efi  vfat  %s  0  2\n' \
                "$_esp_uuid" "$_vfat_options"
        else
            printf 'UUID=%s  /efi  vfat  %s  0  2\n' "$_esp_uuid" "$_vfat_options"
            _xbootldr_options="$_vfat_options"
            if [ "$_xbootldr_fstype" != "vfat" ]; then
                _xbootldr_options="defaults"
            fi
            printf 'UUID=%s  /boot  %s  %s  0  2\n' \
                "$_xbootldr_uuid" "$_xbootldr_fstype" "$_xbootldr_options"
        fi
    } >> "$GKH_ROOT_DIR/etc/fstab"

    gkh_info "Migrate mounts from /etc/fstab"
    while read -r _fs_spec _fs_file _fs_vfstype _fs_mntops _fs_freq _fs_pass; do
        case "$_fs_spec" in
            ""|\#*) continue ;;
        esac
        case "$_fs_file" in
            / | /boot* | /dev* | /proc* | /run* | /sys* | /tmp* | /usr | /var)
                continue
                ;;
            *)
                # btrfs subvolumes need special handling
                if [ "$_fs_vfstype" = "btrfs" ]; then
                    if [ "${_fs_mntops#*subvol=}" != "$_fs_mntops" ]; then
                        _fs_mntops=$(printf '%s' "$_fs_mntops" \
                            | sed 's|subvol=[^,]*|subvol='"${_fstab_subvol_root}${_fs_file%/}"'|')
                    else
                        _fs_mntops="subvol=${_fstab_subvol_root}${_fs_file},${_fs_mntops}"
                    fi
                fi
                ;;
        esac
        gkh_info "$_fs_spec -> $_fs_file ($_fs_vfstype)"
        printf '%s  %s  %s  %s  %s  %s\n' \
            "$_fs_spec" \
            "$_fs_file" \
            "$_fs_vfstype" \
            "$_fs_mntops" \
            "${_fs_freq:-0}" \
            "${_fs_pass:-0}" \
            >> "$GKH_ROOT_DIR/etc/fstab"
    done < /etc/fstab

    if findmnt --verify --fstab --tab-file "$GKH_ROOT_DIR/etc/fstab" \
        --target "$GKH_ROOT_DIR" > /dev/null; then
        gkh_info "Verified syntax of $GKH_ROOT_DIR/etc/fstab"
    else
        gkh_error "Verification of $GKH_ROOT_DIR/etc/fstab failed"
        return 1
    fi

    return 0
}

gkh_migrate_dm_conf() {
    gkh_info "Migrate device mapper configuration"
    for _f in integritytab clonetab crypttab veritytab; do
        [ -e "/etc/$_f" ] || continue
        gkh_cp "/etc/$_f" || return 1
    done

    # verity certificates
    if ! gkh_is_dir_empty "/etc/verity.d"; then
        gkh_info "Migrate verity certificates"
        gkh_mkdir "/etc/verity.d" || return 1
        for _f in /etc/verity.d/*; do
            [ -e "$_f" ] || continue
            gkh_cp "$_f" || return 1
        done
    fi

    #TODO: there is probably more work to be done here

    return 0
}

gkh_migrate_users() {
    # root password
    _root_hash="$(awk -F: '$1=="root" {print $2}' /etc/shadow)"
    case "$_root_hash" in
        \$*)
            gkh_info "Migrate root password"
            if ! awk -F: -v hash="$_root_hash" 'BEGIN {OFS=":"} $1=="root" {$2=hash} {print}' \
                "$GKH_ROOT_DIR/etc/shadow" > "$GKH_ROOT_DIR/etc/shadow.tmp"; then
                gkh_error "Failed to create $GKH_ROOT_DIR/etc/shadow.tmp"
                return 1
            fi
            if ! mv "$GKH_ROOT_DIR/etc/shadow.tmp" "$GKH_ROOT_DIR/etc/shadow"; then
                gkh_error "Failed to move $GKH_ROOT_DIR/etc/shadow.tmp to \
$GKH_ROOT_DIR/etc/shadow"
                return 1
            fi
            if ! chroot "$GKH_ROOT_DIR" /usr/bin/chown root:shadow /etc/shadow; then
                gkh_error "Failed to chown $GKH_ROOT_DIR/etc/shadow"
                return 1
            fi
            if ! chmod 640 "$GKH_ROOT_DIR/etc/shadow"; then
                gkh_error "Failed to chmod $GKH_ROOT_DIR/etc/shadow"
                return 1
            fi
            # Double-check
            if ! grep -q "^root:\$[^:]*:" "$GKH_ROOT_DIR/etc/shadow"; then
                gkh_error "Failed to migrate root password"
                return 1
            fi
            ;;
        *)
            # "*", "!!", "!", or any other locked state
            gkh_info "Root account locked or has no password, skipping \
migration"
            ;;
    esac

    # /root directory: authorized_keys, bash history...
    if ! gkh_is_dir_empty "/root"; then
        gkh_cp "/root/." "/root/" "-a" || return 1
    fi

    # human users: UID 1000..59999
    _users="$(awk -F: '$3 >= 1000 && $3 < 60000 {print $1}' /etc/passwd \
        | tr '\n' ' ')"
    if [ -n "$_users" ]; then
        gkh_info "Migrate users: $_users"

        # /etc/passwd
        if ! awk -F: '$3 >= 1000 && $3 < 60000' /etc/passwd \
            >> "$GKH_ROOT_DIR/etc/passwd"; then
            gkh_error "Failed to migrate /etc/passwd ($?)"
            return 1
        fi

        # /etc/shadow
        if ! awk -F: 'NR==FNR { if ($3 >= 1000 && $3 < 60000) a[$1]; next } $1 in a' \
            /etc/passwd /etc/shadow >> "$GKH_ROOT_DIR/etc/shadow"; then
            gkh_error "Failed to migrate /etc/shadow ($?)"
            return 1
        fi

        # /etc/group
        if ! awk -F: '$3 >= 1000 && $3 < 60000' /etc/group \
            >> "$GKH_ROOT_DIR/etc/group"; then
            gkh_error "Failed to migrate /etc/group ($?)"
            return 1
        fi
    fi

    # sudoers
    if ! gkh_is_dir_empty "/etc/sudoers.d"; then
        gkh_info "Migrate sudoers configuration drop-ins"
        for _f in /etc/sudoers.d/*; do
            [ -e "$_f" ] || continue
            gkh_cp "$_f" || return 1
            # Set permissions required for sudoers drop-ins
            if ! chmod 440 "${GKH_ROOT_DIR}${_f}"; then
                gkh_error "Failed to chmod ${GKH_ROOT_DIR}${_f} ($?)"
                return 1
            fi
        done
    fi

    return 0
}

gkh_migrate_network_conf() {
    # NetworkManager
    if ! gkh_is_dir_empty "/etc/NetworkManager/system-connections"; then
        gkh_info "Migrate NetworkManager connection profiles"
        gkh_mkdir "/etc/NetworkManager/system-connections" || return 1
        for _f in /etc/NetworkManager/system-connections/*; do
            [ -e "$_f" ] || continue
            gkh_cp "$_f" || return 1
            # Set permissions required by NetworkManager
            if ! chmod 600 "${GKH_ROOT_DIR}${_f}"; then
                gkh_error "Failed to chmod ${GKH_ROOT_DIR}${_f} ($?)"
                return 1
            fi
        done
    fi
    if ! gkh_is_dir_empty "/etc/NetworkManager/conf.d"; then
        gkh_info "Migrate NetworkManager configuration drop-ins as \
$GKH_BAK_EXT"
        gkh_mkdir "/etc/NetworkManager/conf.d" || return 1
        for _f in /etc/NetworkManager/conf.d/*; do
            [ -e "$_f" ] || continue
            gkh_cp "$_f" "${_f}${GKH_BAK_EXT}" || return 1
        done
    fi

    # systemd-networkd
    if ! gkh_is_dir_empty "/etc/systemd/network"; then
        gkh_info "Migrate systemd-networkd configuration files"
        gkh_mkdir "/etc/systemd/network" || return 1
        for _f in /etc/systemd/network/*; do
            [ -e "$_f" ] || continue
            gkh_cp "$_f" || return 1
        done
    fi
    if ! gkh_is_dir_empty "/etc/systemd/networkd.conf.d"; then
        gkh_info "Migrate systemd-networkd configuration drop-ins as \
$GKH_BAK_EXT"
        gkh_mkdir "/etc/systemd/networkd.conf.d" || return 1
        for _f in /etc/systemd/networkd.conf.d/*; do
            [ -e "$_f" ] || continue
            gkh_cp "$_f" "${_f}${GKH_BAK_EXT}" || return 1
        done
    fi

    # iwd
    if ! gkh_is_dir_empty "/var/lib/iwd"; then
        gkh_info "Migrate iwd Wi-Fi configuration files"
        gkh_mkdir "/var/lib/iwd" || return 1
        for _f in /var/lib/iwd/*; do
            [ -e "$_f" ] || continue
            gkh_cp "$_f" || return 1
            # Set permissions required by iwd
            if ! chmod 600 "${GKH_ROOT_DIR}${_f}"; then
                gkh_error "Failed to chmod ${GKH_ROOT_DIR}${_f} ($?)"
                return 1
            fi
        done
    fi

    # wpa_supplicant
    if [ -e "/etc/wpa_supplicant/wpa_supplicant.conf" ]; then
        gkh_info "Migrate wpa_supplicant configuration"
        gkh_mkdir "/etc/wpa_supplicant" || return 1
        gkh_cp "/etc/wpa_supplicant/wpa_supplicant.conf" || return 1
    fi

    # legacy sysconfig network scripts
    if ! gkh_is_dir_empty "/etc/sysconfig/network-scripts"; then
        gkh_info "Migrate legacy sysconfig network scripts"
        # openSUSE expects these scripts in /etc/sysconfig/network
        gkh_mkdir "/etc/sysconfig/network" || return 1
        for _f in /etc/sysconfig/network-scripts/ifcfg-*; do
            [ -e "$_f" ] || continue
            gkh_cp "$_f" "$GKH_ROOT_DIR/etc/sysconfig/network/" || return 1
        done
    fi

    # resolv.conf
    gkh_info "Migrate DNS configuration"
    gkh_cp "/etc/resolv.conf" "/etc/resolv.conf" "-L" || return 1

    # /etc/hosts
    if [ -e "/etc/hosts" ]; then
        gkh_info "Merge /etc/hosts"
        while read -r _l; do
            case "$_l" in
                # skip empty lines, comments and loopback
                "" | \#* | *127.0.0.1*localhost* | *::1*localhost*) 
                    continue
                    ;;
                *)
                    printf '%s\n' "$_l" >> "$GKH_ROOT_DIR/etc/hosts"
                    ;;
            esac
        done < /etc/hosts
    fi

    # dnsmasq
    if ! gkh_is_dir_empty "/etc/dnsmasq.d"; then
        gkh_info "Migrate dnsmasq configuration drop-ins"
        gkh_mkdir "/etc/dnsmasq.d" || return 1
        for _f in /etc/dnsmasq.d/*; do
            [ -e "$_f" ] || continue
            gkh_cp "$_f" || return 1
        done
    fi

    # systemd-resolved
    if ! gkh_is_dir_empty "/etc/systemd/resolved.conf.d"; then
        gkh_info "Migrate systemd-resolved configuration drop-ins"
        gkh_mkdir "/etc/systemd/resolved.conf.d" || return 1
        for _f in /etc/systemd/resolved.conf.d/*; do
            [ -e "$_f" ] || continue
            gkh_cp "$_f" || return 1
        done
    fi

    # OpenVPN
    if [ -d "/etc/openvpn" ]; then
        gkh_info "Migrate OpenVPN profiles and keys"
        gkh_mkdir "/etc/openvpn" || return 1
        for _d in client server; do
            if ! gkh_is_dir_empty "/etc/openvpn/$_d"; then
                gkh_cp "/etc/openvpn/$_d" "/etc/openvpn/" "-a" || return 1
            fi
        done
        # enforce permissions, omit the openvpn/nm-openvpn group for now...
        find "$GKH_ROOT_DIR/etc/openvpn" -type d -exec chmod 700 {} +
        find "$GKH_ROOT_DIR/etc/openvpn" -type f -exec chmod 600 {} +
    fi

    return 0
}

gkh_migrate_ssh_conf() {
    [ -d "/etc/ssh" ] || return 0

    # host keys
    if ls /etc/ssh/ssh_host_* > /dev/null 2>&1; then
        gkh_info "Migrate SSH host keys"
        gkh_mkdir "/etc/ssh" || return 1
        for _f in /etc/ssh/ssh_host_*; do
            [ -e "$_f" ] || continue
            gkh_cp "$_f" || return 1
            _mode="600"
            [ "${_f%.pub}" != "$_f" ] && _mode="644"
            if ! chmod "$_mode" "${GKH_ROOT_DIR}${_f}"; then
                gkh_error "Failed to chmod ${GKH_ROOT_DIR}${_f} ($?)"
                return 1
            fi
        done
    fi

    # server drop-ins
    if ! gkh_is_dir_empty "/etc/ssh/sshd_config.d"; then
        gkh_info "Migrate SSH server configuration drop-ins"
        gkh_mkdir "/etc/ssh/sshd_config.d" || return 1
        for _f in /etc/ssh/sshd_config.d/*; do
            [ -e "$_f" ] || continue
            gkh_cp "$_f" || return 1
        done
    fi

    # client drop-ins
    if ! gkh_is_dir_empty "/etc/ssh/ssh_config.d"; then
        gkh_info "Migrate SSH client configuration drop-ins"
        gkh_mkdir "/etc/ssh/ssh_config.d" || return 1
        for _f in /etc/ssh/ssh_config.d/*; do
            [ -e "$_f" ] || continue
            gkh_cp "$_f" || return 1
        done
    fi

    return 0
}

gkh_migrate_system_conf() {
    _distro="$1"
    _rootfs_uuid="$2"
    _rootfs_fstype="$3"
    _esp_uuid="$4"
    _xbootldr_uuid="$5"
    _xbootldr_fstype="$6"

    gkh_mkdir "/etc" || return 1

    # fstab
    if ! gkh_generate_fstab \
        "$_distro" \
        "$_rootfs_uuid" "$_rootfs_fstype" \
        "$_esp_uuid" \
        "$_xbootldr_uuid" "$_xbootldr_fstype"; then
        gkh_error "Failed to generate $GKH_ROOT_DIR/etc/fstab ($?)"
        return 1
    fi

    # device mapper configuration
    if ! gkh_migrate_dm_conf; then
        gkh_error "Failed to migrate device mapper configuration"
        return 1
    fi

    # users
    if ! gkh_migrate_users; then
        gkh_error "Failed to migrate users"
        return 1
    fi

    # network
    if ! gkh_migrate_network_conf; then
        gkh_error "Failed to migrate network configuration"
        return 1
    fi

    # ssh
    if ! gkh_migrate_ssh_conf; then
        gkh_error "Failed to migrate SSH configuration"
        return 1
    fi

    # others important
    gkh_info "Migrate hostname, location and console keyboard configuration"
    if [ -e "/etc/hostname" ]; then
        gkh_cp "/etc/hostname" || return 1
    fi
    if [ -e "/etc/localtime" ]; then
        gkh_cp "/etc/localtime" "/etc/localtime" "-P" || return 1
    fi
    if [ -e "/etc/locale.conf" ]; then
        gkh_cp "/etc/locale.conf" || return 1
    fi
    if [ -e "/etc/vconsole.conf" ]; then
        gkh_cp "/etc/vconsole.conf" || return 1
    fi

    # bluetooth pairings
    if ! gkh_is_dir_empty "/var/lib/bluetooth"; then
        gkh_info "Migrate Bluetooth pairings"
        gkh_mkdir "/var/lib/bluetooth" || return 1
        gkh_cp "/var/lib/bluetooth" "/var/lib/" "-a" || return 1
    fi

    # libvirt
    if ! gkh_is_dir_empty "/etc/libvirt"; then
        gkh_info "Migrate libvirt definitions"
        gkh_mkdir "/etc/libvirt" || return 1
        gkh_cp "/etc/libvirt" "/etc/" "-a" || return 1
    fi

    #TODO: systemd drop-ins?

    #TODO: more configuration that should be migrated?

    gkh_confirm "You can review and modify configuration in $GKH_ROOT_DIR/etc. \
Confirm to continue" \
        || return 1

    return 0
}

gkh_post_install_actions() {
    _os_id="$1"

    # apply systemd presets
    if ! chroot "$GKH_ROOT_DIR" /usr/bin/systemctl preset-all > /dev/null 2>&1; then
        gkh_error "Failed to run 'systemctl preset-all' in $GKH_ROOT_DIR ($?)"
        return 1
    fi

    #TODO: what other systemd units should be enabled in openSUSE?
    for _u in $GKH_SYSTEMD_UNITS; do
        if systemctl -q is-enabled "${_u}.service"; then
            gkh_info "Enable ${_u}.service"
            if ! chroot "$GKH_ROOT_DIR" /usr/bin/systemctl enable "${_u}.service" > /dev/null 2>&1; then
                gkh_error "Failed to enable ${_u}.service in $GKH_ROOT_DIR ($?)"
                return 1
            fi
        fi
    done

    # Fedora handles sudo via wheel group
    if [ "$_os_id" = "fedora" ]; then
        gkh_mkdir "/etc/sudoers.d" || return 1
        {
            printf 'Defaults !targetpw\n'
            printf '%%wheel ALL=(ALL:ALL) ALL\n'
        } > "$GKH_ROOT_DIR/etc/sudoers.d/10-wheel"
        _users="$(awk -F: '$3 >= 1000 && $3 < 60000 {print $1}' /etc/passwd \
            | tr '\n' ' ')"
        for _u in $_users; do
            _u_groups=" $(id -nG "$_u") "
            case "$_u_groups" in
                *" wheel "*)
                    gkh_info "Grant wheel/sudo access to $_u"
                    if ! chroot "$GKH_ROOT_DIR" /usr/sbin/usermod -aG wheel "$_u" > /dev/null 2>&1; then
                        gkh_error "Failed to usermod -aG wheel $_u in $GKH_ROOT_DIR"
                        return 1
                    fi
                    ;;
            esac
        done
    fi

    # force SELinux relabel on first boot
    if [ -e "$GKH_ROOT_DIR/etc/selinux/config" ] \
        && ! echo "-F" > "$GKH_ROOT_DIR/.autorelabel"; then
        gkh_error "Failed to create $GKH_ROOT_DIR/.autorelabel ($?)"
        return 1
    fi

    # copy ourselves, the user has to commit from there
    gkh_cp "$GKH_SCRIPT" "$GKH_SCRIPT" "-L" || return 1
    gkh_mkdir "$GKH_LIB_DIR" || return 1
    gkh_cp "$GKH_LIB_DIR/." "$GKH_LIB_DIR/" "-a" || return 1

    # copy os-release, so we know the previous distro
    gkh_mkdir "/etc/$GKH_BACKUP_NAME" || return 1
    gkh_cp "/etc/os-release" "/etc/$GKH_BACKUP_NAME" "-L" || return 1

    gkh_confirm "You can review and modify post-install actions performed in \
$GKH_ROOT_DIR. Confirm to continue" \
        || return 1

    return 0
}

gkh_migrate_system_data() {
    _distro="$1"
    _rootfs_dev="$2"
    _rootfs_fstype="$3"

    # skip for now if there is no btrfs CoW
    #TODO: plan for non-btrfs rootfs
    #TODO: plan for NoCoW directories with a lot of data
    [ "$_rootfs_fstype" = "btrfs" ] || return 0

    # /home
    _home_dirs=
    for _d in /home/*; do
        [ -d "$_d" ] || continue
        gkh_is_dir_in_dev "$_d" "$_rootfs_dev" || continue

        gkh_info "Migrate $_d data"
        if gkh_is_nocow "$_d"; then
            gkh_warn "$_d has the NoCoW attribute set"
            gkh_confirm "Reflink copy not available in $_d, if it takes up a \
lot of space, an equivalent amount of available space will be required. \
Confirm to continue" \
                || continue
        fi

        gkh_mkdir "$_d" || return 1
        gkh_cp "$_d/." "$_d/" "-a --reflink=auto" || return 1
        _home_dirs=1

        # get user from directory name
        _user="${_d#/home/*}"
        if ! chroot "$GKH_ROOT_DIR" /usr/bin/chown -R "$_user:" "$_d"; then
            gkh_error "Failed to chown ${GKH_ROOT_DIR}${_d}"
            return 1
        fi
    done
    if [ -n "$_home_dirs" ]; then
        gkh_confirm "You can review and modify data in $GKH_ROOT_DIR/home. \
Confirm to continue" \
            || return 1
    fi

    # /srv
    _srv_dirs=""
    for _d in /srv/*; do
        if gkh_is_dir_empty "$_d" \
            || ! gkh_is_dir_in_dev "$_d" "$_rootfs_dev"; then
            continue
        fi

        gkh_info "Migrate $_d data"
        if gkh_is_nocow "$_d"; then
            gkh_warn "$_d has the NoCoW attribute set"
            gkh_confirm "Reflink copy not available in $_d, if it takes up a \
lot of space, an equivalent amount of available space will be required. \
Confirm to continue" \
                || continue
        fi

        gkh_mkdir "$_d" || return 1
        gkh_cp "$_d/." "$_d/" "-a --reflink=auto" || return 1
        _srv_dirs=1

        # set specific users/groups in openSUSE
        unset _owner
        case "${_d#/srv/*}" in
            ftp)
                _owner="ftp:ftp"
                ;;
            git)
                _owner="git:git"
                ;;
            svn)
                _owner="svn:svn"
                ;;
            tftpboot)
                _owner="tftp:tftp"
                ;;
            www)
                _owner="wwwrun:www"
                ;;
            *)
                gkh_warn "Ownership of $_d not automatically handled, it \
may need a manual 'chown -R' after reboot (or before, using chroot) if it's \
owned by a specific user/group"
                ;;
        esac
        [ -n "$_owner" ] || continue
        gkh_info "Set user/group for $_d in $(gkh_print_name "$_distro")"
        if ! chroot "$GKH_ROOT_DIR" /usr/bin/chown -R "$_owner" "$_d"; then
            gkh_error "Failed to chown ${GKH_ROOT_DIR}${_d}"
            return 1
        fi
    done
    if [ -n "$_srv_dirs" ]; then
        gkh_confirm "You can review and modify data in $GKH_ROOT_DIR/srv. \
Confirm to continue" \
            || return 1
    fi

    # some directories in /var/lib that contain data
    _var_lib_dirs=""
    for _d in libvirt machines mariadb mysql pgsql redis; do
        _d="/var/lib/$_d"
        if gkh_is_dir_empty "$_d" \
            || ! gkh_is_dir_in_dev "$_d" "$_rootfs_dev"; then
            continue
        fi

        gkh_info "Migrate $_d data"
        if gkh_is_nocow "$_d"; then
            gkh_warn "$_d has the NoCoW attribute set"
            gkh_confirm "Reflink copy not available in $_d, if it takes up a \
lot of space, an equivalent amount of available space will be required. \
Confirm to continue" \
                || continue
        fi

        gkh_mkdir "$_d" || return 1
        gkh_cp "$_d/." "$_d/" "-a --reflink=auto" || return 1
        _var_lib_dirs="${_var_lib_dirs}${_var_lib_dirs:+, }${_d#/var/lib/*}"

        # set specific users/groups in openSUSE
        unset _owner
        case "${_d#/var/lib/*}" in
            libvirt)
                _d="$_d/qemu"
                _owner="qemu:qemu"
                ;;
            mariadb|mysql)
                _owner="mysql:mysql"
                ;;
            pgsql)
                _owner="postgres:postgres"
                ;;
            redis)
                _owner="redis:redis"
                ;;
        esac
        [ -n "$_owner" ] || continue
        gkh_info "Set user/group for $_d in $(gkh_print_name "$_distro")"
        if ! chroot "$GKH_ROOT_DIR" /usr/bin/chown -R "$_owner" "$_d"; then
            gkh_error "Failed to chown ${GKH_ROOT_DIR}${_d}"
            return 1
        fi
    done
    if [ -n "$_var_lib_dirs" ]; then
        gkh_confirm "You can review and modify data from ${_var_lib_dirs} in \
$GKH_ROOT_DIR/var/lib/. Confirm to continue" \
            || return 1
    fi

    return 0
}

gkh_migrate_system_applications() {
    _rootfs_dev="$1"

    #TODO: /opt
    if ! gkh_is_dir_empty "/opt" \
        && gkh_is_dir_in_dev "/opt" "$_rootfs_dev"; then
        gkh_warn "Migration of /opt not yet implemented"
    fi

    #TODO: /usr/local trap, conf + data + compiled binaries...
    if [ -d "/usr/local" ]; then
        gkh_warn "Migration of /usr/local not yet implemented"
    fi

    return 0
}

gkh_final_actions() {
    # let openSUSE regenerate DNS conf
    if ! rm -f "$GKH_ROOT_DIR/etc/resolv.conf"; then
        gkh_error "Failed to remove $GKH_ROOT_DIR/etc/resolv.conf ($?)"
        return 1
    fi

    return 0
}
