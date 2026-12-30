# cloudflared

The Cloudflare Tunnel: an outbound connection from sieve to Cloudflare's edge. The
house is behind CGNAT, so this is the only way in from the internet, and no port is
opened on the router or on sieve. Image `cloudflare/cloudflared:2026.12.2`. The tunnel
is called **purrNet** in the Cloudflare dashboard.

## Create the tunnel

The tunnel is **remotely managed**. Its routes live in the Cloudflare dashboard, and
sieve holds only a token.

1. Cloudflare dashboard → **Zero Trust → Networks → Tunnels → Create a tunnel** →
   *Cloudflared*, name it `purrNet`.
2. On the install page, copy the token: the long string after `--token`. You don't
   need to install anything, since the container is the connector.
3. On sieve, run `./setup-secrets.sh` and paste the token when asked. It's stored
   in `cloudflared/secrets.env.local`.
4. `./compose.sh cloudflared up -d`. The tunnel turns **Healthy** in the dashboard
   within a minute.

## Public hostnames

These live under the tunnel's **Published application routes** (called *Public
Hostnames* in older dashboards). cloudflared resolves container names on
`proxy`. Each hostname also needs a proxied DNS record (CNAME) pointing at this
tunnel; the dashboard shows it as *Tunnel purrNet*.

What the dashboard held on 2026-12-27 (read there that day; cafe, vikunja and
chat got their missing DNS records then, and ntfy's record was moved from an old,
deleted tunnel to purrNet):

