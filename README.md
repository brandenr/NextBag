# Next Bag

Track the LEGO sets you own and how far each rebuild has got, on iPhone, iPad
and Mac. Sort by theme, progress, name or set number, and keep photos of each
build.

LEGO is a trademark of the LEGO Group, which does not sponsor this app.

## Development

Open `NextBag.xcodeproj` in Xcode 27 and run the `NextBag` scheme.
Read [PROJECT_GUIDE.md](PROJECT_GUIDE.md) first. Shared Claude skills come from
[brandenr/claude-plugins](https://github.com/brandenr/claude-plugins); see
[AI_SETUP.md](AI_SETUP.md).

## TestFlight

One-time setup:

1. **Web:** register the App ID `com.goplaysoftware.nextbag.app` in
   Certificates, Identifiers & Profiles.
   Turn on **iCloud** (CloudKit, container
   `iCloud.com.goplaysoftware.nextbag.app`, created under Identifiers →
   iCloud Containers) and **Push Notifications** for it, and for the Debug ID
   `com.goplaysoftware.nextbag.app-debug` too.
2. **Web:** in App Store Connect, create the app with iOS and macOS, that
   bundle ID, and any SKU.
3. **Web:** in App Store Connect → Users and Access → Integrations → App Store
   Connect API, create a **team** key with the **Admin** role (each run
   makes and then deletes its own signing certificates and profiles, which
   needs Admin). Download the `.p8` once.
4. **Web:** in this repo's Settings → Secrets and variables → Actions, add
   three repository secrets: `ASC_KEY_ID` (the key ID), `ASC_ISSUER_ID` (the
   issuer ID shown above the keys list) and `ASC_KEY_P8` (the whole text of
   the `.p8` file, including the BEGIN and END lines).

`.github/workflows/testflight.yml` then archives iOS and macOS on GitHub's Mac
runner and uploads both to TestFlight. It runs only by hand: Actions tab →
TestFlight upload → Run workflow, on `main`. Merging doesn't upload. Without the secrets it
skips with a notice. The build number is the run number and attempt, like `12.1`.

## iCloud schema

TestFlight and App Store builds sync through CloudKit's Production
environment, which only accepts record types that were first set up in
Development and then deployed. `CloudKit/NextBag.ckdb` holds the full schema
the SwiftData models need, so no Mac or debug build is required:

1. In the CloudKit Console (icloud.developer.apple.com), open your account
   settings and create a **management token**. Copy it.
2. In NextBag's GitHub settings, add it as the repository secret
   `CLOUDKIT_MANAGEMENT_TOKEN` (Secrets and variables → Actions).
3. In the Actions tab, run **CloudKit schema**. It loads the file into
   Development and prints both environments' schemas.
4. In the CloudKit Console, pick `iCloud.com.goplaysoftware.nextbag.app`,
   choose **Deploy Schema Changes…** and confirm.

Repeat steps 3 and 4 before shipping a build that changes a model. The
"Build and test" check fails until `CloudKit/NextBag.ckdb` matches the models,
and its failure message holds the new file.

Later, Xcode Cloud (25 free hours a month with the developer membership) can
take over: on a Mac, Xcode → Report navigator → Cloud → Get Started, pick
`NextBag`, and add Archive actions for iOS and macOS with a TestFlight
post-action. Set its next build number above the last GitHub run number in
App Store Connect → Xcode Cloud → Settings, then delete `testflight.yml`.
