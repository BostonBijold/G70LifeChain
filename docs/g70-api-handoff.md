# G70 handoff: LifeChain API (`/api/lifechain/*`)

**For:** the G70 repo (`~/repos/g70`, Vite + Vercel serverless, MongoDB).
**From:** the LifeChain iPhone app (`G70LifeChain` repo). The app is built and currently runs against an in-app mock server. These routes replace the mock.
**Goal:** add one serverless function that implements the API below, a seed script, and indexes. **No map UI in this task** (that comes later).

The app's mock server is the reference implementation. When this spec and the mock disagree, the mock wins; tell the app team. Mock source, for reading only:
`G70LifeChain/LifeChain/Core/API/MockLifeChainAPI*.swift` (rules), `LifeChain/Core/Models/*.swift` (JSON shapes), `LifeChainTests/*RulesTests.swift` (expected behavior, one test per rule).

---

## 1. What to add

| File | Purpose |
|---|---|
| `api/lifechain.js` | **One** function that routes every `/api/lifechain/*` request (see §3). Keeps G70 at 12 functions, the historical Vercel Hobby cap (currently 11). Confirm the plan's limit. |
| `api/_lib/lifechain/*.js` | Helpers: auth, errors, serialization, rules. `_lib` is not deployed as a function. |
| `vercel.json` | One rewrite (§3). |
| `server/server.js` | Mount the same handler for local `npm run server` (§3). |
| `scripts/seed-lifechain.js` | Idempotent seed + index creation (§9). |

No new npm dependencies: use `node:crypto` for password hashing and tokens (§4). The repo is ESM (`"type": "module"`), Node 22, `mongodb` v7.

### Environment variables (Vercel project + local `.env`)

| Var | Value | Notes |
|---|---|---|
| `MONGODB_URI` | exists | Same cluster. |
| `LIFECYCLE_DB` | `lifecycle` | Map-facing data: users, boxes, vials, scan_events. |
| `LIFECYCLE_PHI_DB` | `lifecycle_phi` | Patients and administrations. **Never read by the public `map` route.** |
| `LIFECYCLE_JWT_SECRET` | 32+ random bytes, base64 | Signs session tokens. Never commit. |

### Database access

`api/_lib/mongodb.js` caches one client and returns `db` = `africa`. Do not change it. Use the cached client:

```js
import connectToDatabase from '../mongodb.js';

export async function lifechainDbs() {
  const { client } = await connectToDatabase();
  return {
    client,
    db: client.db(process.env.LIFECYCLE_DB || 'lifecycle'),
    phi: client.db(process.env.LIFECYCLE_PHI_DB || 'lifecycle_phi'),
  };
}
```

---

## 2. Conventions (all routes)

- **JSON keys are camelCase; enum values are snake_case.** Responses use `id` (string); store it as `_id`.
- **IDs:** boxes, vials, patients, administrations and users use string ids (`box_a`, `vial_a1`, `pat_…`, `adm_…`, `user_nurse`). New ones: `<prefix>_<8 hex chars>`. **`scan_events` use MongoDB `ObjectId`** for `_id` (creation-ordered; needed for ordering ties, §6.8), returned as `id: _id.toHexString()`.
- **Dates:** store BSON `Date`; send `date.toISOString()` (`2026-11-27T16:14:00.000Z`). Request dates are ISO strings; parse with `new Date(s)`. `expiresOn` is a `YYYY-MM-DD` string; "expired" means `expiresOn < today in UTC` (string compare with `new Date().toISOString().slice(0, 10)`).
- **Tag UIDs:** normalize every incoming UID: lowercase, keep only hex digits. `"04:A1:B2"` → `"04a1b2"`.
- **Optional fields:** send `null` (or omit) when unknown. The app accepts both.
- **Auth:** every route except `auth/login` and `map` requires `Authorization: Bearer <token>`.
- **Body:** Vercel and Express both parse JSON bodies into `req.body`.

### Error format (every non-2xx)

```json
{ "error": { "code": "already_administered", "message": "This vial has already been used. Scan a new vial." } }
```

