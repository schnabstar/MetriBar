# Setting up Glances 5 for MetriBar

MetriBar reads the REST API of **Glances 5** (`/api/5`) and needs Glances 5.0.0 or later. Glances 4 is not supported.

Glances 5.0 was released on 5 December 2026: `pip install glances` and the Docker tags `latest` and `latest-full` now give you Glances 5. Glances 4 lives on as 4.5.x releases from the `support/glancesv4` branch.

> **Coming from a Glances 5 beta?** Switch to the release. The Docker tag `dev` and the `develop` branch now follow the next development version, not 5.0. Password hashes of the betas keep working.

Glances runs on the machine you want to monitor (a Raspberry Pi, NAS, server or Docker host). MetriBar connects to it over HTTP or HTTPS; nothing else is installed on the server.

## Option A: Docker (recommended on Docker hosts)

`docker-compose.yml`:

```yaml
services:
  glances:
    image: nicolargo/glances:latest   # Glances 5; or pin a version such as 5.0.0.1
    restart: always
    pid: host                      # host processes instead of the container's
    network_mode: host             # host network interfaces; Glances listens on port 61208
    read_only: true
    volumes:
      - /:/rootfs:ro                                  # host file systems
      - /var/run/docker.sock:/var/run/docker.sock:ro  # containers (see the security note)
      - ./glances.conf:/glances/conf/glances.conf:ro
    tmpfs:
      - /tmp
    environment:
      - GLANCES_OPT=-C /glances/conf/glances.conf -s
      - TZ=Europe/Berlin
```

`glances.conf` next to it (only the relevant part):

```ini
[outputs]
# Listen on all interfaces so MetriBar can connect from your Mac.
bind_address=0.0.0.0
# Protect the API with a password (see "Password" below).
#password=pbkdf2_sha256$600000$...
# Only answer requests for these host names (DNS rebinding protection).
#webui_allowed_hosts=nas.local,192.168.1.10
```

Start it with `docker compose up -d`, and update it later with `docker compose pull && docker compose up -d`.

The images also ship a configuration file of their own (`/etc/glances/glances.conf`). The example above replaces it with yours through `-C`, so `bind_address=0.0.0.0` must be in your file; otherwise Glances only listens on `127.0.0.1` and your Mac cannot reach it.

What the options do for MetriBar:

| Option | Without it |
|---|---|
| `pid: host` | Only the processes inside the Glances container are shown. |
| `network_mode: host` | Only the container's network interfaces are shown. |
| `/:/rootfs:ro` | Only the container's file systems are shown, many of them bind mounts. |
| `/var/run/docker.sock` | No containers are shown. |

**Security note:** mounting the Docker socket read-only (`:ro`) protects the file, not the Docker API. A process in the Glances container can still control the Docker daemon. Only do this on hosts where you accept that risk. For Podman, mount the Podman socket instead.

## Option B: pipx (Linux, macOS)

```sh
pipx install "glances[web,containers,sensors]"
glances -s -B 0.0.0.0
```

Glances 5 needs Python 3.11 or later. Update it with `pipx upgrade glances`. If you installed a beta from the `develop` branch, replace it with `pipx install --force "glances[web,containers,sensors]"`.

`-s` starts the REST API and web UI on port 61208. Add `--disable-webui` to serve only the API. Glances 5 listens on `127.0.0.1` by default; `-B 0.0.0.0` (or `bind_address=0.0.0.0` in `[outputs]`) makes it reachable from your Mac.

To keep it running, create a systemd service, for example `/etc/systemd/system/glances.service`:

```ini
[Unit]
Description=Glances
After=network-online.target

[Service]
ExecStart=/home/pi/.local/bin/glances -s -C /etc/glances/glances.conf
Restart=on-failure
User=pi

[Install]
WantedBy=multi-user.target
```

Then `sudo systemctl enable --now glances`.

## Password

Glances 5 serves the API without authentication unless you set a password:

```sh
glances --set-password
```

Paste the printed hash (`pbkdf2_sha256$600000$…`) into the `password` key of the `[outputs]` section of `glances.conf` and restart Glances. Hashes of Glances 4 do not work with Glances 5 and must be created again; those of the Glances 5 betas still work. The default user name is `glances` (`[outputs] username` changes it). In MetriBar, turn on "Server requires a password" and enter user name and password; the password is stored in the macOS Keychain.

After 10 failed logins per minute, Glances blocks further attempts for a while. MetriBar stops polling after a rejected password, so a wrong password cannot lock you out.

## HTTPS

Use HTTPS whenever you set a password, otherwise it travels unencrypted.

**Reverse proxy (recommended).** For example with Caddy:

```
glances.example.lan {
    reverse_proxy 127.0.0.1:61208
}
```

When Glances listens on `127.0.0.1` behind a proxy on the same host, Glances 5 only accepts the host names `localhost`, `127.0.0.1` and `[::1]`. Add the proxy's host name to `webui_allowed_hosts` (or let the proxy send `Host: localhost`).

**Path prefix.** A proxy that serves Glances under a path such as `https://proxy.example.com/glances/` either strips the prefix (then Glances needs no setting) or forwards it unchanged (then set `url_prefix=/glances` in `[outputs]`; `/status` moves under the prefix too). In both cases enter the URL with the prefix in MetriBar.

**Glances itself.** Set `ssl_keyfile` and `ssl_certfile` in `[outputs]`.

**Self-signed certificates.** Either install your own certificate authority in the macOS keychain (then MetriBar trusts it like any other certificate), or click "Check Certificate" in MetriBar's server settings, compare the SHA-256 fingerprint with the server's

```sh
openssl x509 -in cert.pem -noout -fingerprint -sha256
```

and click "Trust This Certificate". MetriBar then accepts exactly this certificate and rejects any other.

## Check that it works

From your Mac:

```sh
curl http://SERVER:61208/status
```

The answer must contain `"version": "5"`, for example `{"status": "ok", "version": "5", "glances_version": "5.0.0", "history": true}`. If you see `404`, the server runs Glances 4 or something else answers on that port.

Then add the server in MetriBar (menu bar icon › Add Server…) and click **Test Connection**. If something fails, see [troubleshooting.md](troubleshooting.md).

## History

MetriBar's history charts show the values Glances keeps in memory: the last `history_size` values (`[global]` section, 1200 by default, about an hour). With `history_size=0` or `--disable-history`, Glances keeps no history and reports `"history": false` in `/status`; MetriBar then says so instead of showing charts. Glances 5.0 keeps no history of the 5-minute load, so the load chart shows 1 and 15 minutes.

## Processes

The process list needs the `processlist` and `processcount` plugins. If they are turned off (`[processlist] disable=True`), MetriBar shows the rest and says that the plugin is not active.

## More plugins

MetriBar shows what Glances publishes and leaves out the rest. Some plugins need a setting or a package:

- The `glances.conf` that comes with Glances turns `vms`, `raid` and `smart` off. Set `disable=False` in their sections to see virtual machines, RAID arrays and SMART values.
- **Port checks** (`ports`) and **watched folders** (`folders`) show the hosts and folders you list in `glances.conf`.
- **SMART values** (`smart`) also need the Python package `pySMART`, `smartmontools` and root rights; **RAID arrays** (`raid`) need `pymdstat`, on Linux only.

After a restart of Glances, MetriBar notices the change within a minute.

## Exposing Glances safely

Glances is meant for your local network. Do not expose it to the internet without HTTPS, a password and a firewall; use a VPN such as WireGuard or Tailscale to reach it from outside. See [security.md](security.md).
