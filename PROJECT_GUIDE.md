# NextBag — project guide

Next Bag tracks the LEGO sets you own and how far each rebuild has
got. It is one native SwiftUI app for iPhone, iPad and Mac.

## Stack

- Swift 6 language mode on the newest Xcode (27.1 in CI), with approachable
  concurrency, main-actor default isolation and member import visibility
  on, as new Xcode projects have. SwiftUI, SwiftData, PhotosUI.
- Dependencies come only through Swift Package Manager. No CocoaPods or
  Carthage. The one package is local: `Packages/NextBagKit` (models and
  services, no remote dependencies), linked to the app target.
- iCloud sync: SwiftData with CloudKit, private database, container
  `iCloud.com.goplaysoftware.nextbag.app`. Entitlements:
  `NextBag-iOS.entitlements` and `NextBag-macOS.entitlements`
  (`aps-environment` has a different key on macOS). Background remote
  notifications are on so iOS receives sync pushes.
- iOS, iPadOS and macOS 26.0+. One multiplatform target (`SDKROOT = auto`).
- Team `5339UE75EW`. Bundle IDs: `com.goplaysoftware.nextbag.app`
  (Release), `com.goplaysoftware.nextbag.app-debug` (Debug).
- Version: `MARKETING_VERSION` in the project; the TestFlight workflow
  passes the build number, so leave `CURRENT_PROJECT_VERSION` at 1.
- Tests: Swift Testing in `Tests/NextBagTests`, hosted in the app. UI tests
  in `Tests/NextBagUITests` (XCTest) launch the app with `-UITesting`, which
  opens an in-memory store with three made-up sets (`UITestingLaunch`, Debug
  builds only). Each UI test names the bug it guards; find rows by their
  `SetRow-<name>` identifier.

## File map

`Kit/` below is short for `Packages/NextBagKit/Sources/NextBagKit/`, the
`NextBagKit` package's one target.

