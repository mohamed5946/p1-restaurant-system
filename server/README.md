# Qadora server (Cloudflare Worker + D1 + Durable Object hub)

## Realtime contract (Flutter)

Primary path — server-pushed WebSocket, no routine polling:

```
GET /api/v1/realtime/ws?since=<lastSeq>
Authorization: Bearer <jwt>          (header only; ?token= is rejected 400)
Upgrade: websocket
```

Frames (JSON text): `hello {latestSeq, serverTimeMs}` → zero+ `event {event:{seq,
eventType, orderId, branchId, titleAr, bodyAr, soundKey, data, createdAt}}` (catch-up,
visibility-filtered) → `caught_up {latestSeq}` → live `event` frames as orders
change (`order_created/accepted/ready/picked_up/delivered/cancelled/transferred`,
`delivery_failed`, `return_confirmed`). Heartbeat: send text `ping`, get `pong`
(auto-answered while the hub hibernates), or `{"type":"ping"}` →
`{"type":"pong","serverTimeMs":...}`. Reconnect with `since=<last received seq>`;
D1 `realtime_events` is the source of truth, the Durable Object is fan-out only.
Errors: 401 no/bad Bearer, 426 missing Upgrade, 501 `REALTIME_WS_UNAVAILABLE`
(hub binding absent) with `fallback: /api/v1/events/feed`. Keep
`GET /api/v1/events/feed?since=<seq>` as catch-up fallback only.
`GET /api/v1/events/stream` is a deprecated one-shot sync snapshot.

### Stop-ringing realtime events

Branch approval window is **600s** (`SLA_ACCEPT_SECONDS`). `AUTO_TRANSFER_SECONDS`
(default 300) is the grace **after** that deadline, so auto-transfer fires at
~15 minutes and can never fire inside the approval window. A cron trigger
(every minute, `scheduled` in worker.ts) plus lazy sweeps on orders/dashboard
reads emit expiry. Every event below carries `data:{orderStatus, ...}` (FCM
data also carries `orderStatus` + `acceptDeadlineAt`) so all devices stop
ringing immediately without a refetch. Payloads never contain PIN/phone/coords.

| eventType | When | Recipients |
| --- | --- | --- |
| `order_created` | new order (data: acceptDeadlineAt, slaAcceptSeconds) | branch staff, owner |
| `order_accepted` | branch accepts | customer, branch staff, owner |
| `order_rejected` | branch rejects in window (`POST /orders/:id/reject {reason}`) | branch staff, owner, customer |
| `order_acceptance_expired` | 600s window passed, once per branch assignment | branch staff, owner, customer |
| `order_cancelled` | customer cancels before accept | branch staff, owner, customer |
| `order_transferred` | auto/manual transfer (new branch rings, new deadline in data) | new branch staff, owner, customer |
| `order_transferred_away` | same transfer, old branch stops ringing | old branch staff, owner |
| `order_ready` | ready for pickup | couriers (online), customer, staff, owner |
| `order_picked_up` | courier claimed/picked up (data: claimedByCourierId) | **all online couriers**, customer, staff, owner |
| `order_delivered` | PIN (+geofence/override) completion | customer, staff, owner, courier |
| `delivery_failed` | courier failed-delivery | staff, owner, customer |
| `return_confirmed` | branch confirmed returned order | courier, staff, owner, customer |
| `order_location_changed` / `order_location_change_requested` / `order_location_change_rejected` | location edit applied / pending approval / rejected | branch, owner, assigned courier, customer (requested: branch/owner/customer) |
| `courier_registration_code_rotated` | courier code rotated (no code in payload) | owner, that branch's staff |


## Push tokens (FCM background)

- `POST /api/v1/push/register-token {token, platform}`
- `POST /api/v1/push/refresh-token {oldToken, newToken, platform}`
- `DELETE /api/v1/push/register-token {token}` (logout) or
  `POST /api/v1/push/unregister-token {token}`

Android channels the apps must create: `qadora_urgent_orders`,
`qadora_ready_pickup`, `qadora_alerts`, `qadora_order_updates` (sounds named
`urgent_order`/`ready_pickup`/`alert_warning`/`order_update`). Payloads never
contain PIN, phone, or address. Dead tokens (FCM `UNREGISTERED`) are pruned.

## Courier registration code contract

Courier first-time account creation needs the branch's 4-digit registration
code (replaces SMS/WhatsApp OTP for courier signup; owner sensitive-operation
OTP is unchanged).

