PREFIX     ?= /usr/local
DESTDIR    ?=
BINDIR     := $(DESTDIR)$(PREFIX)/bin
SYSTEMDDIR ?= $(DESTDIR)/etc/systemd/system
CONFFILE   ?= $(DESTDIR)/etc/cf-ips-sync.conf

.PHONY: install uninstall enable disable lint test

install:
	install -D -m 0755 bin/cf-ips-sync $(BINDIR)/cf-ips-sync
	install -D -m 0644 systemd/cf-ips-sync.service $(SYSTEMDDIR)/cf-ips-sync.service
	install -D -m 0644 systemd/cf-ips-sync.timer $(SYSTEMDDIR)/cf-ips-sync.timer
	@if [ -e $(CONFFILE) ]; then echo "keeping existing $(CONFFILE)"; \
	else install -D -m 0600 etc/cf-ips-sync.conf.example $(CONFFILE); echo "installed $(CONFFILE) - edit it"; fi
	@echo "next: edit $(CONFFILE), run 'cf-ips-sync --dry-run', then 'make enable'"

enable:
	systemctl daemon-reload
	systemctl enable --now cf-ips-sync.timer

disable:
	-systemctl disable --now cf-ips-sync.timer

uninstall: disable
	rm -f $(BINDIR)/cf-ips-sync $(SYSTEMDDIR)/cf-ips-sync.service $(SYSTEMDDIR)/cf-ips-sync.timer
	-systemctl daemon-reload
	@echo "config kept: $(CONFFILE)"

lint:
	shellcheck -s sh bin/cf-ips-sync

test:
	bats tests