| Path | What it holds |
|---|---|
| `Packages/NextBagKit/Package.swift` | The local package: library `NextBagKit` (iOS and macOS 26), the app's Swift settings, its own `Resources/Localizable.xcstrings` |
| `Source/App/NextBagApp.swift` | App entry, CloudKit-backed SwiftData container opened through the migration plan, duplicate merge and Keychain reload on activation, Mac Settings window, menu commands |
| `Kit/Models/NextBagSchema.swift` | `NextBagSchemaV1` (frozen copy of the models as they first shipped), `NextBagSchemaV5` (current: adds the typed lists, issue 38), `NextBagMigrationPlan` and `NextBagStore.schema` (how to add a model version) |
| `Kit/Models/NextBagSchemaHistory.swift` | Frozen `NextBagSchemaV2` (bags, storage spot, missing parts, build log, saved instructions), `NextBagSchemaV3` (the wishlist) and `NextBagSchemaV4` (`LegoSet.missingMinifiguresRaw`, issue 37) |
| `Kit/Models/LegoSet+TypedLists.swift` | Keeps the typed lists (`missingPartList`, `missingMinifigureList`, `instructionBooklets`) in step with the text they copy; synced for every set when the app becomes active |
| `Kit/Services/SyncMonitor.swift` | `SyncActivity` (pure iCloud sync state, tested) and `SyncMonitor`, which feeds it from the store's sync events and publishes `status` only when what's shown changes |
| `Kit/Models/LegoSet.swift` | `LegoSet` and `SetPhoto` models; bag counting (`setBagCount`, `setBagsDone`), `missingParts`, `missingMinifigures`, `savedBooklets`, `lastWorkedOn` |
| `Kit/Models/BuildLogEntry.swift`, `MissingParts.swift`, `MissingMinifigures.swift` | Build log entries (dated note and optional photo), the missing-pieces list stored as text on the set, and the missing minifigures, stored in the same text format with no color |
| `Kit/Models/SetOrganizer.swift` | Sorting, grouping (theme, progress, name, number, recently worked on) and search (also the storage spot) |
| `Kit/Models/SetKind.swift` | Project Set (rebuilding from loose pieces, percent progress), New Build (numbered bags, "Bag 3 of 8") or Built Set (still built, no progress), and the list's kind filter |
| `Kit/Models/SetDetailsDraft.swift` | Unsaved edits to a set's name, number, theme, pieces and kind; cleans them (trims, drops a catalog's "-1" suffix) before saving |
| `Kit/Models/WishlistItem.swift`, `Wishlist.swift`, `WishlistOrganizer.swift`, `WishlistExporter.swift` | The wishlist (issue 25), a model of its own so the collection's counts and filters don't change: `WishlistItem` (catalog details, a stored picture, note, `WishlistPriority`, and price fields: `retailPrice`, `currencyCode` and `priceCheckedAt` are filled by `WishlistPrices` (issue 28), `targetPrice` is kept for issues 29 and 30), `Wishlist` (add once per set, update, merge duplicates two devices made before syncing, keeping the entry with the lowest `entryID` so every device keeps the same one), `WishlistOrganizer` (priority, theme, date added and price order, search) and `WishlistExporter` (issue 31: the list as share text, grouped by priority with the first `StoreLinkProvider` link for each set; each set's line reads like an Add Sets line, so a shared list pastes back in). `WishlistPrices.swift` looks up entries whose price is missing or a week old, at most 20 per visit to the list, stopping at a failure every set would share (no key, Brickset's daily limit, offline), and saves each answer on the entry so it syncs. `Kit/Services/WishlistSyncMerger.swift` runs the merge after each iCloud import. `WishlistMove.swift` is Got It (issue 26): the add form's draft for a wishlist set (the catalog's details as a New Build) and `stage(into:in:)`, which carries the entry's stored picture over as the catalog picture and deletes the entry (or the entry a sync merge kept in its place), so the add form saves both in one save. `CatalogPictureTarget.isGone` is checked before a target's other properties, since a picture download can finish after Got It deleted the entry |
| `Kit/Models/SeedImporter.swift` | Merges sets that two devices both seeded in early builds (the app now starts empty) |
| `Source/Features/Collection/` | The window's root `ContentView` (posture layouts, sheets, deletes), `SetListView` (list, empty states, toolbar), `CollectionRows` (header brick stack, section headers, `SetRow`), `SetGridView` (cards beside the list), `SetDeletionWording`, `CollectionCommands` (File > Add Set, Command-N) |
| `Source/Features/SetDetail/` | The set page (`SetDetailView`, two columns when wide through the shared `SetPageColumns`) and its `SetInfoSection` and `SetPhotosSection`, the shared `SetProgressPanel`, `PhotoViewer` (zoom, cover, delete) |
| `Source/Features/SetEditor/` | The add and edit sheet (`SetEditorView`; `SetEditorMode` says whether it adds blank, adds prefilled from the catalog, moves a set from the wishlist or edits; a failed move save rolls back, bringing the entry back), its field sections (`SetEditorFields`), `CatalogDetailsFill` (fill from the catalog) and `SavedSetState` (undoes a failed save) |
| `Source/Features/Settings/` | Settings sheet and `ServiceKeyForm` (one form for each `ServiceKey`: Rebrickable, Brickset; the Brickset key serves instructions and retail prices) |
| `Source/Shared/` | Pieces several features use: `PendingDeletes`, `UndoToast` and `ModelContext.deleteWithUndo`, preview sample data (`SampleData`, used as `#Preview(traits: .sampleData)`), `ServicesEnvironment` (the `\.services` environment value), `SetPageColumns` (the one- or two-column set page layout), `SetFactRows` (name, number, theme and pieces rows) and `CatalogListLoader` (loads one of a set's catalog lists, parts or minifigures, with `CatalogListWording` for its messages; `SetPartsLoader` is the parts one) and `CatalogListStatusRows` (its loading and failed rows), `MissingCountControl` (minus and plus around a missing count, for parts and minifigures), `SheetPick` (holds a set picked in a sheet until the sheet's `onDismiss`, so its page never pushes while the sheet is still closing, which left a blank title on iPhone) |
| `Source/Shared/Photos/` | `PhotoInput` and its buttons and `.photoInput` modifier (library, iOS camera through `CameraPicker`, loading, limits, downscale), `SetPhotoImage` and `StoredImage`, `SetThumbnail`, `CatalogThumbnail` (a catalog picture from its web address, for set and part rows) |
| `Kit/Services/` | Protocols for outside data (catalog, instructions, photo part lookup, retail prices), `AppServices` (read through `\.services`), `ServiceError` and `ServiceFailure` (`CatalogTypes.swift`), `OwnedSetMatcher`, `SetFinder` (ranks sets for pieces seen in a photo), `PhotoSetSearch` (the one recognize-then-find-sets flow, shared by Photo Lookup, the photo matches page and Visual Intelligence), `VisualLookup` (that flow within time limits, owned sets first, then catalog sets, then pieces), `TimeLimit`, `ServiceSettings`, `ServiceKey` and `KeychainStore` (the Rebrickable and Brickset keys), `SettingsKey` (every `@AppStorage`/`UserDefaults` key), `ImageDownscaler`, `PartsListCache` (each set's parts list, or that it has none, kept a month in memory and the caches folder) and `CachedPartsCatalog`, which `AppServices.live` puts in front of Rebrickable so the parts list, the brick spill and the piece finder share one fetch per set, spaced a second apart |
| `Kit/Services/Rebrickable/`, `Kit/Services/Brickognize/`, `Kit/Services/Brickset/` | Live `SetCatalog` (needs the user's Rebrickable key; also searches the whole catalog with `searchSets(_:)` and lists top-level `themes()`), `PartRecognizer` (no key), and `InstructionsProvider` and `PriceProvider` (`BricksetInstructions` and `BricksetRetailPrices`, both on the user's Brickset key). `BricksetClient` is the one place that builds Brickset requests and maps its errors; a new Brickset method builds on it |
| `Source/Features/CatalogPictures/` | Fill in what sets are missing (pictures, empty piece count, name or theme, instruction links): `CatalogPictureBackfill` (progress, Stop, paced lookups, several at once, only empty fields filled) and its Settings section. `CatalogLookupMemo` (in `Kit/Services/`) leaves out sets the catalog had nothing for, for a month. `CatalogPictureFetcher` and `CatalogPictureTarget` (in `Kit/Services/`) look one set up |
| `Packages/NextBagKit/Sources/NextBagIntents/` | Siri, Shortcuts and Spotlight, in their own module (`NextBagIntents`, part of the `NextBagKit` product) because App Intents types must be nonisolated: `SetEntity` (an `IndexedEntity`, ID from the set's `PersistentIdentifier`, `SetEntityID`) and `SetEntityQuery`, the `OpenSetIntent`, `AddBagIntent` and `CurrentBuildIntent` actions (in `SetIntents.swift`, with `NextBagIntentsPackage`), `SetNavigator` (hands "show this" to the window: an owned set, a catalog set, a piece, a picture's matches or a catalog search) and `SetSpotlightIndexer` (indexes sets at launch and after each save or iCloud download, removes deleted ones). Every LEGO set in Spotlight (issue 46, off by default, Settings' `SpotlightCatalogSection`): `CatalogSpotlightIndexer` checks Rebrickable's downloadable set list at most weekly (`CatalogSetDownload`, `Gzip` and `CSVReader` in `Kit/Services/CatalogDownload/`, keyless, conditional on the file's date), indexes the sets the collection doesn't own as `CatalogSetEntity` items (text only, ranked below owned `SetEntity` items) and keeps a `CatalogSpotlightList` in Application Support so only changes are reindexed and a set leaving the collection comes back. `FindCatalogSetIntent` ("Find a set in Next Bag", a `ShowInAppSearchResultsIntent`) opens Find a Set with the words given. Visual Intelligence (issue 47, iOS 26 and macOS 27): `VisualSearch.swift` (`VisualSearchQuery`, the app's one `IntentValueQuery`, returning the `VisualSearchResult` union; `ShowVisualSearchResultsIntent` for More Results) and `CatalogLookupEntities.swift` (`CatalogSetEntity`, `PieceEntity`, their queries and open intents). In the package so a widget can reuse them |
| `Kit/Models/SetProgressSummary.swift`, `AddBagOutcome.swift` | Where one set's build stands as plain values: the status line ("Bag 3 of 8"), Siri's sentence and the "What am I building?" answer, shared by the set page, Siri and Spotlight; `LegoSet.addNextBag()` and what Siri says about it |
| `Source/Features/Shortcuts/` | `NextBagShortcuts` (the Siri phrases), the app's `AppIntentsPackage` and `opensRequestedSets` (shows what Siri, Spotlight or Visual Intelligence asked for: an owned set's page, or a sheet for a catalog set, a piece or a picture's matches) |
| `Source/Features/PartsList/` | The parts list with stickers and printed parts: `PartsListSection` takes a set number and, when given `MissingPiecesMarking`, lets pieces be marked missing (the owned page's `SetPartsSection` does this); without it the list is read-only, as on a catalog set's page. `PartRow` is one part |
| `Source/Features/Minifigures/` | A set's minifigures (issue 37): `MinifiguresSection` loads the set's figures from the catalog (`SetCatalog.minifigures(inSet:)`) when asked and, given `MissingMinifiguresMarking`, lets each be marked missing; read-only on a catalog set's page. `SetMinifiguresSection` saves the marks on `LegoSet.missingMinifigures`. `MinifigureRules` counts them; `MinifigureRow` is one figure |
| `Source/Features/PieceFinder/` | "Which of my sets is this piece from": photo or part number, owned sets only. `OwnedSetMatcher` reads each owned set's own parts list, so a piece in any color is found (issue 33), and the screen counts the sets checked; only if Rebrickable stops answering partway does it fall back to Rebrickable's list of sets with the part, which covers just its two commonest colors |
| `Source/Features/CatalogSearch/` | "Find a Set" (More menu): search every set in the catalog by name, number or top-level theme, owned or not. It can open with words already in the search (`initialText`). `CatalogSearchModel` waits for typing to pause, drops replaced searches, pages on scroll and marks owned sets (`OwnedSetMatcher.normalized`); `CatalogSetRow` is one result. A set you own opens your set; any other opens its catalog page |
| `Source/Features/Wishlist/` | The wishlist sheet (the list's Wishlist row and the More menu): `WishlistView` (sections, sort, search, Remove with Undo, a set opens its catalog page, Share sends `WishlistExporter`'s text), `WishlistItemEditor` (priority and note), `WishlistRow`, `WishlistAdder` (adds from the catalog set page and Find a Set's row menu and fetches the picture), `WishlistGotItSheet` (Got It: the add form for a `WishlistMove`, from a row's menu or leading swipe, left off sets you own; fetches the catalog picture when none came along) |
| `Source/Features/CatalogSet/` | The page for a catalog set you may not own (issue 24): `CatalogSetView` with the picture, facts, "In your collection" or Add to Collection (the add sheet prefilled; Cancel saves nothing; Got It in its place when the set is on the wishlist, which moves it off), and the same instructions and parts list sections as your own sets. `CatalogSetPicture` gives a set added there the picture the page showed (`startAttaching` for any just-saved set or wishlist entry). `CatalogSetSheet` shows the page by set number in its own sheet, for Visual Intelligence. `CatalogSetWishlistSection` adds the set to the wishlist or edits its entry. The retail price comes from `RetailPriceSection` and Where to Buy from `StoreLinksSection`. A price found for a set on the wishlist is saved on its entry |
| `Source/Features/RetailPrice/`, `Kit/Services/Prices/` | Retail price (issue 28): `RetailPriceSection` on the owned and catalog set pages (`RetailPriceModel` holds where the lookup stands) shows LEGO.com's price for the device's `RetailRegion` (US, UK, Canada, Germany for other euro countries) and a `RetailStatus` tag (coming, on sale, retired). `RetailInfo` is what a `PriceProvider` answers; `RetailPriceLookup` (one in the app's environment) answers from `RetailPriceCache` for a week (saved under `SettingsKey.retailPriceCache`) and shares a request among callers asking at once, because a Brickset key allows about 100 set lookups a day. A set Brickset doesn't know is remembered too; failures aren't. Without a key the section says how to add one. A set retires when its exit date has passed, or with none, when LEGO.com last listed it over 60 days ago. Wishlist rows show the saved price and the cached status ("$59.99 at LEGO.com · Retired 2024") |
| `Source/Features/StoreLinks/`, `Kit/Services/Stores/` | Where to Buy (issue 27): `StoreLinksSection` on the owned and catalog set pages and `StoreLinksMenu` in a wishlist row's menu, each a `StoreLinkButton` that opens the link with `openURL`. Links come from `AppServices.storeLinks` (`StoreLinkProvider`); `StoreSearchLinks` fills `StoreLinkTemplate.unitedStates` (LEGO.com, Amazon, Walmart and Target searches for the number without its variant, BrickLink's catalog page with one, from `SetDetailsDraft.catalogSetNumber`, which Brickset uses too; a set without a number is searched by name). A store or a country's list is one `StoreLinkTemplate` entry. No network, no key, no store page is read |
| `Source/Features/Instructions/` | The set page's instruction booklets and the in-app PDF reader |
| `Source/Features/Import/` | Import sets from a pasted list or a Rebrickable CSV |
| `Source/Features/BoxScan/` | Read a set number off a box with the camera (iOS, Live Text) |
| `Source/Features/BuildLog/` | The set page's build log and the entry composer |
| `Kit/Models/SetPictures.swift` | Photo roles (own, catalog, pieces), the picked-cover mark, `LegoSet.coverPhoto`, `chooseCover` and `needsCatalogPicture` |
| `Source/Features/PhotoLookup/` | Find a set from a photo of pieces in the add sheet: `PhotoSetLookup` view model, `PhotoLookupSection`, `SetCandidateRow`. `PhotoMatchesView` lists every set a picture could be from (Visual Intelligence's More Results) |
| `Source/Features/BrickSpill/` | Spill a set's bricks from its context menu: `.brickSpill()` overlay and `SpillBricksButton`, optional shake for a random handful, SpriteKit `BrickSpillScene`, `SpillPalette` (shapes and colors from the parts list), shared `BrickMotionMonitor` (Core Motion), pure `SpillPhysics` rules |
| `Source/DesignSystem/` | Brick look: color and page tokens, metrics and type, drawn `BrickSurface`, brick button, card, tag, progress bar, stack, burst and busy indicator, `BrickMotion` timings |
| `Source/Duo/` | iPhone Duo posture (`DuoPosture`), pane frames around the hinge (`DuoPanes`), `DuoPostureReader` and `DuoSplitView`, the tented and tabletop screens (`DuoSetViews`) |
| `CloudKit/NextBag.ckdb` | CloudKit schema for the models; checked by `CloudKitSchemaTests` (generator in `CloudKitSchemaFile.swift`), loaded by `.github/workflows/cloudkit-schema.yml` |
| `NextBag-Info.plist` | Keys merged into the generated Info.plist (export compliance) |

## Building for change

The owner's standing rule: code is reusable and easy to extend with new
features. In this repo that means:

- **Outside data sits behind a protocol.** `SetCatalog` (Rebrickable),
  `InstructionsProvider` and `PriceProvider` (Brickset) and
  `PartRecognizer` (Brickognize) live
  in `Kit/Services/ServiceProtocols.swift` (see the file map for `Kit/`). Views read them from
  `@Environment(\.services)`, never construct a client. Web services take an
  `HTTPClient`, so tests never go online. `AppServices.http` is the one
  client for keyless downloads (set pictures, instruction PDFs), and
  `AppServices.liveHTTP` (`URLSession.shared`) is the only place the app
  picks a live session.
- **Service errors are named, not numbered.** Every `HTTPClient` maps a
  status through `ServiceError(httpStatus:)`: 401/403 `.unauthorized`
  (keyed services turn it into `.notConfigured`), 404 `.notFound`, 429
  `.rateLimited`, anything else `.badResponse(statusCode:)`. Features word a
  failure from `ServiceFailure(error)` (`needsKey`, `busy`, `notFound`,
  `offline`, ...) in their own `describe`, never by matching status codes.
- **Adding an integration:** write the live type conforming to its protocol,
  build it in `AppServices.live(rebrickableKey:)`, and test against a fake
  (`FakeHTTPClient` for web services) (see
  `Tests/NextBagTests/ServiceTests.swift`). Until then
  `UnconfiguredService` throws `ServiceError.notConfigured`, which a view can
  show as "coming soon".
- **Logic lives in plain types, not views.** Sorting is `SetOrganizer`,
  duplicate merging is `SeedImporter`, piece lookup is `OwnedSetMatcher`; each takes
  protocols or value types so it can be tested and reused on every platform.
- **Every screen lives in a feature folder.** Each screen or feature has a
  folder under `Source/Features/<Feature>/` with its views and view models,
  sharing `Models`, `Services`, the design system and `Source/Shared`
  (pieces two or more features use). Keep a view file under about 250
  lines: give a big screen's sections their own subview files, and move
  logic into a plain or observable type that tests can reach.
- **Models and services live in the `NextBagKit` package**, so a later
  target (a widget extension, a watch app) can link the same core. The app
  target holds the UI: views, view models, the design system and anything
  that needs SwiftUI (the `\.services` environment value stays in the app).
  To add a model or service file, put it under
  `Packages/NextBagKit/Sources/NextBagKit/` (the package picks up every file
  there; there's no project file to edit). Access control: whatever the app
  uses is `public` (types, their members, and a `public init` for a struct
  the app builds, since memberwise inits are internal); everything else
  stays internal, such as the web clients `AppServices.live` builds, their
  JSON types and `KeychainStore`. Unit tests reach internals with
  `@testable import NextBagKit`. App and test files `import NextBagKit`
  wherever they use it (member import visibility is on). Package code never
  imports SwiftUI. A new target links the `NextBagKit` product.

- **Concurrency: main actor by default.** The app and unit-test targets
  set `SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor` and the package sets
  `.defaultIsolation(MainActor.self)` (with the same upcoming features), so views, view models
  and `@Model` types need no `@MainActor`. Mark a type `nonisolated` when
  it is used off the main actor: service protocols and their live clients,
  `Decodable` response types, value types passed between actors, parsers,
  image work and pure logic (its nested types and extensions too). Mark an
  `async` function `@concurrent` only when its work must leave the caller's
  actor (decoding, downscaling); a plain `nonisolated async` function runs
  on the caller's actor. Test fakes for `nonisolated` protocols are
  `nonisolated` as well.
- **User-facing text is localizable.** Strings live in
  `Source/Localizable.xcstrings` (English source). SwiftUI literals are
  keys already; code that returns a `String` for the screen uses
  `String(localized:)`. The package has its own catalog
  (`Kit/Resources/Localizable.xcstrings`), and its code passes
  `bundle: .module`; a key the app also shows is in both. Counts use one interpolated string with plural
  variations in the catalog (`String(localized: "\(count) sets found")`),
  never a hand-built `count == 1 ? ... : ...`.

## Invariants

- `@AppStorage` and `UserDefaults` keys live in `SettingsKey`. Their strings
  are what's saved on devices: never rename one (`SettingsKeyTests` pins them).
- API keys are the user's own, typed in Settings and kept in the Keychain
  (`KeychainStore`, synced with iCloud Keychain). Never commit a key or put
  one in the Info.plist. `ServiceSettings` rebuilds `AppServices` when the
  key changes; views read `@Environment(\.services)`.

- CloudKit model rules: every stored property is optional or has a default,
  every relationship is optional, and nothing is `@Attribute(.unique)`.
  Breaking one makes the synced store fail to load; the app then
  logs the error and opens a local-only store, so sync stops. Read `photos` through
  `LegoSet.sortedPhotos`.
- Schema changes after the first TestFlight build must be additive (new
  optional or defaulted properties). `CloudKit/NextBag.ckdb` is the schema
  SwiftData's CloudKit mirroring expects (`CD_` record types, `CD_entityName`,
  `_ckAsset` companions for strings and data, to-one relationships as record
  names). `CloudKitSchemaTests` regenerates it from the models and fails on any
  difference. The manual "CloudKit schema" workflow imports it into
  Development with `cktool` (secret `CLOUDKIT_MANAGEMENT_TOKEN`); then deploy
  to Production in the CloudKit Console before shipping a build that changes
  models. Many-to-many relationships and model inheritance aren't mapped yet;
  the test throws for them.
- Builds without the iCloud entitlement (CI, unsigned tests) open a
  local-only store, so tests never touch CloudKit.
- Sets seeded by early builds carry a `seedKey`. Two devices could seed
  before their first sync; `SeedImporter.mergeSeededDuplicates` keeps the copy with the
  most progress (then photos, then oldest) and moves the rest onto it. Sets
  added by hand have no `seedKey` and are never merged.
- A set's name, number, theme, pieces and kind are added and edited through `SetEditorView` and
  `SetDetailsDraft`, never with text fields bound straight to the model, so
  Cancel works and every save is cleaned the same way.
- Sorting and grouping rules live in `SetOrganizer` and are tested through
  `SetSortable`, never re-implemented in views. The list works from one
  `CollectionSnapshot` per redraw (filtered, searched, sorted and counted
  once); pass it down rather than filtering or counting `sets` again.
- Performance rules: show stored photos only through `SetPhotoImage` or
  `StoredImage`, which decode off the main actor and cache thumbnails; never
  decode image bytes in a view body. Work out anything that walks every set
  once per body (`let` it at the top) instead of in a computed property read
  several times. Quick edits that save after an animation go through
  `CoalescedEdits`.
- A set's kind is stored as `LegoSet.kindRawValue` and read through `kind`;
  unknown text reads as a project set. Built sets have no rebuild: they skip
  the progress bar and the rebuild counts, and sort into "Still built" after
  the rebuild stages. Their `buildProgress` is kept, so switching a set back
  to a project restores it. Ask `SetOrganizer.stage(of:)` rather than
  `BuildStatus(progress:)` wherever the kind matters. The kind stays stored as
  text, not a typed field: a kind added by a newer build must survive on an
  older one, and an enum field can't hold a value its build doesn't know.
- Missing parts, missing minifigures and saved instructions are stored twice:
  as text (`missingPartsRaw`, `missingMinifiguresRaw`, `instructionsRaw`) and
  as typed lists (schema version 5, issue 38). Read and write them through
  `missingParts`, `missingMinifigures` and `savedBooklets`, which write both
  and read the text, because builds before version 5 write only the text. After
  setting a `…Raw` field directly, call `syncTypedLists()`. Once every device
  runs a version 5 build, a later build reads the typed lists and stops writing
  the text (issue 59).
- Photos are `SetPhoto` rows with `.externalStorage` data and cascade-delete
  with their set.
- A photo's role comes from its caption (`SetPictureRules`): the app writes
  "Catalog picture" on pictures it fetches and "Pieces photo" on the add-by-photo
  shot; anything else is the user's own. Cards and the Duo screens show
  `coverPhoto` (newest own photo, else the catalog picture, else the pieces
  photo), never `sortedPhotos.first`. A cover the user picks is marked by a
  "Cover photo · " prefix on its caption (`LegoSet.chooseCover`), which keeps
  its role and needs no schema change; the picked cover beats the usual order.
  Catalog pictures are 1024 px JPEGs, and photos the user adds or takes are
  stored at most `ImageDownscaler.storageEdge` across, so they sync cheaply.
- Stores open through `NextBagMigrationPlan` (`NextBagStore.schema`). To change
  the models, copy the current ones into a frozen version (like
  `NextBagSchemaV2`, checked against the live models' hashes by
  `CloudKitSchemaTests`), add a new version with the live types and a
  lightweight stage, keep the change additive, update
  `CloudKit/NextBag.ckdb`, and run the "CloudKit schema" workflow and the
  Production deploy before the next TestFlight build. Sheets that delete show
  their own Undo toast with `.undoToastInSheet()`.
- Deletes go through the window's `PendingDeletes`: the items are hidden, an
  Undo toast shows for a few seconds, then `ModelContext.deleteAndSave` deletes
  and saves (rolling back on failure). Lists filter out `isHidden` items. A
  set's delete asks for confirmation first.
- Present sheets and full-screen views (such as the camera, through
  `.photoInput`) from the form or screen, never from inside a form or list row: a row that redraws closes
  what it presented. Buttons that share a form or list row need a non-default
  style (`.plain`, `.borderless`, `.brick`), or a tap fires all of them.
- Large images decode off the main actor (`SetPhotoImage`, `CameraPicker`,
  `PhotoInput`, `ImageDownscaler`).
- `NextBag-Info.plist` stays outside `Source/` so the synchronized group
  doesn't copy it as a resource.

## UI building blocks

New screens and features should be built from these rather than restyled
by hand, so the look and motion stay consistent:

- **Colors:** `BrickColor` for brick faces (each has `fill`, `shade` and a
  readable `label` color), `BrickColor.forTheme(_:)` for a theme's stable
  color, and `BrickPalette` for page, panel and text colors in light and
  dark mode. Never hard-code a color in a view.
- **Shapes and type:** `.brickBackground(_:)` puts any content on a drawn
  brick; `BrickCard`, `BrickTag` and `.buttonStyle(.brick(_:))` cover cards,
  labels and buttons. `Font.brick(_:weight:)` is the rounded heavy type.
  Bricks whose width follows their content (tags, cards, buttons) leave
  `studCount` out, so studs keep one size and spacing and a wider brick gets
  more of them; pass a count only for bricks drawn at a fixed size.
  Bricks are drawn from scratch: no maker's logo, figures or artwork.
- **Motion:** take timings from `BrickMotion` and transitions from
  `.brickDrop(reduceMotion:)`. Reusable effects: `BrickProgressBar` (bricks
  fill), `BrickStackView` (brick drops on add), `.brickBurst(trigger:)`
  (celebrate a save or a finish) and `BrickBuildingIndicator` (busy). Every
  animated view reads `accessibilityReduceMotion` and fades instead of
  moving; haptics come with the component, so callers don't add their own.
- **iPhone Duo:** wrap a screen in `DuoPostureReader` and switch on
  `context.posture`; place two panes with `DuoSplitView(context:)`, which
  keeps content off the hinge. Postures: `.cover`, `.tented`, `.book`,
  `.tabletop`, `.flat`, and `.standard` on every other device. Set
  `\.duoPostureOverride` to preview or UI-test a posture. Posture and pane
  math is pure and tested in `DuoPostureTests`. The reader resolves the
  posture from the size with the keyboard ignored, since the keyboard
  changes the layout area but not how the phone is held. One-set screens
  (tented, tabletop) keep their own focus (`SetOrganizer.focus`) and never
  write the list's selection: on iPhone a selection pushes the set's page.
- **Selectable lists:** never put a tap gesture on a row of a `List(selection:)`,
  not even `simultaneousGesture`; it cancels the list's own touch and the row
  can't be selected. Where a list must select by hand, make the row a button.
- **Brick spill:** `.brickSpill()` sits once at the window root, inside the
  environment that carries the app's services and its one
  `BrickMotionMonitor`. Put `SpillBricksButton` in a set's context menu;
  choosing it pours that set's bricks over the window in a SpriteKit scene.
  `SpillPaletteLibrary` turns the set's Rebrickable parts list into a
  `SpillPalette` (bricks, plates and tiles in the set's colors, weighted by
  count, cached per set) and falls back to the theme color without a key,
  on an error or after 2 s. With Shake to Spill on in Settings (off by
  default), a shake pours `SpillPalette.playful` instead. Gravity comes from the tilt, mapped to the interface
  orientation; a wall opens once gravity pulls hard toward it, so upright
  bricks fall away and flat ones stay to be pushed and flicked. While bricks
  are out the overlay takes every touch, then removes itself when they've
  gone (fallen out, 20 s untouched, or Clear Bricks). The motion sensor runs
  only while the app is in front, and then only to listen for shakes when
  that's on, or for tilt while bricks are out. Off with Reduce Motion or the
  Settings switch. The rules (gravity mapping, wall gate, shake detection,
  palette and part shapes) are pure and tested in `BrickSpillTests`; new drawn shapes go in
  `SpillShape`.
- **Photos:** a screen that takes photos holds one `PhotoInput` (`@State`),
  puts `PhotoLibraryButton`, `TakePhotoButton` or the pair
  `PhotoSourceButtons` in its rows, and adds `.photoInput(_:onStart:onPhoto:onFinish:)`
  to the form or screen, which loads picks (one at a time, logged, shrunk
  when `maxEdge` is set) and presents the iOS camera outside any row. Set
  `maxSelectionCount` for a multi-photo pick. Don't add another
  `PhotosPicker` or `CameraPicker` by hand.
- **Pure logic stays testable:** layout and step math live in
  `nonisolated` types (`BrickProgressMath`, `BrickGeometry`,
  `DuoPosture`, `DuoPanes`) with Swift Testing suites; grouping and
  counting stay in `SetOrganizer`.

## Build, test, ship

- CI: `.github/workflows/build-test.yml` runs the tests on an iOS simulator and
  builds for macOS on every PR except fork PRs (public repo; keeps outsiders
  off the paid Mac runner). Its job name, `NextBag build and tests`,
  is the required check in `.github/repo-governance.json`.
- TestFlight: `.github/workflows/testflight.yml` archives `NextBag` for iOS and
  macOS when run by hand from the Actions tab (never on merges, to save Mac
  minutes) and uploads both with an Admin-role App Store
  Connect API key from the `ASC_KEY_ID`, `ASC_ISSUER_ID` and `ASC_KEY_P8`
  secrets. Build number = run number and attempt (`12.1`). Signing is manual,
  through `.github/scripts/asc_signing.rb` (offline tests:
  `ruby .github/scripts/test_asc_signing.rb`). Lasting signing: the
  `signing-certificate.yml` workflow (Linux, by hand) makes an Apple
  Distribution and a Mac Installer Distribution certificate from one key and
  writes the key into the `SIGNING_PRIVATE_KEY` secret with a one-time
  `SECRETS_WRITE_TOKEN` (fine-grained PAT, Secrets read/write, deleted by the
  run). Uploads find the certificates by public key and reuse App Store
  profiles named `NextBag CI <type> <certificate id>`, revoking nothing.
  Without that secret, or if its certificates are gone, an upload falls back
  to per-run signing: its own key, certificates and profiles, deleted at the
  end (Apple emails about each revoke). Only certificates made from a key
  these workflows created are ever revoked. The repo is public, so the key
  must never reach a log, artifact or commit. Cloud-managed signing isn't used, because
  Apple refused it even for an Admin key ("You haven't been given access to
  cloud-managed distribution certificates").
  It archives with `CODE_SIGNING_ALLOWED=NO`, then signs the app ad hoc with
  its entitlements (push set to production; macOS adds the sandbox,
  network-client and read-only user-selected-files keys that the `ENABLE_*`
  settings normally add) so export keeps them. Keep that list in step with
  those settings. If one platform can't be signed, the other still uploads
  and the run fails.
  It may move to Xcode Cloud later (README). Either way the shared
  scheme in `NextBag.xcodeproj/xcshareddata/xcschemes` must keep its Archive
  action.

## Roadmap

1. Done: parts and stickers per set, with missing pieces.
2. Done: instruction PDFs per set from Brickset (the user adds a free key).
3. Done: photo lookup for adding a set, and the standalone "which of my sets
   is this piece from" screen. Whole chunks are unreliable; single parts and
   printed or sticker pieces work best.
   Done: Siri, Shortcuts and Spotlight for sets (issue 36).
   Done: Visual Intelligence camera and screenshot lookup (issue 47).
   Done: each set's minifigures, with the ones no longer there marked
   (issue 37, schema version 4).
   Done: typed copies of a set's text lists, written alongside the text
   (issue 38, schema version 5).
   Done: every LEGO set in Spotlight, owned ones first, and "Find a set in
   Next Bag" (issue 46).
   Later: widgets ("Next up", reusing `SetEntity`) and a Live Activity (need a widget extension,
   an App Group and portal setup), and sharing one collection between people
   (needs the CloudKit shared database).
4. Camera capture straight into a set's photos.
5. Wishlist and store deals (plan issue 22). Done: catalog search, "Find a
   Set" (issue 23), a page for sets you don't own (issue 24) and the
   wishlist (issue 25, schema version 3), Got It (issue 26), Where to Buy
   (issue 27), LEGO.com retail prices from Brickset (issue 28) and sharing
   the wishlist as a list (issue 31). Next: live deals (issue 29), waiting
   on a choice of deal price source.
