#!/bin/sh
# Copyright 2026 SUSE LLC
# SPDX-License-Identifier: Apache-2.0

GKH_EFIVARS_DIR="/sys/firmware/efi/efivars"
GKH_SECURE_BOOT_GUID="8be4df61-93ca-11d2-aa0d-00e098032b8c"
GKH_SYSTEMD_BOOT_GUID="4a67b082-0a4c-41cf-b6c7-440b29bb8c4f"
GKH_ESP_GUID="c12a7328-f81f-11d2-ba4b-00a0c93ec93b"
GKH_XBOOTLDR_GUID="bc13c2ff-59e6-4262-a352-b275fd6f7172"

# shellcheck disable=SC2034
GKH_grub_NAME="GRUB"
# shellcheck disable=SC2034
GKH_systemd_boot_NAME="systemd-boot"

GKH_EFI_BOOT_ORDER=
GKH_EFI_NEW_BOOT_ID=
GKH_GRUB_ESP_DIR=
GKH_GRUB_CUSTOM_ENTRY="/etc/grub.d/40_custom"
GKH_GRUB_CUSTOM_ENTRY_TMP_FILE=

gkh_is_secure_boot_enabled() {
    _var="$GKH_EFIVARS_DIR/SecureBoot-$GKH_SECURE_BOOT_GUID"
    [ -f "$_var" ] || return 1
    # 5th byte is 0x01 (enabled) or 0x00 (disabled)
    _val=$(od -An -t u1 -j 4 -N 1 "$_var" | tr -d ' ')
    [ "$_val" = "1" ]
}

gkh_is_grub() {
    grep -q "BOOT_IMAGE=" /proc/cmdline
}

gkh_is_systemd_boot() {
    ls "$GKH_EFIVARS_DIR/LoaderInfo-$GKH_SYSTEMD_BOOT_GUID" > /dev/null 2>&1 \
        && return 0
    return 1
}

gkh_get_esp_dev() {
    _dev="$(lsblk -r -n -o PATH,PARTTYPE \
        | awk -v guid="$GKH_ESP_GUID" '$2 == guid { print $1 }')"
    if [ -z "$_dev" ]; then
        _dev="$(findmnt -n -o SOURCE /boot/efi 2>/dev/null \
            || findmnt -n -o SOURCE /efi 2>/dev/null)"
    fi
    printf "%s" "$_dev"
}

gkh_get_xbootldr_dev() {
    lsblk -r -n -o PATH,PARTTYPE \
        | awk -v guid="$GKH_XBOOTLDR_GUID" '$2 == guid { print $1 }'
}

gkh_get_esp_distro_id() {
    _distro="$1"
    _distro_id=
    case "$_distro" in
        leap|tumbleweed) _distro_id="opensuse" ;;
        sles) _distro_id="sles" ;;
        *) return 1 ;;
    esac
    [ -z "$_distro_id" ] || printf '%s' "$_distro_id"
    return 0
}

gkh_get_efi_boot_order() {
    _boot_order="$(efibootmgr 2> /dev/null | awk '/^BootOrder:/ {print $2}')"
    _ret="$?"
    if [ "$_ret" -ne 0 ] || [ -z "$_boot_order" ]; then
        gkh_error "Failed to get BootOrder EFI variable ($_ret)"
        return 1
    fi
    # minimal format check (4 digits separated by commas)
    case "$_boot_order" in
        *,*) ;;
        *)
            gkh_error "Got an incorrectly formatted value in the BootOrder EFI \
variable: '$_boot_order'"
            return 1
            ;;
    esac
    printf '%s' "$_boot_order"
    return 0
}

gkh_set_efi_boot_order() {
    _boot_order="$1"
    if ! efibootmgr --bootorder "$_boot_order" > /dev/null 2>&1; then
        gkh_error "Failed to set BootOrder EFI variable ($?)"
        return 1
    fi
    return 0
}

gkh_restore_boot_order() {
    gkh_set_efi_boot_order "$GKH_EFI_BOOT_ORDER" || return 1
}

