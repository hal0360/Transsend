# CLAUDE.md

> **This is a Review Branch.**

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Overview

Transsend is a native iOS (SwiftUI) client for the **AMS / Tabral** server-driven forms-and-messaging platform. The server pushes **templates** (form definitions made of cards and fields), **lists** (lookup data), and a **config** (message views/filters). The user fills in templates to create **messages**, which are uploaded back to the server as protobuf over HTTP, with image/signature attachments uploaded separately to AWS S3. The entire UI is dynamic — there are no hardcoded forms; screens are rendered at runtime from server-supplied template definitions.

Bundle id `com.exodesk.transsend.Transsend`. Swift 5, deployment target iOS 17.4/18.6. Originally named "Tabral Test" / "AMS" — that legacy naming survives in file headers and type prefixes.

## Build, Run, Test

This is an Xcode project (`Transsend.xcodeproj`, **no** `.xcworkspace` / no CocoaPods — all deps are Swift Package Manager). The default scheme is `Transsend`.

`xcodebuild` requires full Xcode, not just Command Line Tools. On this machine `xcode-select` points at Command Line Tools, so prefix commands with `DEVELOPER_DIR` (no `sudo` needed). Alternatively switch globally once with `sudo xcode-select -s /Applications/Xcode.app/Contents/Developer`.

The only installed simulator runtime is **iOS 26.5** (iPhone 17 family / iPads); older-named sims like "iPhone 16" are rejected by the scheme. Use an iPhone 17 destination.

```bash
export DEVELOPER_DIR=/Applications/Xcode.app/Contents/Developer

# Build for simulator
xcodebuild -project Transsend.xcodeproj -scheme Transsend \
  -destination 'platform=iOS Simulator,name=iPhone 17' build

# Run all tests
xcodebuild -project Transsend.xcodeproj -scheme Transsend \
  -destination 'platform=iOS Simulator,name=iPhone 17' test

# Run a single test class / method
xcodebuild ... test -only-testing:TranssendTests/TranssendTests/testExample

# List available simulator destinations if 'iPhone 17' isn't found
xcodebuild -project Transsend.xcodeproj -scheme Transsend -showdestinations
```

A clean build pulls all SPM packages (Firebase, AWS SDK, SwiftProtobuf, Strongbox, CodeScanner) and takes a few minutes. The generated `Protos/*.pb.swift` files emit many benign SwiftProtobuf deprecation warnings (`init(dictionaryLiteral:)`, `emptyData`) — they don't affect the build and shouldn't be "fixed" by hand (regenerate the protos instead).

Most day-to-day work happens in the Xcode GUI (build/run with ⌘R, test with ⌘U).

**Tests.** `TranssendTests` (unit) is still an Xcode template stub; its deployment target was stuck at 17.4 while the app module is 18.6, so `@testable import Transsend` couldn't compile and `xcodebuild test` failed outright — it's now aligned at 18.6. `TranssendUITests` has a few real tests driving Settings (reachable from the login screen, so no credentials needed). Two things learned the hard way there:

- A `Form`/`List` renders lazily, so anything below the fold is **absent from the accessibility tree** until scrolled into view — `exists` is false, not just off-screen.
- Drive app state through UserDefaults launch arguments (`app.launchArguments += ["-AutomaticSync", "YES"]`) rather than tapping toggles; `@AppStorage` picks them up and the test stops depending on whatever the simulator kept from last run.

A build succeeding proves very little in this app — most defects here are runtime/layout. `xcrun simctl` (with `DEVELOPER_DIR` set) can install, launch, and screenshot, which catches launch-time and visual problems; it cannot inject taps.

## Architecture

### Three data layers (the key concept)

Data flows through three distinct representations. Understanding the boundaries between them is the single most important thing for working in this codebase:

1. **Wire types — `Ams_Protos_*`** (`Transsend/Protos/*.pb.swift`): swift-protobuf generated structs. **Do not edit** — regenerate them from the server repo's sources, `/Users/mike/Development/AMS/protos/src/main/protobuf/` (`common`, `messages`, `lists`, `mobile_protocols`, `device_config`, `templates`). The plugin must match the SPM `swift-protobuf` version in `Package.resolved` (1.32.0 at the last regeneration, 2026-09-25): build it with `swift build -c release --product protoc-gen-swift` from a copy of the checkout under DerivedData `SourcePackages/checkouts/swift-protobuf`, then `protoc --plugin=protoc-gen-swift=<built plugin> -I <protobuf dir> --swift_out=Transsend/Protos <the six .proto files>`. Homebrew's protobuf won't install on this machine (Intel brew, outdated CLT); Google's prebuilt `protoc-*-osx-universal_binary.zip` release works.

2. **Domain model — `AMS*`** (`Transsend/ZinModel/AMS*.swift`): runtime, in-memory domain objects (e.g. `AMSTemplate`, `AMSFormCard`, `AMSListCard`, `AMSTextField`, `AMSChoiceGroupField`, `AMSList`, `AMSMessage`, `AMSAttachment`). These drive the dynamic UI. Templates are a tree: `AMSTemplate` → cards (`AMSFormCard`/`AMSListCard`) → fields (`AMSField` subclasses) + commands (`AMSCommand` subclasses) + `VisibilityConfig` rules.

3. **Persistence — `Zin*` SwiftData `@Model`** (`Transsend/ZinModel/Zin*.swift`): `ZinMessage`, `ZinTemplate`, `ZinMessageView`, `ZinList`. These are the only types in the `modelContainer` (declared in `TranssendApp.swift`). They store the *serialized proto bytes* (`fullTemplate: Data`, etc.) plus denormalized summary parts for list display. To get a usable domain object you re-decode the stored bytes through `TabralSwiftProtoIO`.

**`TabralSwiftProtoIO`** (`Transsend/TabralSwiftProtoIO.swift`, ~1800 lines) is the central translation layer between layers 1 and 2 — every `Ams_Protos_*` ⇄ `AMS*` conversion lives here, as well as request builders (`templateDownloadRequest()`, `pushRequest()`, etc.) and response parsers. When the server protocol changes, this file changes.

### App state and networking

- **`ZinData`** (`Transsend/ZinUtil/ZinData.swift`) is the `@MainActor @Observable` god-object holding app state, the SwiftData `modelContext`, and the login/navigation state. It owns all the server-sync methods: `getTemplates()`, `getLists()`, `getMessages()`, `getConfig()`, `uploadMessage(...)`, plus AWS S3 attachment upload. It's injected app-wide via `.environment(zinData)`. Sync methods replace stored data only after a successful, parsed response — a failed or offline sync keeps what is there. `syncAllInOrder()` (launch/sign-in and Sync All) runs templates → lists → config → messages and stops at the first failure, as Android's `loadTemplatesAndListsInOrder` does; message rows store their summary/title text when saved or downloaded (`summaryText`/`titleText`), so messages must arrive after their templates and lists.

- **`ZinUrl`** (`Transsend/ZinUtil/ZinUrl.swift`) is networking. `zinSession(endPoint:requestData:)` is the main async POST helper (protobuf body, `application/binary`). Endpoint codes map to `/g2/{code}`: `tg`=templates, `dl`=download messages, `ld`=lists, `cg`=config, `pm`=post message, `pr`=push register, `a`=login/auth, `awsToken`. Host/port/SSL are read from `@AppStorage` at call time (defaults `g.ams.io:443`, SSL on), so the server is user-configurable in Settings. `logglyLog(...)` ships logs to Loggly (toggled by `RemoteLogging`).

- **Auth/session**: device credentials (`AMSDeviceId`, `AMSNumericDeviceId`) are stored in the keychain via **Strongbox**. Login state derives from their presence (`ZinData.isNowLogIn`).

