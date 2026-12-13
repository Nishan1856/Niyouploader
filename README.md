# NIYOUploader

An iOS ZIP-based resource uploader inspired by the workflow of LONG ML SKIN.

## Current project status

This repository contains an initial SwiftUI app scaffold and a GitHub Actions workflow that builds an **unsigned IPA** on a macOS runner.

### Included in this initial build
- ZIP pack selection through the iOS Files picker
- ZIP extraction into app-managed staging storage
- User-selected destination folder access
- Backup of files that are replaced
- Apply extracted files to the selected accessible folder
- Restore backed-up originals
- Local applied-pack history
- iPhone and iPad layout

### Important iOS limitation
On a normal, non-jailbroken iOS device, an app cannot directly browse or modify another app's private container. NIYOUploader therefore operates only on folders that iPadOS explicitly grants it access to. This initial scaffold does not claim direct access to Mobile Legends: Bang Bang's private data.

## License-free design
NIYOUploader does not implement a license manager, activation keys, license login, expiry validation, license heartbeat, or license-server verification.

## Build
1. Open the **Actions** tab.
2. Select **Build NIYOUploader IPA**.
3. Tap **Run workflow** (or push a commit to `main`).
4. Download the `NIYOUploader-unsigned-IPA` artifact from the completed run.

The artifact is unsigned and must be signed with a valid Apple development certificate before installation. The workflow uses XcodeGen and ZIPFoundation.

## Next development work
- Add complete applied-file manifests so restore can also remove files introduced by a pack.
- Add GitHub release asset browsing and downloads.
- Add theme and language settings.
- Add robust folder scanning and safer ZIP path validation.
- Validate the build on the GitHub macOS runner and fix any compiler or packaging issues.