- `GET /api/v1/admin/courier-registration-code?branchId=<id>` (owner: any
  branch, branchId required; branch_staff: own branch only, mismatch 403;
  customer/courier 403) →
  `{ok, branchId, code:'1234', expiresAt, serverTimeMs, ttlSeconds:120}`.
  Lazily generated/rotated when missing/expired; UI fetches on open, expiry
  countdown, or `courier_registration_code_rotated` event only.
- `POST /api/v1/auth/register {role:'courier', branchId, courierRegistrationCode, name, phone, password}`
  → 201 `{ok, token, user}` with `user.branchId` bound. Consume+rotate+create
  is one atomic batch; the code rotates immediately after each successful use.
  Errors: `COURIER_CODE_REQUIRED` 400, `COURIER_CODE_INVALID` 400,
  `COURIER_CODE_EXPIRED` 410 (incl. just-rotated/reused code),
  `COURIER_CODE_LOCKED` 423 (5 wrong guesses lock that IP+phone+branch for
  10 minutes; 20 wrong guesses rotate the code early; branch never locks for
  everyone). Customer registration and owner-created staff are unchanged.
- Storage (migration 0005): HMAC hash + AES-GCM ciphertext (keys HKDF-derived
  from `JWT_SECRET`); plaintext never stored/logged/audited/emitted.

## Branch pin, delivery pin, location edit, geofence contracts

- Branch pin: `PATCH /api/v1/branches/:id/status` (owner any branch,
  branch_staff own only) accepts `nameAr, addressAr, lat, lng` (+ radius/fee/
  zones/...). Coordinates validated (lat -90..90, lng -180..180, no (0,0),
  lat/lng together); invalid values are rejected, never clamped/ignored.
  Changes audited with before/after. Routing/zone/fee use stored coords.
  `POST /api/v1/branches` requires an exact pin (no default location).
- Customer pin: `POST /api/v1/orders` accepts `lat, lng, pinSource:'gps'|'manual',
  accuracyMeters?` plus label/area/street/landmark snapshot. A manual pin away
  from device GPS is accepted exactly as sent. Half/invalid pins rejected.
  Snapshot is immutable except through the location-edit flow.
- Location edit (active orders only: pending/preparing/ready/out_for_delivery):
  `POST /api/v1/orders/:id/location/quote {lat,lng,label?,area?,street?,landmark?,pinSource?}`
  → `{ok, quote:{quoteId, status:'quoted', expiresAt, oldLocation, newLocation,
  oldDistanceKm, newDistanceKm, branchRadiusKm, outsideZone,
  requiresBranchApproval, old/newDeliveryFeePiasters, extraFeePiasters,
  old/newTotalPiasters, editsUsed, editsRemaining}}`.
  `POST /api/v1/orders/:id/location/confirm {quoteId, acceptExtraFee}` applies
  immediately inside the zone; outside zone it becomes
  `pending_branch_approval` (order unchanged) until
  `POST /api/v1/admin/orders/:id/location-change/approve|reject {changeId?, reason}`
  (owner/own-branch staff; reject reason mandatory). Extra fee outside zone =
  ceil(extraKm × `LOCATION_EDIT_EXTRA_FEE_PER_KM_PIASTERS` (default 500) /100)×100
  piasters added to fee + COD total; confirm without `acceptExtraFee:true`
  → 409 `LOCATION_FEE_CONFIRMATION_REQUIRED`. Max 3 applied edits, 60s
  cooldown, quote 5min / pending 15min expiry. History:
  `GET /api/v1/orders/:id/location-changes`; order detail carries
  `pendingLocationChange` (not for courier). After a reject, an unreachable
  customer goes through the existing fail-delivery/return flow.
- Geofenced completion: `POST /api/v1/courier/orders/:id/deliver
  {pin, lat, lng, accuracyMeters}` — PIN first, then courier GPS distance to
  the customer pin; effective = max(0, distance − min(accuracy,100m));
  reject > `DELIVERY_GEOFENCE_RADIUS_METERS` (default 200) with
  422 `GEOFENCE_OUTSIDE_RADIUS` + `{distanceMeters, effectiveDistanceMeters,
  accuracyMeters, radiusMeters}`. Missing GPS → 400
  `GEOFENCE_LOCATION_REQUIRED`. Address-only orders (no pin) complete with
  geofence skipped + audited. Courier raw coords are never stored.
  Override: `POST /api/v1/admin/orders/:id/deliver-override {pin, reason, lat?,
  lng?, accuracyMeters?}` (owner/own-branch staff only, reason mandatory,
  PIN still required, audited). Couriers cannot self-override (403
  `GEOFENCE_OVERRIDE_FORBIDDEN`).

