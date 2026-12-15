# BrickRebuild — project guide

Brick Rebuild tracks the LEGO sets Branden owns and how far each rebuild has
got. It is one native SwiftUI app for iPhone, iPad and Mac.

## Stack

- Swift 6 (strict concurrency), SwiftUI, SwiftData, PhotosUI.
- iOS, iPadOS and macOS 26.0+. One multiplatform target (`SDKROOT = auto`).
- Team `5339UE75EW`. Bundle IDs: `com.goplaysoftware.brickrebuild.app`
  (Release), `com.goplaysoftware.brickrebuild.app-debug` (Debug).
- Version: `MARKETING_VERSION` in the project; build numbers come from
  Xcode Cloud, so leave `CURRENT_PROJECT_VERSION` at 1.
- Tests: Swift Testing in `Tests/BrickRebuildTests`, hosted in the app.

## File map

| Path | What it holds |
|---|---|
| `Source/App/BrickRebuildApp.swift` | App entry, SwiftData container |
| `Source/Models/LegoSet.swift` | `LegoSet` and `SetPhoto` models |
| `Source/Models/SetOrganizer.swift` | Sorting, grouping (theme, progress, name, number) and search |
| `Source/Models/OwnedSetSeed.swift` | Branden's owned-set list, imported on first launch |
| `Source/Models/SeedImporter.swift` | One-time seed import |
| `Source/Views/` | Split-view list, set detail with progress and photos, add-set sheet |
| `BrickRebuild-Info.plist` | Keys merged into the generated Info.plist (export compliance) |

## Invariants

- Sorting and grouping rules live in `SetOrganizer` and are tested through
  `SetSortable`, never re-implemented in views.
- Photos are `SetPhoto` rows with `.externalStorage` data and cascade-delete
  with their set.
- The seed import runs once (`didSeedOwnedSets`) and never over existing data.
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
4. iCloud sync between iPhone, iPad and Mac (CloudKit-backed SwiftData).
5. Camera capture straight into a set's photos.
