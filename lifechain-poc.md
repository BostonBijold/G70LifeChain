> **Keep this file updated after any code change in this area — do not let it drift from actual implementation.**

# LifeChain — iOS App for G70 (MVP design doc)

**Status: iOS app IN PROGRESS (mock server only). G70 API routes and map overlay: NOT BUILT.**

This repository (`G70LifeChain`) holds a **native SwiftUI iPhone app** (`LifeChain`) that scans NFC tags on boxes and vials. It is a companion to G70, not part of Ch'rps.

- The app talks **only HTTPS JSON** to API routes that will live in the **G70 Vercel project** (`~/repos/g70`, one function `api/lifechain.js` behind a `vercel.json` rewrite). **Implementation spec for the G70 team: [`docs/g70-api-handoff.md`](docs/g70-api-handoff.md).** Data model and map integration: [`docs/g70-data-model.md`](docs/g70-data-model.md)..
- Those routes read and write MongoDB. The G70 map reads the same collections.
- The app **never connects to MongoDB directly**. There is no supported MongoDB driver for iOS (the Swift driver is server-only, and Atlas Device Sync and the Data API were retired in September 2025). A direct connection would also ship database credentials inside the app.
- Until the G70 routes exist, the app runs against a **built-in mock server** (`MockLifeChainAPI.swift`). It implements the same contract and the same state rules described below. The G70 routes are to be written from this doc, and the mock is the reference implementation.

Anything not verified in code is marked **ASSUMPTION**. Undecided product questions are in "Open questions" at the bottom.

## Why

Prove one closed loop end to end: a box of vials arrives and is scanned in (received), and each vial is scanned when it is administered. Every scan is an append-only event with a time, a user and a GPS point. The G70 map shows boxes and used vials.

**MVP rule: fictional patients only.** The intake form collects first name, last name, age and sex as an example. Until the compliance items below are resolved, only made-up people go in, and the form says so. No photos, dates of birth or ID numbers.

## Decisions (settled)

