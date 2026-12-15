# BrickRebuild — project guide

Brick Rebuild tracks the LEGO sets Branden owns and how far each rebuild has
got. It is one native SwiftUI app for iPhone, iPad and Mac.

## Stack

- Swift 6 (strict concurrency), SwiftUI, SwiftData, PhotosUI.
- iCloud sync: SwiftData with CloudKit, private database, container
  `iCloud.com.goplaysoftware.brickrebuild.app`. Entitlements:
  `BrickRebuild-iOS.entitlements` and `BrickRebuild-macOS.entitlements`
  (`aps-environment` has a different key on macOS). Background remote
  notifications are on so iOS receives sync pushes.
- iOS, iPadOS and macOS 26.0+. One multiplatform target (`SDKROOT = auto`).
- Team `5339UE75EW`. Bundle IDs: `com.goplaysoftware.brickrebuild.app`
  (Release), `com.goplaysoftware.brickrebuild.app-debug` (Debug).
- Version: `MARKETING_VERSION` in the project; build numbers come from
  Xcode Cloud, so leave `CURRENT_PROJECT_VERSION` at 1.
- Tests: Swift Testing in `Tests/BrickRebuildTests`, hosted in the app.

## File map

| Path | What it holds |
|---|---|
| `Source/App/BrickRebuildApp.swift` | App entry, CloudKit-backed SwiftData container, seed and merge on launch |
| `Source/Models/LegoSet.swift` | `LegoSet` and `SetPhoto` models |
| `Source/Models/SetOrganizer.swift` | Sorting, grouping (theme, progress, name, number) and search |
| `Source/Models/OwnedSetSeed.swift` | Branden's owned-set list, imported on first launch |
| `Source/Models/SeedImporter.swift` | One-time seed import, and merging of sets two devices both seeded |
| `Source/Views/` | Split-view list, set detail with progress and photos, add-set sheet |
| `BrickRebuild-Info.plist` | Keys merged into the generated Info.plist (export compliance) |

## Invariants

- CloudKit model rules: every stored property is optional or has a default,
  every relationship is optional, and nothing is `@Attribute(.unique)`.
  Breaking one makes the store fall back to local-only. Read `photos` through
  `LegoSet.sortedPhotos`.
- Schema changes after the first TestFlight build must be additive (new
  optional or defaulted properties). Deploy the CloudKit schema from
  Development to Production in the CloudKit Console before shipping a build
  that adds fields.
- Builds without the iCloud entitlement (CI, unsigned tests) open a
  local-only store, so tests never touch CloudKit.
- Each seeded set carries a `seedKey`. Two devices can seed before their
  first sync; `SeedImporter.mergeSeededDuplicates` keeps the copy with the
  most progress (then photos, then oldest) and moves the rest onto it. Sets
  added by hand have no `seedKey` and are never merged.
- Sorting and grouping rules live in `SetOrganizer` and are tested through
  `SetSortable`, never re-implemented in views.
- Photos are `SetPhoto` rows with `.externalStorage` data and cascade-delete
  with their set.
- The seed import runs once per device (`didSeedOwnedSets`) and never over existing data.
- `BrickRebuild-Info.plist` stays outside `Source/` so the synchronized group
  doesn't copy it as a resource.

## Build, test, ship

- CI: `.github/workflows/build-test.yml` runs the tests on an iOS simulator and
  builds for macOS on every PR. Its job name, `BrickRebuild build and tests`,
  is the required check in `.github/repo-governance.json`.
- Xcode Cloud archives `BrickRebuild` for iOS and macOS and sends builds to
  TestFlight. Workflows live in App Store Connect; the shared scheme in
  `BrickRebuild.xcodeproj/xcshareddata/xcschemes` must keep its Archive action.
  See README for first-time setup.

## Roadmap

1. Parts and stickers per set from Rebrickable (inventory API, needs a key).
2. Instruction PDFs per set from Brickset.
3. Photo lookup: identify a single part with Brickognize, then list owned sets
   that contain it (Rebrickable "sets containing part"). Whole chunks are
   unreliable; start with single parts and printed or sticker pieces.
4. Camera capture straight into a set's photos.
