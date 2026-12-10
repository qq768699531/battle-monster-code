# Prime compatibility service

This standard-library Python service provides a substitute for the original
Prime server. Its backend listens only on loopback; an HTTPS reverse proxy can
make one shared instance available to players on other devices.

Start the service separately from the game, from the repository root in PowerShell:

```powershell
python tools\local_service\local_server.py
```

The game's default endpoint is `https://api-bm.vorga.cn/api/v1`. The Godot Prime
Network page retains the native notice, occupied-save selection with OK/BACK footers, waiting
dialog, and server-time synchronization before opening the four native online
entries. The game only connects to the service; it never starts or stops the
service process. If the service is unavailable, the request reports a connection
error. Start or stop the service independently with the command above.

The publisher selects the endpoint before export in the ignored file
`server-config.tres` at the project root:

```ini
[gd_resource type="Resource" format=3]

[resource]
metadata/service_url = "https://game.example.com/api/v1"
```

An explicit configuration takes priority, including an empty URL, which selects
the local default `http://127.0.0.1:8765/api/v1`. Without that file the game
uses its bundled production endpoint; setting `BATTLEMONSTER_LOCAL_SERVICE_PORT`
instead selects the local service at that port. With an empty configured URL,
the same variable can select a different local port. Remote URLs require HTTPS;
HTTP is accepted only for `localhost` and `127.0.0.1`. Godot's
`all_resources` export includes the `.tres`; ensure the export preset does not
exclude it, and verify the exported pack after changing it. The file is not
committed, but the address and certificate are visible to anyone with the build:
do not place secrets in it.

The editor reads this configuration on startup. Native builds embed it: rebuild
and redistribute the EXE or APK after changing either the bundled default or
publisher configuration; existing installed builds cannot pick up this change
automatically. On Android, localhost refers to the device itself.

For a private/self-signed certificate, the publisher may additionally set
`metadata/trusted_certificate` to its PEM text (with line breaks encoded as
`\n`). Native clients still verify the certificate's hostname and validity; a
certificate change requires updating the config and publishing a new build.
For Web, the browser controls certificate trust: users must trust the certificate
or the server must use a publicly trusted certificate.

The selected save stores its randomly generated 11-digit public ID, reused across
servers. Old saves without an ID get one on selection and save it immediately;
new games save their ID with their progress. Connecting with an ID creates its
server record if necessary or opens the existing record. No additional client
account binding or password is used. **Anyone who knows an ID can access its
server data and act as that player**, including changing cloud saves and items;
this is not suitable for private or valuable data.

Existing password-based accounts are not automatically attached to saves. On
first accessing a save, legacy
account bindings and their pending operations and challenges are discarded; a
monster reserved for a pending market listing is restored locally. The old server
may already have processed an abandoned operation and its data is not deleted.
If a legacy username equals a save ID, the service relocates the legacy username
and its account references before creating the new save-ID record; the new record
does not inherit the legacy account's data.
Changing servers does not move records or pending transactions; return to the
original server to recover an unfinished transaction. Service data defaults to
`%LOCALAPPDATA%\BattleMonster\local-service\service.json`. Use `--data-dir`
to select another local data directory or `--port` to select another port.

## Shared server deployment

To publish the API over SSH, create `tools/local_service/.env` (ignored by Git):

```ini
BM_API_SSH=root@example.com
BM_API_SSH_PORT=22
BM_API_PORT=18765
BM_API_INSTALL_DIR=/opt/battlemonster-service
BM_API_DATA_DIR=/var/lib/battlemonster-service
```

The SSH target is required; the remaining values shown are defaults and can be
overridden by environment variables with the same names. The client needs
Python 3 and OpenSSH with the server host key already trusted. The remote host
must be Linux with root SSH access, Python 3.10+ at `/usr/bin/python3`, systemd,
`useradd` and `groupadd`. Run from the repository root:

```powershell
python tools\local_service\deploy.py
```

The script uploads `local_server.py` and its service modules as one package,
creates a dedicated service account and systemd unit on a fresh installation,
starts the shared-mode service on loopback, and verifies `/health`. A failed
health check restores the complete previous module set. For an existing
installation, its unit, account, port
and paths must match the configuration; mismatches stop deployment rather than
overwriting an unrelated service. A deployment lock prevents concurrent runs.
If restart or health verification fails, the previous code is restored and
restarted when possible. This is a **code rollback only**: back up the data
directory before deployment, since data changes or migrations are not reversed.
The deployment restarts the service, invalidating active login tokens.