`message` is shown to the nurse as is: plain language, no raw timestamps or internal ids. Existing G70 routes return `{ error: "string" }`; **lifechain routes must use this object format.**

| Code | HTTP | Logged as `rejected_scan`? |
|---|---|---|
| `invalid_request` | 400 | no |
| `invalid_credentials` | 401 | no |
| `unauthorized` | 401 | no |
| `unknown_patient` | 404 | no |
| `unknown_tag` | 404 | **yes** |
| `wrong_kind` | 409 | **yes** |
| `already_shipped` | 409 | **yes** |
| `already_received` | 409 | **yes** |
| `box_not_in_transit` | 409 | **yes** |
| `vial_not_received` | 409 | **yes** |
| `already_administered` | 409 | **yes** |
| `vial_void` | 409 | **yes** |
| `wrong_product` | 409 | **yes** |
| `expired` | 409 | **yes** |
| (unknown route / method) | 404 / 405 | no; use `invalid_request` as the code |

A logged rejection writes one `scan_events` doc with `type: "rejected_scan"`, `reason: <code>`, the normalized `tagUid`, `boxId`/`vialId` when known, `userId`, `gps`, `place` (box scans only), `at`, `clientAt`, `clientEventId`. **Nothing else changes.**

---

## 3. Routing

### `vercel.json`

Add to `rewrites` (keep the existing one):

```json
{ "source": "/api/lifechain/:path*", "destination": "/api/lifechain?path=:path*" }
```

Existing headers send `Access-Control-Allow-Methods: GET, OPTIONS` for `/api/*`. That only affects browsers; the iPhone app ignores CORS. Leave it unless a browser client needs to POST.

### `api/lifechain.js`

```js
import { lifechainDbs } from './_lib/lifechain/db.js';
import { sendError, ApiError } from './_lib/lifechain/errors.js';
import { requireUser } from './_lib/lifechain/auth.js';
import * as auth from './_lib/lifechain/routes/auth.js';
import * as shipments from './_lib/lifechain/routes/shipments.js';
import * as administration from './_lib/lifechain/routes/administration.js';
import * as shared from './_lib/lifechain/routes/shared.js';

// [method, pattern, handler, needsAuth]
const ROUTES = [
  ['POST', /^auth\/login$/, auth.login, false],
  ['GET', /^shipments\/inventory$/, shipments.inventory, true],
  ['POST', /^shipments\/ship$/, shipments.ship, true],
  ['POST', /^shipments\/receive$/, shipments.receive, true],
  ['GET', /^administration\/summary$/, administration.summary, true],
  ['GET', /^administration\/patients$/, administration.listPatients, true],
  ['POST', /^administration\/patients$/, administration.createPatient, true],
  ['GET', /^administration\/patients\/([^/]+)$/, administration.patientDetail, true],
  ['POST', /^administration\/administer$/, administration.administer, true],
  ['GET', /^events$/, shared.events, true],
  ['GET', /^map$/, shared.map, false],
];

/** "shipments/receive" from the rewrite's ?path=, or from the URL (local Express). */
function routePath(req) {
  const q = req.query?.path;
  if (q) return [q].flat().join('/').replace(/^\/+|\/+$/g, '');
  const pathname = new URL(req.url, 'http://local').pathname;
  return pathname.replace(/^\/api\/lifechain\/?/, '').replace(/\/+$/, '');
}

export default async function handler(req, res) {
  try {
    const path = routePath(req);
    // Match path AND method: GET and POST administration/patients share a path.
    const byPath = ROUTES.map(([m, re, fn, needsAuth]) => ({ m, fn, needsAuth, args: path.match(re) }))
      .filter((r) => r.args);
    if (byPath.length === 0) throw new ApiError('invalid_request', 404, 'Unknown route.');
    const match = byPath.find((r) => r.m === req.method);
    if (!match) throw new ApiError('invalid_request', 405, 'Method not allowed.');
    const dbs = await lifechainDbs();
    const user = match.needsAuth ? await requireUser(req, dbs) : null;
    const result = await match.fn({ req, dbs, user, params: match.args.slice(1) });
    res.status(200).json(result);
  } catch (err) {
    sendError(res, err);
  }
}
```

