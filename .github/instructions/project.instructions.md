---
applyTo: "**"
---

# Copilot PR Review Instructions — NextBag

## Project at a glance

- One native SwiftUI app for iPhone, iPad and Mac (iOS/iPadOS/macOS 26+),
  tracking the LEGO sets you own and how far each rebuild has got.
- Persistence: SwiftData (`LegoSet`, `SetPhoto`) synced through CloudKit
  (private database). Photos use external storage, uploaded as CloudKit assets.
- Strict Swift 6 concurrency. Ships to TestFlight through Xcode Cloud.

Defer to `PROJECT_GUIDE.md` for the architecture map and roadmap.

## Review priorities, in order

1. **Swift 6 concurrency correctness.** Code is main-actor by default
   (`SWIFT_DEFAULT_ACTOR_ISOLATION = MainActor`), so flag redundant
   `@MainActor`. Off-main types are `nonisolated` on the type rather than per
   method; flag unchecked `Sendable` escapes.
2. **One app, three platforms.** Platform code goes behind `#if os(...)` or
   `#if canImport(...)`, never a second target. Flag anything that would break
   the macOS build.
3. **CloudKit model rules.** Every stored property optional or defaulted,
   every relationship optional, no `.unique`. Schema changes must be additive.
4. **Persistence errors at boundaries.** `try context.save()` is wrapped in
   `do/catch` with `os.Logger` and a rollback; no silent `try?`.
5. **Sorting and grouping rules live in `SetOrganizer`** and are unit-tested
   through `SetSortable`; views must not re-implement them.
6. **No signing or Xcode Cloud changes in feature PRs.** Bundle IDs, team,
   versioning and the shared scheme are owned by the project setup.