gkh_get_efi_boot_ids() {
    _partuuid="$1"
    _distro_id="$2"
    _exclude_filter="$3"

    # use only the first part of the PARTUUID, at least some images do not use
    # the full value on the EFI entry...
    # $ blkid -s PARTUUID -o value /dev/vda1
    # 511fa2c1-01
    # $ efibootmgr | grep fedora
    # Boot0002* Fedora	HD(1,MBR,0x511fa2c1,0x8800,0xfa000)/\EFI\fedora\shimaa64.efi
    _partuuid="${_partuuid%%-*}"
    _boot_entries="$(efibootmgr | grep "$_partuuid.*\\\\EFI\\\\$_distro_id\\\\")"
    _ret="$?"
    if [ "$_ret" -ne 0 ]; then
        gkh_error "Failed to get EFI boot entries ($_ret)"
        return 1
    fi
    _ret=1
    while IFS= read -r _boot_entry; do
        [ -n "$_boot_entry" ] || continue
        if [ -n "$_exclude_filter" ]; then
            _boot_id="$(printf '%s' "$_boot_entry" | grep -v "$_exclude_filter" | awk '{ print $1 }')"
        else
            _boot_id="$(printf '%s' "$_boot_entry" | awk '{ print $1 }')"
        fi
        _boot_id=${_boot_id#Boot}
        _boot_id=${_boot_id%\*}
        case "$_boot_id" in
            [0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f][0-9A-Fa-f])
                printf '%s\n' "$_boot_id"
                _ret=0
                ;;
        esac
    done <<EOF
$_boot_entries
EOF
    return "$_ret"
}

gkh_remove_efi_boot_id() {
    _boot_id="$1"
    if ! efibootmgr --bootnum "$_boot_id" --delete-bootnum > /dev/null 2>&1; then
        gkh_error "Failed to remove boot entry with id '$_boot_id' ($?)"
        return 1
    fi
    return 0
}

gkh_remove_new_boot_id() {
    gkh_remove_efi_boot_id "$GKH_EFI_NEW_BOOT_ID"
}

gkh_set_efi_boot_next() {
    _boot_id="$1"
    if ! efibootmgr --bootnext "$_boot_id" > /dev/null 2>&1; then
        gkh_error "Failed to set BootNext EFI variable ($?)"
        return 1
    fi
    return 0
}

gkh_remove_efi_boot_next() {
    if ! efibootmgr --delete-bootnext > /dev/null 2>&1; then
        gkh_error "Failed to remove BootNext EFI variable ($?)"
        return 1
    fi
    return 0
}

gkh_grub_install_package() {
    _arch="$1"

    # map system architecture to string used in package name
    case "$_arch" in
        aarch64) _arch="arm64" ;;
    esac
    _pkg="grub2-$_arch-efi"
    gkh_info "Install $_pkg in $GKH_ROOT_DIR"
    gkh_install_package "$_pkg" || return 1

    return 0
}