`sendError` returns `{ error: { code, message } }` with the `ApiError`'s status. For any other error, it logs and returns 500 with code `server_error` and message "Something went wrong. Try again." The app treats 5xx as retryable.

### `server/server.js` (local dev)

```js
const lifechain = (await import('../api/lifechain.js')).default;
app.all(/^\/api\/lifechain\/.*/, (req, res) => lifechain(req, res));
```

The handler parses the path from `req.url` when there is no `?path=`.

---

## 4. Auth

- **Users** live in `lifecycle.users`: `{ _id: "user_nurse", email (unique, lowercase), name, role: "nurse", passwordHash }`.
- **Password hash:** `scrypt$<saltHex>$<hashHex>` with `crypto.scryptSync(password, salt, 64)` and a 16-byte random salt. Verify with `timingSafeEqual`.
- **Token:** HS256 JWT, `{ sub: userId, exp: now + 7 days }`, signed with `LIFECYCLE_JWT_SECRET`. The app stores it in the Keychain and sends it as a bearer token. On `401 unauthorized` it signs the user out.

```js
import { createHmac, timingSafeEqual, scryptSync, randomBytes } from 'node:crypto';
const secret = () => {
  const s = process.env.LIFECYCLE_JWT_SECRET;
  if (!s || s.length < 32) throw new Error('LIFECYCLE_JWT_SECRET is missing or too short'); // → 500, logged
  return s;
};
const b64u = (v) => Buffer.from(typeof v === 'string' ? v : JSON.stringify(v)).toString('base64url');

export function signToken(userId) {
  const head = b64u({ alg: 'HS256', typ: 'JWT' });
  const body = b64u({ sub: userId, exp: Math.floor(Date.now() / 1000) + 7 * 24 * 3600 });
  const sig = createHmac('sha256', secret()).update(`${head}.${body}`).digest('base64url');
  return `${head}.${body}.${sig}`;
}

/** userId, or null for any bad, tampered or expired token (never throws on bad input). */
export function verifyToken(token) {
  const [head, body, sig, extra] = String(token).split('.');
  if (!head || !body || !sig || extra !== undefined) return null;
  const expected = createHmac('sha256', secret()).update(`${head}.${body}`).digest();
  const given = Buffer.from(sig, 'base64url');
  if (given.length !== expected.length || !timingSafeEqual(given, expected)) return null;
  let payload;
  try {
    payload = JSON.parse(Buffer.from(body, 'base64url').toString());
  } catch {
    return null;
  }
  if (typeof payload?.sub !== 'string' || typeof payload.exp !== 'number') return null;
  return payload.exp > Date.now() / 1000 ? payload.sub : null;
}

export function hashPassword(pw) {
  const salt = randomBytes(16);
  return `scrypt$${salt.toString('hex')}$${scryptSync(pw, salt, 64).toString('hex')}`;
}

export function verifyPassword(pw, stored) {
  const [, saltHex, hashHex] = String(stored).split('$');
  if (!saltHex || !hashHex || typeof pw !== 'string') return false;
  const hash = Buffer.from(hashHex, 'hex');
  const test = scryptSync(pw, Buffer.from(saltHex, 'hex'), hash.length);
  return timingSafeEqual(hash, test);
}
```

`requireUser`: read the bearer token, `verifyToken`, then load the user by id. If any step fails (missing header, malformed or expired token, unknown user), throw `401 unauthorized` ("Sign in again."). A bad token must never produce a 500: the app signs out only on 401, so a 500 would leave it stuck with a broken token. A missing `LIFECYCLE_JWT_SECRET` is a server misconfiguration and may 500.

---

## 5. Data shapes (what responses contain)

