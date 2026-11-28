# LifeChain (G70 Life Chain)

Native SwiftUI iPhone app that scans NFC tags on vaccine boxes and vials. Two separate features: **Shipments** (ship and receive boxes, with each box's status and city/country location) and **Administration** (patient list and intake, select a vaccine, scan the vial to administer). Every scan is recorded for the G70 map. Design, API contract and status: [`lifechain-poc.md`](lifechain-poc.md).

## Run it

```sh
brew install xcodegen      # once
xcodegen generate          # after any change to project.yml or added/removed files
open LifeChain.xcodeproj
```

- **Simulator:** runs against the built-in mock server. NFC is replaced by a manual-entry sheet that lists the demo tag UIDs. The camera is replaced by a simulated camera with placeholder photos (the simulator has no camera). Sign in as `nurse@demo.test` / `demo1234`.
- **iPhone (needed for NFC):** select your device and run. Signing uses team `X3DPK5Y29G`, bundle ID `com.bostonbijold.g70lifecycle` (Xcode registers the App ID and the NFC capability automatically). To test real stickers before the G70 routes exist: Settings → Mock server → *Create demo box from real tags*.
- **Live server:** Settings → Server → Live, then enter `https://<g70-host>/api/lifechain` (the G70 routes are not built yet).

## Tests

```sh
xcodebuild test -project LifeChain.xcodeproj -scheme LifeChain \
  -destination 'platform=iOS Simulator,name=iPhone 17 Pro' CODE_SIGNING_ALLOWED=NO
```

`LifeChainUITests` drives the Administer and Shipments flows end to end in the simulator. For the receive step to resolve a city, first grant location and set a position: `xcrun simctl privacy booted grant location com.bostonbijold.g70lifecycle` and `xcrun simctl location booted set 12.0022,8.5920` (Kano). `ShipmentsRulesTests` and `AdministrationRulesTests` cover every state rule for each feature, and `SharedRulesTests` covers login and the scan log (the G70 routes must behave the same). `ContractTests` pins the JSON shapes.
