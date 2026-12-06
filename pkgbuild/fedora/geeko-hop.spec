#
# spec file for package geeko-hop
#
# Copyright (c) 2026 SUSE LLC and contributors
#
# All modifications and additions to the file contributed by third parties
# remain the property of their copyright owners, unless otherwise agreed
# upon. The license for this file, and modifications and additions to the
# file, is the same license as for the pristine package itself (unless the
# license for the pristine package is not an Open Source License, in which
# case the license is the MIT License). An "Open Source License" is a
# license that conforms to the Open Source Definition (Version 1.9)
# published by the Open Source Initiative.

# Please submit bugfixes or comments via https://bugs.opensuse.org/
#

Name:           geeko-hop
Version:        0.0~devel
Release:        %autorelease
Summary:        In-place installation of an (open)SUSE distribution
License:        Apache-2.0
URL:            https://github.com/aafeijoo-suse/%{name}
Source:         %{url}/archive/%{version}/%{name}-%{version}.tar.gz
BuildArch:      noarch
BuildRequires:  asciidoc
BuildRequires:  libxslt
Requires:       coreutils
Requires:       curl
Requires:       e2fsprogs
Requires:       efibootmgr
Requires:       findutils
Requires:       gawk
Requires:       glibc-common
Requires:       jq
Requires:       sed
Requires:       tar
Requires:       util-linux

%description
Install an (open)SUSE distribution, starting from a system running a
non-(open)SUSE distribution.

%prep
%autosetup -p1

%build
%make_build all

%install
%make_install

%files
%license LICENSE
%doc README.md
%{_bindir}/geeko-hop
%{_bindir}/geeko-hop-to-leap
%{_bindir}/geeko-hop-to-tumbleweed
%dir %{_prefix}/lib/geeko-hop
%{_prefix}/lib/geeko-hop
%{_mandir}/man8/geeko-hop.8*

%changelog
%autochangelog
