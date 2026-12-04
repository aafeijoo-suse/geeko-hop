prefix ?= /usr
libdir ?= ${prefix}/lib
pkglibdir ?= ${libdir}/geeko-hop
sbindir ?= ${prefix}/sbin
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
	mkdir -p $(DESTDIR)$(sbindir)
	mkdir -p $(DESTDIR)$(mandir)/man8
	install -m 0755 src/geeko-hop.sh $(DESTDIR)$(sbindir)/geeko-hop
	ln -srf $(DESTDIR)$(sbindir)/geeko-hop $(DESTDIR)$(sbindir)/geeko-hop-to-leap
	ln -srf $(DESTDIR)$(sbindir)/geeko-hop $(DESTDIR)$(sbindir)/geeko-hop-to-tumbleweed
	cp -arx src/lib/*.sh $(DESTDIR)$(pkglibdir)
	install -m 0644 $(man) $(DESTDIR)$(mandir)/man8/$${man##*/}

clean:
	$(RM) $(man)