The script never changes Nginx or TLS certificates. Configure the HTTPS proxy
separately as below, using the configured loopback API port. The game endpoint
and certificate are separately configured in `server-config.tres`; changing
deployment settings does not update or republish the game.

The game Web client is deployed via GitHub Pages, not to this API server.
The Pages workflow writes `BATTLEMONSTER_SERVICE_URL` into the exported service
resource; if the Actions variable is unset, it uses
`https://api-bm.vorga.cn/api/v1`. The variable remains available for another
deployment endpoint.
Removing the former SSH publisher does not remove a previously deployed site:
on the server, identify the old static site by the former `BM_PUBLISH_DIR`
setting and its `battle-monster.html` entry point, then disable only its Nginx
static-file routing. Preserve the `/api/v1` proxy, HTTPS configuration and
service data. The old target was configured outside the repository, so its
actual host, path and Nginx configuration must be checked by the operator.

Run **one** backend process on the server's loopback interface, with a persistent
data directory and shared mode enabled:

```sh
python3 tools/local_service/local_server.py --host 127.0.0.1 --port 18765 \
  --data-dir /var/lib/battlemonster-service --shared
```

Run it under a dedicated unprivileged user with write access to that directory,
use a process supervisor to restart it, and back up the directory securely.
Do not run multiple instances against the same directory: the JSON store and
locks are single-process. Keep the backend port private, including from other
hosts or containers. `--shared` disables test credits and legacy direct battle
record/match writes; ordinary idempotent encounter endpoints remain enabled.

Terminate TLS at a reverse proxy using a valid certificate for the public domain.
The proxy must preserve the `/api/v1` path, `Authorization`, `Idempotency-Key`,
and `X-Service-Id` headers, and must not redirect API requests. For example,
the following Nginx directives belong in its `http` configuration (replace the
domain and certificate paths, and configure certificate renewal separately):

```nginx
limit_req_zone $binary_remote_addr zone=battle_api:10m rate=5r/s;
limit_req_zone $binary_remote_addr zone=battle_auth:10m rate=10r/m;

server {
    listen 443 ssl;
    server_name game.example.com;
    ssl_certificate /etc/letsencrypt/live/game.example.com/fullchain.pem;
    ssl_certificate_key /etc/letsencrypt/live/game.example.com/privkey.pem;
    client_max_body_size 1m;
    client_body_timeout 10s;

    location = /api/v1/auth/register {
        limit_req zone=battle_api burst=20 nodelay;
        limit_req zone=battle_auth burst=5 nodelay;
        proxy_pass http://127.0.0.1:18765;
        proxy_set_header Host $host;
    }
    location = /api/v1/auth/save-id {
        limit_req zone=battle_api burst=20 nodelay;
        limit_req zone=battle_auth burst=5 nodelay;
        proxy_pass http://127.0.0.1:18765;
        proxy_set_header Host $host;
    }
    location = /api/v1/auth/login {
        limit_req zone=battle_api burst=20 nodelay;
        limit_req zone=battle_auth burst=5 nodelay;
        proxy_pass http://127.0.0.1:18765;
        proxy_set_header Host $host;
    }
    location /api/v1/ {
        limit_req zone=battle_api burst=20 nodelay;
        proxy_pass http://127.0.0.1:18765;
        proxy_set_header Host $host;
    }
}
```