1. **Native SwiftUI app**, iPhone only (Core NFC does not exist on iPad), iOS 17+, Swift 6. Project generated with XcodeGen from `project.yml`.
2. **Bundle ID** `com.bostonbijold.g70lifecycle`, display name "LifeChain", Apple team `X3DPK5Y29G` (same team as Ch'rps, separate App ID). Capability: NFC Tag Reading (`com.apple.developer.nfc.readersession.formats = TAG`). Location when in use.
3. **API lives in G70's Vercel project**, as a **single** serverless function `api/lifechain.js`, with the rewrite `/api/lifechain/:path*` → `/api/lifechain?path=:path*` (G70 is a Vite project, so a catch-all file route is not relied on). It adds one function to G70's existing 11 (Vercel Hobby has historically capped deployments at 12; check the plan).
4. **No location matching** in the MVP. Any signed-in nurse can receive any in-transit box and administer any received vial.
5. **No App Store review** for now. Distribution is direct install from Xcode or TestFlight internal testing.
6. **App first.** The G70 routes come later, built against the contract below.
7. **Two separate features: Shipments and Administration.** Each has its own tab, its own folder and state object in the app, its own API protocol, its own route group (`shipments/*`, `administration/*`) and its own tests. Administration does not read shipment inventory: it has its own summary route. They share only login, the scan event log and the tag/GPS plumbing, so they can later become separate apps or roles without a redesign.

## MVP scope

| In | Deferred |
|---|---|
| NFC scan returns the tag UID (ISO 14443 + ISO 15693) | Pack and ship screens (seed data creates in-transit boxes) |
| Login (seeded accounts, bearer token) | Patient DOB, photo, contact details, ID numbers; editing or deleting patients |
| **Shipments:** boxes grouped by status (**Ordered → In transit → Received**), each with its location (city, country), when it was last seen, its route and vial counts | Dose selection (number or volume) |
| **Shipments:** **Ship box** scan when the box leaves inventory (ordered → in transit) and **Receive box** scan when it arrives (in transit → received); each sets the box's location from the phone's GPS, reverse-geocoded to city and country | Roles beyond `nurse`, user management, tag provisioning UI |
| **Administration:** patient list with search, new-patient intake (first, last, age, sex), select a vaccine, scan the vial to administer; per-patient history; reject a reused vial or a vial of a different vaccine | Location matching, destinations, transit arcs |
| GPS + time on every scan, append-only event log | Offline queueing (online only; a failed request can be retried with the same id) |
| Activity list of recent scans, including rejections | Multi-dose vials, recalls, wastage, cold chain, Android |
| Simulator support: manual tag entry instead of NFC | App Store submission |

## App structure (this repo)

```
project.yml                  XcodeGen spec (run `xcodegen generate` after editing)
LifeChain/
  App/                 LifeChainApp (tabs), AppModel (settings, session, activity log, shared scan plumbing), Keychain
  Core/Models/         Models.swift (wire types), APIContract.swift (requests/responses, error codes), JSONCoding
  Core/API/            LifeChainAPI.swift (AuthAPI, ShipmentsAPI, AdministrationAPI, ActivityAPI), HTTPLifeChainAPI (live)
                       MockLifeChainAPI (shared core) + MockLifeChainAPI+Shipments + MockLifeChainAPI+Administration
  Core/Services/       NFCScanner (Core NFC), TagReader (NFC or manual entry), LocationProvider
  Features/Auth/       LoginView
  Features/Shipments/  ShipmentsStore, ShipmentsView (tab), BoxScanView (Ship box and Receive box)
  Features/Administration/  AdministrationStore, AdministrationView (tab: patient list), NewPatientView (intake),
                            PatientAdministerView (select vaccine, verify, scan, history),
                            Verification/ (DualCaptureView, SingleCaptureView, photo thumbnails)
  Core/Camera/         DualCamera, SingleCamera, CameraSupport (capture, simulated-camera detection)
  Core/Photos/         LocalPhotoStore (on-phone photo storage), PhotoProcessing (resize, face check, placeholders)
  Features/Activity/   ActivityView (shared scan log)
  Features/Settings/   SettingsView, mock tools
  Shared/              ScanResultCard, ScanButton, ManualTagEntryView, MockBadge, SettingsButton + SettingsSheet
LifeChainTests/        ShipmentsRulesTests, AdministrationRulesTests, SharedRulesTests (auth, event log, mock tools), ContractTests,
                       LocalPhotoStoreTests, PhotoProcessingTests, LiveAPITests (opt-in)
LifeChainUITests/      AdministerFlowUITests (new patient with photo, verify with simulated dual camera, scan, reused verification and vial refused),
                       ShipmentsFlowUITests (statuses with locations; receiving an ordered box refused; ship Box E,
                       second ship refused; receive Box E)
```

Tabs: **Shipments**, **Administer**, **Activity**. Settings opens as a sheet from the gear button in the top-right corner of every screen (including login).

**Shipments screen:** "Ship box" and "Receive box" at the top, then three sections, Ordered, In transit and Received. Each box shows "At supplier: Lagos, Nigeria" (ordered), "Last seen: Abuja, Nigeria" (in transit) or "Received in Kano, Nigeria" (received), with how long ago, plus its route (origin → destination).

**Administer flow:** patient list (search, "New patient") → patient screen → select vaccine → "Verify nurse and patient" (dual photo) → "Scan vial to administer" → result → "Administer another" or "Done". Saving a new patient opens that patient straight away.

- **Server mode** (Settings): `Mock` (default) or `Live` with a base URL, e.g. `https://<g70-host>/api/lifechain`.
- **Manual tag entry** is used automatically when NFC is unavailable (simulator) and can be forced in Settings. In mock mode it lists demo tags of the kind being scanned (boxes or vials), usable ones first.
- **Mock tools** (Settings, mock mode only): reset demo data, list demo tag UIDs, and "Create demo box from real tags" (scan a box sticker, then vial stickers) so real hardware can be tested before the G70 routes exist.
- The NFC reader is ported from Ch'rps `ios/App/App/NfcScanPlugin.swift` (same polling options, same lowercase-hex UID normalization), without Capacitor.

## API contract (`/api/lifechain/*`)

All bodies are JSON. Dates are ISO 8601 UTC strings; the server should send JavaScript `toISOString()` format (`2026-11-27T16:14:00.000Z`). The app accepts with or without fractional seconds. `expiresOn` is a date-only string `YYYY-MM-DD`.

Authentication: every route except `auth/login` and `map` requires `Authorization: Bearer <token>`. Missing or bad token → `401 { "error": { "code": "unauthorized", ... } }`.

### Errors

Every non-2xx response has this body:
```json
{ "error": { "code": "already_administered", "message": "This vial has already been used. Scan a new vial." } }
```
`message` is shown to the nurse as is, so it should be plain language without raw timestamps or ids.

| Code | HTTP | When |
|---|---|---|
| `invalid_request` | 400 | Missing or malformed field |
| `invalid_credentials` | 401 | Login failed |
| `unauthorized` | 401 | Missing/invalid token |
| `unknown_tag` | 404 | UID is not a known box or vial |
| `wrong_kind` | 409 | A vial UID sent to `receive`, or a box UID sent to `administer` |
| `already_received` | 409 | Box is already `received` |
| `already_shipped` | 409 | `ship` on a box that is already `in_transit` |
| `box_not_in_transit` | 409 | `receive` on a box that is still `ordered` (has not shipped) |
| `vial_not_received` | 409 | Vial's box has not been received yet |
| `already_administered` | 409 | Vial is already `administered` |
| `vial_void` | 409 | Vial is `void` |
| `expired` | 409 | `expiresOn` is before today (UTC) |
| `wrong_product` | 409 | The scanned vial's `productCode` is not the selected vaccine (`serviceCode`) |
| `unknown_patient` | 404 | `patientId` does not exist (not logged as a scan) |
| `unknown_box` | 404 | `boxId` sent to `shipments/tags/*` does not exist (not logged as a scan) |
| `tag_in_use` | 409 | `shipments/tags/*`: the sticker is already another box's tag or a dose (not logged as a scan) |

Every rejection of a scan (`unknown_tag` through `wrong_product`) also writes a `rejected_scan` event with `reason` = the code. Validation (`400`), auth (`401`), `unknown_patient`, `unknown_box` and `tag_in_use` errors do not.

### Shared shapes

```jsonc
// GPS point (wire format; stored in Mongo as GeoJSON Point [lng, lat])
{ "lat": 6.5244, "lng": 3.3792, "accuracyM": 12.0 }   // or null if unavailable

// Place: what people see ("Kano, Nigeria") plus coordinates for the map. Any field may be null.
{ "city": "Kano", "country": "Nigeria", "lat": 12.0022, "lng": 8.5920 }

// Box
{ "id": "box_a", "label": "Box A", "tagUid": "04a1b2c3d4e501",
  "status": "in_transit",                  // ordered | in_transit | received
  "vialCounts": { "ordered": 0, "inTransit": 6, "received": 0, "administered": 0 },
  "origin": Place,                         // supplier the order ships from
  "destination": Place,                    // where it is going (may be null)
  "lastLocation": Place,                   // where it is now: supplier while ordered, then the last scan
  "lastLocationAt": "2026-11-27T13:00:00.000Z",
  "orderedAt": "2026-11-24T09:00:00.000Z", "shippedAt": "2026-11-26T09:00:00.000Z", "shippedByUserId": "user_nurse",
  "receivedAt": null, "receivedByUserId": null }

// Vial
{ "id": "vial_a1", "tagUid": "04aa0000000101", "boxId": "box_a",
  "productCode": "hiv-treatment", "lotNumber": "LOT-DEMO-001", "expiresOn": "2027-06-30",
  "status": "received",                    // ordered | in_transit | received | administered | void (follows its box until administered)
  "administeredAt": null, "administeredByUserId": null, "administrationId": null }

// ScanEvent
{ "id": "evt_...", "type": "vial_administered",
  // box_ordered | box_shipped | box_received | vial_administered | rejected_scan
  "tagUid": "04aa0000000101", "boxId": "box_a", "vialId": "vial_a1", "userId": "user_nurse",
  "gps": { "lat": 6.5244, "lng": 3.3792, "accuracyM": 12.0 },
  "place": { "city": "Kano", "country": "Nigeria", "lat": 12.0022, "lng": 8.5920 },   // or null
  "at": "2026-11-27T16:14:00.000Z", "clientAt": "2026-11-27T16:13:59.412Z",
  "clientEventId": "6F1C...", "reason": null }
```

### Auth

#### `POST /api/lifechain/auth/login`
Request `{ "email": "nurse@demo.test", "password": "demo1234" }`
→ `200 { "token": "...", "user": { "id": "user_nurse", "name": "Demo Nurse", "email": "nurse@demo.test", "role": "nurse" } }`
Token format is the server's choice (**ASSUMPTION:** a signed JWT with `userId` and a 7-day expiry). The app stores it in the Keychain.

### Shipments

#### `GET /api/lifechain/shipments/inventory`
→ `200 { "boxes": [Box], "generatedAt": "..." }`
All boxes (ordered, in transit, received), most recently seen first. The app groups them by status.

#### `POST /api/lifechain/shipments/ship` and `POST /api/lifechain/shipments/receive`
Both take the same body (`BoxScanRequest`) and return the same response.

Request
```json
{ "clientEventId": "6F1C9A2E-...", "clientAt": "2026-11-27T16:13:59.412Z",
  "boxUid": "04a1b2c3d4e501", "gps": { "lat": 6.5244, "lng": 3.3792, "accuracyM": 12.0 },
  "place": { "city": "Kano", "country": "Nigeria", "lat": 12.0022, "lng": 8.5920 } }
```
`place` is optional: the phone reverse-geocodes `gps` with Apple's geocoder (3-second limit) and omits it if offline or unresolved. The server does not geocode.
→ `200 { "box": Box, "event": ScanEvent, "replayed": false }`
**Ship** (scanned when the box is taken out of inventory at the supplier): box `ordered` → `in_transit` (`shippedAt`, `shippedByUserId`); location set as below; every `ordered` vial in it → `in_transit`; one `box_shipped` event carrying `place`. An `in_transit` box is refused with `already_shipped`, a `received` one with `already_received`. MVP: any signed-in user can ship (no dispatcher role yet).

**Receive**: box `in_transit` → `received` (`receivedAt`, `receivedByUserId`); `lastLocation` = `place`, or a coordinates-only Place from `gps` if no place was sent (unchanged if neither); `lastLocationAt` = now; every `in_transit` vial in it → `received`; one `box_received` event carrying `place`. An `ordered` box is refused with `box_not_in_transit` ("has not shipped yet").

#### `POST /api/lifechain/shipments/tags/box` and `POST /api/lifechain/shipments/tags/vial`
Register an NFC sticker for an existing shipment (app: Settings → Tags; works on mock and live). Not scans: no event is written and the box does not move. A `tagUid` must be unique across boxes and vials.

Request (both): `{ "boxId": "box_a", "tagUid": "04:A1:B2:C3:D4:E5:99" }` (normalized like scan UIDs).

**Box tag** → `200 { "box": Box, "replayed": false }`. The sticker replaces the box's `tagUid` (any status); the old sticker stops resolving. Sets `tagAssignedAt`, `tagAssignedByUserId` in MongoDB. Same tag as now → `replayed: true`, nothing changes.

**Dose tag** → `200 { "box": Box, "vial": Vial, "replayed": false }`. Adds one vial to the box with this tag, copying `productCode`, `lotNumber` and `expiresOn` from the box's first vial (by id), with the box's current status (`ordered`, `in_transit` or `received`), so it follows the box through ship and receive. A box with no vials is refused with `invalid_request`. A tag that is already a dose in this box → `replayed: true`. The insert runs in a transaction that also writes the box, so a concurrent ship/receive cannot leave the new dose in the old status.

### Administration

Vaccine catalog (app config `VaccineCatalog`; the server validates `serviceCode` against the same list):

| `serviceCode` | Name |
|---|---|
| `polio-vaccine` | Polio vaccine |
| `hiv-treatment` | HIV/AIDS treatment |
| `tb-treatment` | Tuberculosis treatment |
| `malaria-treatment` | Malaria treatment |

```jsonc
// Patient (fictional only in the MVP)
{ "id": "pat_demo1", "firstName": "Ada", "lastName": "Okafor", "age": 34,
  "sex": "female",                          // female | male | other
  "createdAt": "...", "createdByUserId": "user_nurse",
  "administrationCount": 0, "lastAdministeredAt": null }   // derived by the server for the list
```

#### `GET /api/lifechain/administration/patients`
→ `200 { "patients": [Patient] }`, sorted by last name then first name. (MVP: all patients; search is done in the app.)

#### `POST /api/lifechain/administration/patients`
Request `{ "clientRequestId": "UUID", "firstName": "Lina", "lastName": "Adams", "age": 29, "sex": "female" }`
→ `200 { "patient": Patient, "replayed": false }`
Names are trimmed, 1 to 50 characters; age 0 to 130; sex one of the three values. Otherwise `400 invalid_request`. A retry with the same `clientRequestId` returns the same patient with `"replayed": true`.

#### `GET /api/lifechain/administration/patients/:id`
→ `200 { "patient": Patient, "administrations": [Administration] }` (newest first), or `404 unknown_patient`.

#### `GET /api/lifechain/administration/summary`
→ `200 { "vialsAvailable": 3, "recent": [Administration], "generatedAt": "..." }`
`vialsAvailable` counts vials with status `received` that are not expired. `recent` is newest first, at most 20.

#### `POST /api/lifechain/administration/administer`
Request
```json
{ "clientEventId": "...", "clientAt": "...", "vialUid": "04aa0000000101",
  "patientId": "pat_demo1", "serviceCode": "hiv-treatment", "gps": { ... } }
```
`serviceCode` is the vaccine the nurse selected.
→ `200 { "vial": Vial, "administration": Administration, "event": ScanEvent, "replayed": false }`
```jsonc
// Administration
{ "id": "adm_...", "vialId": "vial_a1", "vialTagUid": "04aa0000000101",
  "patientId": "pat_demo1", "serviceCode": "hiv-treatment", "nurseUserId": "user_nurse",
  "administeredAt": "...", "gps": { ... } }
```
Checks, in order: `serviceCode` in the catalog (else 400) → patient exists (else `unknown_patient`, not logged) → tag known → is a vial → not `void` → not `administered` → status `received` → `productCode` = `serviceCode` (else `wrong_product`) → not expired. Effect: vial → `administered`, one `administrations` row, one `vial_administered` event.

### Shared

#### `GET /api/lifechain/stock`
→ `200 { "products": [{ "productCode", "name", "onHand", "administered", "expired", "lots": [{ "lotNumber", "expiresOn", "onHand" }] }], "generatedAt" }`
Medication delivered to the clinic, by product, for the Inventory tab ("HIV/AIDS treatment · 3,200 doses"). Counts vials from received boxes only (`received` or `administered`); ordered and in-transit stock is not included, void vials are not counted. `onHand` = received and not expired; `expired` = received and past `expiresOn`; `lots` lists lots with doses on hand, soonest expiry first. Products sorted by name.

#### `GET /api/lifechain/events?limit=50`
→ `200 { "events": [ScanEvent] }`, newest first, max 200. Ties on `at` are broken by insertion order, newest first (sort `{ at: -1, _id: -1 }`), so events written in the same millisecond keep their order.

#### Idempotency
`clientEventId` is a UUID the app creates once per user action and reuses on retry. If a **successful** event with that id already exists, the server returns the result for that event (rebuilt from current documents on the server; the mock keeps a snapshot) with `"replayed": true` and changes nothing. Rejections are not cached: retrying a rejected request re-evaluates it. Server implementation: successful events carry `idempotencyKey = clientEventId` with a unique partial index `{ idempotencyKey: 1 }, { unique: true, partialFilterExpression: { idempotencyKey: { $exists: true } } }`.

#### `GET /api/lifechain/map` (for the G70 map; public, no auth)
**No patient fields, no user ids.**
```jsonc
{ "generatedAt": "...", "meta": { "demo": true },
  "boxes": [ { "id": "box_a", "label": "Box A", "status": "received", "vialCounts": { ... },
               "origin": Place, "destination": Place, "lastLocation": Place, "lastLocationAt": "..." } ],
  "events": [ { "type": "vial_administered", "at": "...", "boxId": "box_a", "gps": { "lat": 6.52, "lng": 3.38 }, "reason": null } ] }
```
GPS in this public feed is rounded to 2 decimal places (about 1 km) by default (see Open question 4). The app does not call this route.

## MongoDB layout (for the G70 routes)

Databases `lifecycle` (map-facing) and `lifecycle_phi` (patients) on the G70 Atlas cluster (**ASSUMPTION**, separate from G70's `africa` and `test` databases). G70's existing helper `api/_lib/mongodb.js` caches one client; the vial routes use `client.db(process.env.LIFECYCLE_DB || 'lifecycle')`. All documents carry `orgId` (one seeded org).

| Collection | Notes / indexes |
|---|---|
| `users` | `{ email (unique), passwordHash (bcrypt), name, role: 'nurse' }` |
| `boxes` | as Box above; unique `tagUid` |
| `vials` | as Vial above; unique `tagUid`, `{ boxId: 1 }` |
| `patients` | **in `lifecycle_phi`**; as Patient above (stats are derived, not stored); `{ orgId, lastName, firstName }` |
| `administrations` | **in `lifecycle_phi`**; as Administration above; `{ patientId, administeredAt }` |
| `scan_events` | append-only, no update or delete routes; `{ orgId, at }`, `{ boxId, at }`, `{ vialId, at }`, `{ gps: '2dsphere' }`, idempotency index above |

**Patient data stays out of the map database.** `patients` and `administrations` live in `lifecycle_phi`, which only the app's routes read (env `LIFECYCLE_PHI_DB`). `scan_events` and `vials` refer to an administration by id only, never a patient name, and the public `map` route reads only `lifecycle`.

State guards are conditional atomic updates (`findOneAndUpdate({ _id, status: 'in_transit' }, ...)`). If nothing matches, re-read to pick the right rejection code, write a `rejected_scan` event, and return 409. `administer` writes the vial update, the administration and the event in one transaction (Atlas replica sets support this).

## G70 side (later, in order)

1. `api/lifechain.js` + rewrite: the routes above. Full spec, conventions, auth (node:crypto, no new dependencies), seed and acceptance checks: [`docs/g70-api-handoff.md`](docs/g70-api-handoff.md). Needs env vars `MONGODB_URI` (exists), `LIFECYCLE_DB`, `LIFECYCLE_PHI_DB`, `LIFECYCLE_JWT_SECRET`. POST routes must check the bearer token; G70's current login is client-side only and protects nothing. `vercel.json` currently sends `Access-Control-Allow-Methods: GET, OPTIONS` for `/api/*`; that only matters to browsers, not the iOS app.
2. A seed script (`scripts/seed-lifechain.js`) that creates the same demo users, boxes, vials and fictional patients as `MockLifeChainAPI.seed()`, all labeled `meta.demo: true`.
3. Map overlay copying the "G70 Operations" pattern: `src/utils/lifeChain.js` (polls `/api/lifechain/map` every 30 s), `src/components/maplibre/LifeChainLayerML.jsx` (box markers by status, administered points), `src/components/LifeChainPanel.jsx` (Boxes / Vials / Events tabs, "DEMO DATA" badge), and a `showLifeChain` toggle in `HUD.jsx` / `MapLibreMap.jsx`. No invented routes or numbers: only real scan points.

## Demo data (mock and future seed)

- Login `nurse@demo.test` / `demo1234`.
Demo geography (real cities, demo data): supplier in **Lagos, Nigeria** (Box D from **Accra, Ghana**), destination clinic in **Kano, Nigeria**.

- **Box E** `04a1b2c3d4e505`, **ordered**, at supplier in Lagos, 5 vials `04aa0000000501`…`04aa0000000505`. Receiving it is refused (`box_not_in_transit`) until it is shipped.
- **Box A** `04a1b2c3d4e501`, in transit, last seen in Abuja, 6 vials `04aa0000000101`…`04aa0000000106`.
- **Box B** `04a1b2c3d4e502`, in transit, last seen in Kaduna, 4 vials `04aa0000000201`…`04aa0000000204`; vial `…0204` is expired (`2026-01-31`).
- **Box C** `04a1b2c3d4e503`, already received, 3 HIV/AIDS treatment vials `04aa0000000301`…`04aa0000000303`, ready to administer.
- **Box D (polio)** `04a1b2c3d4e504`, already received, 3 polio vials `04aa0000000401`…`04aa0000000403`.
- **Patients** (fictional): Ada Okafor 34 F (`pat_demo1`), Tomas Reyes 61 M (`pat_demo2`), Mei Chen 8 F (`pat_demo3`).

Demo script: ship Box E (moves to In transit), ship it again (rejected `already_shipped`), receive Box E (moves to Received). Add a new patient, select HIV/AIDS treatment, scan a Box C vial (administered), scan it again (rejected `already_administered`), scan a Box D polio vial with HIV/AIDS treatment selected (rejected `wrong_product`), then select Polio vaccine and scan it again (administered). Receive Box A, scan a Box B vial before receiving Box B (rejected `vial_not_received`), receive Box B, scan `…0204` (rejected `expired`).

## Photo verification at administration (BUILT: photos stored on the phone only)

**Goal:** record who gave the dose and to whom, at the moment it is given. One tap captures a photo of the **patient** (rear camera) and the **nurse** (front camera) together. Photos only for now; face matching (biometrics) and Face ID come later and elsewhere.

**Status: built in the app as a proof of concept with local storage.** Photos are stored on the phone, not on the server; the G70 API is unchanged. Tested in the simulator with a simulated camera (unit tests and the Administer UI test); the real cameras still need testing on a device.

**Flow (patient screen):**

```
Patient list ─► Patient screen
                 1. Select vaccine
                 2. Verify ──► dual camera: rear = patient (full screen), front = nurse (small corner)
                 │             ► review both photos with a face check (Vision: at least one face in each) · Retake / Use
                 3. Scan vial to administer   (disabled until verified)
                 4. Result
```

- **Taken last, right before the vial scan,** not at patient selection, so the photos, the patient and the vial form one record of one moment.
- **Valid for 5 minutes, for this patient only.** Leaving the screen or waiting longer asks again. A refused vial scan (wrong vaccine, used vial) does not need new photos; a successful administration uses the verification up.
- **Patient screen** shows a thumbnail strip ("Verified 10:42 · Retake"). Patient history shows both photos for each dose.
- **Reference photos for later matching:** an optional patient photo (rear camera) in the new-patient intake form, also tappable on the patient screen; the nurse's own photo from "Add your reference photo" on the Administer tab or Settings → Account → Reference photo.
- **Camera:** `AVCaptureMultiCamSession` (A12 or newer; the demo phones are iPhone 17 and iPhone 12), two preview layers, two photo outputs fired from one shutter tap (milliseconds apart, not frame-synced; lower resolution than a single-camera photo). Phones without multi-camera support fall back to two quick photos in sequence (rear, then front). The simulator has no camera: test on device. Needs `NSCameraUsageDescription`.

**Storage (built, proof of concept):** `LocalPhotoStore` keeps JPEGs (max 1600 px, about 200–400 KB) in Application Support/Photos with complete file protection (unreadable while the phone is locked), excluded from iCloud backup. An index links each verification to the administration that used it (`markUsed` after a successful `administer`) and holds the reference photos. Limits: photos exist only on the phone that took them; deleting the app deletes them; verification is enforced by the app, not the server. "Reset demo data" (mock) and `-uiTestReset` delete the photos too.

**Camera (built):** `DualCamera` (both cameras, multi-cam formats up to 1920 px wide), `SingleCamera` (reference photos, and the two-photos-in-sequence fallback when dual capture isn't supported or fails), and a simulated camera with labelled placeholder photos where there is no camera (simulator, UI tests; no face check). The face check runs on the captured photos, not on the live preview.

**API (G70, later; not built):** for server-side storage and enforcement.
1. `POST administration/verifications` with `patientId` and two JPEG photos (compressed to roughly 200 KB each, well under Vercel's 4.5 MB request limit) → `{ verificationId, takenAt }`.
2. `administer` adds `verificationId`. The server checks that it belongs to this nurse and this patient, is under 5 minutes old, and is unused; new rejection codes for a missing, expired or used verification.
3. Photos stored privately in `lifecycle_phi` (never public URLs, never in the `map` route), served only through authenticated routes.

**Decisions (2026-11-28):**
- This is a **demo**: HIPAA and biometric-consent requirements are out of scope for now.
- Patients who can't be photographed, and who appears in the rear shot for a child: **not handled for now.**
- Masks and face shields making the nurse's photo harder: **acceptable.**
- **Face ID / biometric matching: later, elsewhere.** Now: photos only (Vision is used only to check that a face is present, not to identify anyone).

## Hardware checks (before relying on real tags)

- **Read test on a real vial**: liquid, glass curvature and metal caps reduce range or block reads. Test the actual sticker placement on a full vial inside its box.
- **Temperature rating** of chip and adhesive against storage temperature (some vaccines are stored frozen).
- **Core NFC reads one tag at a time**, at a few centimetres. Each vial is scanned individually.
- A physical iPhone (7 or newer) is required; the simulator has no NFC.

## Compliance and security

- **HIPAA**: fictional patients only. The intake form (name, age, sex) plus a vaccine record is PHI once real people are entered. Real patient data needs signed BAAs with Vercel and MongoDB Atlas and the right plan tiers first. Go/no-go for anything beyond the demo.
- **UID tags are not authentication**: a UID is readable and cloneable. Fine for the MVP; production would use NTAG 424 DNA (signed reads).
- **Audit**: `scan_events` is append-only.
- **Secrets**: database credentials only in Vercel env vars. The app holds only its own bearer token, in the Keychain.
- The public `map` route must never return patient fields, patient ids or user ids, and never reads `lifecycle_phi`.

## Open questions

1. **Dose**: when service/dose selection returns, what are the allowed values, and who supplies them? (Not invented here.)
2. **Multi-dose vials**: single-dose assumed. Multi-dose needs a doses-remaining counter.
3. **Tag hardware**: which sticker (chip, size, temperature rating), and are samples available?
4. **Map privacy**: is 2-decimal rounding of administered points enough, or should they snap to a clinic site?
5. **Demo geography**: the seed uses real Nigerian and Ghanaian cities (Lagos, Accra, Abuja, Kaduna, Kano). Keep real places, or switch to clearly fictional ones?
6. **Vercel plan**: confirm the function limit before adding `api/lifechain.js` (it makes 12).
7. **Shipping and tracking**: the "Ship box" scan moves a box to In transit. Should shipping be limited to a dispatcher role at the supplier (separate login)? An in-transit box's location only changes on a scan; checkpoint scans along the way, or a carrier feed, would be needed for live tracking. Should orders be created in the app or imported from a supplier system?
8. **Intake fields**: are first name, last name, age and sex the right fields? Age or date of birth? Any ID (e.g. national ID, phone) for finding returning patients? Each added field raises the compliance stakes.
9. **Vaccine list**: the three entries are examples. Who supplies the real catalog, and should it come from the server instead of app config?
10. **City names**: Apple's reverse geocoder sometimes returns a district rather than the city (central Kano comes back as "Nasarawa"). Acceptable, or should the app show district + state ("Nasarawa, Kano") or snap to known clinic sites?
