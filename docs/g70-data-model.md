# LifeChain data model, and how the G70 map can use it

**For:** the G70 web app (`~/repos/g70`): updating its display to show LifeChain activity on the map.
**Covers:** every LifeChain service, the MongoDB collections behind them, what the public map feed exposes today, and how app actions show up on the map.
**Source of truth:** the G70 implementation (`api/_lib/lifechain/*`, as merged in PR #29) and the iPhone app (`G70LifeChain`). The API contract is in `G70LifeChain/lifechain-poc.md`; the API build spec is in `docs/g70-api-handoff.md`.

---

## 1. The big picture

```
 iPhone app (LifeChain)                       G70 (Vercel)                         MongoDB Atlas (cluster g70)
┌──────────────────────────┐   HTTPS + token  ┌───────────────────────────┐        ┌─────────────────────────────────┐
│ Shipments: ship, receive │ ───────────────► │ /api/lifechain/*          │ ─────► │ lifechain      (map-facing)     │
│ Administration: patients,│                  │  (one function, 11 routes)│        │   users, boxes, vials,          │
│   verify, administer     │ ◄─────────────── │                           │ ◄───── │   scan_events                   │
│ Activity log             │                  └───────────────────────────┘        │ lifecycle_phi  (patient data)   │
│                          │                  ┌───────────────────────────┐        │   patients, administrations     │
│ Photos: ON THE PHONE ONLY│                  │ G70 map (React, MapLibre) │ ─────► │ (map reads `lifecycle` only,    │
└──────────────────────────┘                  │  GET /api/lifechain/map   │  no    │  through the public map route)  │
                                              │  (public, no login)       │  auth  └─────────────────────────────────┘
                                              └───────────────────────────┘
```

- The app never talks to MongoDB; it calls the API. The G70 map should also go through the API (the public `map` route), not query MongoDB from the browser.
- **Patient data never reaches the map.** It lives in `lifecycle_phi`, which the `map` route does not read.
- **Verification photos are not in MongoDB at all** (proof of concept: stored on the phone that took them). The map cannot show them (§9).

---

## 2. Services and the data each one uses

| Service (app feature) | API routes | Reads / writes | On the public map? |
|---|---|---|---|
| **Auth** | `POST auth/login` | reads `users` | No |
| **Shipments**: inventory, ship a box, receive a box | `GET shipments/inventory`, `POST shipments/ship`, `POST shipments/receive` | `boxes`, `vials`, writes `scan_events` | **Yes**: boxes, their locations and vial counts, ship/receive events |
| **Administration**: patients, intake, administer a vial | `GET administration/summary`, `GET/POST administration/patients`, `GET administration/patients/:id`, `POST administration/administer` | `patients`, `administrations` (PHI), `vials`, writes `scan_events` | **Partly**: the `vial_administered` event (time, box, rounded GPS). Never the patient or the administration record |
| **Activity**: shared scan log | `GET events` (login required) | `scan_events` | The `map` route exposes a reduced copy (§5) |
| **Map feed** | `GET map` (public) | `boxes`, `vials` (counts), `scan_events` | This *is* the map's data source |
| **Photo verification** | none (photos stay on the phone) | none | No |

---

## 3. Collections and fields

All documents carry `orgId: "org_demo"` (single organization for now). Seeded documents carry `meta: { demo: true }`. Dates are BSON `Date` in MongoDB and ISO strings (`2026-11-27T16:14:00.000Z`) in API responses. In API responses, `_id` is returned as `id`.

**Visibility key:** 🌍 in the public `map` feed · 🔒 only through logged-in app routes · ⛔ never leaves the server.

### 3.1 `lifecycle.users`

| Field | Type | Notes | Visibility |
|---|---|---|---|
| `_id` | string | `user_nurse`, `user_<8 hex>` | 🔒 (as `userId` on events, in app routes only) |
| `email` | string | lowercase, unique | 🔒 |
| `name` | string | "Demo Nurse" | 🔒 |
| `role` | string | `nurse` (only role so far) | 🔒 |
| `clinic` | object \| absent | `{ name, city, country }`: where the user works, e.g. Yanawaki Primary Health Center, Kano, Nigeria. Returned by login; shown in the app's header | 🔒 |
| `passwordHash` | string | `scrypt$<salt>$<hash>` | ⛔ |

Users are added with `npm run lifechain:add-user` in G70.

### 3.2 `lifecycle.boxes`

| Field | Type | Notes | Visibility |
|---|---|---|---|
| `_id` | string | `box_a`…`box_e`, or `box_<8 hex>` | 🌍 |
| `label` | string | "Box A", "Box D (polio)" | 🌍 |
| `tagUid` | string | NFC sticker ID, lowercase hex, unique | 🔒 |
| `status` | enum | `ordered` → `in_transit` → `received` | 🌍 |
| `origin` | Place | supplier the order ships from | 🌍 (coordinates rounded) |
| `destination` | Place | where it's going (the clinic) | 🌍 (rounded) |
| `lastLocation` | Place | **where the box is now**: the supplier while ordered, then the place of the last ship/receive scan | 🌍 (rounded) |
| `lastLocationAt` | Date | when it was last seen there | 🌍 |
| `orderedAt` | Date | | 🔒 |
| `shippedAt`, `shippedByUserId` | Date, string | set by the Ship box scan | 🔒 |
| `receivedAt`, `receivedByUserId` | Date, string | set by the Receive box scan | 🔒 |
| `vialCounts` | object | **computed, not stored**: `{ ordered, inTransit, received, administered }` from `vials` | 🌍 |

**Place** (`origin`, `destination`, `lastLocation`, and `place` on events):
```json
{ "city": "Kano", "country": "Nigeria", "lat": 12.0022, "lng": 8.592 }
```
Any field can be null. City and country come from the phone's reverse geocoding at scan time, so they can be a district ("Nasarawa" for central Kano). If the phone had GPS but no place, the box gets `{ city: null, country: null, lat, lng }`.

### 3.3 `lifecycle.vials`

| Field | Type | Notes | Visibility |
|---|---|---|---|
| `_id` | string | `vial_a1`… | 🔒 |
| `tagUid` | string | NFC sticker ID, unique | 🔒 |
| `boxId` | string | → `boxes._id` (the link between a vial and its box) | 🔒 (used for counts) |
| `productCode` | enum | `polio-vaccine`, `hiv-treatment`, `tb-treatment`, `malaria-treatment` | 🔒 (not in the feed today; see §8) |
| `lotNumber` | string | `LOT-DEMO-001` | 🔒 |
| `expiresOn` | string | `YYYY-MM-DD`; expired = before today (UTC) | 🔒 |
| `status` | enum | `ordered`, `in_transit`, `received` (follow the box), `administered`, `void` | 🌍 as counts only |
| `administeredAt`, `administeredByUserId` | Date, string | | 🔒 |
| `administrationId` | string | → `lifecycle_phi.administrations._id` | ⛔ in the map |

### 3.4 `lifecycle.scan_events` (append-only; the map's timeline)

One document per scan, including refused scans. Never updated or deleted.

| Field | Type | Notes | Visibility |
|---|---|---|---|
| `_id` | ObjectId | creation-ordered; tie-break for sorting | 🔒 |
| `type` | enum | see §4 | 🌍 |
| `at` | Date | server time | 🌍 |
| `clientAt` | Date | phone time when scanned | 🔒 |
| `boxId` | string or null | the box scanned, or the vial's box | 🌍 |
| `vialId` | string or null | | 🔒 |
| `tagUid` | string | the sticker scanned (normalized) | 🔒 |
| `userId` | string | who scanned | 🔒 |
| `gps` | GeoJSON Point | `{ type: "Point", coordinates: [lng, lat] }`; absent if location was off. Indexed `2dsphere` | 🌍 rounded to 2 decimals (~1 km) |
| `gpsAccuracyM` | number | metres; absent if unknown | 🔒 |
| `place` | Place or null | **box scans only**; `vial_administered` and its refusals have `place: null` | 🌍 (rounded) |
| `reason` | string or null | for `rejected_scan`: the refusal code (§4) | 🌍 |
| `clientEventId`, `idempotencyKey` | string | retry safety (successful events only have `idempotencyKey`) | ⛔ |

### 3.5 `lifecycle_phi.patients` ⛔ (never on the map)

| Field | Type | Notes |
|---|---|---|
| `_id` | string | `pat_demo1`, `pat_<8 hex>` |
| `firstName`, `lastName` | string | 1–50 characters (fictional people only in this demo) |
| `age` | integer | 0–130 |
| `sex` | enum | `female`, `male`, `other` |
| `createdAt`, `createdByUserId` | Date, string | |
| `clientRequestId` | string | retry safety on create |

`administrationCount` and `lastAdministeredAt` are computed by the API from `administrations`, not stored.

### 3.6 `lifecycle_phi.administrations` ⛔ (never on the map)

| Field | Type | Notes |
|---|---|---|
| `_id` | string | `adm_<8 hex>` |
| `vialId`, `vialTagUid` | string | the vial used |
| `patientId` | string | → `patients._id` |
| `serviceCode` | enum | the vaccine the nurse selected (equals the vial's `productCode`) |
| `nurseUserId` | string | |
| `administeredAt` | Date | |
| `gps` | `{ lat, lng, accuracyM }` or null | app format, not GeoJSON |

### 3.7 Relationships

```
users ─┬─< scan_events.userId
       ├─< boxes.shippedByUserId / receivedByUserId
       └─< administrations.nurseUserId                      (PHI side)

boxes ──< vials.boxId                 a box holds many vials (linked by box id, not by NFC tag)
boxes ──< scan_events.boxId           every ship / receive / administer / refusal on that box
vials ──< scan_events.vialId
vials ──1 administrations             vials.administrationId ⇄ administrations.vialId   (PHI side)
patients ──< administrations.patientId                                                 (PHI side)
```

The map can join **events → boxes** on `boxId`, both of which the public feed includes. Everything right of the PHI line stays out.

---

## 4. Lifecycles and the events they write

```
Box:   ordered ──Ship box scan──► in_transit ──Receive box scan──► received
         event: box_shipped          event: box_received
         box.lastLocation = place of the scan (each time)

Vial:  ordered ──(with its box)──► in_transit ──(with its box)──► received ──Administer scan──► administered
                                                                      event: vial_administered
```

| `type` | Written when | `boxId` | `vialId` | `place` | Map meaning |
|---|---|---|---|---|---|
| `box_ordered` | (reserved; not written yet: orders come from the seed) | | | | |
| `box_shipped` | Ship box scan at the supplier | ✓ | – | ✓ | box left; start of its trip |
| `box_received` | Receive box scan at the clinic | ✓ | – | ✓ | box arrived; end of its trip |
| `vial_administered` | successful administer scan | ✓ (the vial's box) | ✓ | null | **one dose given** |
| `rejected_scan` | any refused scan | when known | when known | box scans only | data quality / misuse signal; see `reason` |

`reason` values on `rejected_scan`: `unknown_tag`, `wrong_kind`, `already_shipped`, `already_received`, `box_not_in_transit`, `vial_not_received`, `already_administered`, `vial_void`, `wrong_product`, `expired`.

---

## 5. What the map can use today: `GET /api/lifechain/map`

Public (no login), reads only `lifecycle`, coordinates rounded to 2 decimals. Production: `https://g70intelligence.com/api/lifechain/map`.

```jsonc
{
  "generatedAt": "2026-11-28T01:33:58.358Z",
  "meta": { "demo": true },                        // true while any seeded (demo) box exists
  "boxes": [                                       // all boxes, most recently seen first
    { "id": "box_a", "label": "Box A", "status": "in_transit",
      "vialCounts": { "ordered": 0, "inTransit": 6, "received": 0, "administered": 0 },
      "origin":       { "city": "Lagos", "country": "Nigeria", "lat": 6.52,  "lng": 3.38 },
      "destination":  { "city": "Kano",  "country": "Nigeria", "lat": 12.0,  "lng": 8.59 },
      "lastLocation": { "city": "Abuja", "country": "Nigeria", "lat": 9.08,  "lng": 7.4 },
      "lastLocationAt": "2026-11-27T22:30:00.000Z" }
  ],
  "events": [                                      // newest 200 scans, newest first
    { "type": "box_shipped", "at": "…", "boxId": "box_e",
      "place": { "city": "Lagos", "country": "Nigeria", "lat": 6.52, "lng": 3.38 },
      "gps": { "lat": 6.52, "lng": 3.38 }, "reason": null },
    { "type": "vial_administered", "at": "…", "boxId": "box_c",
      "place": null, "gps": { "lat": 12.0, "lng": 8.59 }, "reason": null }
  ]
}
```

Not in the feed: tag IDs, user IDs, vial IDs, products, lots, expiry, patients, administrations, photos. `gps` is null when the phone had location off.

---

## 6. How app actions show up on the map

There is no push: the map sees changes on its next poll. **Poll `map` every 30 seconds** (as the Operations overlay does) and refetch on focus.

| Nurse does (app) | API writes | Map shows after the next poll |
|---|---|---|
| **Ship box** at the supplier | box → `in_transit`, `lastLocation` = scan place; vials → `in_transit`; event `box_shipped` | marker turns "in transit" at the supplier; trip line origin → destination appears; event in the feed |
| **Receive box** at the clinic | box → `received`, `lastLocation` = clinic place; vials → `received`; event `box_received` | marker moves to the clinic and turns "received"; trip complete; stock at the clinic = `vialCounts.received` |
| **Administer** a vial | vial → `administered`; administration (PHI); event `vial_administered` | dose point at the rounded GPS (or the box's clinic); `vialCounts.received` −1, `administered` +1 |
| **Refused scan** (wrong vaccine, used vial…) | event `rejected_scan` with `reason` only | refusal marker / count by reason |
| Create a patient, take photos | PHI or phone only | **nothing**, by design |

Note on "in transit" positions: a box's location only changes when someone scans it, so between Ship and Receive the map shows the **last scan place**, not a live position. Draw the trip as a straight origin → destination line, not a route on roads.

---

## 7. Display ideas for the G70 map

Built from the feed in §5 with no API changes, unless marked otherwise.

**Layers**

| Layer | Data | Display |
|---|---|---|
| **Boxes** | `boxes[]` at `lastLocation` | marker per box, colored by status (ordered gray, in transit orange, received green), label + vial counts in a popup |
| **Trips** | `origin` → `destination` per box | straight arc; dashed while `in_transit`, solid once `received`, hidden while `ordered` |
| **Trip history** | `events` with the same `boxId`, ordered by `at` | small dots at each scan `place` (shipped → received) |
| **Doses** | `events` where `type = vial_administered` | points at `gps`, or at the box's `lastLocation` when `gps` is null (join on `boxId`); cluster or heatmap by area |
| **Stock** | `boxes` where `status = received`: sum `vialCounts.received` by `lastLocation.city` | circle sized by vials on hand per clinic |
| **Refusals** | `events` where `type = rejected_scan` | red markers or a count by `reason`; a high `already_administered` rate is worth flagging |

**Panel** (copy `OperationsPanel.jsx` tabs, with the "DEMO DATA" badge when `meta.demo`):
- **Summary:** boxes by status, vials in transit / on hand / administered (sums of `vialCounts`), doses and refusals in the last 24 h (from `events`).
- **Boxes:** list with status, "Last seen: Abuja, Nigeria · 3 h ago", route, counts. Click to fly to the box and highlight its trip.
- **Events:** live feed (type, place or box, time, refusal reason).

**Timeline:** `events[].at` fits the existing `TimelineSlider.jsx`. Replay boxes moving and doses accumulating over the window, or filter layers to a time range.

**Context with existing G70 layers:**
- Show doses and stock next to `HealthFacilitiesLayer` (where vaccines are, and where facilities are).
- Compare against G70's population or other indicator layers to show coverage gaps.

---

## 8. Additions to the map feed (not built; suggested)

The feed is enough for a first overlay. These would help at scale or for richer display, all without exposing patient data:

| Addition | Why | Shape (suggestion) |
|---|---|---|
| `summary` counts | avoid summing on the client; correct beyond the 200-event limit | `{ boxes: { ordered, inTransit, received }, vials: { ordered, inTransit, received, administered }, doses24h, refusals24h }` |
| Doses by place | the events list stops at 200; a map needs totals | `dosesByPlace: [{ city, country, lat, lng, count, byProduct: { "hiv-treatment": n } }]` (aggregate `vial_administered` by the box's `lastLocation`) |
| Product per box | color stock by product | `boxes[].products: ["hiv-treatment"]` (distinct `vials.productCode`) |
| Expiring soon | stock at risk | `boxes[].expiringWithin30d: n` (counts only, no lots) |
| Time window | timeline queries | `GET map?since=<ISO>&until=<ISO>` on `events` |

Keep the rule: counts, places and times only. No tag IDs, user IDs, patient data or administration IDs.

---

## 9. Not available to the map

- **Patients and administrations** (`lifecycle_phi`): by design. The map shows a dose as an event, never who received it.
- **Verification photos:** proof of concept, stored only on the phone that took them (`LocalPhotoStore` in the app). No server copy exists yet. When photos move to the server, they'd still be patient data and stay off the public map.
- **Users:** who scanned is in `scan_events.userId` but not in the public feed. A logged-in G70 view could show it later; the public map should not.

---

## 10. Quick reference

| Item | Values |
|---|---|
| Box status | `ordered`, `in_transit`, `received` |
| Vial status | `ordered`, `in_transit`, `received`, `administered`, `void` |
| Event types | `box_ordered` (reserved), `box_shipped`, `box_received`, `vial_administered`, `rejected_scan` |
| Aid products (`productCode` / `serviceCode`) | `polio-vaccine` (Polio vaccine), `hiv-treatment` (HIV/AIDS treatment), `tb-treatment` (Tuberculosis treatment), `malaria-treatment` (Malaria treatment) |
| Sex | `female`, `male`, `other` |
| IDs | `user_…`, `box_…`, `vial_…`, `pat_…`, `adm_…` (strings); `scan_events._id` is an ObjectId |
| Dates | ISO 8601 UTC with milliseconds; `expiresOn` is `YYYY-MM-DD` |
| Coordinates | Places: `{ lat, lng }`; events stored as GeoJSON `[lng, lat]`; map feed rounds to 2 decimals |
| Databases | `lifecycle` (env `LIFECYCLE_DB`), `lifecycle_phi` (env `LIFECYCLE_PHI_DB`) on the G70 Atlas cluster |

**Demo data** (`npm run seed:lifechain -- --reset` in G70):

The demo matches the journey story on the G70 map (`src/data/lifechainStages.json`): one box of 3,200 bottles of HIV/AIDS treatment, ordered from Gilead Sciences (Foster City, US) for Yanawaki Primary Health Center in Kano Municipal (from GRID3), shipped and last scanned at Lagos Port Complex. Clinic stock and restocks cover the rest of the aid catalog (polio vaccine, tuberculosis and malaria treatment). `--reset` clears boxes, vials, scan events, patients and administrations, never users.

| Box | Status | Origin → destination | Now in | Vials |
|---|---|---|---|---|
| HIV/AIDS treatment · 3,200 bottles (`box_a`, tag `04a1b2c3d4e501`) | in_transit | Foster City → Kano clinic | Lagos Port Complex | 3,200 HIV/AIDS treatment, lot `LOT-HIV-001`, expire 2027-06-30 |

Vial tags: the first 21 reuse the earlier demo's tags (`04aa0000000101` … `04aa0000000505`), so existing stickers still scan; the rest are `04ab` + 10 hex digits.

Patients (fictional): Ada Okafor, Tomas Reyes, Mei Chen. Login: `nurse@demo.test` / `demo1234`. Seed has no events: they appear as the app is used.
