# Qadora server (Cloudflare Worker + D1 + Durable Object hub)

## Realtime contract (Flutter)

Primary path — server-pushed WebSocket, no routine polling:

```
GET /api/v1/realtime/ws?since=<lastSeq>
Authorization: Bearer <jwt>          (header only; ?token= is rejected 400)
Upgrade: websocket
```

Frames (JSON text): `hello {latestSeq, serverTimeMs}` → zero+ `event {event:{seq,
eventType, orderId, branchId, titleAr, bodyAr, soundKey, createdAt}}` (catch-up,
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

## Push tokens (FCM background)

- `POST /api/v1/push/register-token {token, platform}`
- `POST /api/v1/push/refresh-token {oldToken, newToken, platform}`
- `DELETE /api/v1/push/register-token {token}` (logout) or
  `POST /api/v1/push/unregister-token {token}`

Android channels the apps must create: `qadora_urgent_orders`,
`qadora_ready_pickup`, `qadora_alerts`, `qadora_order_updates` (sounds named
`urgent_order`/`ready_pickup`/`alert_warning`/`order_update`). Payloads never
contain PIN, phone, or address. Dead tokens (FCM `UNREGISTERED`) are pruned.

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
(default 210000), `FCM_PROJECT_ID` (optional if inside the service-account JSON).

Secrets (`wrangler secret put`, never in source): `JWT_SECRET`,
`OWNER_BOOTSTRAP_SECRET`, `FCM_SERVICE_ACCOUNT_JSON` (preferred; or
`FCM_SERVICE_ACCOUNT_EMAIL` + `FCM_SERVICE_ACCOUNT_PRIVATE_KEY`; legacy
`FCM_ACCESS_TOKEN` still accepted), `WHATSAPP_ACCESS_TOKEN`,
`WHATSAPP_PHONE_NUMBER_ID`, `WHATSAPP_APP_SECRET`, `SMS_PROVIDER_URL`,
`SMS_PROVIDER_API_KEY`, `OTP_REVERSE_WEBHOOK_SECRET`.

## Deploy notes for the coordinator

- `database_id` in `wrangler.jsonc` is a placeholder; inject the real ID via
  local config at deploy time. Do not commit a guessed ID.
- Apply D1 migration `0004_qadora_realtime_security_perf.sql` (audit log,
  reverse-OTP table, indexes) — backward compatible, `IF NOT EXISTS`
  throughout. Code deployed before it degrades gracefully except
  reverse-WhatsApp endpoints.
- Durable Objects: `REALTIME_HUB` binding + migration `v1`
  `new_sqlite_classes: ["RealtimeHub"]` (SQLite-backed = free-plan eligible),
  WebSocket Hibernation API. One hub instance (`qadora-realtime`) is enough at
  current scale; shard by branch only if socket counts grow large.
- Optional R2: bind `MEDIA_BUCKET` to use R2 for product photos; D1 fallback
  and honest print state are unchanged.
- Tests: `node --test tests/*.test.ts` (CI currently names the two older files
  explicitly; add `tests/qadora_update.test.ts`).