| Hostname | Service | Origin Server Name | Node |
|---|---|---|---|
| `ntfy.${DOMAIN}` | `http://ntfy:8080` | none (straight to the container, so it doesn't depend on Traefik) | sieve |
| `authelia.${DOMAIN}` | `https://${PERCOLATOR_LAN_IP}:443` | `authelia.${DOMAIN}` | percolator |
| `homepage.${DOMAIN}` | `https://${PERCOLATOR_LAN_IP}:443` | `homepage.${DOMAIN}` | percolator |
| `cafe.${DOMAIN}` | `https://${PERCOLATOR_LAN_IP}:443` | `cafe.${DOMAIN}` | percolator |
| `radicale.${DOMAIN}` | `https://${PERCOLATOR_LAN_IP}:443` | `radicale.${DOMAIN}` | percolator |
| `vault.${DOMAIN}` | `https://${PERCOLATOR_LAN_IP}:443` | `vault.${DOMAIN}` | percolator |
| `mealie.${DOMAIN}` | `https://${PERCOLATOR_LAN_IP}:443` | `mealie.${DOMAIN}` | percolator |
| `vikunja.${DOMAIN}` | `https://${PERCOLATOR_LAN_IP}:443` | `vikunja.${DOMAIN}` | percolator |
| `meow.${DOMAIN}` | `https://${PERCOLATOR_LAN_IP}:443` | `meow.${DOMAIN}` | percolator |
| `freshrss.${DOMAIN}` | `https://${PERCOLATOR_LAN_IP}:443` | `freshrss.${DOMAIN}` | percolator |
| `homeassistant.${DOMAIN}` | `https://${CELLAR_LAN_IP}:443` | `homeassistant.${DOMAIN}` | cellar |
| `immich.${DOMAIN}` | `https://${GRINDER_LAN_IP}:443` | `immich.${DOMAIN}` | grinder |
| `opencloud.${DOMAIN}` | `https://${GRINDER_LAN_IP}:443` | `opencloud.${DOMAIN}` | grinder |
| `paperless.${DOMAIN}` | `https://${GRINDER_LAN_IP}:443` | `paperless.${DOMAIN}` | grinder |
| `chat.${DOMAIN}` | `https://${GRINDER_LAN_IP}:443` | `chat.${DOMAIN}` | grinder |

`actualbudget.${DOMAIN}` was a 16th route until Actual Budget left the fleet (2026-12-28, PR #225):
delete it and its DNS record in the dashboard, then delete this line.

The `${…_LAN_IP}` names are the node addresses in `stacks/fleet.env`. The
same routes are in [`config/config.yml.template`](config/config.yml.template), which
also has four mochaPot apps (karakeep, fittrackee, traccar, music) that aren't live
yet, since mochaPot isn't built. tabbytally, meowmery, pourover, git (Forgejo), n8n, ESPHome,
Speedtest and the admin-only hosts stay off the tunnel (the template says why).

To add one: apps on other nodes go to **that node's** Traefik:

| Hostname | Service | Additional settings → TLS |
|---|---|---|
| `<app>.${DOMAIN}` | `https://<node IP>:443` | **Origin Server Name** = `<app>.${DOMAIN}` |

- Use `https://…:443`, not `http://…:80`. Traefik redirects HTTP to HTTPS, and
  cloudflared passes that redirect back to the browser, which loops.
- Set **Origin Server Name**. Otherwise cloudflared sends the IP as the SNI, Traefik
  presents its default self-signed certificate, and the route fails with a 502.

These settings exist only in the Cloudflare dashboard. Record every route you add or
remove in the table above, with the date, so a rebuilt tunnel can be recreated from it.

**Never route** Pi-hole (8080) or NetAlertX (20211) straight to their ports, and don't
publish sieve's admin UIs at all. They have no login of their own; on the LAN they are
behind Authelia.

## Moving to this file

[`config/config.yml.template`](config/config.yml.template) holds every public route
in Git: every app except Authelia's admin-only hosts and LLDAP, ESPHome and
Speedtest (the template says why). Those are reachable over Tailscale instead, like
everything else. `tests/test_infrastructure.py` (`Tunnel`) fails if a route is added to Traefik
and not decided on here, or if an admin host ever lands in it. sieve renders it with
its other templates, but nothing uses it yet. `/srv/data/cloudflared` (the zone cert
and the tunnel's credentials) stays on sieve, is in sieve's backups
(`cloudflared/backup`), and never enters Git.
**Before switching:**

1. **Two-factor in Authelia** (`AUTH_POLICY=two_factor` on percolator,
   `../../identity/authelia/README.md`, "Two-factor"). Check it's on before switching:
   password-only is fine on the LAN and not on the internet.
2. **Phone apps.** Immich, OpenCloud, Vaultwarden and the others that sign in with
   OIDC or their own login work through the tunnel as they are. Apps behind the
   Authelia ForwardAuth middleware (Karakeep, FitTrackee, Traccar, Open WebUI,
   Music Assistant) only work in a browser through the tunnel (over Tailscale they
   still need Authelia too, since it's the same Traefik route); their phone apps would need Authelia
   bypass rules for their API paths, decided app by app.
3. **Limits of Cloudflare's free plan:** 100 MB per request (long Immich videos from
   the phone won't upload through the tunnel; they will over Tailscale or at home),
   and Cloudflare terminates TLS, so it sees the traffic.

**Switching** (on sieve; the token tunnel keeps running until the last step):

```bash
sudo install -d -m 700 -o 65532 -g 65532 /srv/data/cloudflared   # cloudflared's non-root user
sudo docker run --rm -it -v /srv/data/cloudflared:/home/nonroot/.cloudflared \
  cloudflare/cloudflared:2026.9.1 tunnel login          # once: authorise the zone
sudo docker run --rm -it -v /srv/data/cloudflared:/home/nonroot/.cloudflared \
  cloudflare/cloudflared:2026.9.1 tunnel create sieve-git   # prints the tunnel UUID
./render-configs.sh
sudo docker run --rm -v "$PWD/cloudflared/config:/etc/cloudflared:ro" \
  cloudflare/cloudflared:2026.9.1 tunnel --config /etc/cloudflared/config.yml ingress validate
```

Then point each hostname's DNS at the new tunnel (`tunnel route dns sieve-git
<host>`), change `docker-compose.yml` to mount `config/` and the credentials file and
run `tunnel --config /etc/cloudflared/config.yml run <UUID>` instead of the token, and
delete the old dashboard tunnel. That compose change is the one step not written yet.

## Checks

```bash
./compose.sh cloudflared logs --tail 20      # "Registered tunnel connection" ×4
sudo docker run --rm --network proxy curlimages/curl -s http://cloudflared:2000/ready
```

Gatus checks `/ready` every minute and alerts through ntfy.sh if the tunnel drops.
While the tunnel is down, the self-hosted ntfy can't reach phones that are away from
home.

## Notes

- `--no-autoupdate`: the image tag is the version, and upgrades are a tag bump.
- `--metrics 0.0.0.0:2000` is reachable only on `proxy`; the port is not published.
- Rotating the token: dashboard → tunnel → *Refresh token*. Then delete `TUNNEL_TOKEN`
  from `secrets.env.local`, re-run `./setup-secrets.sh` and recreate the container.