Set the publisher's endpoint to `https://game.example.com/api/v1` after DNS,
firewall and TLS are configured. Tune rate limits for shared IPs and monitor and
back up the service. Enable Internet permission in each Android export preset.
Web exports require a secure origin and browser-compatible CORS; see [Web
builds](#web-builds) for the exact allowed origins.

**Trust boundary:** this is a shared-service prototype, not an authoritative or
production-hardened game backend. Clients still supply saves, teams and battle
results; a modified client can fabricate them and influence rankings. The JSON
store, unmoderated account registration and other simulated features are not
suitable for valuable items, real payments, or competitive anti-cheat. HTTPS
and proxy rate limits do not solve those problems.

## Routes

All routes except health, capabilities, time, registration and login require the `Authorization: Bearer`
token returned by registration or login.

| Route | Behavior |
|---|---|
| `GET /health`, `GET /capabilities` | Readiness and explicit simulation limits |
| `GET /time` | Unix time for the native connection handshake; no authentication or state mutation |
| `POST /auth/save-id`, `POST /auth/logout` | Select or create a record by save ID; no ownership verification |
| `POST /auth/register`, `POST /auth/login` | Legacy password-based API, not used by the game |
| `GET/PUT /profile` | Local display name and profile |
| `GET /saves`, `GET/PUT/DELETE /saves/{0,1}` | Per-account copies of the two game slots |
| `GET/POST /mail`, `POST /mail/{id}` | Legacy mailbox API; its messages are isolated from the game mailbox |
| `GET/POST /mailbox`, `GET /mailbox/present`, `POST /mailbox/{id}/claim`, `POST /mailbox/{id}/delete` | Transactional mailbox, daily gift preview, claim and deletion |
| `GET/POST /friends`, `DELETE /friends/{username}` | Local friend list, capped at ten; POST accepts a username or the player's island identifier and returns the resolved `friend` username and `id` alongside `friends` |
| `GET /battles/records`, `POST /battles/records` | Local result history |
| `PUT /battles/team`, `GET /battles/teams/{username}` | Register and read up to three saved party records; own/opponent summaries include rank, wins, losses and island identifier |
| `GET /battles/opponents?mode={quick,ranked,friendly,challenge}` | Eligible registered teams in the native rank window or local friend list |
| `PUT/GET/POST /battles/encounters/{id}` | Start or retrieve a quick, ranked, friendly, challenge or log-rematch encounter with both teams snapshotted, and finish it with an idempotent client-reported result |
| `GET/POST /battles/matches`, `GET/POST /battles/matches/{id}` | Local match lobby and participant-reported result records |
| `GET /ranking` | Local Elo-rating ranking, with identifiers and a separate authenticated player's `own` row |
| `GET/POST /market`, `GET /market/prices`, `GET /market/mine`, `DELETE /market/{id}`, `POST /market/{id}:buy`, `POST /market/{id}:collect` | Local monster listings: filtered/paged listing page, per-species available count and lowest price, own listings, cancel, buy and collect |
| `GET/PUT /island`, `GET /islands`, `GET /islands/{id}`, `POST /islands/{id}/visit`, `POST /islands/{id}/like`, `GET /island/visits`, `GET /island/logs`, `GET/POST /island/favorites`, `DELETE /island/favorites/{id}` | Local island snapshots, likes, favorites and chronological visit history for both visits made and received |
| `POST /island/progress` | Idempotent island battle victory settlement |
| `GET /cash`, `POST /cash/test-credit` | Simulated local balance and explicitly confirmed test credits |
| `POST /cash/purchase` | Always rejects real-money purchases |

JSON errors have `error` and `message` fields. The service caps request bodies
at 1 MiB and uses atomic replacement for persisted state.
Malformed integer market query parameters return HTTP 400 rather than using defaults.
Opponent rows include the player's `id` and local `rating` for the masked PHONE
and SCORE columns; recorded wins are not a score substitute. Ranked encounters
(quick, ranked, challenge and rematch) apply zero-sum Elo updates with a 400-point
scale and K=32, rounded to integer points. Rating transfers cannot reduce a score
below zero. Each completed encounter writes reciprocal result records for both
accounts, including each opponent's rank and identifier at match start and the
signed rating change. This is the local service's scoring rule: the native
client displays a server-provided signed rank change, but does not expose the
original server's scoring formula.
Older records without these fields retain unknown-value placeholders in the UI.
The challenge description reads today's completion from the saved challenge state
and the server-corrected clock, using the same daily boundary as the start check.
Encounter results are reported by the game client, not independently verified by the service.
Each encounter request requires `Idempotency-Key` equal to the encounter ID and
`X-Service-Id` equal to the ID returned by `/health`; its response identifies both
the service and authenticated username. PUT and POST bodies must also contain the
same `username` as the authenticated account. Retrying the same result cannot award a
second recorded win. The Godot client saves an encounter journal before creating
the encounter, starts the local battle from the saved snapshots, and retries
unconfirmed results after reconnecting. Challenge streaks and rewards are saved
with the battle result before it is reported.

Mailbox writes require `Idempotency-Key` and `X-Service-Id`; the client saves
the request and its success snapshot before sending, then replays an uncertain
request against the original service and account. A successful claim removes
the message; replay returns the same receipt. Mail created through the legacy
`/mail` API is retained but quarantined because its attachments were not tied
to a save transaction. Monster gifts may request 0–20,000 G; a paid claim saves
the recipient's deduction with the received monster and atomically creates one
claimable money mail for the sender. This payment mail is the compatibility
service's design, not a confirmed behavior of the original server. Older
services lack `mail_paid_gifts` and cannot process paid gifts. As with other
client-side save transactions, the service cannot independently verify a
modified client's balance. The daily gift uses the service's local clock shifted
by 12 hours and a stable account-derived selection. Deploy the updated service
before using this mailbox on a shared server.

Run the API and Godot client tests with:

```powershell
python -m unittest discover -s tools\local_service -p "test_*.py" -v
.\tests\run_tests.ps1 -Tests test_service_client
```

For the battle transport integration test, start an isolated disposable service,
set `BM_TEST_SERVICE_URL` to its `/api/v1` URL, and run
`.\tests\run_tests.ps1 -Tests test_battle_transport`. The test creates accounts
and records a battle in that service's data directory.

## Compatibility boundary

These are protocol substitutes, not a reconstruction of the defunct original
server. Account credentials, saves, mailbox, rankings, friends, matches,
listings, islands, and simulated balance belong to the selected service's data
directory. No real payment or SMS is performed.

Mailbox asset changes are calculated from the client save and are not
server-authoritative; the service cannot prevent a modified client from
creating gifts without owning the assets.

Market listings are a registry only: the listing payload is the client's own
monster record, and buying or cancelling moves that record back through the
client. Game money lives in the save file, so no simulated Cash is debited or
credited here, and no inbox delivery is created; `/cash` stays a separate
simulation for account-level tests.

Listings require the save's species, level and five native arguments; optional
legacy monster fields remain optional and are not fabricated by the service.
Invalid stored listings cause an explicit error on queries or transactions
that need them; they are not silently filtered or rewritten. Collected sales no
longer appear in the seller's list.
Purchase-list entries include `seller_id`, the seller's public ID; `seller` remains
the service's transaction identity, including for legacy accounts.

The native battle engine is not an authoritative server simulation: a local
match stores participant-reported results, and the ranking view reflects the
local Elo rating rather than claiming the original ranking formula.
Likewise, island snapshots and gifts are user-supplied local payloads; the
original inventory/economy rules are not inferred by this service.

The island routes keep the native view/enter split: `GET /islands/{id}`
only reads a profile, while `POST /islands/{id}/visit` records the visit
on both sides (the owner's received-visit count and the visitor's own log) and
is what the game sends when a target is confirmed. Favorite lists are capped at
ten entries. A new service record initializes its standard points from the
client's first `PUT /island` with `standard_points`; afterwards the service's
points determine the snapshot's level and experience. Legacy snapshots without
that field remain supported.

`POST /island/progress` takes an island ID and map 97–121, plus
`Idempotency-Key` and `X-Service-Id`. It records a win for the requesting
player: 5 points on their own island, 7 on another, capped at 99000. The
client saves the intent before sending and applies the returned points after
the matching receipt; reconnecting to the same service replays the same ID.
Repeated requests never grant twice, and a replay returns the latest server
points. The service trusts client-reported wins; the original server's other
possible awards are unknown.

For snapshots with a `day`, same-day box bitmaps are merged with visitor
updates; a later day starts a new bitmap, and older uploads are rejected.
`POST /islands/{id}/box` accepts an optional visit `day` and rejects it if the
island has since refreshed. Legacy requests without a day remain supported.
Box updates are not an atomic transaction with the visitor's local rewards.
The separate `POST /islands/{id}/box-claim` route requires `map`, `day`,
`Idempotency-Key` and `X-Service-Id`. It atomically reserves an unopened box
and persists a receipt that can be replayed after a restart or day rollover.
Updates from visits to the same snapshot are merged; they are not an exclusive
real-time reservation. The client records its intent before reporting the box
and applies the saved reward only after a matching receipt.
Visit responses identify the service so a different service cannot claim the box.

Every save uses an 11-digit island number (`id`), shaped like
the phone number the native client used: it starts with `01` and both four-digit
groups are non-zero, so the original `Online_phnIsERROR` / `Online_phnCONVERT2`
formatting and masking still apply. The island routes address accounts by that
number rather than by username, and `POST /island/favorites` takes `{"id": "…"}`
so the client can add a favorite from an ID the player typed in.

## Web builds

The exported Web build runs in a browser, which cannot start a local Python
process. Production Pages builds use `https://api-bm.vorga.cn/api/v1`; local
Web development may serve the page from `http://127.0.0.1:8060` and connect to
the local service over HTTP. The service grants CORS only to
`https://qq768699531.github.io` (the current Pages origin) and
`http://127.0.0.1:8060`; arbitrary origins and ports are not allowed. If the
Pages origin changes, update `CORS_ALLOWED_ORIGINS` in `local_server.py` and
deploy the service update. An HTTPS page must use an HTTPS API endpoint because
browsers block mixed-content requests. The game's HTTP client also has a
watchdog, so a blocked request surfaces as `request_timeout` instead of
freezing the network page.