```jsonc
// GPS (wire). Storage differs by collection:
//  - scan_events: `gps` = GeoJSON { type: "Point", coordinates: [lng, lat] } only (2dsphere-indexed),
//    accuracy in a sibling field `gpsAccuracyM`. Omit both when GPS is null.
//  - administrations: stored as the wire object { lat, lng, accuracyM } (no geo index).
{ "lat": 6.5244, "lng": 3.3792, "accuracyM": 12.0 }

// Place — what people see, plus coordinates. Any field may be null.
{ "city": "Kano", "country": "Nigeria", "lat": 12.0022, "lng": 8.592 }

// Box
{ "id": "box_a", "label": "Box A", "tagUid": "04a1b2c3d4e501",
  "status": "in_transit",                       // ordered | in_transit | received
  "vialCounts": { "ordered": 0, "inTransit": 6, "received": 0, "administered": 0 },   // computed from vials
  "origin": Place, "destination": Place, "lastLocation": Place, "lastLocationAt": "…",
  "orderedAt": "…", "shippedAt": "…", "shippedByUserId": "user_nurse",
  "receivedAt": null, "receivedByUserId": null }

// Vial
{ "id": "vial_a1", "tagUid": "04aa0000000101", "boxId": "box_a",
  "productCode": "hiv-treatment", "lotNumber": "LOT-DEMO-001", "expiresOn": "2027-06-30",
  "status": "in_transit",                       // ordered | in_transit | received | administered | void
  "administeredAt": null, "administeredByUserId": null, "administrationId": null }

// Patient (fictional only for now) — administrationCount / lastAdministeredAt are derived, not stored
{ "id": "pat_demo1", "firstName": "Ada", "lastName": "Okafor", "age": 34, "sex": "female",   // female | male | other
  "createdAt": "…", "createdByUserId": "user_nurse", "administrationCount": 0, "lastAdministeredAt": null }

// Administration
{ "id": "adm_…", "vialId": "vial_c1", "vialTagUid": "04aa0000000301", "patientId": "pat_demo1",
  "serviceCode": "hiv-treatment", "nurseUserId": "user_nurse", "administeredAt": "…", "gps": GPS|null }

// ScanEvent
{ "id": "<ObjectId hex>", "type": "box_shipped",
  // box_ordered | box_shipped | box_received | vial_administered | rejected_scan
  "tagUid": "04a1b2c3d4e505", "boxId": "box_e", "vialId": null, "userId": "user_nurse",
  "gps": GPS|null, "place": Place|null, "at": "…", "clientAt": "…", "clientEventId": "…", "reason": null }
```

**Vaccine catalog** (`serviceCode` / `productCode`). Hard-code it, matching the app's `VaccineCatalog`:

| code | name |
|---|---|
| `polio-vaccine` | Polio vaccine |
| `hiv-treatment` | HIV/AIDS treatment |
| `tb-treatment` | Tuberculosis treatment |
| `malaria-treatment` | Malaria treatment |

The name is needed for the `wrong_product` message.

---

## 6. Routes

Box scans (`ship`, `receive`) and `administer` share these rules:

- **Body:** `clientEventId` (UUID string, required), `clientAt` (ISO), `gps` (GPS or null). Box scans also send `place` (Place or null).
- **Idempotency:** if a **successful** event of **this route's type** (`box_shipped`, `box_received` or `vial_administered`) with `idempotencyKey === clientEventId` exists, return that result with `"replayed": true` and change nothing (§7). Rejections are not cached: a retried rejection is evaluated again.
- **Every successful write is one transaction** (`client.startSession()` + `session.withTransaction`): the state change(s) and the event insert commit together or not at all. This applies to ship and receive as well as administer.
- **Before any status rejection, check for a replay again** (§7): a concurrent retry of the same request may have committed since the first check.
- **State guards are atomic:** `findOneAndUpdate({ _id, status: <expected> }, …, { session })`. If it matches nothing, abort the transaction, then **check for a replay again** (the same `clientEventId` may have just committed in a concurrent retry) and return it if found. Only if there is no replay, re-read the doc and return the rejection for its current status (another request won the race).

### 6.1 `POST auth/login` (no auth)

