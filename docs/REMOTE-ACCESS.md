# Remote Access

Hermes Mobile, Hermes Desktop, and the browser workspace connect to the Hermes
**Webapp listener**, not the Telegram/Discord polling gateway and not the optional
OpenAI-compatible API server.

Otto keeps that listener on loopback. A named Cloudflare Tunnel or Tailscale Serve
provides HTTPS without adding a public firewall rule for the service port.

```text
Hermes Mobile/Desktop/browser
             |
           HTTPS
             |
   named Cloudflare Tunnel
       or Tailscale Serve
             |
       http://127.0.0.1:9120
             |
        Hermes Webapp
```

## Requirements and fixed constraints

- Install Otto and Hermes first, or run the `webapp` module during installation.
- Use an HTTPS URL such as `https://hermes.example.com`.
- The listener stays on `127.0.0.1:9120`; do not open port 9120 in ufw,
  firewalld, a provider firewall, or Docker.
- Complete Nous Portal OAuth and register the exact public URL.
- Cloudflare requires a **named tunnel** and DNS hostname. Do not use a
  `trycloudflare` quick URL.
- **Do not enable Cloudflare Access on this hostname.** It places a second
  identity wall in front of the Webapp's own OAuth gate and breaks app pairing.
- Tailscale users choose **Serve**, not Funnel. Serve remains within the
  tailnet; Funnel exposes a public endpoint.

Examples below use service user `hermes`, Hermes home `/opt/hermes/.hermes`, and
hostname `hermes.example.com`. If `--hermes-user` or `--hermes-home` changed the
installation, use those values instead.

## 1. Prepare the Webapp and Nous Portal OAuth

Run Hermes configuration commands as the service account, not as root:

```bash
sudo -H -u hermes hermes auth add nous
sudo -H -u hermes hermes webapp register \
  --public-url https://hermes.example.com
```

The first command opens the Nous Portal OAuth flow. Complete it with the Nous
account that the mobile or desktop client will use. The second associates the
stable HTTPS callback with the Webapp listener.

For a manual foreground listener check, run:

```bash
sudo -H -u hermes hermes webapp \
  --host 127.0.0.1 --port 9120 --no-open
```

Leave it running while checking from another terminal, then stop the foreground
process with Ctrl+C before returning to the systemd-managed service. Skip the
foreground check when Otto's installed service already owns the listener.

Restart the system gateway so it reloads the registration:

```bash
sudo systemctl restart hermes-gateway
sudo -H -u hermes hermes webapp --status
sudo systemctl --no-pager --full status hermes-gateway
```

Do not proceed to client pairing until the listener and local HTTP check work.
The next two sections are alternatives; configure only one for a given hostname.

## 2A. Named Cloudflare Tunnel

### Create the tunnel

Install `cloudflared` using Cloudflare's supported package instructions for your
distribution, then authenticate and create a persistent tunnel:

```bash
sudo cloudflared tunnel login
sudo cloudflared tunnel create hermes-otto
```

Record the tunnel ID printed by the create command and the path to its generated
credentials JSON. The login certificate and credentials JSON are secrets; keep
them in root-only storage and never commit them.

Create `/etc/cloudflared/config.yml`, replacing `TUNNEL-ID` and the credentials
path with the generated values:

```yaml
tunnel: TUNNEL-ID
credentials-file: /root/.cloudflared/TUNNEL-ID.json

ingress:
  - hostname: hermes.example.com
    service: http://127.0.0.1:9120
  - service: http_status:404
```

The hostname rule forwards HTTPS requests from the tunnel to the local Webapp.
The final `http_status:404` rule is the required catch-all; it prevents unmatched
hostnames from being routed to Hermes. Do not add another tunnel service on this
hostname to port 8642.

### Create DNS and start the tunnel

Point the stable hostname at the named tunnel:

```bash
sudo cloudflared tunnel route dns hermes-otto hermes.example.com
```

Test in the foreground first:

```bash
sudo cloudflared tunnel \
  --config /etc/cloudflared/config.yml run hermes-otto
```

After confirming the public HTTPS endpoint, stop that foreground instance and
install the service. Do not run two copies of the same tunnel configuration.

```bash
sudo cloudflared service install
sudo systemctl enable --now cloudflared
sudo systemctl --no-pager --full status cloudflared
```

Cloudflared makes outbound connections; no inbound allow rule for 9120 is needed.
The Cloudflare dashboard must **not** have an Access application policy covering
`hermes.example.com`. A broad Access policy that includes the hostname also
counts. Keep the Webapp's own OAuth gate as its application authentication layer.

A stable named tunnel matters because a new public URL requires re-registration.
Quick tunnels produce changing URLs and are not suitable for OAuth callbacks.

## 2B. Tailscale Serve alternative

Install and authenticate Tailscale, confirm that the server is on the intended
tailnet, then proxy tailnet HTTPS to the loopback listener:

