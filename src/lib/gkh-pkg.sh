#!/bin/sh
# Copyright 2026 SUSE LLC
# SPDX-License-Identifier: Apache-2.0

# static lists of patterns and packages
GKH_GEEKO_HOP_PACKAGES=" coreutils curl e2fsprogs findutils gawk jq sed tar \
 util-linux util-linux-systemd "
GKH_INSTALL_PACKAGES="$GKH_GEEKO_HOP_PACKAGES nano patterns-base-enhanced_base \
 patterns-base-selinux "
GKH_GRUB_PACKAGES=" grub2-branding-openSUSE "
GKH_DESKTOP_PACKAGES=" adwaita-fonts cantarell-fonts google-noto-sans-fonts \
 google-noto-coloremoji-fonts liberation-fonts patterns-fonts-fonts \
 patterns-fonts-fonts_opt wallpaper-branding-openSUSE "
GKH_FEDORA_PACKAGES=" system-group-wheel sudo-policy-wheel-auth-self "
GKH_FEDORA_DESKTOP_PACKAGES=" gnome-shell:gnome plasma-workspace:kde \
 xfce4-session:xfce lxqt-session:lxqt cinnamon:cinnamon \
 mate-session-manager:mate budgie-desktop:budgie sway:sway "
# static list of binaries that can be ignored: shell built-ins, etc.
#TODO: curate list of ignored binaries
GKH_GEEKO_HOP_BINARIES=" geeko-hop geeko-hop-to-leap geeko-hop-to-tumbleweed "
GKH_SHELL_BUILTINS=" alias bg cd command fc fg getopts hash jobs read type \
 ulimit umask unalias wait "
GKH_DNF_BINARIES=" dnf dnf4 microdnf dnf-3 dnf5 dnf5daemon-server yum "
GKH_IGNORE_BINARIES="$GKH_GEEKO_HOP_BINARIES $GKH_SHELL_BUILTINS \
 $GKH_DNF_BINARIES adduser apropos.man-db bashbug-64 gen_grub_cfgstub \
 grub2-switch-to-blscfg grubby ifenslave liveinst man.man-db shepherd-bins \
 whatis.man-db whois.md "
# static list of openSUSE packages that can be ignored: legacy, deprecated, etc.
#TODO: curate list of ignored openSUSE packages
GKH_IGNORE_PACKAGES=" arptables ebtables gnome-bluetooth-1 gnu-netcat mlocate \
 net-tools-deprecated run0-wrappers systemd-mini systemd-mini-experimental \
 udev-mini unzip-rcc uutils-coreutils "
# static variables whose name refers to a binary shipped by other distro, but
# not openSUSE, and their values refer to an openSUSE package that provides a
# binary with a similar functionality (this is important specifically for Leap)
#TODO: curate map of GKH_<distro-bin>_PACKAGE="<openSUSE-pkg>"
#TODO: replace with the above x:y approach
# shellcheck disable=SC2034
GKH_decibels_PACKAGE="rhythmbox"
# shellcheck disable=SC2034
GKH_iscsi_gen_initiatorname_PACKAGE="open-iscsi"
# shellcheck disable=SC2034
GKH_iscsi_iname_PACKAGE="open-iscsi"
# shellcheck disable=SC2034
GKH_iscsi_discovery_PACKAGE="open-iscsi"
# shellcheck disable=SC2034
GKH_iscsi_fw_login_PACKAGE="open-iscsi"
# shellcheck disable=SC2034
GKH_iscsi_offload_PACKAGE="open-iscsi"
# shellcheck disable=SC2034
GKH_iscsiadm_PACKAGE="open-iscsi"
# shellcheck disable=SC2034
GKH_iscsid_PACKAGE="open-iscsi"
# shellcheck disable=SC2034
GKH_iscsistart_PACKAGE="open-iscsi"
# shellcheck disable=SC2034
GKH_loupe_PACKAGE="eog"
# shellcheck disable=SC2034
GKH_papers_PACKAGE="evince"
# shellcheck disable=SC2034
GKH_ptyxis_PACKAGE="gnome-console"
# shellcheck disable=SC2034
GKH_showtime_PACKAGE="totem"
# shellcheck disable=SC2034
GKH_snapshot_PACKAGE="cheese"
# shellcheck disable=SC2034
GKH_toolbox_PACKAGE="distrobox"

gkh_check_binary_map() {
    _bin="$(printf '%s' "$1" | tr -- '-.' '__')"
    eval "printf '%s' \"\${GKH_${_bin}_PACKAGE}\"" 2> /dev/null
}

gkh_install_package() {
    _pkg="$1"
    if ! chroot "$GKH_ROOT_DIR" /usr/bin/zypper -n in "$_pkg" > /dev/null 2>&1; then
        gkh_error "Failed to install $_pkg ($?)"
        return 1
    fi
    return 0
}