Request `{ "email": "nurse@demo.test", "password": "demo1234" }`. Trim and lowercase the email.
→ `200 { "token": "…", "user": { "id", "name", "email", "role", "clinic" } }`. `clinic` is `{ "name", "city", "country" }` (city and country may be null), or null for a user without one; the app shows it in its header.
Bad email or password → `401 invalid_credentials` ("Email or password is incorrect.").

### 6.2 `GET shipments/inventory`

→ `200 { "boxes": [Box], "generatedAt": "…" }`. All boxes in every status, sorted `lastLocationAt` desc, with `vialCounts` computed from vials (one `$group` by `boxId, status`; `void` is not counted).

### 6.3 `POST shipments/ship`: box leaves inventory

Request
```json
{ "clientEventId": "6F1C9A2E-…", "clientAt": "2026-11-27T16:13:59.412Z", "boxUid": "04a1b2c3d4e505",
  "gps": { "lat": 6.5244, "lng": 3.3792, "accuracyM": 12 },
  "place": { "city": "Lagos", "country": "Nigeria", "lat": 6.5244, "lng": 3.3792 } }
```
→ `200 { "box": Box, "event": ScanEvent, "replayed": false }`

Checks, in order:
1. `boxUid` (after normalizing) and `clientEventId` non-empty, else `400 invalid_request`.
2. Replay (§7).
3. Find the box by `tagUid`. If no box matches but a vial does: `wrong_kind` ("That is a vial tag. Scan the box sticker."). Neither: `unknown_tag` ("Tag {uid} is not registered.").
4. Status `in_transit`: `already_shipped` ("{label} has already shipped."). Status `received`: `already_received` ("{label} was already received.").

Effect (status `ordered`), in one transaction:
- box → `in_transit`, `shippedAt` = now, `shippedByUserId` = user;
- **location:** `lastLocation` = `place`, or `{ lat, lng }` from `gps` if no place (unchanged if neither); `lastLocationAt` = now;
- every vial in the box with status `ordered` → `in_transit`;
- one `box_shipped` event carrying `gps` and `place`.

### 6.4 `POST shipments/receive`: box arrives

Same body and response as `ship`. Checks 1–3 as above. Then status `received`: `already_received`; status `ordered`: `box_not_in_transit` ("{label} has been ordered but has not shipped yet.").
Effect (status `in_transit`), in one transaction:
- box → `received`, `receivedAt`, `receivedByUserId`;
- location as in ship;
- every `in_transit` vial in the box → `received`;
- one `box_received` event.

### 6.5 `GET administration/summary`

→ `200 { "vialsAvailable": 6, "recent": [Administration], "generatedAt": "…" }`
`vialsAvailable` counts vials with status `received` and not expired. `recent` is the 20 newest administrations.

### 6.6 Patients

**`GET administration/patients`** → `200 { "patients": [Patient] }`, sorted by `lastName`, then `firstName` (case-insensitive). Add `administrationCount` and `lastAdministeredAt` from `administrations` (group by `patientId`).

**`POST administration/patients`**
Request `{ "clientRequestId": "UUID", "firstName": "Lina", "lastName": "Adams", "age": 29, "sex": "female" }`
→ `200 { "patient": Patient, "replayed": false }`
- **Validation** (`400 invalid_request`):
  - `clientRequestId` is required.
  - Trimmed names must be 1–50 characters ("First and last name are required (up to 50 characters).").
  - `age` must be an integer from 0 to 130 ("Age must be between 0 and 130.").
  - `sex` must be one of `female|male|other`.
- **Idempotency:** store `clientRequestId` on the patient, with a unique index. If a patient with that id already exists, return it with `"replayed": true`.

**`GET administration/patients/:id`** → `200 { "patient": Patient, "administrations": [Administration] }` (newest first), or `404 unknown_patient` ("No patient with id {id}.").

### 6.7 `POST administration/administer`

Request
```json
{ "clientEventId": "…", "clientAt": "…", "vialUid": "04aa0000000301",
  "patientId": "pat_demo1", "serviceCode": "hiv-treatment", "gps": null }
```
→ `200 { "vial": Vial, "administration": Administration, "event": ScanEvent, "replayed": false }`

