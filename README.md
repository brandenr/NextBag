# Brick Rebuild

Track the LEGO sets you own and how far each rebuild has got, on iPhone, iPad
and Mac. Sort by theme, progress, name or set number, and keep photos of each
build.

LEGO is a trademark of the LEGO Group, which does not sponsor this app.

## Development

Open `BrickRebuild.xcodeproj` in Xcode 27 and run the `BrickRebuild` scheme.
Read [PROJECT_GUIDE.md](PROJECT_GUIDE.md) first. Shared Claude skills come from
[brandenr/claude-plugins](https://github.com/brandenr/claude-plugins); see
[AI_SETUP.md](AI_SETUP.md).

## Xcode Cloud and TestFlight

One-time setup:

1. **Web:** register the App ID `com.goplaysoftware.brickrebuild.app` in
   Certificates, Identifiers & Profiles.
   Turn on **iCloud** (CloudKit, container
   `iCloud.com.goplaysoftware.brickrebuild.app`, created under Identifiers →
   iCloud Containers) and **Push Notifications** for it, and for the Debug ID
   `com.goplaysoftware.brickrebuild.app-debug` too.
2. **Web:** in App Store Connect, create the app with iOS and macOS, that
   bundle ID, and any SKU.
3. **Mac, once:** in Xcode, Report navigator → Cloud → Get Started, pick the
   `BrickRebuild` product, grant access to this repo, and create a workflow
   with Archive actions for iOS and macOS and a TestFlight internal-testing
   post-action.

Before a TestFlight build that adds model fields, deploy the CloudKit schema
from Development to Production in the CloudKit Console (icloud.developer.apple.com).

After the first build, workflows can be edited in App Store Connect →
Xcode Cloud on the web. Build numbers are set by Xcode Cloud.