- **Logout does not delete data.** `logout()` clears the keychain credentials and username, nothing more — signing back in with the same device restores the templates, lists, messages and unsent drafts already there. Wiping is deliberate and separate: `resetLocalData()`, exposed as *Reset Local Data* in Settings (which then signs out), and called automatically by `claimSession(deviceKey:)` when a **different** device identity signs in, so a shared device doesn't hand one user's messages to the next. The owning identity is tracked in `@AppStorage("DataOwnerDeviceId")` — not the keychain, which logout clears. `resetLocalData()` clears the navigation path first: routes hold references to the models being deleted, and reading a deleted SwiftData model traps. `flushOutbox()` returns early unless signed in, since queued sends now outlive a logout.

### Persistence and schema

The store is opened by `ZinStore.makeContainer()` (`ZinModel/ZinSchema.swift`), not the `.modelContainer(for:)` shorthand — that shorthand traps on failure, which would make an unresolvable migration a launch loop for every user with delete-and-reinstall as the only escape. Instead it falls back to an **in-memory** store so the app still runs, leaves the file on disk untouched so a later build can recover it, and surfaces a message the app shows as an alert.

`ZinSchemaV1` pins the current shape via `VersionedSchema`, with `ZinMigrationPlan` ready for stages. Adding an optional property or one with a default migrates implicitly; **renames, type changes, new non-optional properties and uniqueness changes do not** — those need a `MigrationStage`. No explicit store URL is set, deliberately: naming one would orphan the data existing installs already have at the default path.

Attachment bytes (photos, signatures) live in files under Application Support, one per attachment (`ZinAttachmentFiles`), with the `ZinMessage` row naming them; bytes older builds kept inline in the row are moved out lazily, and are never dropped before the file is written and read back.

An app update keeps the store, UserDefaults and keychain. A delete-and-reinstall keeps only the keychain, so the app can open already signed in with an empty database.

### UI flow

- `TranssendApp` (`@main`) wires the `AppDelegate` (Firebase + push), creates `ZinData`, and declares the `modelContainer`.
- `RootView` switches between `MainPageView` (logged in), `LoginView`, and `RegisterView` based on `ZinData` flags. It triggers a foreground message sync on `scenePhase`/push-counter changes.
- `MainPageView` is the message list, hosting the app's single `NavigationStack` bound to `zinData.path` (a `NavigationPath`). Navigation is **value-based**: push `Route` enum cases (`.templates`, `.templatesDetail`, `.lists`, `.listDetail`, `.settings`, …) and resolve them in the central `.navigationDestination(for: Route.self)` switch. `zinData.backToRoot()` clears the path.
- **`Transsend/ZinUIs/`** is the dynamic form-rendering engine — one `*View`/`*FieldView` per template construct (`ZinTemplateDetailView`, `ZinFormCardView`, `ZinTextFieldView`, `ZinChoiceGroupFieldView`, `ZinListView`, `ZinSignatureView`, `ZinCameraView`, etc.). These read `AMS*` domain objects and render/edit them. `VisibilityConfig` drives conditional show/hide of fields.

### External dependencies (SPM)

- **firebase-ios-sdk** (`FirebaseMessaging`) — push notifications (FCM token stored in `@AppStorage("fcmToken")`, registered server-side via the `pr` endpoint).
- **swift-protobuf** — wire format.
- **aws-sdk-ios-spm** (`AWSCore`, `AWSS3`) — attachment uploads. Auth via Cognito + a custom `DeveloperAuthenticatedIdentityProvider`; multipart upload to bucket `ioamsattachments`, keyed `<messageExternalId>/<attachmentExternalId>`.
- **Strongbox** — keychain wrapper for device credentials.
- **CodeScanner** — barcode/QR scanning for "scannable" text fields.

## This is a message-driven system

The single most important rule, and it is not obvious from the code:

> The template is a **formatter**. The list supplies data. The unit of state is the **individual message**. A message must never be able to see another message's data.

