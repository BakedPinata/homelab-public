# Authentik

Sign-in for apps that have no login of their own (forward auth), and single sign-on later (Immich, Portainer, BookStack). UI: `https://auth.<domain>`. The sign-in pages are public; the admin UI (`/if/admin`) is internal only.

## First-time setup
1. Fill `.env` from `.env.sample` (secret key, database password, Gmail app password), then `docker compose up -d`. First start takes a minute or two.
2. Open `https://auth.<domain>/` (it redirects to the setup flow; opening `/if/flow/initial-setup/` directly shows "access denied") and set the `akadmin` email and password (store them in Vaultwarden).
3. Your user menu → **Settings → MFA Devices**: enrol a TOTP app for `akadmin`.
4. Test email: `docker exec authentik_worker ak test_email <your address>`.
5. **Applications → Outposts → authentik Embedded Outpost → Edit**: under advanced settings check `authentik_host: https://auth.<domain>` (usually set already).

## Put a sign-in page in front of an app
Gates apply to public routes only; the LAN goes straight in. Which apps are gated: [docs/access.md](../../docs/access.md).

1. **Applications → Applications → New Application ▾ → with New Provider...**: provider type **Proxy Provider**, authorization flow `default-provider-authorization-implicit-consent`, mode **Forward auth (single application)**, external host `https://<app>.<domain>`. Bind the groups allowed in ([below](#users-groups-and-app-access)).
2. **Outposts → authentik Embedded Outpost → Edit**: add the application.
3. In Traefik, add `authentik@file` after `public-chain@file` on the app's public router, plus a router that sends the outpost path to Authentik (labels: see `services/media/compose.yaml`, Seerr; file routes: `speed-outpost` in `devices.yaml`). Until step 1 is done, the gated route returns 404.
4. Add the public router's name to `services/traefik/config/crowdsec-whitelist.yaml` and run `docker compose up -d crowdsec` in `services/traefik`. Without it, CrowdSec can ban signed-in users (Seerr's logout fires a burst of 403s).

## Users, groups and app access
- **Group:** a set of users. Groups are what you grant apps to. A group needs no blueprint.
- **Blueprint:** Authentik settings kept as YAML in `blueprints/` (in git). The worker applies a file as soon as it is created or saved, and re-checks every hour; edits made in the UI to those objects are overwritten. Here blueprints hold the invitation sign-up flows (one per group, plus `noaccess-enrollment` with no group) and their sign-up email, and passkey sign-in ([Passkeys](#passkeys)). A sign-up flow puts new users into one fixed group, so each group you want to *invite* people into has its own small file (`invitation-<group>.yaml`); the form they share is in `invitation-shared.yaml`.

**Add a group** (example `coworkers`):
1. With invitations: `sed 's/family/coworkers/g' blueprints/invitation-family.yaml > blueprints/invitation-coworkers.yaml`, then commit. The server's checkout is mounted into Authentik, so it applies straight away (no redeploy): **Customization → Blueprints** shows it as successful, and a `coworkers` group and `coworkers-enrollment` flow appear.
2. Without invitations: **Directory → Groups → Create** is enough.
3. Give the group its apps (below). A new group can reach nothing until then. Add it to the Users column in [docs/access.md](../../docs/access.md).

**Add a user:**
- Invite (preferred): **Directory → Invitations → Create**: flow `<group>-enrollment`, **Single use** on, an expiry a few days out. Expand the invitation's row to copy the link and send it. For someone who should get specific apps only, use flow `noaccess-enrollment` (`invitation-noaccess.yaml`): it adds them to no group, so they reach nothing until you bind them to apps or add them to a group. Changing an invitation's flow later changes its link (the link holds the flow's slug, and the old link stops working), so send the new one. They choose a username and password, join the group and are signed in. When the account is created, the `authentik Admins` group (`akadmin` and any other admin) gets an email and a bell notification (rule `invitation-notify-signup` in `invitation-shared.yaml`; the email shows the raw event, with the username, name and email).
- By hand: **Directory → Users → Create**, add them to a group, then on the user's page **Set password** (creating a user never asks for one).
- Another group for an existing user: the group's page → **Users → Add existing user**.
- Users change their own password under user menu → **Settings**.

**Give or remove app access:** **Applications → Applications → `<app>` → Policy / Group / User Bindings → Bind existing policy / group / user → Group**. Anyone in any bound group gets in. To remove access, delete the binding; to shut out one person, take them out of the group or **Deactivate** them on their page.
- **An application with no bindings lets every signed-in user in.** Always bind at least one group or user (today every app does).
- Authentik decides only for gated apps and apps signed in through Authentik (BookStack, Grimmory, Immich, Gitea). Apps with their own login (Vaultwarden, Plex for Seerr) also need an account in that app. LAN visitors skip the gate.
- Admin rights: keep **Superuser** (on a group's settings) to `akadmin`. Limited admin rights, such as only creating invitations, are roles (**Directory → Roles**); none are set up.

**OAuth2 providers made in code** (`ak shell`, not the UI) start with no allowed grant types, and sign-in fails with "Invalid grant_type for provider" in the server log. Set `grant_types` (Immich: `authorization_code`, `refresh_token`); the UI ticks them all by default.

**Remove a group's invitations:** delete its blueprint file, then delete its flow and stages in the UI (removing a file leaves what it created in place).

Emailed resets ("Forgot password?", **Email recovery link**) need a recovery flow, which isn't set up yet: run the blueprint `Example - Recovery with email verification` (**Customization → Blueprints**), then set it as **Recovery flow** under **System → Brands → authentik-default**.

## Passkeys
Set up in `blueprints/passkeys.yaml` (2026-12-15). Passwords still work; a passkey sign-in skips the password and TOTP steps.
- **Enrol:** user menu → **Settings → MFA Devices → Enroll → WebAuthn**. Passkeys must be discoverable and ask for a PIN or biometrics, since they replace both factors. A device enrolled before 2026-12-15 may not be discoverable: delete it and enrol again.
- **Sign in, desktop:** click into the username box and pick the passkey from the browser's offer (autofill).
- **Sign in, phone:** use the passwordless link under the username box (flow `passkey-login`). Autofill rarely works on phones with a third-party passkey app (Bitwarden in Brave); the link's plain prompt does. The phone needs the passkey app turned on as a provider: Android, **Settings → Passwords, passkeys & accounts**; iPhone, **Settings → General → AutoFill & Passwords**. Bitwarden's own dropdown in the field only fills passwords, never passkeys.
- Passkeys belong to `auth.<domain>`: they work from the LAN and outside, and break if the hostname changes.

## Data
- Database: `authentik_postgres` (Postgres 18 since 2026-10-28), dumped nightly by `scripts/backup-db.sh`. Its files are in `/srv/appdata/authentik/db/18/docker`: from Postgres 18 the image keeps them under `<major>/docker`, so the mount is the parent folder.
- `/srv/appdata/authentik/data`: uploads. Must be owned by uid 1000 (the container user).
- Never change `AUTHENTIK_SECRET_KEY` after the first start: it signs sessions and encrypts stored secrets.

## Restore the database
Restores into an empty database, on the Authentik version the dump was made with.
1. Stop the stack and move `/srv/appdata/authentik/db` aside, so Postgres starts empty.
2. Start only the database: `docker compose up -d --wait authentik_postgres`
3. Load the dump:
   ```bash
   gunzip --stdout /srv/backups/db/authentik_postgres/latest.sql.gz \
     | docker exec -i authentik_postgres sh -c 'psql -v ON_ERROR_STOP=1 -U "$POSTGRES_USER" -d "$POSTGRES_DB"'
   ```
4. `docker compose up -d --wait`, then sign in. `AUTHENTIK_SECRET_KEY` must be the one from before, or stored secrets can't be read.

## Postgres major upgrade
A new major can't read the old data files, and from 18 on a tag bump alone doesn't even fail: the new image finds `<new>/docker` empty, creates a new empty database, the app sets itself up on it and passes its healthcheck, so the deploy reports success with no users or settings (the old data stays in `<old>/docker`). Never merge Renovate's database-major PR: it's only the reminder. Wait until the app's release notes list the new major. Do it by hand, with the stack's changes uncommitted until it works (deploys refuse meanwhile). Done this way for 16 → 18 on 2026-10-28, about 1.5 minutes of Authentik downtime.
1. Read the release notes of Authentik (supported Postgres versions) and of the Postgres image (data path changes). Pull the new image first.
2. `docker compose stop authentik_server authentik_worker`, so nothing writes from here.
3. Count every table's rows into a file (query `information_schema.tables`, one `count(*)` each) for the comparison in step 6.
4. `scripts/backup-db.sh authentik_postgres`, then copy `latest.sql.gz` to `pre-pg<new>-<date>.sql.gz` in the same folder (the 14-day cleanup only deletes `authentik_postgres-*`).
5. `docker compose stop authentik_postgres`, rename `db` to `db-pg<old>` (same folder; it's the rollback), change the image and mount in `compose.yaml`, then start only the database and load the dump as in [Restore the database](#restore-the-database).
6. Count again and compare: they must match exactly. Then `docker compose up -d --wait`, check the logs (expect "No migrations to apply") and sign in, from the LAN and from outside.
7. Commit, push (the deploy finds nothing to change). Remove `db-pg<old>` and the `pre-pg` dump only once the owner is happy. `db-pg<old>` belongs to the Postgres user, so remove it through a container: `docker run --rm -v /srv/appdata/authentik:/a postgres:<new>-alpine rm -rf /a/db-pg<old>`.

**Rollback** (any time before `db-pg<old>` is removed; changes made in Authentik since the switch are lost): `docker compose stop`, rename `db` to `db-pg<new>-failed` and `db-pg<old>` back to `db`, `git checkout compose.yaml` (or revert the commit), `docker compose up -d --wait`.
