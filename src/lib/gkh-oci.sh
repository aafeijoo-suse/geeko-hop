#!/bin/sh
# Copyright 2026 SUSE LLC
# SPDX-License-Identifier: Apache-2.0

GKH_REGISTRY_URL="https://registry.opensuse.org"
GKH_CURL_COMMON_ARGS="--connect-timeout 15 --retry 3"
GKH_CURL_TMP_FILE=

gkh_remove_curl_tmp_file() {
    rm -f "$GKH_CURL_TMP_FILE"
}

gkh_download_rootfs() {
    _distro="$1"
    _arch="$2"

    #TODO: set URL depending on distro, for non-openSUSE distros I mean

    # map system architecture to OCI architecture string
    case "$_arch" in
        x86_64) _arch="amd64" ;;
        aarch64) _arch="arm64" ;;
    esac

    # left empty on purpose, registry.opensuse.org does not need an auth token
    # at the moment
    _need_auth=

    # get auth token
    if [ -n "$_need_auth" ]; then
        gkh_info "Authenticate with openSUSE Container Registry"
        # shellcheck disable=SC2086
        _token=$(curl -s $GKH_CURL_COMMON_ARGS \
            "$GKH_REGISTRY_URL/auth?service=registry.opensuse.org&scope=repository:opensuse/$_distro:pull" \
            | jq -r '.token')
        if [ -z "$_token" ] || [ "$_token" = "null" ]; then
            gkh_error "Failed to get authentication token"
            return 1
        fi
        _auth_header="-H \"Authorization: Bearer $_token\""
    fi

    # get image digest
    gkh_info "Fetch manifests for $_arch"
    # shellcheck disable=SC2046,SC2086
    _manifests=$(curl -s $GKH_CURL_COMMON_ARGS \
        $([ -n "$_need_auth" ] && echo -H "Authorization: Bearer $_token") \
        -H "Accept: application/vnd.docker.distribution.manifest.list.v2+json" \
        -H "Accept: application/vnd.oci.image.index.v1+json" \
        "$GKH_REGISTRY_URL/v2/opensuse/$_distro/manifests/latest")
    _digest=$(printf '%s' "$_manifests" \
        | jq -r --arg arch "$_arch" '.manifests[] | select(.platform.architecture == $arch) | .digest')
    if [ -z "$_digest" ] || [ "$_digest" = "null" ]; then
        gkh_error "Failed to get image digest for $_arch"
        return 1
    fi

    # get image manifest
    gkh_info "Fetch image manifest ($_digest)"
    # shellcheck disable=SC2046,SC2086
    _manifest=$(curl -s $GKH_CURL_COMMON_ARGS \
        $([ -n "$_need_auth" ] && echo -H "Authorization: Bearer $_token") \
        -H "Accept: application/vnd.docker.distribution.manifest.v2+json" \
        -H "Accept: application/vnd.oci.image.manifest.v1+json" \
        "$GKH_REGISTRY_URL/v2/opensuse/$_distro/manifests/$_digest")

    # get the digest of the layer with the "rootfs" string in its mediaType
    _layer_digest=$(printf '%s' "$_manifest" \
        | jq -r '.layers[] | select(.mediaType | contains("rootfs")) | .digest')
    if [ -z "$_layer_digest" ] || [ "$_layer_digest" = "null" ]; then
        gkh_error "Failed to extract rootfs layer digest"
        exit 1
    fi

    if ! GKH_CURL_TMP_FILE="$(mktemp)"; then
        gkh_error "Failed to create temporary file ($?)"
        return 1
    fi
    gkh_cleanup_add_task gkh_remove_curl_tmp_file

    gkh_info "Download base rootfs"
    # shellcheck disable=SC2046,SC2086
    if ! curl -f -# -L $GKH_CURL_COMMON_ARGS \
        $([ -n "$_need_auth" ] && echo -H "Authorization: Bearer $_token") \
        "$GKH_REGISTRY_URL/v2/opensuse/$_distro/blobs/$_layer_digest" \
         -o "$GKH_CURL_TMP_FILE"; then
        gkh_error "Failed to download rootfs ($?)"
        return 1
    fi

    # the --numeric-owner option ensures we don't map openSUSE system files to
    # current distro user accounts
    gkh_info "Extract base rootfs to $GKH_ROOT_DIR"
    if ! tar --numeric-owner -xzf "$GKH_CURL_TMP_FILE" -C "$GKH_ROOT_DIR"; then
        gkh_error "Failed to extract rootfs ($?)"
        return 1
    fi

    return 0
}