`AMSTemplate` is a class holding live mutable form state — every field's value plus each `AMSMetaData.stringValue`. Caching one instance per templateId and reusing it across messages therefore leaks one message's data into the next, and because `ZinMessage.saveItems` serialises metadata into the outgoing message, the leaked values get **sent to the server** as if the user had typed them.

So: **every path that opens a message decodes a fresh `AMSTemplate` from the stored proto for that message alone** (`MainPageView.openMessage`, `ZinTemplateView.composeNew`). Both build the template on tap and are `Button`s rather than `NavigationLink`s, because a link's value is built during body evaluation and would re-decode on every render. `amsTemps` arrays remain only as read-only catalogues for rendering rows (name, settings, summary parts) — never handed to a detail view. List-card entries are already per-entry instances and are the one place a prebuilt template is passed, with a nil message.

## Conventions and gotchas

- **"Parsed but ignored" is the dominant bug class here.** The proto decodes into an `AMS*` property correctly and then nothing ever reads it, so the feature looks implemented from the model layer and is silently dead in the UI. Found so far: status visibility rules, most remote-load command fields, `AMSListField.displayItems`, `ZinList.noSelectionMessage`, `AMSTemplate.defaultData`. When something server-configured doesn't appear, grep for the property name across `ZinUIs/` before suspecting the parser. Watch for the mirror-image trap too: over-strict parse guards silently drop whole objects (a remote-load command with no `dataId` was discarded entirely by `if c.hasDataID`).
- **The Android client is the behavioural reference.** `/Users/mike/Development/AMS-Android/` — `io/ams/iteractor/rest_client/APIService.java` for endpoint codes, `io/ams/io/AMSIO.java` for parsing, `ui/EditMessageUtils.kt` for command dispatch, `ui/AMSUIListField.kt` for list-field display precedence, `parser/ParserUtils.java` for summary rendering. Check it rather than guessing at server semantics.
- **`SystemEnums`** (`TranssendData/SystemEnums.swift`) is the home for tunable constants — endpoints, default strings, and `SystemEnums.UI` for heading weights (`normal/medium/semibold/bold/bolder`) and colours. Keep it Foundation-only; the SwiftUI mapping lives in `ZinColors`. An empty hex means "use the system default colour" rather than forcing a literal black. Colours must work in **dark mode** (the app follows the system, as Android does): use a `SystemEnums.UI.Hex(light:dark:)` pair mapped through `ZinColors.adaptive`, never a fixed white/black on text, rows, boxes or borders — `DarkModeTests` scans the sources and fails on one. Only the signature pad and its thumbnail stay white (paper, as on Android).
- **The Xcode project has no filesystem-synchronized groups**, so a new source file must be registered in `project.pbxproj` by hand (four places: `PBXBuildFile`, `PBXFileReference`, the group's `children`, and the target's `Sources` phase).
- **Prefixes encode the layer**: `Ams_Protos_*` = wire (generated, don't touch), `AMS*` = domain, `Zin*` = persistence/UI/util. Keep new code in the right layer and convert at the `TabralSwiftProtoIO` boundary rather than mixing.
- **Settings are stored in UserDefaults but acted on through `ZinSettings`** (`ZinUtil/ZinSettings.swift`), which checks managed app configuration first — read a setting through it, not through the raw `@AppStorage` key. Keys: `Hostname`, `PortNumber`, `SSLSecurity`, `DebugLogging`, `HttpLogging`, `RemoteLogging`, `CompressImage`, `CompressPercent`, `AutomaticSync`, `SyncInterval`, `fcmToken`, `Username`.
- `ZinData` is `@MainActor`; its network methods are `async` and spawn `Task`s — be mindful of main-actor isolation when calling them.
- `Transsend/GoogleService-Info.plist` (Firebase config) is committed and required to build/run.
- There is dead/commented-out code throughout (alternate AWS token flows, old `zinSessionOld`, old notification handlers). Prefer the active code paths; don't resurrect commented blocks without reason.