gkh_get_installed_binaries() {
    _os_id="$1"
    _bins=""
    case "$_os_id" in
        fedora)
            # dnf + rpm
            _pkgs="$(dnf repoquery --userinstalled 2> /dev/null)"
            _ret=$?
            if [ "$_ret" -ne 0 ] || [ -z "$_pkgs" ]; then
                gkh_error "Failed to get installed packages"
                return 1
            fi
            for _p in $_pkgs; do
                _pkg_bins="$(rpm -ql "$_p" 2> /dev/null | grep -E '/usr/s?bin/')"
                for _b in $_pkg_bins; do
                    _bname="${_b##*/}"
                    case "$_bins" in
                        *" $_bname "*) ;;
                        *) _bins="$_bins $_bname " ;;
                    esac
                done
            done
            if [ -z "$_bins" ]; then
                gkh_error "Failed to get binaries from installed packages"
                return 1
            fi
            printf '%s' "$_bins"
            ;;
        *)
            gkh_error "Get installed binaries from $_os_id not yet implemented"
            return 1
            ;;
    esac
    return 0
}

gkh_find_package_of_binary() {
    _bname="$1"
    #TODO: cnf could provide its output in JSON...
    #TODO: cnf could allow to pass multiple arguments, that would allow to pass all binaries with just one fork...
    #TODO: cnf is not able to locate iscsiadm and friends, although the open-iscsi package is available... maybe now it has problems locating /sbin binaries?
    _output="$(chroot "$GKH_ROOT_DIR" /usr/bin/cnf "$_bname")"
    _ret=$?
    _pkg="$(printf '%s' "$_output" | awk '/zypper install/ {print $NF}')"
    # a binary can be installed by different packages, in that case we have to
    # ask the user to choose, e.g.:
    # $ cnf nbd-client
    #
    # The program 'nbd-client' can be found in following packages:
    #   * busybox-misc [ path: /usr/sbin/nbd-client, repository: download.opensuse.org-oss_1 ]
    #   * nbd [ path: /usr/sbin/nbd-client, repository: download.opensuse.org-oss_1 ]
    #
    # Try installing with:
    #     sudo zypper install <selected_package>
    if [ "$_pkg" = "<selected_package>" ]; then
        _pkgs="$(printf '%s' "$_output" | awk '/^[[:space:]]*\*/ {print $2}' | uniq | tr '\n' ' ')"
        _pkg=${_pkgs% }
        case "$_pkg" in
            ""|*" "*)
                # more that one package provides the same binary...
                _ret=2
                ;;
        esac
    elif [ -z "$_pkg" ]; then
        # fallback: check if it's defined in the static map
        _pkg="$(gkh_check_binary_map "$_bname")"
    fi
    [ -n "$_pkg" ] && printf '%s' "$_pkg"
    return $_ret
}