gkh_grub_configure() {
    if ! [ -e "$GKH_ROOT_DIR/etc/default/grub" ]; then
        gkh_error "Missing $GKH_ROOT_DIR/etc/default/grub"
        return 1
    fi
    gkh_info "Configure default kernel command line options in /etc/default/grub"
    if ! sed -i 's/^\(GRUB_CMDLINE_LINUX_DEFAULT="[^"]*\)"/\1 preempt=full mitigations=auto"/' "$GKH_ROOT_DIR/etc/default/grub"; then
        gkh_error "Failed to configure default kernel command line options in $GKH_ROOT_DIR/etc/default/grub ($?)"
        return 1
    fi
    if [ -e "$GKH_ROOT_DIR/etc/selinux/config" ]; then
        gkh_info "Configure SELinux in /etc/default/grub"
        if ! sed -i 's/^\(GRUB_CMDLINE_LINUX_DEFAULT="[^"]*\)"/\1 security=selinux selinux=1 enforcing=0"/' "$GKH_ROOT_DIR/etc/default/grub"; then
            gkh_error "Failed to configure SELinux in $GKH_ROOT_DIR/etc/default/grub ($?)"
            return 1
        fi
    fi
    gkh_info "Disable /etc/grub.d/31_efi_bootnext in /etc/default/grub"
    if ! printf 'GRUB_DISABLE_BOOTNEXT="true"\n' >> "$GKH_ROOT_DIR/etc/default/grub"; then
        gkh_error "Failed to configure GRUB_DISABLE_BOOTNEXT in $GKH_ROOT_DIR/etc/default/grub ($?)"
        return 1
    fi
    if _grub_abs="$(chroot "$GKH_ROOT_DIR" grub2-probe --target=abstraction /boot 2> /dev/null | tr '\n' ' ')" \
        && [ -n "$_grub_abs" ]; then
        gkh_info "$GKH_grub_NAME abstractions: ${_grub_abs}"
        case " ${_grub_abs} " in
            *" cryptodisk "*)
                gkh_info "Configure cryptodisk in /etc/default/grub"
                printf 'GRUB_ENABLE_CRYPTODISK="y"\n' >> "$GKH_ROOT_DIR/etc/default/grub"
                ;;
        esac
    fi
    return 0
}

gkh_grub_remove_from_esp() {
    gkh_remove_dir "$GKH_GRUB_ESP_DIR"
}

gkh_grub_install_in_esp() {
    _arch="$1"
    _distro_id="$2"
    _secure_boot="$3"

    GKH_GRUB_ESP_DIR="/boot/efi/EFI/$_distro_id/"
    gkh_info "Install $GKH_grub_NAME in $GKH_GRUB_ESP_DIR"
    # only remove ESP dir if it did not exist before!
    [ -e "$GKH_GRUB_ESP_DIR" ] || gkh_cleanup_add_task gkh_grub_remove_from_esp

    # Secure Boot => shim
    if [ "$_secure_boot" -eq 1 ]; then
        # MokManager.efi and shim.efi moved from /usr/lib64/efi/ to
        # /usr/share/efi/<ARCH>/ in openSUSE, but shim-install expects the
        # first directory
        if ! [ -d "$GKH_ROOT_DIR/usr/lib64/efi" ] \
            && [ -d "$GKH_ROOT_DIR/usr/share/efi/$_arch" ] \
            && ! chroot "$GKH_ROOT_DIR" ln -sfn "/usr/share/efi/$_arch" /usr/lib64/efi; then
            gkh_error "Failed to symlink /usr/share/efi/$_arch to /usr/lib64/efi ($?)"
            return 1
        fi
        if ! chroot "$GKH_ROOT_DIR" /usr/sbin/shim-install > /dev/null; then
            gkh_error "Failed to install $GKH_grub_NAME via shim-install ($?)"
            return 1
        fi
    else
        # map system architecture to string used in target
        case "$_arch" in
            aarch64) _arch="arm64" ;;
        esac
        if ! chroot "$GKH_ROOT_DIR" /usr/sbin/grub2-install \
            --target="$_arch-efi" \
            --efi-directory=/boot/efi \
            --bootloader-id="$_distro_id" \
            --recheck > /dev/null; then
            gkh_error "Failed to install $GKH_grub_NAME via grub2-install ($?)"
            return 1
        fi
    fi

    gkh_info "Generate grub.cfg"
    if ! chroot "$GKH_ROOT_DIR" /usr/sbin/grub2-mkconfig -o /boot/grub2/grub.cfg > /dev/null; then
        gkh_error "Failed to generate grub.cfg ($?)"
        return 1
    fi

    return 0
}

