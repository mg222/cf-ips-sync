# cf-ips-sync

Keep Cloudflare's IP ranges up to date in your proxy config — **without ever locking yourself out**.

If you only allow Cloudflare to reach your origin (`acl from_cf src -f cloudflare.lst` + `deny unless from_cf`),
the usual cron one-liner is dangerous:

```sh
curl https://www.cloudflare.com/ips-v4 > cloudflare.lst && docker restart haproxy   # don't
```

A failed or partial download writes an empty list, and the restart blocks **all traffic**.
`cf-ips-sync` is a single POSIX `sh` script (needs only `curl`) that does it safely:

1. **Fetch** from the Cloudflare API (v4 + v6 in one request) or the text lists, with timeout + retries.
2. **Validate**: API `success:true`, every entry is a CIDR, no catch-alls (`/0` … `/7` v4, below `/16` v6),
   at least `MIN_V4`/`MIN_V6` entries, and the list didn't shrink by more than `MAX_SHRINK_PCT`.
3. **Compare**: unchanged → exit 0, **no reload**.
4. **Write atomically** (temp file + `mv`), previous version kept as `<file>.prev`.
5. **Check** your config (`CHECK_CMD`, e.g. `haproxy -c`). Fails → **automatic rollback**.
6. **Reload** gracefully (`RELOAD_CMD`, e.g. `systemctl reload haproxy` / `docker kill -s HUP haproxy`).
7. Optional **healthchecks.io** pings (start / success / fail).

## Quick start (Debian / Ubuntu, systemd)

```sh
git clone https://github.com/mg222/cf-ips-sync && cd cf-ips-sync
sudo make install                 # /usr/local/bin, systemd units, /etc/cf-ips-sync.conf (0600)
sudoedit /etc/cf-ips-sync.conf    # set OUTPUT_FILE, CHECK_CMD, RELOAD_CMD
sudo cf-ips-sync --dry-run        # shows the diff, changes nothing
sudo cf-ips-sync                  # first real run
sudo make enable                  # daily timer with random delay
systemctl list-timers cf-ips-sync.timer; journalctl -u cf-ips-sync
```

No systemd? Use cron: `17 3 * * * /usr/local/bin/cf-ips-sync -q -c /etc/cf-ips-sync.conf`

## Examples

**HAProxy on the host**
```sh
OUTPUT_FILE=/etc/haproxy/cloudflare.lst
CHECK_CMD="haproxy -c -q -f /etc/haproxy/haproxy.cfg"
RELOAD_CMD="systemctl reload haproxy"
```

**HAProxy in Docker** (config dir bind-mounted at `/usr/local/etc/haproxy`)
```sh
OUTPUT_FILE=/root/haproxy/config/cloudflare.lst
CHECK_CMD="docker exec haproxy haproxy -c -q -f /usr/local/etc/haproxy/haproxy.cfg"
RELOAD_CMD="docker kill -s HUP haproxy"
```

```haproxy
frontend https
    acl from_cloudflare src -f /usr/local/etc/haproxy/cloudflare.lst
    http-request deny unless from_cloudflare
```
The output file has one `#` header line; HAProxy pattern files ignore comments.

## Options

```
-c, --config FILE   config file (default /etc/cf-ips-sync.conf)
-n, --dry-run       fetch + validate + diff only
-f, --force         skip the shrink guard
-q, --quiet | -v, --verbose | -V, --version | -h, --help
```

| Exit | Meaning |
|---|---|
| 0 | updated, or unchanged |
| 1 | usage / config error |
| 2 | fetch or validation failed — nothing changed |
| 3 | `CHECK_CMD` failed — rolled back |
| 4 | `RELOAD_CMD` failed — new list in place (it passed the check) |

All settings: [`etc/cf-ips-sync.conf.example`](etc/cf-ips-sync.conf.example).

## Development

```sh
make lint    # shellcheck
make test    # bats (tests use file:// fixtures, no network)
```

## Roadmap
- v0.2 — optional nftables module (off by default): Cloudflare-only access to chosen ports, atomic set
  updates, Docker-aware (published ports bypass INPUT; rules must hook the forward path).
- nginx `set_real_ip_from` output.

## License
MIT