```bash
sudo tailscale status
sudo tailscale serve --bg --https=443 http://127.0.0.1:9120
sudo tailscale serve status
```

Use the machine's HTTPS tailnet URL shown by Tailscale, typically:

```text
https://machine-name.tailnet-name.ts.net
```

Register that exact URL if it differs from the URL already registered:

```bash
sudo -H -u hermes hermes webapp register \
  --public-url https://machine-name.tailnet-name.ts.net
sudo systemctl restart hermes-gateway
```

Clients must be signed into a tailnet and identity allowed to reach that machine.
Do **not** run `tailscale funnel` for this service, and do not append `:9120` to
the client URL. Tailscale Serve terminates tailnet HTTPS on the standard HTTPS
port and forwards locally to 9120.

## 3. Pair Hermes Mobile

First confirm the push plugin. The connector name is
`hermes-mobile-app-connector`:

```bash
sudo -H -u hermes hermes plugins list
```

If the plugin is absent, install it and restart the system service:

```bash
sudo -H -u hermes hermes plugins install hermes-mobile-app-connector
sudo systemctl restart hermes-gateway
```

On the phone:

1. Open **Hermes Mobile**.
2. Choose **Connect to a Self-Hosted Server**.
3. Choose **Direct**.
4. Enter the HTTPS URL **without a port**, for example
   `https://hermes.example.com`.
5. Sign in with the same Nous account used for `hermes auth add nous`.
6. Select the agents to connect.
7. Review notification settings; the mobile connector supports paired device
   notifications with end-to-end encrypted previews.

A Nous Cloud subscription is not required to pair a self-hosted server. OAuth to
Nous Portal and a Nous Cloud-hosted agent subscription are different things.

If pairing returns an identity-provider page instead of the Hermes OAuth flow,
check Cloudflare Access first. If the callback host changed, register the new URL
and restart the gateway. A bare hostname, an `http://` URL, or a URL ending in
`:9120` is not the expected Direct connection value.

## 4. Connect Hermes Desktop

In Hermes Desktop:

1. Open **Settings**, then **Machines**.
2. Choose **Add connection** and **Remote machine**.
3. Enter the same HTTPS Webapp URL and sign in with the Nous account.

Alternatively, choose an **SSH** connection and provide `user@host` with a working
SSH key. SSH connection setup and Webapp OAuth are separate authentication paths.
If SSH fails, test it independently before troubleshooting the tunnel.

## 5. Keep the API server distinction clear

The optional OpenAI-compatible API server used by Open WebUI is not part of app
pairing and is disabled by default.

+---------------------+----------------+--------------------------------------+
| LISTENER            | DEFAULT BIND   | PURPOSE                              |
+---------------------+----------------+--------------------------------------+
| Webapp              | 127.0.0.1:9120 | Mobile, Desktop, browser workspace.  |
| API server          | 127.0.0.1:8642 | OpenAI-compatible API (Open WebUI).  |
+---------------------+----------------+--------------------------------------+

Enabling the API server requires separate Hermes API-server configuration and
its own authentication and TLS decisions. Pairing a phone to 8642, forwarding a
Cloudflare Tunnel to 8642, or opening either port with ufw/firewalld is not a
supported remote-access setup.

## Verification and troubleshooting

Run these checks from the server as needed:

```bash
# Gateway and listener state.
sudo systemctl is-active hermes-gateway
sudo -H -u hermes hermes webapp --status
sudo ss -lntp '( sport = :9120 )'

# A local HTTP response proves the listener is reachable; inspect the code.
curl -sS -o /dev/null -w '%{http_code}\n' http://127.0.0.1:9120/

# Logs for the service and the selected HTTPS transport.
sudo journalctl -u hermes-gateway -n 100 --no-pager
sudo journalctl -u cloudflared -n 100 --no-pager

# Cloudflare's view of the named tunnel.
sudo cloudflared tunnel info hermes-otto

# Tailscale's configured Serve target.
sudo tailscale serve status
```

Use the public URL check only for the transport actually configured:

```bash
curl -sS -o /dev/null -w '%{http_code}\n' https://hermes.example.com
```

A 200 or redirect response can be normal for an OAuth entry point; interpret the
returned page and logs rather than treating every non-200 response as a dead
listener. Work upward in this order:

1. `hermes-gateway` active and Webapp status healthy.
2. A socket on `127.0.0.1:9120` and a local HTTP response.
3. Correct tunnel/service target and no second live tunnel process.
4. Correct DNS/tailnet identity and exact registered public URL.
5. No Cloudflare Access policy, quick URL, Funnel, or public port mapping.
6. Correct Nous account, connector plugin, and a gateway restart after changes.

Redact OAuth codes, tokens, cookies, tunnel credentials, and personal session
content before sharing any output. Suspected security defects should go to the
private process in [SECURITY.md](SECURITY.md), not a public issue.