gkh_install_bootloader() {
    _distro="$1"
    _arch="$2"
    _fw="$3"
    _secure_boot="$4"
    _bootloader="$5"
    _esp_partuuid="$6"

    # implemented UEFI only
    [ "$_fw" = "uefi" ] || return 1

    # get id for distro
    _distro_id="$(gkh_get_esp_distro_id "$_distro")" || return 1

    # get current BootOrder
    gkh_info "Get BootOrder EFI variable"
    GKH_EFI_BOOT_ORDER="$(gkh_get_efi_boot_order)" || return 1
    gkh_cleanup_add_task gkh_restore_boot_order

    # install bootloader in ESP
    case "$_bootloader" in
        grub)
            gkh_grub_install_package "$_arch" || return 1
            gkh_grub_configure || return 1
            gkh_grub_install_in_esp "$_arch" "$_distro_id" "$_secure_boot" \
                || return 1
            ;;
        systemd-boot)
            #TODO: implement systemd-boot installation
            return 1
            ;;
    esac

    # get id of the new openSUSE entry, excluding "non-nx"
    # shim creates 2 entries in Tumbleweed: one for shim.efi (W^X) and other for
    # shim.non-nx.efi (No-Execute compatibility for older UEFI fw)
    gkh_info "Get identifier of $(gkh_print_name "$_distro") boot entry"
    GKH_EFI_NEW_BOOT_ID="$(gkh_get_efi_boot_ids "$_esp_partuuid" "$_distro_id" non-nx)" \
        || return 1
    gkh_cleanup_add_task gkh_remove_new_boot_id

    # restore original BootOrder, so a failed boot falls back to the previous OS
    gkh_info "Restore previous value in BootOrder EFI variable"
    gkh_restore_boot_order || return 1

    # set BootNext to openSUSE for the upcoming reboot only
    gkh_info "Set BootNext EFI variable to boot $(gkh_print_name "$_distro")"
    gkh_set_efi_boot_next "$GKH_EFI_NEW_BOOT_ID" || return 1
    gkh_cleanup_add_task gkh_remove_efi_boot_next

    return 0
}

gkh_remove_bootloader() {
    _distro="$1"
    _fw="$2"
    _bootloader="$3"
    _esp_partuuid="$4"
    _esp_dir="$5"

    # implemented UEFI only
    [ "$_fw" = "uefi" ] || return 1

    # get id for distro
    _distro_id="$(gkh_get_esp_distro_id "$_distro")" || return 1

    # remove openSUSE boot entries from UEFI
    if _boot_ids="$(gkh_get_efi_boot_ids "$_esp_partuuid" "$_distro_id" 2> /dev/null)"; then
        gkh_info "Remove $(gkh_print_name "$_distro") boot entries from UEFI"
        for _boot_id in $_boot_ids; do
            gkh_remove_efi_boot_id "$_boot_id" || return 1
        done
    fi

    # remove bootloader from ESP
    case "$_bootloader" in
        grub)
            GKH_GRUB_ESP_DIR="$_esp_dir/EFI/$_distro_id/"
            if [ -e "$GKH_GRUB_ESP_DIR" ]; then
                gkh_info "Remove $GKH_grub_NAME from $GKH_GRUB_ESP_DIR"
                gkh_grub_remove_from_esp || return 1
            fi
            ;;
        systemd-boot)
            #TODO: implement systemd-boot removal
            return 1
            ;;
    esac

    return 0
}

gkh_boot() {
    _distro="$1"
    _fw="$2"
    _esp_partuuid="$3"

    # implemented UEFI only
    [ "$_fw" = "uefi" ] || return 1

    # get id for distro
    _distro_id="$(gkh_get_esp_distro_id "$_distro")" || return 1

    # get id of the new openSUSE entry
    GKH_EFI_NEW_BOOT_ID="$(gkh_get_efi_boot_ids "$_esp_partuuid" "$_distro_id" non-nx)" \
        || return 1

    # set BootNext to openSUSE for the upcoming reboot only
    gkh_info "Set BootNext EFI variable to boot $(gkh_print_name "$_distro")"
    gkh_set_efi_boot_next "$GKH_EFI_NEW_BOOT_ID" || return 1
    gkh_cleanup_add_task gkh_remove_efi_boot_next

    return 0
}

