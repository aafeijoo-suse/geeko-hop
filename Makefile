prefix ?= /usr
libdir ?= ${prefix}/lib
pkglibdir ?= ${libdir}/geeko-hop
bindir ?= ${prefix}/bin
mandir ?= ${prefix}/share/man
man = man/geeko-hop.8

doc: $(man)

all: doc

%: %.xml
	@rm -f -- "$@"
	xsltproc -o "$@" -nonet http://docbook.sourceforge.net/release/xsl/current/manpages/docbook.xsl $<

%.xml: %.asc
	@rm -f -- "$@"
	asciidoc -d manpage -b docbook -o "$@" $<

check:
	find * -name '*.sh' -print0 | xargs -0 shellcheck

install: all
	mkdir -p $(DESTDIR)$(pkglibdir)
	mkdir -p $(DESTDIR)$(bindir)
	mkdir -p $(DESTDIR)$(mandir)/man8
	install -m 0755 src/geeko-hop.sh $(DESTDIR)$(bindir)/geeko-hop
	ln -srf $(DESTDIR)$(bindir)/geeko-hop $(DESTDIR)$(bindir)/geeko-hop-to-leap
	ln -srf $(DESTDIR)$(bindir)/geeko-hop $(DESTDIR)$(bindir)/geeko-hop-to-tumbleweed
	cp -arx src/lib/*.sh $(DESTDIR)$(pkglibdir)
	install -m 0644 $(man) $(DESTDIR)$(mandir)/man8/$${man##*/}

clean:
	$(RM) $(man)
