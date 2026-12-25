# Lords of Llewsac in the stores

Lords of Llewsac is free on the web at lol.creationix.com, and sold for $0.99 in
the App Store and on Google Play, as a way to support it (like Monkey Fist).

- iOS: bundle identifier `com.creationix.lol`, team `WH3H4749G6`.
- Android: package `com.creationix.lol`, signed with the upload key shared
  with Monkey Fist (`~/.android/monkey-fist-upload.jks`, alias `upload`).
- The Mac app (`com.creationix.conquestTv`) isn't in the store yet.

## Releasing

`sh tv/tool/release.sh X.Y.Z` sets the version (build number = commit count),
tags and pushes, and the Release button at https://testers.revision.site/admin/#releases
does the same from GitHub's main (`.github/workflows/start-release.yml`). The web game isn't
rebuilt: `site/app/` is committed with each change to `tv/`. The tag starts `.github/workflows/android-builds.yml`,
which publishes the GitHub release with the APKs and `lords-of-llewsac-X.Y.Z.aab`.

Then `.github/workflows/stores.yml` sends the version to Google Play's closed test and TestFlight, with its notes from
https://testers.revision.site/admin/#releases. To try one store again, run the Stores workflow by hand with the version.
Its `play-status` is `draft` until the first closed test is live: change it to `completed` then.

To upload to TestFlight by hand instead, run `flutter build ipa --release` in `tv/` and send `build/ios/ipa/*.ipa` with
Apple's Transporter app. `Info.plist` declares `ITSAppUsesNonExemptEncryption` false (the
app uses only the system's HTTPS), so uploads skip the export compliance
question.

A test build asks its player once to share finished games. An Android app can't tell that it's
one, so a release adds its build to `site/testing.json`. Take a build off that list, and push,
before promoting it to production.

## Once, in App Store Connect

1. My Apps → + → New App: iOS, bundle identifier `com.creationix.lol`,
   SKU `lordsllewsac`. The App Store name must be unique across the store: it's
   "Lords of Llewsac", with the subtitle "Turn-based family strategy", and the name under the icon is "Llewsac".
2. Pricing and Availability: $0.99, no in-app purchases.
3. TestFlight tab: internal testers (members of the App Store Connect team) get a
   build as soon as it's processed. External testers join by email or a public
   link after the first build of each version passes Beta App Review, which
   asks for a description, contact email and the privacy policy URL
   (https://lol.creationix.com/privacy.md).

## Once, in the Play Console

1. Create app: name Lords of Llewsac, game, paid, and the declarations.
2. Fill the store listing and App content forms from `google-play/listing.md`.
3. Test and release → Closed testing: create a track (or use Alpha), add testers
   by email list or Google Group, and upload the `.aab` from the GitHub release.
   The first upload must be made in the Console; it enrolls the app in Play App
   Signing with the upload key above.
4. Add Android TV under Advanced settings → Form factors.

## GitHub secrets

CI signs with the same two secrets as Monkey Fist, set on this repository:

```sh
base64 -i ~/.android/monkey-fist-upload.jks | gh secret set ANDROID_UPLOAD_KEYSTORE -R creationix/lords-of-llewsac
gh secret set ANDROID_UPLOAD_PASSWORD -R creationix/lords-of-llewsac   # prompts for it
```