gkh_install_packages() {
    _os_id="$1"
    _os_name="$2"
    _hop_to="$3"
    _arch="$4"
    _bare_metal="$5"
    _bootloader="$6"

    # check if busybox is installed in this system
    _prefer_busybox=
    if rpm -q busybox > /dev/null 2>&1; then
        gkh_info "BusyBox installed in $_os_name"
        _prefer_busybox=1
    fi

    # refresh repos
    gkh_info "Refresh $(gkh_print_name "$_hop_to") repositories"
    if ! chroot "$GKH_ROOT_DIR" /usr/bin/zypper -n ref > /dev/null 2>&1; then
        gkh_error "Failed to refresh repositories ($?)"
        return 1
    fi

    # feeding zypper with paths to binaries does not work without filelists.xml,
    # so use cnf to get their packages
    gkh_install_package "cnf" || return 1

    # get installed binaries
    gkh_info "Get binaries installed in $_os_name"
    _bins="$(gkh_get_installed_binaries "$_os_id")"
    _ret=$?
    if [ "$_ret" -ne 0 ] || [ -z "$_bins" ]; then
        return 1
    fi

    # find packages that provide these binaries
    gkh_info "Find packages that provide these binaries in $(gkh_print_name "$_hop_to")"
    _pkgs=""
    _any_not_found=
    for _b in $_bins; do
        # check if the binary is included in the ignore list
        case "$GKH_IGNORE_BINARIES" in
            *" $_b "*) continue ;;
        esac
        _pkg="$(gkh_find_package_of_binary "$_b")"
        _ret=$?
        if [ -n "$_pkg" ]; then
            # binary provided by  one package
            if [ "$_ret" -eq 0 ]; then
                # for binaries only provided by busybox packages, skip them if we
                # don't want busybox
                if [ "${_pkg#busybox}" != "$_pkg" ] \
                    && [ -z "$_prefer_busybox" ]; then
                    continue
                fi
            elif [ "$_ret" -eq 2 ]; then
                # binary provided by more that one package, if one of those
                # proposed packages is already in the list, we have already
                # chosen
                _pkg_in=
                _pkg_filter=""
                for _p in $_pkg; do
                    # check if the package should be ignored
                    case "$GKH_IGNORE_PACKAGES" in
                        *" $_p "*) continue ;;
                        *)
                            # check if the package belongs to busybox and we
                            # prefer it, or we should skip it
                            if [ "${_p#busybox}" != "$_p" ]; then
                                if [ -n "$_prefer_busybox" ]; then
                                    _pkg_filter="$_p"
                                    break
                                fi
                                continue
                            fi
                            _pkg_filter="$_pkg_filter $_p"
                            ;;
                    esac
                    
                    # if one of those proposed packages is already in the list,
                    # we have already chosen...
                    case "$_pkgs" in
                        *" $_p "*)
                            _pkg_in=1
                            break
                            ;;
                    esac
                done
                [ -z "$_pkg_in" ] || continue
                _pkg="${_pkg_filter# *}"
                case "$_pkg" in
                    *" "*)
                        # shellcheck disable=SC2086
                        if [ -n "$GKH_NON_INTERACTIVE" ]; then
                            #TODO: what package should be taken in non-interactive mode? take the first one... for now
                            _pkg="${_pkg%% *}"
                        elif ! gkh_option _pkg "Select package to install $_b:" $_pkg; then
                            return 1
                        fi
                        ;;
                esac
            fi
            case "$_pkgs" in
                *" $_pkg "*) ;;
                *) _pkgs="$_pkgs $_pkg " ;;
            esac
        elif [ "$_ret" -ne 0 ]; then
            gkh_warn "No packages were found that provide '$_b'"
            _any_not_found=1
        fi
    done
    if [ -n "$_any_not_found" ]; then
        gkh_confirm "Binaries whose matching packages were not found will not \
be installed. Confirm to continue" \
            || return 1
    fi

    # force at least one kernel package
    _kernel_pkg="kernel-default"
    case "$_arch" in
        aarch64)
            _page_size="$(getconf PAGESIZE)"
            if [ "$_page_size" = "65536" ]; then
                _kernel_pkg="kernel-64kb"
            fi
            ;;
    esac
    GKH_INSTALL_PACKAGES="$GKH_INSTALL_PACKAGES $_kernel_pkg"

    # fw and ucode packages for bare-metal
    if [ "$_bare_metal" -eq 1 ]; then
        GKH_INSTALL_PACKAGES="$GKH_INSTALL_PACKAGES kernel-firmware-all"
        case "$_arch" in
            x86_64)
                if grep -q "GenuineIntel" /proc/cpuinfo; then
                    GKH_INSTALL_PACKAGES="$GKH_INSTALL_PACKAGES ucode-intel"
                elif grep -q "AuthenticAMD" /proc/cpuinfo; then
                    GKH_INSTALL_PACKAGES="$GKH_INSTALL_PACKAGES ucode-amd"
                fi
                ;;
        esac
    fi

    # packages required for bootloader
    case "$_bootloader" in
        grub)
            GKH_INSTALL_PACKAGES="$GKH_INSTALL_PACKAGES $GKH_GRUB_PACKAGES"
            ;;
    esac

    # packages required for desktop
    _boot_target="$(systemctl get-default)"
    if [ "$_boot_target" = "graphical.target" ]; then
        GKH_INSTALL_PACKAGES="$GKH_INSTALL_PACKAGES $GKH_DESKTOP_PACKAGES"
    fi

    # packages required for a specific distribution
    case "$_os_id" in
        fedora)
            GKH_INSTALL_PACKAGES="$GKH_INSTALL_PACKAGES $GKH_FEDORA_PACKAGES"
            if [ "$_boot_target" = "graphical.target" ]; then
                for _pair in $GKH_FEDORA_DESKTOP_PACKAGES; do
                    _fed_pkg="${_pair%%:*}"
                    _suse_pat="${_pair##*:}"
                    if rpm -q "${_fed_pkg}" > /dev/null 2>&1; then
                        GKH_INSTALL_PACKAGES="$GKH_INSTALL_PACKAGES patterns-${_suse_pat}-${_suse_pat}"
                    fi
                done
            fi
            ;;
    esac

    # install packages
    gkh_info "Install packages in $GKH_ROOT_DIR"
    # shellcheck disable=SC2086
    if ! chroot "$GKH_ROOT_DIR" /usr/bin/zypper ${GKH_NON_INTERACTIVE:+-n} in $GKH_INSTALL_PACKAGES $_pkgs; then
        gkh_error "Failed to install packages ($?)"
        return 1
    fi

    return 0
}