Checks, **in this order** (the app's tests depend on it):
1. `vialUid`, `patientId` and `clientEventId` non-empty, else `400 invalid_request`.
2. `serviceCode` in the catalog, else `400 invalid_request` ("Unknown serviceCode {code}.").
3. Replay (§7).
4. Patient exists, else `404 unknown_patient`. **Not** logged as a scan.
5. Vial found by `tagUid`. If it's a box tag: `wrong_kind` ("That is a box tag. Scan the vial sticker."). Otherwise: `unknown_tag`.
6. Status checks:
   - `void`: `vial_void` ("This vial has been voided.").
   - `administered`: `already_administered` ("This vial has already been used. Scan a new vial.").
   - `ordered` or `in_transit`: `vial_not_received` ("Receive {box label} before administering its vials.").
7. `productCode !== serviceCode`: `wrong_product` ("This vial is {vial product name}, not {selected name}.").
8. Expired: `expired` ("This vial expired on {expiresOn}.").

Effect, **in one transaction** (`client.startSession()`, `withTransaction`; it spans `lifecycle` and `lifecycle_phi` on the same cluster):
- **In `lifecycle_phi`:** insert the administration (`adm_…`).
- **In `lifecycle`, the vial:** atomically guard `{ _id, status: 'received' }` and set status `administered`, plus `administeredAt`, `administeredByUserId` and `administrationId`.
- **In `lifecycle`, the log:** insert a `vial_administered` event.

If the guard matches nothing, abort the transaction, check for a replay again (§7), and if there is none, re-read the vial and return the rejection for its current status (usually `already_administered`).

The `vial_administered` event has `place: null` (the request carries no place) and `gps` only if the request sent one. It must not carry `patientId` or any patient field: `scan_events` is in the map-facing database.

### 6.8 `GET events?limit=50`

→ `200 { "events": [ScanEvent] }`. `limit` defaults to 50 and is clamped to 1–200. Sort `{ at: -1, _id: -1 }`, so events with the same `at` come back newest first (ObjectId order).

### 6.9 `GET map` (public, no auth): for the G70 overlay later

Reads **only** the `lifecycle` database. **No patient fields, patient ids, administration ids, user ids, or tag UIDs.**

```jsonc
{ "generatedAt": "…", "meta": { "demo": true },
  "boxes": [ { "id": "box_a", "label": "Box A", "status": "in_transit", "vialCounts": { … },
               "origin": Place, "destination": Place, "lastLocation": Place, "lastLocationAt": "…" } ],
  "events": [ { "type": "box_received", "at": "…", "boxId": "box_e",
                "place": { "city": "Kano", "country": "Nigeria", "lat": 12.0, "lng": 8.59 },
                "gps": { "lat": 12.0, "lng": 8.59 }, "reason": null } ] }
```

- **Events:** `type`, `at`, `boxId`, `place`, `gps` (`lat`/`lng` only, no accuracy), `reason`. `place` is null for `vial_administered` events (§6.7) and for rejected vial scans; `gps` is null when the device sent none.

- **Precision:** round every `lat`/`lng` in this response to 2 decimals (~1 km).
- **Events:** at most the 200 newest.
- **Demo flag:** `meta.demo` is true while the data is seed/demo data.

---

## 7. Idempotency (replays)

- **Events:** successful events store `idempotencyKey: clientEventId`. Replays are per operation, as in the mock (separate `shipReplies` / `receiveReplies` / `administerReplies`), so the key is unique **per event type**. Unique partial index:
  `{ idempotencyKey: 1, type: 1 }, { unique: true, partialFilterExpression: { idempotencyKey: { $exists: true } } }`.
  Rejected events have no `idempotencyKey`.
- **Replay check:** look up `{ idempotencyKey: clientEventId, type: <this route's event type> }`. If found, rebuild the response from current documents and return it with `"replayed": true`:
  - ship/receive: the box (with counts) and the event;
  - administer: the vial, the administration via `vial.administrationId`, and the event.
- **When to check:** before any validation of state (the step listed in §6.3, §6.4, §6.7), and **again before returning any status rejection** (§6.3 step 4, §6.4, §6.7 steps 6–8) and **whenever a write loses** (guard matched nothing, or E11000 on the event insert). The original can commit between the first check and the status read, so without the re-check a retry racing its own original is refused with `already_shipped` / `already_administered` and logged as a false `rejected_scan`. (This is safe because the original commits its state change and its event together: if the status read sees the change, the event is visible too.)
- **Race:** if inserting the event throws a duplicate-key error (E11000), another request with the same key won. Abort the transaction (rolling back the box/vial change) and return the replay.
- **Patients:** use `clientRequestId` the same way (§6.6). Like the mock, check for the replay **before** validating the body. On E11000 from the insert, return the existing patient with `"replayed": true`.

---

## 8. Collections and indexes

**`lifecycle`**

| Collection | Indexes |
|---|---|
| `users` | `{ email: 1 }` unique |
| `boxes` | `{ tagUid: 1 }` unique, `{ lastLocationAt: -1 }` |
| `vials` | `{ tagUid: 1 }` unique, `{ boxId: 1, status: 1 }` |
| `scan_events` | `{ at: -1, _id: -1 }`, `{ boxId: 1, at: -1 }`, `{ vialId: 1, at: -1 }`, `{ gps: "2dsphere" }` (GeoJSON Point only; accuracy in `gpsAccuracyM`; omit both when null), idempotency index `{ idempotencyKey: 1, type: 1 }` (§7). **Append-only: no update or delete routes.** |

**`lifecycle_phi`**

| Collection | Indexes |
|---|---|
| `patients` | `{ lastName: 1, firstName: 1 }`, `{ clientRequestId: 1 }` unique sparse |
| `administrations` | `{ patientId: 1, administeredAt: -1 }`, `{ administeredAt: -1 }` |

Multi-tenancy: add `orgId: "org_demo"` to every document now (single org), so a second customer needs no migration. Responses don't include it.

---

## 9. Seed (`scripts/seed-lifechain.js`)

Must be idempotent: upsert by `_id`, and create the indexes. Add a `--reset` flag that drops both databases first (demo only). Times are relative to when the seed runs. Mark every seeded doc `meta: { demo: true }`.

- **User:** `user_nurse`, "Demo Nurse", `nurse@demo.test`, password `demo1234`, role `nurse`.
- **Places** (real cities, demo data):

  | Place | lat | lng |
  |---|---|---|
  | Lagos, Nigeria | 6.5244 | 3.3792 |
  | Accra, Ghana | 5.6037 | -0.1870 |
  | Abuja, Nigeria | 9.0765 | 7.3986 |
  | Kaduna, Nigeria | 10.5105 | 7.4165 |
  | Kano, Nigeria | 12.0022 | 8.5920 |

- **Boxes:** all have `destination` Kano and `orderedAt` = now − 72 h. Boxes that have shipped have `shippedAt` = now − 24 h. Received boxes have `receivedAt` = `lastLocationAt` and `receivedByUserId` = `user_nurse`.

  | id | label | tagUid | status | origin | lastLocation | lastLocationAt |
  |---|---|---|---|---|---|---|
  | box_a | Box A | 04a1b2c3d4e501 | in_transit | Lagos | Abuja | now − 3 h |
  | box_b | Box B | 04a1b2c3d4e502 | in_transit | Lagos | Kaduna | now − 1 h |
  | box_c | Box C | 04a1b2c3d4e503 | received | Lagos | Kano | now − 2 h |
  | box_d | Box D (polio) | 04a1b2c3d4e504 | received | Accra | Kano | now − 5 h |
  | box_e | Box E | 04a1b2c3d4e505 | ordered | Lagos | Lagos | now − 48 h |

- **Vials:**
  - **Numbering:** box group g = 1–5 (A–E). Vial n of a group gets id `vial_<letter><n>` and tagUid `04aa00000` + g as 3 digits + n as 2 digits. Box A's vial 1 is `vial_a1`, tag `04aa0000000101`.
  - **Lot and expiry:** lot is `LOT-DEMO-00<g>`. Expiry is `2027-06-30`, **except** `04aa0000000204`, which is `2026-01-31` (expired).
  - **Product and status:** product is `hiv-treatment`, except box D, which is `polio-vaccine`. Each vial's status matches its box.

  | Box | Vials | Tags |
  |---|---|---|
  | A | 6 | `…0101`–`…0106` |
  | B | 4 | `…0201`–`…0204` |
  | C | 3 | `…0301`–`…0303` |
  | D | 3 | `…0401`–`…0403` |
  | E | 5 | `…0501`–`…0505` |

- **Patients** (in `lifecycle_phi`): `pat_demo1` Ada Okafor 34 female, `pat_demo2` Tomas Reyes 61 male, `pat_demo3` Mei Chen 8 female. Each has `createdAt` = now − 24 h and `createdByUserId` = `user_nurse`.
- **No events, no administrations.**

---

## 10. Acceptance checks

Run against `vercel dev` or a preview deployment. `T` is the token from login. Use a fresh `clientEventId` for each call unless a step says to reuse one.

1. **Login:**
   - Wrong password → 401 `invalid_credentials`.
   - Right password → token.
   - Any route without a token → 401 `unauthorized`.
2. **Inventory:** 5 boxes, with box E `ordered` (5 vials) and box A `in_transit` with `lastLocation` Abuja.
3. **Receive box E** → 409 `box_not_in_transit`; `events` shows a `rejected_scan` with that reason.
4. **Ship box E** with place Lagos:
   - Result: `in_transit`, `vialCounts.inTransit` 5, a `box_shipped` event.
   - Same `clientEventId` again → same event, `replayed: true`, still only one `box_shipped`.
   - New `clientEventId` → 409 `already_shipped`.
5. **Receive box E** with place Kano → `received`, `lastLocation` Kano.
6. **Ship with a vial tag** → `wrong_kind`. **Unknown tag** → `unknown_tag`.
7. **Summary:** seed gives `vialsAvailable` 6 (C + D). After step 5: 11.
8. **Create patient:**
   - Lina Adams 29 female → appears first in the list (sorted by last name).
   - Same `clientRequestId` again → `replayed: true`, no duplicate.
   - Age 131 → 400.
9. **Administer:**

   | Request | Expected |
   |---|---|
   | `…0301`, `pat_demo1`, HIV/AIDS treatment | ok; patient detail shows 1 administration |
   | `…0301` again | `already_administered` |
   | `…0401` with HIV/AIDS treatment | `wrong_product` |
   | `…0401` with polio | ok |
   | `…0201` before box B is received | `vial_not_received` |
   | (receive box B, then summary) | `vialsAvailable` rises by 3, not 4: the expired vial is excluded |
   | `…0204` after box B is received | `expired` |
   | patient `pat_missing` | 404 `unknown_patient`, **no** event logged |
   | serviceCode `made-up` | 400 |
   | a box tag | `wrong_kind` |

10. **Events:** newest first. For box E, reading down: `box_received`, the `already_shipped` rejection from step 4, `box_shipped`, then the `box_not_in_transit` rejection from step 3 (it happened before the box shipped).
11. **Map:** no auth needed; no `patientId`, `userId`, `tagUid` or names anywhere in the JSON; coordinates rounded to 2 decimals.
12. **From the app:** Settings → Server → Live, URL `https://<g70-host>/api/lifechain`. Sign in, then run the demo:
    - ship Box E;
    - receive it;
    - add a patient;
    - administer an HIV/AIDS treatment vial;
    - scan the same vial again (refused).

## 11. Out of scope here

- **Map:** the overlay UI (`LifeChainLayerML.jsx`, `LifeChainPanel.jsx`, HUD toggle).
- **Admin:** user management and roles beyond `nurse`.
- **Orders and tags:** creating orders and provisioning tags (the seed does this).
- **Pack step:** linking vials to boxes by scanning.
- **Patient changes:** editing or deleting patients.

**Compliance:** patients are fictional only. Real patient data needs signed BAAs with Vercel and MongoDB Atlas, on plans that support them, before anyone enters a real person.