gkh_restore_grub_custom_entry() {
    if [ -e "$GKH_GRUB_CUSTOM_ENTRY_TMP_FILE" ]; then
        gkh_cp "$GKH_GRUB_CUSTOM_ENTRY_TMP_FILE" "$GKH_GRUB_CUSTOM_ENTRY" "-a" \
            || return 1
        rm -f "$GKH_GRUB_CUSTOM_ENTRY_TMP_FILE"
    fi
    return 0
}

gkh_grub_generate_backup_entry() {
    _backup_id="$1"
    _backup_pretty_name="$2"
    _arch="$3"
    _secure_boot="$4"
    _esp_uuid="$5"

    _title="Geeko Backup"
    [ -n "$_backup_pretty_name" ] && _title="$_backup_pretty_name - $_title"

    case "$_arch" in
        x86_64) _arch="x64" ;;
        aarch64) _arch="aa64" ;;
    esac

    _chainloader="grub${_arch}.efi"
    [ "$_secure_boot" -eq 1 ] && _chainloader="shim${_arch}.efi"

    if [ -e "$GKH_GRUB_CUSTOM_ENTRY" ]; then
        if ! GKH_GRUB_CUSTOM_ENTRY_TMP_FILE="$(mktemp)"; then
            gkh_error "Failed to create temporary file ($?)"
            return 1
        fi
        gkh_cp "$GKH_GRUB_CUSTOM_ENTRY" "$GKH_GRUB_CUSTOM_ENTRY_TMP_FILE" "-a" \
            || return 1
        gkh_cleanup_add_task gkh_restore_grub_custom_entry
    fi

    {
        printf "menuentry '%s' --class %s --class gnu-linux --class gnu --class os {\n" \
            "$_title" "$_backup_id"
        printf '    insmod part_gpt\n'
        printf '    insmod fat\n'
        printf '    insmod chain\n'
        printf '    search --no-floppy --fs-uuid --set=root %s\n' \
            "$_esp_uuid"
        printf '    chainloader /EFI/%s/%s\n' "$_backup_id" "$_chainloader"
        printf '}\n'
    } >> "$GKH_GRUB_CUSTOM_ENTRY"

    return 0
}

gkh_generate_backup_bootloader_entry() {
    _backup_id="$1"
    _backup_pretty_name="$2"
    _arch="$3"
    _secure_boot="$4"
    _bootloader="$5"
    _esp_uuid="$6"

    case "$_bootloader" in
        grub)
            gkh_info "Generate boot entry in $GKH_grub_NAME for $_backup_pretty_name"
            if ! gkh_grub_generate_backup_entry \
                "$_backup_id" "$_backup_pretty_name" "$_arch" "$_secure_boot" "$_esp_uuid"; then
                gkh_error "Failed to generate boot entry in $GKH_grub_NAME ($?)"
                return 1
            fi
            ;;
        systemd-boot)
            #TODO: add backup entry in systemd-boot
            return 1
            ;;
    esac

    return 0
}

gkh_boost_bootloader() {
    _distro="$1"
    _bootloader="$2"
    _esp_partuuid="$3"

    # get id for distro
    _distro_id="$(gkh_get_esp_distro_id "$_distro")" || return 1

    # get id of the openSUSE entry
    _boot_id="$(gkh_get_efi_boot_ids "$_esp_partuuid" "$_distro_id" non-nx)" \
        || return 1

    # get current BootOrder
    gkh_info "Get BootOrder EFI variable"
    GKH_EFI_BOOT_ORDER="$(gkh_get_efi_boot_order)" || return 1
    gkh_cleanup_add_task gkh_restore_boot_order

    # set openSUSE first in BootOrder
    gkh_info "Set $(gkh_print_name "$_distro") boot entry $_boot_id first in \
BootNext EFI variable"
    gkh_set_efi_boot_order "${_boot_id},${GKH_EFI_BOOT_ORDER}" || return 1

    return 0
}
