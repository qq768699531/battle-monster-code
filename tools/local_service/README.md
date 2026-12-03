# Local Prime service

This standard-library Python service provides the local substitute for the
network-facing Prime flows. It listens only on loopback; it does not accept a
LAN host address.

Start the service separately from the game, from the repository root in PowerShell:

```powershell
python tools\local_service\local_server.py
```

The default endpoint is `http://127.0.0.1:8765/api/v1`. The Godot Prime
Network page retains the native notice, occupied-save selection with OK/BACK footers, waiting
dialog, and server-time synchronization before opening the four native online
entries. The game only connects to the service; it never starts or stops the
service process. If the service is unavailable, the request reports a connection
error. Start or stop the service independently with the command above.
Authenticated actions register a random local account and reuse it. Its generated
password is saved in Godot's `user://` configuration; the service stores only a
salted PBKDF2 hash. Service data defaults to
`%LOCALAPPDATA%\BattleMonster\local-service\service.json`. Use `--data-dir`
to select another local data directory or `--port` to select another port. Set
`BATTLEMONSTER_LOCAL_SERVICE_PORT` for the game when connecting to a non-default
service port.

## Routes

All routes except health, capabilities, time, registration and login require the `Authorization: Bearer`
token returned by registration or login.

| Route | Behavior |
|---|---|
| `GET /health`, `GET /capabilities` | Readiness and explicit simulation limits |
| `GET /time` | Unix time for the native connection handshake; no authentication or state mutation |
| `POST /auth/register`, `POST /auth/login`, `POST /auth/logout` | Local accounts; no phone or SMS verification |
| `GET/PUT /profile` | Local display name and profile |
| `GET /saves`, `GET/PUT/DELETE /saves/{0,1}` | Per-account copies of the two game slots |
| `GET/POST /mail`, `POST /mail/{id}` | Local inbox, gift messages, and claim state |
| `GET/POST /friends`, `DELETE /friends/{username}` | Username-based local friend list, capped at ten |
| `GET /battles/records`, `POST /battles/records` | Local result history |
| `GET/POST /battles/matches`, `GET/POST /battles/matches/{id}` | Local match lobby and participant-reported result records |
| `GET /ranking` | Ranking view over local recorded wins/losses |
| `GET/POST /market`, `GET /market/prices`, `GET /market/mine`, `DELETE /market/{id}`, `POST /market/{id}:buy`, `POST /market/{id}:collect` | Local monster listings: filtered/paged listing page, per-species lowest price, own listings, cancel, buy and collect |
| `GET/PUT /island`, `GET /islands`, `GET /islands/{id}`, `POST /islands/{id}/visit`, `POST /islands/{id}/like`, `GET /island/visits`, `GET /island/logs`, `GET/POST /island/favorites`, `DELETE /island/favorites/{id}` | Local island snapshots, visits, likes, favorites and visit history |
| `GET /cash`, `POST /cash/test-credit` | Simulated local balance and explicitly confirmed test credits |
| `POST /cash/purchase` | Always rejects real-money purchases |

JSON errors have `error` and `message` fields. The service caps request bodies
at 1 MiB and uses atomic replacement for persisted state.

Run the API and Godot client tests with:

```powershell
python -m unittest discover -s tools\local_service -p "test_*.py" -v
.\tests\run_tests.ps1 -Tests test_local_service_client
```

## Compatibility boundary

These are local protocol substitutes, not a reconstruction of the defunct
original server. The game connects only to loopback. Account credentials,
saves, mailbox, rankings, friends, matches, listings, islands, and the
simulated balance are isolated to the local data directory. No real payment,
SMS, or external network request is performed.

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

The native battle engine is not an authoritative server simulation: a local
match stores participant-reported results, and the ranking view reflects
recorded wins/losses rather than claiming the original ranking formula.
Likewise, island snapshots and gifts are user-supplied local payloads; the
original inventory/economy rules are not inferred by this service.

The island routes keep the native view/enter split: `GET /islands/{id}`
only reads a profile, while `POST /islands/{id}/visit` records the visit
on both sides (the owner's received-visit count and the visitor's own log) and
is what the game sends when a target is confirmed. Favorite lists are capped at
ten entries, and `level`/`experience` in a snapshot are self-reported by the
client rather than derived from the uploaded save.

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

Every account gets an 11-digit island number at registration (`id`), shaped like
the phone number the native client used: it starts with `01` and both four-digit
groups are non-zero, so the original `Online_phnIsERROR` / `Online_phnCONVERT2`
formatting and masking still apply. The island routes address accounts by that
number rather than by username, and `POST /island/favorites` takes `{"id": "…"}`
so the client can add a favorite from an ID the player typed in.

## Web builds

The exported Web build runs in a browser, which cannot start a local Python
process. Start the service yourself and open the game page over plain `http`
(an `https` page cannot call `http://127.0.0.1` because of mixed-content
blocking). The service answers CORS preflight and sends
`Access-Control-Allow-Origin: *`, so the page may be served from any port; the
game's HTTP client also has a watchdog, so a blocked request surfaces as
`request_timeout` instead of freezing the network page.