## Load test (isolated, synthetic only)

`node scripts/load_test.ts` runs Mohamed's ramp against an in-memory DB +
in-process app (no production URL/DB, no real push/SMS/printer/payment):
100 orders/10s → 500/60s → 1,000/60s → 2,000/300s sustained with concurrent
transitions, 50 simulated realtime subscribers, dashboard/menu/branches/feed
reads. It stops before later stages if a stage errors, and reports
success/errors, p50/p95/p99 per operation, duplicates/lost orders and
realtime counts. `tests/load_smoke.test.ts` is the 100-order burst version in
the normal suite. Live server: small smoke checks only, never heavy load.

Latest full run (2027-01-01, in-memory SQLite, concurrency 25, 50 simulated
realtime subscribers; raw JSON in `scripts/load-results.json`):

| Stage | Orders created/delivered | Requests | Errors | Duration | create p50/p95 | accept p50/p95 | deliver p50/p95 |
| --- | --- | --- | --- | --- | --- | --- | --- |
| 100 in 10s | 100/100 | 500 | 0 | 9.9s | 3.6/8.0ms | 2.3/5.9ms | 2.0/6.0ms |
| 500 in 60s | 500/500 | 2,500 | 0 | 59.9s | 3.4/8.2ms | 1.9/4.7ms | 1.9/5.0ms |
| 1,000 in 60s | 1,000/1,000 | 5,000 | 0 | 60.0s | 3.4/5.9ms | 1.9/7.8ms | 1.9/8.0ms |
| 2,000 in 300s sustained + reads | 2,000/2,000 | 10,625 | 0 | 300.3s | 3.5/5.7ms | 1.9/4.8ms | 1.9/4.1ms |

Totals: 3,600 orders, 3,600 distinct order numbers/idempotency keys, 0 lost,
0 duplicates, 18,000 realtime events (900,000 simulated subscriber
deliveries). Stage-4 background reads: dashboard p50/p95 10.7/15.7ms,
events feed 10.4/14.8ms, orders list 14.7/23.8ms, menu 2.2/3.9ms,
branches 1.0/1.5ms — dashboard/feed/list are the slowest reads (aggregate +
visibility filtering), still well inside budget at this scale. Bottleneck
found and fixed before the run: menus-for-all-branches on the order hot path
went from 2 queries per branch to 2 queries total. Note: in-process numbers
exclude network/D1 latency; production capacity must be smoke-checked after
deploy, not load-tested live.

## OTP contract

`POST /api/v1/auth/otp/request {phone, purpose}` →
`{ok, sent, channel, deliveryStatus, expiresAt, reverseWhatsappAvailable, demoCode?}`
`channel`: `demo|whatsapp|sms|none`; `deliveryStatus`:
`demo_hint|sent|failed|not_configured`. `demoCode` appears ONLY when
`DEMO_OTP_HINT=true` AND (`ENVIRONMENT != production` OR `TRIAL_MODE=true`).

Reverse WhatsApp (user sends code from their number, zero outbound cost):
`POST /api/v1/auth/otp/reverse/start {phone, purpose}` →
`{ok, channel:'reverse_whatsapp', deliveryStatus:'awaiting_user_message',
status:'pending', challengeId, code:'QD-123456', restaurantWhatsappNumber,
whatsappUrl, expiresAt}`; poll `GET /api/v1/auth/otp/reverse/status?challengeId=&phone=`
→ `{ok, channel, status:'pending|confirmed|expired|not_found', verifiedUntil}`.
Inbound confirmation: `POST /api/v1/auth/otp/reverse/confirm` with header
`X-Webhook-Secret: <OTP_REVERSE_WEBHOOK_SECRET>` (or Meta
`X-Hub-Signature-256` HMAC when `WHATSAPP_APP_SECRET` is set), body
`{fromPhone, messageText, purpose?}`.

### Switch-on sequence (do not lock the trial owner out)

1. Configure a real channel first (`OTP_CHANNEL=whatsapp|sms` + provider
   secrets, or `OTP_REVERSE_WHATSAPP_NUMBER` + webhook) and test it on a real
   number while `ENFORCE_SENSITIVE_OTP=false`.
