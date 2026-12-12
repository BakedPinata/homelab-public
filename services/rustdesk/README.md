# RustDesk

Self-hosted RustDesk server, so RustDesk clients (the owner's Windows PC and laptop) find each other and relay through this server instead of RustDesk's public one. One container runs both parts: `hbbs` (ID and rendezvous) and `hbbr` (relay). Not HTTP, so no Traefik and no `<app>.<domain>` name: clients use the server's IP. Internal: LAN and Tailscale only.

Only clients with the server's public key can use it (`ENCRYPTED_ONLY=1`); connections are end-to-end encrypted. Who may control a machine is still that machine's RustDesk password.

## Setup (once)
1. **`.env`:** copy `.env.sample`. `RUSTDESK_HOST` stays `192.168.10.103`.
2. **Start:** commit and push (the deploy starts it), or `docker compose up -d --wait` here. The first start writes the key pair to `/srv/appdata/rustdesk`.
3. **Public key:** `cat /srv/appdata/rustdesk/id_ed25519.pub`. Store it in Vaultwarden with the RustDesk entry; every client needs it.
4. **Each client** (RustDesk → **Settings → Network → ID/Relay server**, unlock first):
   - **ID server:** `192.168.10.103`
   - **Relay server:** `192.168.10.103`
   - **API server:** empty (that's RustDesk Server Pro)
   - **Key:** the public key from step 3

   **OK.** The bottom of the main window shows **Ready**. The client gets a new ID from this server: note the PC's.
5. **The PC being controlled:** set a permanent password (**Settings → Security → Password → Use permanent password**), store it in Vaultwarden. Install RustDesk as a service (it offers on first run) so it works at the sign-in screen and after a reboot.
6. **Test** from the laptop: enter the PC's ID, **Connect**, the password.

## Away from home
Turn on Tailscale on the laptop: `192.168.10.103` is reached through the subnet route ([services/tailscale](../tailscale/README.md)), so nothing changes in RustDesk. The PC at home needs nothing extra. The laptop can't hole-punch to the PC through Tailscale's NAT, so the session goes through the relay here (`hbbr`); the PC and relay are on the same LAN, so the home upload speed is the limit.

Without Tailscale the laptop shows "Connecting to the RendezvousServer…" and never gets **Ready**: intended. Making it public would need UX7 forwards for 21115–21117 TCP and 21116 UDP straight to this server, past Traefik and CrowdSec. Don't.

## Data and backups
`/srv/appdata/rustdesk`, backed up by Duplicati `nas-full`:
- `id_ed25519` and `id_ed25519.pub`: the server key. Restore them with the rest. A new key means re-entering the key on every client.
- `db_v2.sqlite3`: which ID is at which address. No dump needed: clients re-register within seconds.

## Updates
Renovate opens a PR for each new `rustdesk/rustdesk-server-s6` version; read the release notes, then merge. Clients and server don't have to be the same version.

## Gotchas
- **Client stuck on "Connecting…" at home:** `docker logs rustdesk`, then check the client's ID server and key match step 4 (a wrong key shows "Key mismatch"). Windows Firewall needs nothing: the clients connect out.
- **`Not ready. Please check your connection`** on the laptop while away: Tailscale is off, or its subnet route isn't accepted.