2. Owner verifies once through the new channel (30-minute window).
3. Set `ENFORCE_SENSITIVE_OTP=true`.
4. Set `DEMO_OTP_HINT=false` and `TRIAL_MODE=false`; replace trial accounts/data.

## Trial vs production vars

`wrangler.jsonc` carries the **production** var set plus `keep_vars: true`, so
a deploy does not overwrite dashboard vars. The live trial deliberately runs
different values in the dashboard; align them by hand at the switch-on above,
never by a blind deploy:

| Var | Trial (live dashboard) | Production (repo) |
| --- | --- | --- |
| `ENVIRONMENT` | `production` | `production` |
| `TRIAL_MODE` | `true` (required for hint under production) | `false` |
| `DEMO_OTP_HINT` | `true` | `false` |
| `ENFORCE_SENSITIVE_OTP` | `false` (until OTP channel works) | `true` |
| `ALLOW_DEMO_SEED` | `false` | `false` (hard-disabled in production anyway) |
| `ALLOWED_ORIGINS` | empty (native apps) | explicit browser origins only, never `*` |
| `OTP_CHANNEL` | `none` | `whatsapp` or `sms` once configured |

## Environment variables / secrets

Vars: `ENVIRONMENT`, `TRIAL_MODE`, `DEMO_OTP_HINT`, `ALLOW_DEMO_SEED`,
`ENFORCE_SENSITIVE_OTP`, `ALLOWED_ORIGINS` (comma-separated; legacy
`ALLOWED_ORIGIN` still read), `SLA_ACCEPT_SECONDS`, `AUTO_TRANSFER_SECONDS`,
`OTP_CHANNEL`, `WHATSAPP_TEMPLATE_NAME`, `WHATSAPP_TEMPLATE_LANGUAGE`,
`SMS_SENDER_ID`, `OTP_REVERSE_WHATSAPP_NUMBER`, `PASSWORD_PBKDF2_ITERATIONS`
(default 210000), `SLA_ACCEPT_SECONDS` (default 600), `AUTO_TRANSFER_SECONDS`
(grace after deadline, default 300), `DELIVERY_GEOFENCE_RADIUS_METERS`
(default 200), `LOCATION_EDIT_EXTRA_FEE_PER_KM_PIASTERS` (default 500),
`FCM_PROJECT_ID` (optional if inside the service-account JSON).

Secrets (`wrangler secret put`, never in source): `JWT_SECRET`,
`OWNER_BOOTSTRAP_SECRET`, `FCM_SERVICE_ACCOUNT_JSON` (preferred; or
`FCM_SERVICE_ACCOUNT_EMAIL` + `FCM_SERVICE_ACCOUNT_PRIVATE_KEY`; legacy
`FCM_ACCESS_TOKEN` still accepted), `WHATSAPP_ACCESS_TOKEN`,
`WHATSAPP_PHONE_NUMBER_ID`, `WHATSAPP_APP_SECRET`, `SMS_PROVIDER_URL`,
`SMS_PROVIDER_API_KEY`, `OTP_REVERSE_WEBHOOK_SECRET`.

## Deploy notes for the coordinator

- `database_id` in `wrangler.jsonc` is a placeholder; inject the real ID via
  local config at deploy time. Do not commit a guessed ID.
- Apply D1 migrations in order BEFORE deploying matching code:
  `0004` (audit/reverse-OTP/indexes), `0005` (courier registration codes —
  courier signup fails closed without it), `0006` (location/geofence columns
  + `order_location_changes`), `0007` (realtime `data_json` + expiry marker).
  0006/0007 use plain `ALTER TABLE ADD COLUMN` (not re-runnable manually).
- Cron trigger `* * * * *` (wrangler.jsonc) drives the approval-window
  expiry/auto-transfer sweep; lazy sweeps on orders/dashboard reads remain
  as fallback if the trigger is removed.
- Durable Objects: `REALTIME_HUB` binding + migration `v1`
  `new_sqlite_classes: ["RealtimeHub"]` (SQLite-backed = free-plan eligible),
  WebSocket Hibernation API. One hub instance (`qadora-realtime`) is enough at
  current scale; shard by branch only if socket counts grow large.
- Optional R2: bind `MEDIA_BUCKET` to use R2 for product photos; D1 fallback
  and honest print state are unchanged.
- Tests: `npm test` (`node --test tests/*.test.ts`) — includes courier-code,
  location/geofence, SLA/realtime and load-smoke suites.
