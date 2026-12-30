# Android parity — progress

Status as of **2026-09-29**. **All 25 packages, the completeness sweep and the residual fixes are done.** Packages 1–20 are in commit `e3cc5c5` "Parity" (tracked files only — its ~36 new files were never added); everything from 2026-09-28/29 is **uncommitted** on top, on branch `android-parity-commands-autodelete`. See *Final pass (2026-09-28/29)* below.

Android (`/Users/mike/Development/AMS-Android/`) is the gold standard. This file supersedes the open items in `AndroidParityGaps.md` (2026-09-16).

## How we got here

1. **Crash (2026-09-24).** On 2.03, *3. Daily Timesheet* → *Timesheet Entry* → **Insert New** killed the app. The child template ("Timesheet Hour Entry") registers `calculateHours` but carries no JS; only the parent defines it. 2.03 passed the child's nil `jsFunctions` to `JSContext.evaluateScript`, which segfaults.
   - **App fix:** one guarded `ZinJSON.evaluate`, entries run in the root's full script scope, Insert New goes through `prepareAsNewEntry`, and the date field was rewritten to Android parity.
   - **Server workaround for 2.03 users:** copy `calculateHours` into the child template's JS. Hrs Total still shows 0.00 on 2.03.
2. **Audit (2026-09-25).** A multi-agent audit of JS, commands, every field type, list cards, field sets, the form lifecycle and the parser found **301 verified gaps**, each adversarially checked against both codebases. The planner merged 59 duplicate groups and set aside 12 Android-bug candidates, leaving **289 findings in 25 ordered packages**.
3. **Protos regenerated (2026-09-25)** from `AMS/protos/src/main/protobuf` with a `protoc-gen-swift` 1.32.0 built to match SPM (see `CLAUDE.md`). Purely additive: `strict`, `showCharactersRemaining`, Message type UPDATE/CANCELED, `canceledMessageIds`, view `grouping`, `showAsChips`, `icon`, `showInToolbar` and more.
4. **Implementation (2026-09-25/26).** One package at a time: implementer, then an adversarial reviewer who fixes what it finds, keeping the build green and unit tests passing throughout. The run stopped when the session ended, during the review of package 20.

## Package status

| # | Package | Scope | Findings | Status |
|---|---------|-------|---------:|--------|
| 1 | `crash-hardening` | Crash-risk hardening (JS numbers/dates, range bounds, deleted models, choice index, camera, PhotosPicker, retain cycles) | 14 | Done (implemented + reviewed) |
| 2 | `item-roundtrip` | Message item round-trip: guarded wire decode, MAP storage, unowned and type-mismatched items, metadata raw items | 6 | Done (implemented + reviewed) |
| 3 | `received-messages` | Received messages: incoming status, UPDATE merge, cancellations, list timestamp and icons, tokens, local notifications | 8 | Done (implemented + reviewed) |
| 4 | `sync-post` | Sync and post robustness: no wipe on failed sync, HTTP status on post, modifiedData merge, catalogue rebuild | 4 | Done (implemented + reviewed) |
| 5 | `listcard-model` | List-card entries in the model: load-time hydration, single source of truth, message-state inheritance, missing-child handling | 10 | Done (implemented + reviewed) |
| 6 | `text-values` | Text fields: stored vs typed value, read-only, type default, input filters, keyboards, strict/counter, Next, scan, live buttons, linkified display | 20 | Done (implemented + reviewed) |
| 7 | `dynamic-fields` | Dynamic fields: realDataId (valueDataId) storage and events, dynamic choices from choicesDataId, dynamic choice-group send, empty choices | 7 | Done (implemented + reviewed) |
| 8 | `open-render-lifecycle` | Message open and card render lifecycle: creation-only defaults, CREATE/REPLY order and choice, per-card date/choice/range defaults, render-time value-change JS, visibility transitions | 24 | Done (implemented + reviewed) |
| 9 | `listfield-identity` | List-field values: applyValue list branch, typed identity everywhere, missing-item state, draft re-resolve, JS assignment | 8 | Done (implemented + reviewed) |
| 10 | `dynamic-lists` | Dynamic lists (listType DYNAMIC): store, send and restore the whole selected row as a MAP | 2 | Done (implemented + reviewed) |
| 11 | `js-bridge` | JS bridge: result type coercion, data/merge/delete handling, msgData presence, one-context dispatch, recursive root scope, done-change events | 19 | Done (implemented + reviewed) |
| 12 | `media-signature` | Media and signature: stable attachment ids, draft attachment persistence, video/file parity, button rules, signature pad background/orientation/actions, received and remote-load attachments, read-only and label polish | 17 | Done (implemented + reviewed) |
| 13 | `setvalue-toolbar` | Set-value command, partial-send copies, entry command menus, and Send/Resend/Retry toolbar parity | 16 | Done (implemented + reviewed) |
| 14 | `remote-location-call` | Remote load (request, required check, merge, events, texts), location stamps and message location, call command | 19 | Done (implemented + reviewed) |
| 15 | `validation-rules` | Validation (text methods, emptiness, parse checks, messages, report, link validateCurrentCard) and visibility-rule parsing and typed evaluation | 16 | Done (implemented + reviewed) |
| 16 | `autosave-settings` | Auto-save and exit handling (discard dialogs, change baseline, periodic and background saves) plus settings defaults, managed config, auto sync and template grouping | 10 | Done (implemented + reviewed) |
| 17 | `summary-parserutils` | ParserUtils port: one summary renderer for message rows, list rows, list-field text, initial filter and remote-load results | 14 | Done (implemented + reviewed) |
| 18 | `form-structure-tabs` | Form structure: showCardsAsTabs, card titleItems and TAB_NAVIGATION, horizontal field sets, stable field/command order, text uiStyle | 13 | Done (implemented + reviewed) |
| 19 | `template-links` | Template links: parse guards, conditional evaluation, and linked sub-forms stored as MAPs with Android's toolbar, back, JS, command and status rules | 11 | Done (implemented + reviewed) |
| 20 | `list-chooser` | List chooser: categories and preselection, empty states, typed per-column search, ordering, item style/HTML, prompts, row taps, record detail | 11 | Done (implemented + reviewed, 2026-09-28) |
| 21 | `listcard-noedit` | allowEdit=false list cards and entry forms: push-on-add, entry rows, delete confirmation, sort, search, back validation with Ignore | 10 | Done (implemented + reviewed, 2026-09-28) |
| 22 | `show-list-selection` | showListSelection: add list-card entries by multi-picking list rows | 2 | Done (implemented + reviewed, 2026-09-28) |
| 23 | `inline-embedded` | Inline (allowEdit) and embedded list-card entry rendering: expanded entries, Android label rules and accessories, flat embedded entries, read-only visibility | 11 | Done (implemented + reviewed, 2026-09-28) |
| 24 | `table-mode` | displayAsTable list cards (standalone and embedded) and links to embeddable list cards | 3 | Done (implemented + reviewed, 2026-09-28) |
| 25 | `field-views` | Field view presentation: choice groups (switch, popup, read-only, checkboxes/radios, horizontal), date pickers, range row, leading icons, label hints, button visuals | 14 | Done (implemented + reviewed, 2026-09-28) |

**Still to do:** nothing from the plan. Open decisions for Mike are listed under *Final pass*.

## Final pass (2026-09-28/29)

**Mike's rulings (2026-09-28):**
- **JS events inside list-card entries (#20, #21, #239, #267):** "try to run local if not local then try parent for event else do nothing." Implemented once in `AMSTemplate` (`JSEvent`, `jsEventHandler(for:displayed:)`, `raiseJS`), with `EnvironmentValues.displayedForm`. The walk stops at the form on screen, so an entry opened as its own screen doesn't reach the root (as Android) — Mike asked whether it should (open question 10 below).
- **#257 direct template links:** match Android — sub-form data at key 0 (`ZinTemplateLinks.directLinkKey`). **To investigate with the server team:** the gateway maps `LinkCommandDataElement` by `lc.getDataId` (AMS DataElements.scala:85).
- **Keep iOS** for #84, #165, #241, #243, #266, #245, #247.
- **As Android (unchanged):** #125 video/file never take a value; the Send/Reply/Resend/Retry toolbar; #278 upgrade purge.

**Work done:** list-chooser review (record decoded outside body, lists screen sorted by name); the `mike-decisions` package; packages 21–25; a read-only completeness sweep of all 289 findings plus the 5 decision items (285 DONE, 7 PARTIAL, 2 QUIRK); an open-items consolidation (32 FIX) and a quirk audit (16 Android behaviours that had been skipped without clear harm → copied); seven residual groups (value typing, shared value slots, attachments, sync/outbox, message list, UI behaviour, visual); a final verification (50/52 refs DONE) and regression hunt, whose findings were fixed in a last group:
- **2.03 upgrade:** 2.03 stamped `replyToId` = the task's own `externalId` on every download, so `markLegacyIncoming` had been turning every 2.03 received task into an editable draft. Now recognised by that self-reference (`isLegacyDownload`, new flag `LegacyDownloadsMarked`); partly sent 2.03 tasks go back to being the received task.
- **First sync order:** `ZinData.syncAllInOrder()` downloads templates, lists, config, then messages, stopping at the first failure (Android `loadTemplatesAndListsInOrder`), so stored row text isn't "Template Missing".

**Notable behaviour changes since e3cc5c5** (all Android parity): values keep their wire type (INT at a text field stays INT, LONG stays LONG, no ISO-date parsing, range is Int32, DATE of 0 is a real value); fields sharing a value slot share one value; a loaded INT_LIST is kept as it came; attachment bytes now live in files (Application Support), migrated lazily from the SwiftData row; sent photos are kept so a resend re-uploads them; Android's automatic skip of stuck attachments and its three Message Sending Options settings; a 5-minute unsent-message flush and `BGAppRefreshTask` background sync; a session generation so a sign-out/claim discards in-flight responses; message rows show a summary/title stored at save time (`summaryText`/`titleText`); one keyboard focus chain per screen; table mode, inline and embedded entry rendering, list selection add, allowEdit=false entry forms.

**Mike's rulings on the open decisions (2026-09-29):**
1. Set-value on a read-only (received/sent) message: **as Android** — nothing is saved or sent, and the form closes.
2. Editable text labels: **keep iOS** (label above the box, red "(*)"). Android has no label above an editable text field (floating hint, "* Required" helper, red " *").
3. Completed list-card row marker: **keep iOS** (green tick). Android now shows only an indent.
4. Table header/row lines: **yes, lines** (as iOS draws them).
5. Popup choice groups: **both** — Settings → UI → *Full-width Popups* (off by default = iOS compact menu; on = Android's full-width spinner look; managed key `AMSFullWidthPopups`). Done.
6. Photo viewer pinch-zoom: **keep** (Android has none).
7. Video fields' Capture/Select: **keep hidden** (Android shows buttons that do nothing).
8. List id typing: **keep iOS for now** — see *Deliberate differences* below.
9. Launch screen and app stay portrait; the signature pad rotates to landscape for a wide signature.
10. JS fallback from an entry opened as its own screen: **as Android** — it stops at that screen.
Also asked for: username/password fields must not auto-capitalise.

**Deliberate differences from Android (keep in mind when comparing the two apps):**
- **List id typing (#8).** iOS matches an id against a list's rows by its text and re-types it to the list's identity type, so a STRING "11" (or a LONG) at an INT-keyed list resolves to the row and is sent as INT 11. Android's typed lookup (ListsManager.java:118-127) finds no row, shows "Item Missing From List." and sends the id back with the type it came with. iOS does this because the server joins on the typed id (commit 2961d58). Revisit if the server team says the held type must be preserved.
- **Labels and required markers (#2).** iOS: label above the field with a red "(*)". Android: floating hint, "* Required" helper under the box, red " *".
- **Completed-row marker (#3):** iOS green tick; Android indent only.
- **Photo zoom (#6):** iOS has pinch-to-zoom and pan; Android fits only.
- **Video fields (#7):** iOS hides Capture/Select; Android shows buttons that do nothing.
- **The seven Android-bug candidates** (#84, #165, #241, #243, #266, #245, #247) keep iOS behaviour; dynamic choice groups send every selected label (#183/#209); Appendix C lists the smaller ones.
- **Direct template links (#257)** match Android (key 0), but the gateway maps by `lc.getDataId` — to investigate with the server team.

**Added 2026-09-29 (after c25dcf2):**
- **Concertina layout** (Android `7514c9f6`, on `origin/GRADLE_9_PRODUCTION` — not in the local `GRADLE_9_LockOut` checkout): Settings → Display → *List Table Layout* (Table / Concertina, default Table) and *Open All Concertina Sections* (default off), as Android; applies to every displayAsTable list card, embedded or on its own screen (`ZinListCardConcertinaView`). Embedded tables now take the field's label as their title. Full-width Popups moved into Display. Android gives these two settings no MDM control, so neither does iOS.
- **Dark mode:** users reported unreadable text — form rows had a fixed white background under system (white) text. The app follows the system appearance like Android; colours are light/dark pairs, light mode is pixel-identical, and the logo has a dark variant. A template that sets text colour #000000 is black-on-black in dark mode on both platforms.
- `origin/GRADLE_9_CHILDLISTS` "Add in child lists full forms" (`94bd3b0c`) was ported in 2.05 as the first form card per concertina section.

**Added 2026-10-03 — Android `86e7dd0d` "Run full child forms, buttons and JS inside list card entries" (GRADLE_9_CHILDLISTS, 4.5.0/179):**
- Concertina sections and flat embedded entries draw each entry as its **full child form**: every form card of `displayableCards` in card order, field sets, each card's command buttons, card visibility rules, and the card's name as a bold heading when the child has more than one card (`ZinEntryChildForm`, `AMSTemplate.childFormCards`). Every one of those cards is built and live (`buildAsChildForm`), so Next and the build lifecycle cover them all. The `embedded` field layout context is gone: a flat entry now lays out as a form (field sets group).
- **Tables** get an extra end column holding the entry's command buttons, grouped per card so card visibility applies, with an empty heading cell (`ZinListCardTable.hasCommandColumn`).
- **Command buttons in an entry act on the entry** (`ZinCommandAction`, `arrangeEntryCMD`): set-value-and-send writes into the entry while validation and the send stay the screen form's; call reads the entry's number; location stamps the entry; trigger-event raises on the entry. Link and remote-load commands from an entry are ignored and logged, as Android.
- **Named events climb past the screen** (`JSEvent.climbsScreens`): a button field's or trigger-event command's event that no template on the screen handles goes on to the form the screen was pushed from (an entry's owner, a sub-form's linking form), up to the message's root, as Android's `recordStack` parent chain. This supersedes ruling 10 for named events only.
- **Kept iOS, by ruling (2026-09-28, reaffirmed 2026-10-03: "child first, if not child then parent"):** a *value change* (or remote-load / link / tab event) that an entry doesn't handle still falls back to its parent up to the form on screen. Android now runs these on the entry only, with no fallback.
- Already matching before this: lists inside an entry add into that entry (each entry is its own template instance); trigger-event commands in a list card's own menu run on the form (#20). Android's `ReplaySubject` skip and attached-view checks fix Android-only problems; nothing to port.

**Other open items:** FCM pushes must be silent `content-available` pushes (server team). `BGAppRefreshTask` timing is up to iOS, so Android's exact background cadence can't be matched; the foreground 5-minute flush does match. Tap-driven flows (keyboard Next on the phone pad, taps within a shared Form row, tab picker, link buttons) have no automated coverage — `simctl` can't tap and `TranssendUITests` can't start on this machine. A date-and-time field with a value wraps each "Set" to "Se/t" at iPhone 17 width (pre-existing layout, left for Mike). Devices that ran the interim dev-build partial-send fix-up keep 2.03 partly-sent tasks as reply drafts (no shipped build ran it).

## Build and tests at time of writing

**2026-09-29:** build green; `TranssendTests` 649/649 after the 2026-09-29 rulings (638/638 confirmed independently before them); the app installs and launches on the iPhone 17 simulator. The 2026-09-26 figures follow for history.

Checked 2026-09-26 on the working tree as the interrupted run left it:

- **Build:** green.
- **Unit tests:** `TranssendTests` **418/418 passed**, on the iPhone 17 simulator (iOS 26.5).
- **UI tests:** `TranssendUITests` not run; its runner fails to initialise on this machine (`Timed out waiting for AX loaded notification`), which is an infrastructure problem, not the code.

The interrupted list-chooser reviewer therefore didn't leave the tree broken. Its partial edits, if any, are unreviewed.

## Decisions needed from Mike (2026-09-26 — ruled on or re-asked; see Final pass)

Raised by implementers and reviewers:

- **Video and file fields (#125).** These now match Android, so they never take a value, and a *required* video or file field can never be satisfied. Keep that, or make them actually upload, which goes beyond Android?
- **Toolbar change (setvalue-toolbar).** Send, Reply, Resend and Retry now sit on the bar as on Android, with a paperplane Send. The before/after renders were in the old session scratchpad and are gone. Approve from a device run before committing (UI-change-scope rule).
- **A full send started inside a list-card entry validates only the entry form,** not the root. This is copied from Android (`CardManager.java:478-481`), but it lets a message with empty root fields go out.
- **Received tasks from older builds are now purgeable** (status IN), with openedDate as the expiry clock. The first sync after upgrading can delete tasks opened longer ago than the expiry setting (#278).
- **Direct template links (#257).** Android devices store sub-form data at key 0; iOS keys by `cmd.dataId`, matching the gateway. Should iOS also read key 0 when `dataId` holds nothing?
- **Horizontal field sets** (form-structure-tabs) share one white row with no dividers between inputs that have no outline. Check visually.
- **`Info.plist` now lists landscape** (signature pad orientation). Check that the launch screen doesn't flash landscape when the phone is held sideways at launch.
- **Server team:** FCM data pushes must be silent `content-available` pushes (`apns-push-type: background`), or iOS won't wake for them.
- **The 12 Android-bug candidates below:** keep iOS's behaviour (current) or copy Android.

## Android-bug candidates (Mike ruled 2026-09-28; see Final pass)

- #20 — While a list card is the current card, Android's processEvent looks root-partition events (NAMED from action commands, post-remote-load VALUE_CHANGE, set-value, jsDone changes) up among the list card's entries, finds none and runs no JS (EditMessageUtils.kt:716-754). This is a partition-id lookup accident; copying it would silently skip JS the template asked for.
- #21 — In embedded entries only text fields carry embeddedListCardField (AMSUI.kt:239, AMSUITextField.kt:472-474). Choice, date, media and list changes therefore run the parent's VALUE_CHANGE on parent data, and the child's own actions (e.g. calculateHours on a date change) never run. This is incomplete event plumbing that silently drops JS; the auditor also flagged it as an Android bug.
- #239 — This is the same routing accident in embedded tables. AMSUITable builds every cell with embeddedListCardField=null, so every cell (text included) runs the parent's actions on parent data, and the entry's own value-change JS never runs.
- #267 — At depth 2+, Android resolves the embedded card with the non-recursive cardWithId (AMSTemplate.java:559-566). Grandchild text edits run no JS, and other types run the displayed form's actions against the wrong data. This is accidental and silently drops or misroutes JS.
- #84 — Android never sets SeekBar.min, so a range with a positive minValue still lets the user pick and send 0, a value outside the template's declared range (AMSUIRangeField.kt:21, 56-61). The auditor calls it an Android defect; copying would send out-of-range data.
- #165 — CardManager.listCardContainsInvalidData falls through to 'hasMin && minEntries > 0 -> invalid' for any embedded non-table card (CardManager.java:564-600). Such a message can never pass validation or be sent.
- #241 — listFieldView takes no isEditable, and the date long-press clear is ungated (AMSUIListField.kt:93-111; AMSUIDateField.kt:69-86, 141-158). Android users can change list selections and clear dates on received and sent read-only messages, which lets them edit messages that should be read-only.
- #257 — Direct template links store sub-form data at key 0, because the TEMPLATE LinkCommand constructor never sets targetCardId and that value is passed as the dataId (AMSLinkCommand.java:40-45; EditMessageUtils.kt:1425, 389-390). Every direct link in a scope shares and overwrites one slot, and the gateway maps the link's own dataId. That corrupts and loses data.
- #243 — Android's inline recycler editor has no branch for button fields or embedded list cards: the 'else -> errorTextView' is evaluated but never added (ListCardRecyclerFragment.kt:446-553). Buttons become dead labels and nested embedded cards vanish. This is an unimplemented branch, and copying it would remove working iOS features.
- #266 — This is the same unimplemented recycler branch as #243 (ListCardRecyclerFragment.kt:400-552). Copying it would hide nested embedded list cards (grandchild entries become invisible and uneditable inline) and kill buttons. The verifier notes the error view was left out on purpose, not built as a feature.
- #245 — The inline editor reads only static label, required and editable attributes (ListCardRecyclerFragment.kt:439, 610, 702) and ignores editableDataId, labelDataId and requiredDataId, which the form path honours. Copying it would make fields that the template locks through editableDataId editable inside inline entries.
- #247 — The inline editor's range listener and list Clear write the value but raise no ValueChangeEvent (ListCardRecyclerFragment.kt:1686-1695, 1816-1827), while the form-path listeners do. Dependent calculation JS and visibility never run, so stale computed values are sent. These JS events are dropped by accident.

The implementers and reviewers noted many more small deliberate differences; they're listed per package in Appendix C.

## Known open items (2026-09-26 highlights — addressed in the Final pass)

The full per-package lists are in Appendix B. These cut across packages or matter most:

- **Remote-load double JS.** A remote-load merge can run a field's value-change JS twice: `mergeRemoteData` leaves no programmatic-write marks, so the views' `onChange` fire again after `onJSvalues`. Reported by four reviewers.
- **TAB_NAVIGATION on open.** iOS still fires it for the root card when a message opens; confirmed with a probe. Owned by form-structure-tabs, so check it in the completeness sweep.
- **Data typing mismatches.**
  - `applyValue` stores an Int at a text field as the STRING "5"; Android keeps the INT.
  - Metadata JS writes stay typed; Android stores Strings only.
  - `dictionaryFromProtoData` decodes LONG as Int, so small LONGs come back as INT.
- **Fields sharing one value slot.** Two dynamic fields with the same `valueDataId` (or none) share one slot on Android; iOS keeps a value per field.
- **No periodic outbox flush.** Android's 5-minute `UnsentMessagesJobService` has no iOS counterpart. A retry started during a running flush waits for the next trigger.
- **Attachments on resend.** Photos and signatures are discarded after a successful send, so a resend sends uuid references only. Android re-uploads them.
- **Draft photo storage.** Draft photo bytes live in the SwiftData row (`storedAttachments`). Consider `@Attribute(.externalStorage)`, which is a schema change.
- **Location prompt blocks the main thread.** `ZinTemplateDetailView.onAppear` calls `LocationManager.checkLocationAuthorization()` on every open, and it blocked for about 10 s on the simulator the first time.
- **Untested UI flows.** Tap-driven flows (keyboard Next, tab picker, link buttons, swipe-back from sub-forms) have no automated coverage: `simctl` can't tap, and the UITests runner fails to initialise on this machine.
- **`CLAUDE.md` is out of date on settings:** they are now read through `ZinSettings`, which checks managed app config first.

## How to resume

The plan is finished; only Mike's open decisions remain. Durable data is in `~/.claude/projects/-Users-mike-Development-Transsend-IOS/parity-data/` (`audit.json`: the 301 verified findings, `confirmed[n].id == n`; `plan.json`: the 25 packages). The 2026-09-28/29 workflow script is `~/.claude/projects/-Users-mike-Development-Transsend-IOS/bd8bd3d0-d75b-4b50-8c83-cdd2baf32e59/workflows/scripts/parity-finish-wf_5d2acbf8-9c7.js` (args: `packages` for plan keys, `groups` for residual work lists, `dispatchNote`); its residual work lists were in that session's scratchpad and are summarised in *Final pass* above.

## Appendix A — What each package did (implementer summaries)

### `crash-hardening`

I implemented every finding in the crash-hardening package. The unit suite passes: 52 tests, 13 of them new, run with -only-testing:TranssendTests on the iPhone 17 simulator. The app also installs and launches on that simulator, reaching the login screen with no crash.

(a) JS numbers and dates [#0 #59 #118]
- I added two helpers in ZinJSON: `nonisolated static epochMillis(Date) -> Int64?` (nil unless the value is finite and under 9.2e18) and `int32(Any) -> Int32?` (only a finite, whole NSNumber that fits Int32 exactly, never a boolean).
- A range field now takes a JS value only through `int32`. Strings, fractions, NaN and ±Infinity are dropped, as Android's `instanceof Integer` rule does.
- A date field accepts only a Date. An Invalid Date sets longValue to 0. JS numbers and strings are now ignored, as Android's jsToJava throws on them and skips them. Before this, iOS took a number as epoch milliseconds.
- `stringify` turns an Invalid Date into "".
- `AMSMetaData.set(fromJS:)` converts with Int32(exactly:) or Int64(exactly:) behind an isFinite guard. NaN, Infinity and 1e20 fall back to DOUBLE with the number's string form, and an Invalid Date leaves the existing value in place.
- Defence in depth:
  - `ZinSetUp.stringValue` uses `Int(exactly:)` on the rounded value, or "".
  - `saveItems` uses `Int32(exactly:)` on the rounded value, or the initial value.
  - `currentData` does the same.
  - `AMSTemplate.applyValue` takes a range Int only if it fits Int32 exactly.

(b) Range bounds [#1 #58 #170 #204]
- An absent maxValue now parses as 0, not 5, matching Android.
- ZinRangeFieldView builds the Slider only when max > min. Otherwise it shows only the value Text. The Slider's binding clamps into the bounds when read, so the stored value is not rewritten.
- New `AMSRangeField` properties `boundsAreOrdered`, `hasSlidableRange` and `valueIsInBounds` guard `getValidate` and `applyDefaultOnVisible`. With min > max they no longer flag an error or reset the value.
- minValue is still enforced (Android bug #84 is not copied), and the range row layout is unchanged.

(c) A list sync deleting the ZinList an open screen reads [#89]
- The routes are now `.listsIndex(listId: Int64, AMSListField?)` and `.listDetail(listId: Int64, ListItem, Bool)`.
- ZinListIndexView and ZinListDetailView look the list up with `getListByNumeric` on each use. When it is gone they show Android's "List Not Found", which I added as `SystemEnums.DefaultStrings.ListNotFound`.
- Chooser rows now carry their label and summary text worked out in advance, so drawing a row never reads the model.
- `ZinData.listsVersion` is bumped by getLists on every exit path (a `defer`). The index view rebuilds its rows when it changes, and the detail view reads it so it redraws.
- ZinListFieldView and ZinListView pass the numeric id.

(d) Multiple choice [#117]
- The ForEach now iterates `choices.indices`, through a Binding that reads past the end of boolArrayVal as "off" and resizes it to the choice count in a single assignment before writing.
- boolArrayVal is sized to the choice count in the field's init, in clearFields (it used to be emptied) and in populateFields (built whole, then assigned once).
- I left the onAppear resize alone, because open-render-lifecycle removes it. With the model always sized, it no longer mutates anything.

(e) Camera [#119]
- New `ZinCameraView.canCapture(type)` requires `isSourceTypeAvailable(.camera)` and that the camera's media types include image (for photo) or movie (for video).
- The photo and video Capture buttons are shown only when that holds. Signature and drawing are unchanged.
- As a backstop, makeUIViewController never assigns `.camera` when it is unavailable; it keeps the photo-library source.
- On the iOS 26.5 simulator the camera exists but offers only public.image. The old code would have thrown NSInvalidArgumentException on video Capture there.

(f) PhotosPicker [#120 #144]
- Loading now runs in `Task { @MainActor in … try? await loadTransferable(type: Data.self) }`. The photo is set only when UIImage decodes, and the video's temp file is written on the main actor. There is no force-unwrap and no write from a background thread.
- The selection is set to nil after each load and in both Clear buttons.
- I deleted the dead ZinPhotoView.swift and its four project.pbxproj entries.

(g) Auto-delete purging a message an open screen reads [#286]
- ZinData now tracks displayed messages with `beginDisplaying` / `endDisplaying` / `isDisplayed`. They are keyed by object identity with a screen count, not by PersistentIdentifier, because a new message's id is temporary until its first save and changes then. The main context keeps returning the same instance. This is a deliberate change from the brief's `Set<PersistentIdentifier>`.
- ZinTemplateDetailView keeps a `@State DisplayedMessageClaim` and claims its message in onAppear. The claim is released only when the screen is popped, from the claim's deinit, which hops to the main actor. That way pushing a list chooser or an entry on top does not release it.
- purgeCompletedMessages drops displayed messages from the delete set, and the next sweep removes them. `isDisplayed` is exposed for the cancellation handler, which still has to call backToRoot() before deleting.

(h) Retain cycles [#203]
- `AMSCard.rootTemp`, `AMSField.rootTemp` and `rootCard`, and `AMSCommand.rootTemp` are now weak, as in Android's AbstractCard WeakReference. The force-unwraps in the field and command `getVisibility` are replaced by guards that treat a missing template as visible.
- Audit of places that hand out cards or fields:
  - ZinListDetailView's decoded template: its fields only read their own label and ids, never rootTemp. I added a comment saying so.
  - listCardContainsInvalidData: the entries array keeps the child templates alive.
  - ZinRemoteLoadResultsView, MainPageView's and ZinTemplateView's amsTemps, JS-created entries and `templateFor` users: each keeps its template alive through a route, @State, `listCard.templates` or a local that is still in use.
- The leak test confirms that a decoded Daily Timesheet, its cards and an inserted entry are all freed after a JS run.

Other things found while testing:
- In unit tests, a SwiftUI render still queued when a test returns can outlive the test's in-memory ModelContainer, and SwiftData then traps on the fetch. The test helper now runs the run loop after taking its window down. The app's container lives for the whole app, so the app is not affected.
- Existing bug, not fixed (out of scope): getLists calls `delete(model: ZinList.self)` before checking the response. On a failed download the deletes stay pending in the main context and could be saved later by autosave.

Files: `/Users/mike/Development/Transsend-IOS/Transsend/ZinUtil/ZinJSON.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinModel/AMSTemplate.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinModel/ZinMessage.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUtil/ZinSetUp.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/TranssendSwiftProtoIO.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinRangeFieldView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/MainPageView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinListIndexView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinListDetailView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinListFieldView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinListView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUtil/ZinData.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/TranssendData/SystemEnums.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinChoiceGroupFieldView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinCameraView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinMediaFieldView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinTemplateDetailView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinPhotoView.swift (deleted)`, `/Users/mike/Development/Transsend-IOS/Transsend.xcodeproj/project.pbxproj`, `/Users/mike/Development/Transsend-IOS/TranssendTests/CrashHardeningTests.swift (new)`

### `item-roundtrip`

Package item-roundtrip is done. Message data now round-trips the way Android's untyped data map does. The build is green and all 66 unit tests pass (54 existing, 12 new; none needed changing).

(1) Guarded decode. `MessageItem.fromWire(_:)` and `MessageItem.items(fromWire:)` in ZinMessage.swift port the AMSIO.fromProtoData guards (AMSIO.java:1357-1407):
- An item needs an id and a value. The type comes from the getter, so an unset type means STRING.
- Each type keeps its value only when the matching slot is present: hasStringValue, hasIntValue, hasLongValue for DATE and LONG, hasMapValue, and at least one element for the array types.
- DOUBLE, FLOAT, BOOLEAN, BYTES, TIMESTAMP and LIST are dropped.
- It is used by ZinData.getMessages and by the list rows in getLists. recurItem, now unused, is removed. ZinUserData.swift is untouched.
- A key-only item used to be stored as a phantom value at id 0. That no longer happens.

(2) MAP storage. A MAP is stored as type .MAP with `mapArrayValue = [MapArray(items)]`, decoded recursively, including MAPs inside MAP_ARRAY rows. The Codable shape is unchanged, so there is no SwiftData migration. The existing list-field `mapArrayValue.first` restore and ZinListIndexView path lookup now see MAP contents.

(3) Sending MAP. commonData gains a .MAP branch, and an empty map is still sent (AMSIO.java:1588-1592, 1717). An empty MAPARRAY is no longer sent, matching Android's untyped empty MAP_LIST. innerSave never emitted one anyway.

(4) Items no field owns. AMSTemplate now has `@ObservationIgnored private(set) var extraItems`, plus `setExtraItem(_:)` (upsert by id) and `removeExtraItem(id:)`.
- repopulate resets extraItems, then fills it with items whose id matches no value-bearing field (text, date, range, choice, list, media), metadata entry or list card. Separators and buttons (dataId 0) and embedded-card placeholders don't own their ids.
- innerSave appends extraItems last, so these items survive save, reply and resend. List-card entry templates carry their own extras.
- Because repopulate resets them, one message's extras never reach the next message.
- Per the brief, the remote-load merge, default data and set-value writes to unowned ids are left for later packages to add through setExtraItem.

(5) Type-mismatched values at owned ids. `AMSField.passthroughItem` holds the item when its type doesn't suit the field.
- Text field: a STRING sets stringValue. Any other type is held, and the field shows its Java toString (AMSModel.kt:40-53): digits for INT and LONG, `{1, 2}` for a Trove int list, `[a, b]` for a string list, java.util.Date's format for a date, and blank for a map.
- Date field: only a DATE sets longValue. Any other type is held, the field shows no value, and applyDateDefaults skips it (AMSUIDateField.kt:45-50).
- Range field: only an INT sets setValue. Anything else gets initialValue. The 'default value' change event is left to open-render-lifecycle, as the brief says.
- innerSave sends the held item back unchanged.
- The held item is cleared by any write to the value. `didSet` on AMSTextField.stringValue and AMSDateField.longValue does this, so user typing, scans, JS, remote merges, set-value, clearValue and clearFields are all covered without hooking each path. I checked that `didSet` works on @Observable properties.
- Everything else judges a held value by its own type, as Android does:
  - msgData gives JS the typed value (an INT arrives as a number) and leaves out MAP and STRING_LIST (AMSJsAPI.java:417-488).
  - ZinSetUp.ruleValue treats a held STRING as a string, an INT_ARRAY as a list, and anything else as missing (ValueVisibilityRule.java:60-127).
  - hasValidValue follows the Android data-value rules.
  - extraIsValid returns true for a non-STRING value.

(6) Metadata round-trip. AMSMetaData keeps `rawItem`, which is cleared by `didSet` on any write to stringValue or valueType. While it is set, messageItem() returns it unchanged, and innerSave sends it even when the text form is "". So INT_ARRAY, STRING_ARRAY, MAP, MAP_ARRAY and empty-STRING metadata round-trip as on Android. An INT_ARRAY metadata value reaches JS as an int array; a STRING_LIST is not passed to JS.

Tests are in the new file TranssendTests/ItemRoundTripTests.swift, registered in the TranssendTests target in four places. They use copies of the two repo-root message dumps placed in TranssendTests/Fixtures (the root files are left in place). They cover:
- every decode guard, including a recursive MAP;
- both handset messages keep all 53 items, STRING_ARRAYs included (id 137 EngineOilOK = ["OK"]), with key-only and value-less items dropped;
- a hand-built MAP surviving download, repopulate, saveItems and commonData, with an empty MAP still sent;
- unowned ids surviving save and reply, and not leaking into the next message;
- an INT at MeterStart showing '5', resending as INT, reaching JS as a number, and becoming STRING after an edit;
- a STRING or LONG at U_Date getting no default and resending unchanged;
- range initialValue replacing a non-INT;
- array and map metadata round-tripping until edited;
- JS and remote-merge writes clearing a held value.

One approximation: the Java Date.toString text uses a DateFormatter with 'zzz', so the time-zone abbreviation may differ from Java's (for example 'GMT+13' where Java prints 'NZDT'). It only matters when a DATE sits at a text field.

Later packages can rely on these entry points: fromWire for the UPDATE merge and modifiedData (received-messages, sync-post), and setExtraItem for set-value, remote-load and location writes.

Files: `/Users/mike/Development/Transsend-IOS/Transsend/ZinModel/ZinMessage.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinModel/AMSTemplate.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/TranssendSwiftProtoIO.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUtil/ZinData.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUtil/ZinJSON.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUtil/ZinSetUp.swift`, `/Users/mike/Development/Transsend-IOS/Transsend.xcodeproj/project.pbxproj`, `/Users/mike/Development/Transsend-IOS/TranssendTests/ItemRoundTripTests.swift`, `/Users/mike/Development/Transsend-IOS/TranssendTests/Fixtures/Message_4494164_15092026_205117.txt`, `/Users/mike/Development/Transsend-IOS/TranssendTests/Fixtures/Message_4494306_15092026_205113.txt`

### `received-messages`

Implemented the whole received-messages package. The unit suite is green: 87 tests, 0 failures, run serially with -parallel-testing-enabled NO, because parallel clones hit simulator launch failures. The app build is green.

**What changed**

(1) Incoming status [#278]
- New defaulted `ZinMessage.incoming`. It is set on every STANDARD download, matching Android's IN_UNOPENED at DownloadMessagesAction.java:295.
- `AMSTemplate.adoptStatus` now returns `.in` from `incoming` rather than from the wire status, which the gateway clears. Received tasks are therefore read-only: Reply and autoReply work, and autosave no longer rewrites them.
- `isPurgeable` uses `incoming && openedDate != nil`.
- A one-time launch pass, `ZinStore.markLegacyIncoming`, runs from `TranssendApp.init` before the UI. It has a UserDefaults flag and is skipped on the in-memory fallback store.
  - It marks as incoming any stored row that was never queued or sent and is not a reply or resend, when that row has either a token or a status only the server stamps.
  - It gives tokenless rows the token Android would have given them: a received task gets its own external id, a reply draft gets its original's id, and an unsent compose gets a new UUID.
- The old test fixture now sets `incoming = true` instead of `.deliveredToDevice`.

(2) UPDATE [#279]
- `getMessages` is split into a network part and `applyDownload(_:)`, which keeps Android's order: inserts, cancellations, purge, notifications, then updates.
- An UPDATE is never inserted and skips the external-id dedupe. It merges top level only (putAll) into the newest received task with that token, via `incomingMessage(withToken:)` (Android messageWithToken: incoming, not queued, not fully sent, newest `lastUpdated`). The merge bumps `lastUpdated`.
- With no match the update is dropped and NO_MATCH is logged to Loggly. A form already open on the task is left alone.

(3) Cancellations [#280]
- Each id in `canceledMessageIds` is deleted whatever its state.
- The brief's plan (backToRoot, then delete immediately) trapped in a test: SwiftUI re-rendered the closing detail screen and read the deleted model's `sendState`. So when the task is on screen, `backToRoot()` runs and the delete waits until the last screen releases the message (`deleteWhenReleased`, drained in `endDisplaying`). A task waiting there cannot be matched by an UPDATE or opened from a notification. The delete can't wait for the next sync the way purge does, because the gateway sends each cancellation only once.
- The on-screen cancellation test then passed 15 times in a row.
- `applyDownload` saves after the inserts so a cancellation in the same response finds its task. Duplicate ids within one response are now deduped, as Android's per-insert check does.

(4) List timestamp and icons [#285, #274]
- New defaulted `ZinMessage.lastUpdated`, with `listDate = lastUpdated ?? messageDate`. `messageDate` stays the creation stamp.
- `lastUpdated` is set on:
  - download insert
  - the first open of a received task (IN_UNOPENED to IN, now in `ZinData.open`; opening a draft saves nothing)
  - an UPDATE merge
  - `safeDraft` and `enqueueMessage`
  - `flushOutbox` when sending starts and when it finishes, success or failure, matching the Android sender's saves
- MainPageView uses `listDate` for sorting, the latest-only collapse and the row time.
- The auto-delete clock now uses `lastUpdated` first, matching Android's LAST_UPDATED expiry. Older rows fall back to the previous dates.
- The new `MessageStatusIcon` follows `Utility.iconIdForMessageStatus` in SF Symbols: envelope for unopened; an invisible envelope for opened, so the slot is kept like Android's ic_blank; pencil for drafts; clock for queued; cloud upload for sending; a double tick for sent; xmark for failed.
  - SF Symbols has no double tick, so it is two checkmarks, with the inset in a per-OS helper.
  - A partial submit keeps its gear icon until the partial-copy fix in setvalue-toolbar lands.
  - Rendered and checked in a temporary snapshot test, which has since been removed.

(5) Tokens [#287, #174]
- A download's token falls back to its external id, for both STANDARD and UPDATE. The wire `wasResent` is no longer stored.
- `composeNew` mints `UUID().uuidString.lowercased()`. Reply and resend still copy the original's token. The safeDraft and `message(forMessage:)` comments are corrected.
- `message(forMessage:)` writes the token whenever one exists, which is now every message. The empty-token guard is kept only for leftover legacy rows: sending "" would be stored server-side as a real token and tie all such messages together.
- The legacy `ZinUserData` download paths are unreferenced dead code and were left alone, as the plan's #288 advises.

(6) Local notifications [#225]
- `readTemplate` parses `notification.titleTemplate` and `contentTemplate` into `AMSTemplate.notificationTitleItems` and `notificationContentItems`, set only when present.
- `notificationText(for:)` renders the title or falls back to the template name, and renders the content or falls back to the summary, via `ZinText.getSummaryText`.
- After each sync, `postAlerts` posts one `UNNotificationRequest` per inserted message that has a template, only when notifications are authorised. The request identifier and userInfo (`SystemEnums.Notifications.messageIdKey`) carry the external id.
- Tapping a notification sets `AppDelegate.openMessageId`. RootView opens the message on top of the current stack via `ZinData.openMessage(externalId:)`, and waits for sign-in if signed out.
- `willPresent` counts only real pushes (`UNPushNotificationTrigger`), so the app's own notifications don't start another sync.

**Added beyond the brief**
- `application(_:didReceiveRemoteNotification:fetchCompletionHandler:)` syncs on a background content-available push, mirroring Android's FCM data message starting the download worker. It uses a weak `ZinData` that RootView sets. Without it, the silent pushes recommended below would never raise an alert while the app is backgrounded.
- `getMessages` returns early when `modelContext` is nil. The gateway marks messages delivered as it hands them over, so downloading with nowhere to store them would lose them.

**Server-team note**
- FCM data pushes must stay silent (content-available, no alert), or users get the server's alert and the app's local notification for each message.
- The reference gateway's push (AMSPushNotificationFCMTask.java:21) is data-only without content-available. iOS will not wake for that in the background, so it needs content-available / apns-push-type background.

**Migration check**
- The baseline tree was exported with `git archive` to the scratchpad and built there.
- On a throwaway iPhone 17 simulator, a baseline-only seeding test inserted 5 old-schema rows. The current build was then installed over it with `simctl install`.
- The store opened in place: the ZINCOMING and ZLASTUPDATED columns were added, no .quarantined files were created, and every row survived.
- The launch pass marked exactly the two received rows, minted a token for the old compose draft, left the reply and the sent row alone, and set its flag. The flag also proves the on-disk store opened, since the pass never runs on the in-memory fallback.
- The only alert on screen was iOS's notification-permission prompt.
- The simulator and the baseline copy were deleted afterwards.

Not in scope, just seen: `resetLocalData` uses the same backToRoot-then-delete order that trapped here. It is reached from Settings or at sign-in, when no message screen is normally open.

Files: `/Users/mike/Development/Transsend-IOS/Transsend/ZinModel/ZinMessage.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinModel/AMSTemplate.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinModel/ZinSchema.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUtil/ZinData.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/MainPageView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/RootView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/TranssendApp.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/TranssendSwiftProtoIO.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/TranssendData/SystemEnums.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinTemplateView.swift`, `/Users/mike/Development/Transsend-IOS/TranssendTests/TranssendTests.swift`, `/Users/mike/Development/Transsend-IOS/TranssendTests/ReceivedMessagesTests.swift`, `/Users/mike/Development/Transsend-IOS/Transsend.xcodeproj/project.pbxproj`

### `sync-post`

All four sync-post findings are ported. The build is green and all 102 unit tests pass, 14 of them new. Nothing was committed.

#288, a failed sync wiped stored data: getTemplates, getLists and getConfig now return first when zinSession reports an error or the response can't be parsed. Only then do the new storeTemplates, storeLists and storeConfig build the new objects, delete the old ones, insert and save in one step, as Android does (HttpAction.java:72-88, DownloadTemplatesAction.java:33-41, DownloadConfigAction.java:45-49). listsVersion now goes up only when the lists are actually replaced. zinSession treats any 2xx as success, like Android's isSuccessful, through a new ZinUrl.isSuccessful. getMessages also stops on a failed download before parsing or purging. A 200 with no templates still clears the templates, as Android does: that is the server saying none are assigned.

#281, the post ignored the HTTP status: sendQueued now reads the status code and returns one of four outcomes (sent, rejected, attachments incomplete, interrupted). A new settle(_:after:) applies Android's rules:
- A non-2xx reply, or nothing that could be posted, adds one to the new ZinMessage.retryCount (defaults to 0). The message goes back to the queue, or to .failed once the count passes SystemEnums.Send.maxSendRetries, which is 10 (MessageSenderExtensions.kt:440-448).
- A 401 calls ZinUrl.noteIfSuperseded, now internal, which signs the device out. It also ends the flush so the other queued messages don't use up their attempts.
- A dropped connection, or a 2xx reply that can't be read, sends the message back to the queue without counting. This is Android's exception path.
- The message id is replaced only when the server sends a non-empty id that differs.
- Attachments are now uploaded one by one, and one failure no longer stops the rest (Android :1239-1262). If a pass uploads at least one attachment, the count resets to 0 (setMessageStatusAfterAttempt).
- flushOutbox no longer retries .failed messages on its own; Android only retries OUTBOX and SENDING. Rows marked .failed by older builds have no count yet, so they go back to the queue once.
- enqueueMessage starts every new send at a count of 0.
- The detail screen's Retry Send now calls a new ZinData.retrySend, which resets the count and requeues (CardManager.prepareMessageForRetrySend). flushOutbox and retrySend now return their Task so tests can wait on them.
- The row badge now reads 'Failed — open to retry'.

#282, server-assigned values were ignored: AMSPostMessageResponse.messageId is now optional, and a new modifiedItems holds pb.modifiedData decoded with MessageItem.items(fromWire:). On success the values are merged into the sent message through a new ZinMessage.putAll, top level only. The UPDATE merge in applyDownload now uses the same helper. Partial-send copies will get this for free, because the merge goes into whichever message was posted.

#289, a stale row catalogue: MainPageView rebuilds amsTemps before the first await in its launch .task, and again from .onChange(of: zinTemps.map(\.persistentModelID)), so Sync All and the Templates screen's sync both refresh it. ZinTemplateView does the same, and its list is now always sorted by name. A temporary render harness, since removed, showed the list row change from 'Error no template found' to the template's name after storeTemplates, with no relaunch.

Not ported here: Android's automatic skip of stuck attachments after maxUploadRetries (MessageSenderExtensions.kt:312-316). It needs the skipAttachments flag that setvalue-toolbar adds. That package should also make Retry send only the one message. The retry cap is a user setting on Android; here it is a fixed SystemEnums constant, as the brief asked.

Tests: TranssendTests/SyncPostTests.swift uses a URLProtocol stub for URLSession.shared and in-memory stores.

Files: `/Users/mike/Development/Transsend-IOS/Transsend/ZinUtil/ZinData.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUtil/ZinUrl.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinModel/IOModels.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/TranssendSwiftProtoIO.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinModel/ZinMessage.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/TranssendData/SystemEnums.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/MainPageView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinTemplateView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinTemplateDetailView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend.xcodeproj/project.pbxproj`, `/Users/mike/Development/Transsend-IOS/TranssendTests/SyncPostTests.swift`

### `listcard-model`

List-card entries are now built in the model when the message loads, instead of in the views. This fixes entries being lost on save, deleted entries coming back, JS seeing raw rows, and list card B losing its rows after a switch from A. The build is green and all 119 unit tests pass, 14 of them new.

Loading entries (#146, #171, #9, #264):
- `AMSTemplate.repopulate(mssItems:zinData:)` now calls a new `@MainActor hydrateListCardEntries(zinData:)` whenever it gets a `zinData`. That covers drafts, received messages, reply, resend and nested entries.
- Each stored row is decoded into a fresh child template. It gets `parentTemplate` and a new weak `parentListCard`, inherits the message state, then runs repopulate (which recurses into nested cards), popolateMeta, applyDateDefaults and primeVisibilityState. Then `mapArrayValue` is cleared.
- The view `.task` loading in ZinListCardView and the hidden loading row in ZinEmbeddedView are removed.
- ZinTemplateDetailView gives ZinListCardView `.id(ObjectIdentifier(listCard))`, so each card gets its own view state.
- I did not add a second hydrate call in onAppear. The repopulate there already passes `zinData`, and a repeat call would do nothing.

One source of truth (#147, #9):
- `AMSListCard` now has `isHydrated`, plus `load(rows:)`, `replaceEntries(with:)`, `append`, `remove` (matched by identity), `removeRows(atOffsets:)` and `removeAllEntries`.
- `entryCount` counts entries, or the raw rows while a card isn't hydrated. `hasRoomForAnotherEntry` compares that count with `maxEntries` when it is above 0.
- `listCardContainsInvalidData` validates the card's own entries and no longer decodes throwaway copies. Raw rows count toward min/max but pass the entry check, as Android does for a missing template.
- `ZinJSON.msgData` no longer falls back to raw rows. It is now a static builder, so building each entry's object doesn't create a JSContext per entry.
- Two small additions for Android parity: after the last entry is deleted, or once a standalone card has been shown, JS gets `[]` instead of nothing (new `entryListInData` flag). And JS `delete` with a list card's label now removes all its entries.

Missing child template (#253):
- The rows stay unhydrated and `innerSave` sends them back unchanged. JS doesn't see the card.
- A card that edits entries inline shows the alert 'Error' / 'Child template missing. Contact your administrator.' when opened, and Insert New is hidden.
- A card whose entries are rows (allowEdit=false) shows each row as 'Error. Template not valid.'. Insert New stays, and tapping it shows the same alert. Swipe-delete removes a held row.
- An inline card whose child's root card isn't a form shows plain title/summary rows (`ZinText.getSummaryText` over the new `ZinMessage.record(of:zinData:)`) instead of 'Root form card not found!'.
- Insert New adds nothing when the child has no root card.
- The three strings are in `SystemEnums.DefaultStrings`, and the row spacing is a per-OS helper.

Message state (#153, #196):
- New `inheritMessageState(from:)` copies messageEditable and androidStatus down through nested entries. It runs during hydration, in `prepareAsNewEntry` (which now also takes `in listCard:`), in setListCardEntries, and in `adoptStatus`.
- Standalone Insert New now requires: not embedded, allowAdd, an editable message, and room left.
- The inline Delete button requires an editable message and allowDelete. Swipe-delete is removed from inline entries. Swipe-delete on row cards is still not gated.
- In ZinEmbeddedView, add and delete now also require an editable message.
- The rest of #196 (not disabling button fields and embedded cards on read-only messages) is left to text-values (#80) and inline-embedded (#154), as the plan says.

JS-created entries (#25): these now hold only the values the script returned, plus the parent link and the message state. The calls to applyDefaultData, applyDateDefaults and primeVisibilityState are gone.

Parse (#169): `readListCards` skips a card unless it has both a child template id and a dataId. dataId is a required proto field, so a card missing it already fails to decode the whole template. The test covers the missing child template id.

I rendered the card view in a temporary app-hosted test for four cases: inline draft, inline received, row card with a missing child, and inline card with a missing child. All looked right, and the harness file and its pbxproj entries are removed.

Files: `/Users/mike/Development/Transsend-IOS/Transsend/ZinModel/AMSTemplate.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinModel/ZinMessage.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUtil/ZinJSON.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinListCardView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinEmbeddedView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinTemplateDetailView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/TranssendSwiftProtoIO.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/TranssendData/SystemEnums.swift`, `/Users/mike/Development/Transsend-IOS/Transsend.xcodeproj/project.pbxproj`, `/Users/mike/Development/Transsend-IOS/TranssendTests/ListCardModelTests.swift`

### `text-values`

Package "text-values" is done. The build is green and all 139 TranssendTests unit tests pass; 18 of them are new. I also checked the UI by rendering it in an app-hosted test, then removed that harness.

(1) Stored value vs typed text. AMSTextField now keeps three things separately:
- `stringValue`: the data value.
- `hasValue`: whether Android's map would hold the key.
- `editText`: what the control shows and the user edits.

Any code write to `stringValue` works like Android's data.put. That covers JS, remote load, set-value, defaults and populate. The value is stored verbatim ("" included), `hasValue` becomes true, and the control is refreshed. The refresh goes through a pending-text mark, so it is never treated as typing. The existing willWriteProgrammatically / consumeProgrammaticWrite contract is unchanged.

Typing goes through `controlTextChanged(from:to:)`, called from `.onChange(of: editText)` in ZinTextFieldView. It applies the input filters. It then stores the text stripped the way StringUtils.stripToNull does (Java whitespace rules), and whitespace-only input means no value. `clearStoredValue()` is used by clearValue, JS delete and clear-on-hide. `resetToDefaultText()` is used by init and clearFields and keeps the current defaultText behaviour; open-render-lifecycle changes that later.

These now read presence:
- innerSave sends STRING whenever `hasValue` is set, so a JS '' is sent; the passthroughItem from item-roundtrip still wins.
- extraIsValid returns valid when there is no value.
- ruleValue treats an absent text field as `.missing`.
- linkConditionMet is false with no value.
- currentData includes a value only when `hasValue` is set.
- The view raises its value change on `storedValue`.

(2) Read-only. Added `isNonEditable` (STRING type or isReadOnly). It is used in the display branch, getSecColor and the scan gate. A password shown as display text reads '*****'. `displayText` falls back to a non-blank defaultText.

(3) Untyped fields. The parser now switches on `tf.type` directly, so an untyped field is SINGLE_LINE.

(4) Input filters. New file ZinModel/AMSTextInputFilter.swift ports, in Android's order:
- LengthFilter: keeps as much of the insertion as fits, counted in UTF-16 units, and never splits a character.
- DecimalFilter: counts places from the old '.' position, including the quirk that typing before the point counts too. A refused replacement still removes the selected text.
- DigitsKeyListener (numeric and decimal): one leading '-' or '+', one '.'.
- DialerKeyListener (phone).

SwiftUI only reports before and after text, so the edit is recovered from the common prefix and suffix. A refused edit is undone in the control. `maxSize` is parsed with no has-check. `maxDecimalPoints` is parsed only for decimal fields. JS, remote and scan values are stored whole; the control shows them cut to maxSize, as Android's setText does.

(5) Keyboards. Parsed capitalization, autoCorrect and autoSuggest. Applied `.textInputAutocapitalization` only for constraint NONE (never for email, URL, numbers, phone or secure) and `.autocorrectionDisabled(!(autoCorrect || autoSuggest))`. Numeric and decimal fields use `.numbersAndPunctuation`, so a minus sign can be typed, and the filter keeps only what Android's keyboard allows.

(6) strict and the counter. `strict` is `tf.hasStrict ? tf.strict : true`; `showCharactersRemaining` is parsed. The count/maxSize counter shows under editable form-card fields only, not inline entries. Its spacing is a per-OS helper and its colour is `ZinColors.characterCounter`.

(7) Next key. ZinTemplateDetailView owns an `@FocusState` keyed by fieldId. ZinFormCardView passes a `ZinFocusChain` down. Single-line and secure fields get `.submitLabel(.next)`, and Next focuses the card's next visible, editable, non-read-only text field (multi-line fields can be focused, but Return in them is a newline). The phone pad has no return key, so it gets a keyboard-toolbar 'Next' on the form card. Inline entries (expandView) get their own focus chain, but no toolbar Next for phone fields; that is the one part of #88 not ported.

(8) Scan.
- Shown only when the field is scannable, not non-editable, and editable.
- `applyScan` ignores a blank read and trims as Java's trim() does.
- A value that isn't text is replaced; otherwise the scan appends, or overwrites when overwriteOnScan is set.
- Stored whole, and the value change runs JS like an edit.
- `.codabar` added to the scanner's code types.

(9) and (10) Read-only messages. The row-level `.disabled` is gone. ZinFieldView takes `editable` and disables only the controls: date, range, choice, list, media and embedded. Buttons and separators ignore it, so buttons stay live on read-only messages; their JS writes are never saved because saving and auto-save are gated on messageEditable. Display text is an AttributedString with NSDataDetector links (web, mailto, tel through ZinPhone, and Maps for street addresses), drawn full-width so the iOS-only ZinCallButton keeps its place and now works on received jobs.

Not ported / left to later packages:
- UPC-A is not converted to 12 digits. AVFoundation reports a UPC-A as a 13-digit EAN-13 with a leading 0, while ML Kit likely returns 12 digits (unconfirmed here), so iOS and Android may send different values for the same US barcode.
- #182: the metadata presence flag and msgData presence belong to js-bridge; msgData already reads the stripped `stringValue`.
- #76 and #192 are also fixed as a side effect of the presence check in extraIsValid; validation-rules still has the isParsable port to do.

Files: `/Users/mike/Development/Transsend-IOS/Transsend/ZinModel/AMSTemplate.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinModel/AMSTextInputFilter.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinModel/ZinMessage.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/TranssendSwiftProtoIO.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUtil/ZinSetUp.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinTextFieldView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinFormCardView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinListCardView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinTemplateDetailView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinColors.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/TranssendData/SystemEnums.swift`, `/Users/mike/Development/Transsend-IOS/Transsend.xcodeproj/project.pbxproj`, `/Users/mike/Development/Transsend-IOS/TranssendTests/TextValuesTests.swift`

### `dynamic-fields`

Implemented the dynamic-fields package. Build is green and all 163 unit tests pass (15 of them new). A screenshot confirmed the new 'No choices available.' row; the temporary screenshot code has been removed.

What changed:
1. **Where values live.** `AMSField` now has `realDataId` (Android `getRealDataId`), which is `dataId` for normal fields. For a dynamic text field or choice group it is `valueDataId`, or -1 when the template names none. `AMSField` also gained `valueChangeDataId` (the id a change is raised on), `isDynamicField` and `valueLivesElsewhere`.
2. **Loading, saving and lookups.** The following now use `realDataId`:
   - saving (`innerSave` item ids), loading (`populateFields` matching) and extra-item ownership (`ownedDataIds`);
   - `currentData` keys and the reset-on-hide default lookup.
   A new `fieldWithValueId` is used wherever something reads or writes a value slot: default data, remote-load merge, RESTORE_DEFAULT, set-value, `write(toDataId:)`, geo stamp and location commands, call commands, `ZinSetUp.ruleValue`, link conditions and row live values. `fieldWithDataId` is still used for events, labels and validation lists.
3. **Metadata sharing the same id.** When a metadata entry has the same id as a dynamic field's `valueDataId`, the field owns the value. On load the field fills first and the metadata follows. Every field write copies through to the metadata, so JS sees the value under the metadata's key, as Android does. The save sends one item, under the metadata's key, and skips the metadata entry. `currentData` also skips it. JS writes and deletes aimed at that metadata's label go to the field.
4. **Events.** Text fields still raise changes on their own `dataId`; choice groups raise on `realDataId`. Hide-clear and show-default changes are raised on `realDataId`, as Android's are. Programmatic-write marks are keyed on `valueChangeDataId`.
5. **JS.** For a field whose value lives elsewhere, `msgData` leaves its own label out, except for whatever sits at its own `dataId`. A JS write to that label is stored at the field's own `dataId`, typed the way Android's `toJava` types it (or into the metadata at that id, if one exists). A JS delete removes that slot, not the value.
6. **Dynamic choices (#101).** New `currentChoices(in:)` returns the STRING at `choicesDataId` split on commas, dropping empty pieces and not trimming. It returns [] when there is nothing there or the value isn't a STRING. It is used by the choice view, the popup/switch default on show, clearing, and row summaries. JS, link conditions and `stringSelections` stay on the template's own choices.
   - A loaded STRING, string-array or int-array value is held on the field until the whole message is in place (the choices may load later). It is then converted to indices of the dynamic list at the start of `primeVisibilityState`.
   - Remote-load merges and default data apply dynamic choice groups last, so they can find choices arriving in the same batch.
   - A multiple-select's slots are resized when the choice count changes.
7. **Sending dynamic groups (#183, #209).** A dynamic choice group is sent as a string array of every selected label from the choices the user actually saw, at `realDataId`, both at top level and inside list-card entries. This deliberately differs from Android, which sends the template-choice label for the first index only.
8. **No choices (#111).** A group with no choices, editable or not, shows 'No choices available.' in place of the control. The string is in `SystemEnums.DefaultStrings.NoChoicesAvailable`.

One general change beyond the brief: `ZinSetUp.ruleValue` now also reads items at ids nothing on the form owns (STRING or int array), as Android's data map would. This lets rules, and dynamic label/required/editable ids, see JS writes to a dynamic field's own `dataId`. No existing test needed updating.

Files: `/Users/mike/Development/Transsend-IOS/Transsend/ZinModel/AMSTemplate.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinModel/ZinMessage.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinChoiceGroupFieldView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinFormCardView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinListIndexView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinTemplateDetailView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUtil/ZinJSON.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUtil/ZinSetUp.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUtil/ZinUrl.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/TranssendData/SystemEnums.swift`, `/Users/mike/Development/Transsend-IOS/Transsend.xcodeproj/project.pbxproj`, `/Users/mike/Development/Transsend-IOS/TranssendTests/DynamicFieldsTests.swift`

### `open-render-lifecycle`

Implemented the open-render-lifecycle package. The build is green and all 185 unit tests pass (166 existing, some updated, plus 19 new).

A. Creation-only defaults (#7, #61, #177, #208, #179)
- The parser keeps defaultText only for STRING fields. AMSTextField.init and clearFields now leave a text field empty; resetToDefaultText is gone.
- The existing displayText shows the default while nothing is stored, display-only fields included.
- New AMSTemplate.applyCreationDefaults(missingFrom:) mirrors Android's setDefaultFieldValues then setDefaultData. It writes a non-empty STRING default for fields that aren't display-only, at the field's own dataId, then defaultData, which wins.
- It runs only for a message being made. The maker tags the per-message template instance with `creation` (.compose in composeNew, .reply in startReply, .resend in startResend), and only a message not yet in the store counts. A reply's original items stand over the defaults. prepareAsNewEntry now does text defaults plus defaultData only.
- Drafts, received and sent messages, resend copies and hydrated entries get no defaults.

B. Message-open events (#33, #11, #197, #12)
- New AMSTemplate.load(_:zinData:) runs in this order: repopulate/meta, creation defaults, dynamic resolve, then CREATE_MSG (compose or resend) or REPLY_TO_MSG (fresh reply only). No card is built before this.
- autoReply needs only androidStatus == .in plus autoReply; replyAllowed still gates the Reply menu item.
- sendDraft's onJSevent(.create) and second saveItems are removed.
- ZinTemplateDetailView.onAppear calls load, then renders the shown card. A handedOff flag stops an auto-replied original from rendering or firing card JS.

C. Card render
- New onCardRendered(card, editable:, zinData:) builds one card in field order. It puts silent date defaults (hidden fields included), a switch's "off" side at build when editable, and a range's initial value, then applies the display default to fields visible by their own rule.
- It then fires value changes: editable popup, multiple and switch groups; every capture media field; a defaulted range; and the visible popup default a second time. Nothing fires when the combined JS is blank. It ends with one reconcile.
- Embedded list-card entries are built as their own forms at the embedded field's position.
- It is called:
  - after load;
  - on each card change, after the old card is retired and TAB_NAVIGATION has run;
  - for pushed entry forms on first show;
  - for table list-card rows each time the card appears, and for a new table or embedded entry;
  - after the remote-load chooser sheet closes (the card is retired while it is open).
- New onInlineEntryBound(editable:) covers inline (allowEdit, non-table) rows on every row onAppear: date defaults, popup to 0 with its JS and switch to 1 regardless of visibility (editable only), a silent range seed, capture-media JS every bind, then visible defaults.
- showAsSwitch now requires exactly 2 template choices.
- AMSRangeField has hasValue, set by any write and cleared by clearStoredValue. An unset range is not sent, not in msgData or currentData, and reads as missing to rules. A non-INT stored value is held as passthrough until a render replaces it.
- AMSDateField.defaultValue retries on the leading yyyy-M-d H:m prefix.

D. Visibility (#160, #185, #184, #213)
- New AMSField.ownVisibility() drives priming and reconcile; getVisibility() still drives rendering and validation, so a field set hiding clears nothing.
- Transitions act only on the live (rendered) card, and each card is primed as it renders.
- resetValueOnHide restores nothing but still marks the field and fires its value change once.
- A hidden→visible range re-seeds only when it has no value.
- primeVisibilityState() only records visibility now; with no card it treats every card as live, which only the tests use.

Two behaviour changes to flag:
- An unset required range now fails validation, as Android's null check does.
- Received messages no longer get defaultData filled in. The old comment claiming the gateway leaves out default-valued items has no support in the gateway code, and Android doesn't do this either.

Tests updated because the new behaviour legitimately invalidated them:
- CrashHardeningTests: testNonFiniteJSResultsDoNotTrap seeds the gauge first; testUnorderedOrEmptyBoundsRenderWithoutASlider and testRangeTheUserCannotMoveNeverBlocksOrFires now follow hasValue semantics.
- DynamicFieldsTests: the open helper now uses applyCreationDefaults plus onCardRendered.
- ItemRoundTripTests: the range test is renamed and asserts hold-until-render.
- TranssendTests: testVisibleChoiceGroupsDefaultOnPrime… is renamed to …OnRender…, and the Insert New test now builds the table row.

Checks:
- A throwaway hosted probe confirmed SwiftUI re-fires List-row onAppear after a navigation pop, so returning from a list pick rebinds inline rows. The probe was removed.
- A hosted NavigationStack test confirms the view wiring runs CREATE before the root card's date default.

Observed but out of scope, left as they were:
- iOS fires TAB_NAVIGATION for the root card on open (the initial onChange of cardIndex) and on link moves; Android fires it only on a tab selection that isn't the initial one.
- ZinChoiceGroupFieldView's onAppear fitSelections is kept. An earlier package already marks it as a code write, so it no longer fires JS.

Files: `/Users/mike/Development/Transsend-IOS/Transsend/ZinModel/AMSTemplate.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinModel/ZinMessage.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/TranssendSwiftProtoIO.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUtil/ZinJSON.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUtil/ZinSetUp.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinTemplateDetailView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinTemplateView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinListCardView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinEmbeddedView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend.xcodeproj/project.pbxproj`, `/Users/mike/Development/Transsend-IOS/TranssendTests/OpenRenderLifecycleTests.swift`, `/Users/mike/Development/Transsend-IOS/TranssendTests/CrashHardeningTests.swift`, `/Users/mike/Development/Transsend-IOS/TranssendTests/DynamicFieldsTests.swift`, `/Users/mike/Development/Transsend-IOS/TranssendTests/ItemRoundTripTests.swift`, `/Users/mike/Development/Transsend-IOS/TranssendTests/TranssendTests.swift`

Not implemented by the implementer (reviewer may have picked up):

- #248: Partial: inline rows rebind on every row onAppear, which covers first display, scroll-back and the pop back from a list pick (checked with a probe). iOS has no add-from-list (showListSelection) flow, so the 'List Card Change' trigger that rebinds all entries on Android has nothing to hook onto. Only a list pick's pop rebinds; returning without picking rebinds visible rows too, since that is also a pop.
- #13: Partial, on purpose: the brief's 'on returning to the form from a pushed entry/sub-screen' is done only for the remote-load results chooser, which is Android's reloadScreen case for a form card (EditMessageUtils.kt:1263-1265, 1329-1336). Returning from the list chooser, camera, signature or scanner does not rebuild the card, because Android's card fragment survives those activity results. A pushed entry returns to a list card, and table cards rebuild their rows on every reappearance (ListCardTableFragment onResume).
- #100: Brief item C(5), deleting ZinChoiceGroupFieldView's onAppear boolArrayVal resize, was not done: an earlier package already made that resize a marked code write (fitSelections plus willWriteProgrammatically), so it no longer fires JS on first scroll. It still serves dynamic groups whose choice count changes after load. The render-time popup, multiple and switch value changes from #100 are done.

### `listfield-identity`

Implemented package "listfield-identity". The build is green and all 200 unit tests pass, 11 of them new.

List fields now hold their value the way Android does: a typed id (new `ListIdentity {value, intValue}` in ZinList.swift), plus the row that id resolves to.

AMSListField: `listItm` is now backed by `resolvedRow` and `selectedIdentity`, written together through `select`, `holdUnresolved` and `clearSelection`. `assign(_:zinData:)` looks the id up in the device's list. If the row is found, the field selects it and types the id by the list's identity type. If not, it keeps the id as `rawIdentity`, typed by the list, or as it came when there is no list. An empty id clears. `load(_:zinData:)` handles stored and downloaded items: a server id is resolved, a draft keeps only the id from its saved row snapshot and re-resolves it against the current list, and the snapshot is shown only when the list is missing. A MAP item keeps the old behaviour and is left to dynamic-lists. `valueToken` drives onChange, so JS still runs when an unresolved id is set or cleared.

AMSTemplate: `applyValue` gained a list-field branch and `zinData`, and returns whether it wrote anything. `zinData` is also threaded through applyDefault, applyDefaultData/applyCreationDefaults, mergeRemoteData, write(_:toDataId:), the set-value command and the geo stamp. A new message (compose only) runs `normaliseListFieldDefaults`, the port of applyListFieldDefaults: on a list with INT ids, a STRING default becomes that int, and one that isn't a number is dropped. Replies, new entries, RESTORE_DEFAULT and remote merges apply defaults raw. RESTORE_DEFAULT now fires the value change only when something was actually written, and it also covers metadata (typed) and ids nothing on the form owns. applyDefaultData keeps metadata defaults typed (INT/LONG, DATE in ms, INTARRAY, STRINGARRAY, MAP) through `AMSMetaData.set(fromValue:)` and `MessageItem.fromValue`, and puts default keys that no field, metadata or list card owns into extraItems. `currentData` sends an Int for an INT id and the String otherwise. `hasValidValue` and `getValidate` count an unresolved id as a value.

ZinMessage.innerSave sends the typed id, including an unresolved one, which goes out without a row snapshot.

ZinSetUp: `RuleValue.other` is new, and an INT id reads as a value no rule compares (IS, CONTAINS and HAS false; their negatives true). A STRING id compares as the id. `linkConditionMet` is false for an INT id or for no value, and compares a STRING id. `stringValue(of:)` returns the id.

ZinJSON.setListSelection follows AMSJsAPI.toJava. A list with STRING ids accepts only a String. A list with INT ids accepts only an integral NSNumber that fits in Int32 (`int32`). An object is read for its id column. There is no local lookup gate, so an unknown id replaces the old row and is sent, and msgData leaves the field out.

UI: ZinListFieldView shows "Item Missing From List." (SystemEnums.DefaultStrings.ListItemMissing) with the Clear button. I checked this once with a render harness and then removed the harness. The chooser tap stores the typed id. ZinFormCardView and ZinListCardView watch `valueToken`.

Deferred to other packages, as the brief says: the TranssendDictionary (dynamic-list MAP) record in applyValue (dynamic-lists), list-card entries and typed metadata and unowned keys in mergeRemoteData (remote-location-call), and the initial-filter liveValue (summary-parserutils). Downloaded messages whose defaulted list field the gateway left out still show empty, which is what Android does too. A reply now restores the default, because reply applies defaultData.

Files: `/Users/mike/Development/Transsend-IOS/Transsend/ZinModel/AMSTemplate.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinModel/ZinList.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinModel/ZinMessage.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUtil/ZinJSON.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUtil/ZinSetUp.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUtil/ZinUrl.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinListFieldView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinListIndexView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinFormCardView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinListCardView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinTemplateDetailView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/TranssendData/SystemEnums.swift`, `/Users/mike/Development/Transsend-IOS/Transsend.xcodeproj/project.pbxproj`, `/Users/mike/Development/Transsend-IOS/TranssendTests/ListFieldIdentityTests.swift`

### `dynamic-lists`

Dynamic lists (listType DYNAMIC) now work like Android. On a dynamic list the field stores the whole picked row, sends it as a MAP, and restores it from a MAP with no lookup. The build is green and all 216 unit tests pass: the 203 existing ones plus 13 new ones in DynamicListTests.

What changed:
(1) ZinList has a new stored property, `isDynamic: Bool = false`. `storeLists` sets it from `list.hasListType && list.listType == .dynamic` (AMSList.java:161-163). The property is defaulted, so the store migrates implicitly. A test opens a store written with the pre-change ZinList shape under ZinSchemaV1 plus ZinMigrationPlan, and the rows open in place.
(2) AMSListField has a new "row is the value" state: `holdsRow`, `rowValue` and `selectRow(_:)`. In that state `identity` is nil.
   - `pick(_:in:)` is the chooser's tap. A dynamic list stores the row; any other list stores its typed id (EditMessage.java:552-556, CardManager.java:199-213). ZinListIndexView now calls it.
   - `assignRow` is used when a MAP arrives from a remote record, default data, restore-default or set-value; `AMSTemplate.applyValue` now accepts a TranssendDictionary. A dynamic list, or a list the device doesn't have, keeps the MAP as the row. A static list holds the MAP as a passthrough: the field shows 'Item Missing From List.' and the MAP is sent back as it came (ListsManager typed lookup).
   - `assign` with an id on a dynamic list keeps the id: the field shows it as missing and still sends it (AMSUIListField.kt:154-155).
   - `load` restores a `.MAP` item with no lookup. A MAP with no row (the old empty shell) is cleared. An old iOS draft for a dynamic list (a STRING id with a saved row snapshot) now restores as the row.
(3) `innerSave` emits a dynamic row as type .MAP with `mapArrayValue = [row]`: every column keeps its own id and type, and item-roundtrip's `commonData` sends it as MAP (AMSIO.java:1588-1591).
(4) `currentData` posts the row as a TranssendDictionary, using a new `MessageItem.dictionary(of:)`. `protoData(fromDictionary:)` no longer traps (`Int32(v)`) on an Int past 32 bits: such a value is now sent as LONG.
(5) JS bridge.
   - `msgData` builds a list field's object with a new `ZinJSON.jsRow` / `jsObject`, a port of Android's toJS over a data map (AMSJsAPI.java:381-497). A held MAP is used as the row; an id on a dynamic list is looked up by type. Values are named by the list template's data item: metadata first, then fields, then list cards. That means a MAP another client sent without keys still gets labels. Each value is passed by its type: choice labels, nested list rows, list-card entries. With no list template, it falls back to the item keys as before.
   - This applies to static rows too. For gateway lists the result is the same, because the gateway keys each row item with the template field's externalLabel.
   - `setListSelection`: on a dynamic list, a JS object is written through the list template with `apply` (the same toJava port used for list-card entries) and read back with `ZinMessage.record(of:)`. That gives the row its typed columns with no id read and no lookup (AMSJsAPI.java:239-245). A value that is not an object follows the existing id rules (:264-273).
(6) A MAP is never treated as an id.
   - `ZinJSON.idString` returns "" for MAP and MAP_ARRAY; it used to return "0".
   - `ruleValue` returns `.other` for a row, so no rule compares it. `linkConditionMet` is false.
   - `ZinSetUp.stringValue(of:)` gives a row the text of its columns. Without that, a JS write that changes nothing would swallow the user's next pick, and the remote-load required check would treat the field as empty.
Message and list-row summaries that look inside the MAP belong to the later summary-parserutils package, as the plan says. Until then a MAP renders as "" in summaries, never as "0".

Files: `/Users/mike/Development/Transsend-IOS/Transsend/ZinModel/ZinList.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUtil/ZinData.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinModel/AMSTemplate.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinModel/ZinMessage.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUtil/ZinJSON.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUtil/ZinSetUp.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinListIndexView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/TranssendSwiftProtoIO.swift`, `/Users/mike/Development/Transsend-IOS/Transsend.xcodeproj/project.pbxproj`, `/Users/mike/Development/Transsend-IOS/TranssendTests/DynamicListTests.swift`

### `js-bridge`

I've ported the js-bridge package. The build is green and all 235 unit tests pass: the 218 from before plus 17 new ones. One test was renamed, which leaves one extra name in the list.

**Result coercion (#8, #87, #94, #22, #23)**
- `ZinJSON` now works on the returned JS values directly instead of converting them to a dictionary first.
- A new `read()` follows Android's `runScript` (AMSJsAPI.java:86-141):
  - A result that isn't a plain object gives nothing at all.
  - `data` null falls back to `merge`. `data` or `merge` being undefined, a number, a string or an array throws away the whole result, including `delete` and `valid`.
  - With no `data` key, nothing is merged but `delete` still runs.
  - A bad `delete` keeps the data that was already taken and deletes nothing.
- Before anything is written, a new `conversionThrows` check finds the cases where Android throws: a non-string element in a choice group's array, or a non-object entry in a list card's array (recursing into entries and dynamic-list rows). The whole result, including `valid`, is then dropped. I checked on Rhino 1.9.1 that null and undefined elements pass as Java nulls, so they don't abort.
- Values are taken by type:
  - Text fields and all metadata take strings only. `data.Hours = 7.5` now does nothing. `AMSMetaData.set(fromJS:)` accepts only a String and stores it as STRING.
  - Dates take a `Date` only.
  - Choice groups take an array only, matched against the template's labels. An empty array clears, exclusive/popup groups take the first match, multiple groups take every match, and a non-array is ignored.
  - Range fields keep crash-hardening's broader rule (finite, integral, fits Int32), because JavaScriptCore can't tell a passed-through Integer from a computed number.
- Keys are applied in the object's own order. Label lookup now goes metadata, then fields, then list cards, which is Android's `dataItems()` order; it used to check fields first.
- Delete clears metadata so it has no value, empties a list card, and clears fields.
- Every apply path returns the dataIds it wrote or deleted, in order and not deduplicated. A programmatic mark is set only when something was actually written.

**Choice data values (#95, #235)**
I removed `dataValues`, `dataValue(at:)`, `index(forValue:)`, `AMSTemplate.useChoiceGroupDataValues` and every branch that used them. The wire is always INT_ARRAY indices and JS always gets labels. A string, or strings, arriving from populate, remote load, defaults or set-value on a non-dynamic group now means no selection.

**What JS sees (#6, #63, #97)**
- Text is passed only when it has a value, so a JS-written "" is passed.
- Metadata has a new `hasValue` flag and `clear()`. It is set on any write and cleared by `popolateMeta` for missing items, by the shared-slot sync, and by JS delete. `msgData` includes metadata only when it has a value, and leaves out STRING_LIST, MAP and MAP_LIST that are still as the message delivered them. The save sends only metadata that has a value, "" included.
- Choice groups have a new `hasDataEntry` flag. It is set by any write. It is also set when a card is built, for:
  - editable groups that have choices, whether shown or hidden;
  - visible groups, editable or not;
  - inline entries that are visible;
  - groups that become visible again.

  `clearValue` and `clearFields` remove it, and resizing the choice slots doesn't count as a write. `msgData` includes a group only when it has an entry, and the save sends an empty INT_ARRAY for a group with an entry but nothing selected.

**Dispatch and scope (#28, #26, #32, #27, #31, #237, #3)**
- `run()` now creates one `ZinJSON` per dispatch and evaluates the combined script once. It then runs every action for each event in order, with the old per-function dedupe removed, so globals carry across the batch.
- `onJSvalues` is replaced by `dispatchValueChanges(_:zinData:)`. The remote-load merge now passes its keys sorted, one event per key.
- If the combined script is blank, no action runs at all, including GEO_STAMP and RESTORE_DEFAULT.
- `combinedJS` walks up `parentTemplate` to the true root and collects scripts depth-first through the stored child templates, falling back to a card's entries when there is no stored template. It takes each template once, which also stops cycles. The result is cached per root in ZinData (checked against the root's own script) and cleared on template sync and Reset Local Data. An orphan entry still gets its own functions.
- `readActions` skips actions that have no type and trims function names.
- `validateTemp` now runs `done()` and then `dispatchValueChanges` before validating.
- `validate()` uses the same result reading as everything else.

**Re-confirm (#29, #124)**
- Pressing Done in the date sheet on an unchanged value raises the change through `onJSuserEdit`; a changed value is left to `onChange`, so the JS runs once.
- Picking the same row again in the list chooser does the same.

**Updated old tests** (they checked the old behaviour of typing metadata written by JS):
- `CrashHardeningTests.testMetadataFromJSStaysWithinItsType` is renamed to `testMetadataFromJSTakesOnlyAString`.
- `CrashHardeningTests.testNonFiniteJSResultsDoNotTrap` now checks the metadata keeps no value.
- `TranssendTests.testMetadataKeepsItsWireType` now expects a JS number to store nothing. Downloaded INT metadata is still sent as INT.
- `ItemRoundTripTests.testArrayAndMapMetadataRoundTripUntilEdited` now writes the string "5".

**Gaps**
- #3's second call site, the path that runs when leaving an entry form, doesn't exist yet. It is the later listcard-noedit package's job, and `dispatchValueChanges` is ready for it.
- #29 and #124 have no unit test because they live in a SwiftUI sheet/tap closure.

The findingsImplemented list also counts #237 (a duplicate of #31) and #124 (a duplicate of #29).

Files: `/Users/mike/Development/Transsend-IOS/Transsend/ZinUtil/ZinJSON.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinModel/AMSTemplate.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinModel/ZinMessage.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUtil/ZinSetUp.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUtil/ZinData.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/TranssendSwiftProtoIO.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinTemplateDetailView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinDateFieldView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinListIndexView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend.xcodeproj/project.pbxproj`, `/Users/mike/Development/Transsend-IOS/TranssendTests/JSBridgeTests.swift`, `/Users/mike/Development/Transsend-IOS/TranssendTests/CrashHardeningTests.swift`, `/Users/mike/Development/Transsend-IOS/TranssendTests/ItemRoundTripTests.swift`, `/Users/mike/Development/Transsend-IOS/TranssendTests/TranssendTests.swift`

### `media-signature`

I implemented all 17 findings in the media-signature package. The build is green and all 254 unit tests pass, including 10 new ones in TranssendTests/MediaSignatureTests.swift.

- **Stable attachment ids (#122):** `AMSMediaField` now fixes its uuid (`attachmentId`) when something is captured. This covers the camera, PhotosPicker and signature Accept. Received and remote-load values keep the server's uuid. `saveItems` reuses the id instead of minting a new one each call, and Clear, `clearValue` and `clearFields` reset it. Media values are now only written through `capture`, `restore` and `clearMedia`, so the id and the bytes can't drift apart.
- **Draft attachments (#121, #172):** `ZinMessage` has a new defaulted property, `storedAttachments: [StoredAttachment]`. I used a new struct rather than `[QueuedAttachment]` so the stored shape of `pendingAttachments` doesn't change. Save Draft and autosave now store the bytes, list-card entries included. On reopen, `load()` restores each photo or signature from those bytes, and the send uploads the saved bytes as-is under the same uuid, with no re-compression. A uuid with no bytes is kept as `uploadedAttachmentId` only if the message came from the server, was sent, or is a reply or resend. In a draft that never left the device it is dropped, so it can no longer post a uuid that was never uploaded. `enqueueMessage` clears the stored bytes, since the queued send carries them from then on. A new test confirms an older store opens in place with the new property.
- **Received signatures (#130):** a downloaded message keeps signature bytes whose uuid matches a top-level STRING item. Reply and resend copy them. A signature that came from the server is sent back inline (storage LOCAL, bytes in the message) and is not queued for S3.
- **Remote-load attachments (#136):** a remote-loaded attachment keeps the server's uuid and original bytes and is resent inline, including after a draft save, until a new capture or Clear replaces it. A remote-load, set-value or default value that isn't an attachment is now held and sent back as it came, as Android does.
- **Video and file (#125):** these follow Android. File shows only its label, video shows no Capture or Select, and `saveItems` only sends a media item when its attachment goes with it. **This needs Mike's sign-off.** The brief asked me to get it, and I have no way to ask him. Making video and file upload actually work would go beyond what Android does.
- **Buttons (#127, #217):** Capture shows when `showCaptureButton` is set or the field is a signature or drawing, and for a photo only if there is a camera. Select shows only when `showSelectButton` is set on a photo field. With neither and no value, nothing renders.
- **Signature pad (#128, #218, #129, #135):** `backgroundImage` is now parsed for every media type and drawn behind the pad only when it decodes; the fixture's empty value means a plain pad. The saved PNG is the strokes on white at pad size, without the background. `screenOrientation` is parsed: absent or HORIZONTAL means landscape, VERTICAL portrait, NONE any direction. I added landscape to the iPhone orientations in the project settings. The AppDelegate keeps an orientation mask that defaults to portrait on iPhone and all orientations on iPad, so the rest of the app doesn't change. The pad opens full screen, rotates on appear, and goes back to portrait when it closes. The toolbar has Back (discards), Clear and Accept.
- **Pad title:** the brief said to fall back to an empty title. Android actually shows its activity label, "Capture Signature", so I used that.
- **Read-only, labels and viewer (#142, #143, #132):**
  - A read-only field shows only its value.
  - Labels are captureMessage (a blank one counts as none) or "Capture", then "Select" and "Clear".
  - Images are full width and keep their shape; signatures sit on white.
  - A display field with no image that decodes shows nothing.
  - Entry labels now use `getShowLabel()`, so display fields in list entries no longer get a label.
  - Double-tapping a photo opens a full-screen viewer with pinch zoom and Done.
- **Untyped media fields (#145, #219):** the field is kept and reads as a display field.
- **Layout:** each media field is now one row. The camera, pad and viewer screens therefore stay attached when the value switches, and each value change runs the field's JS once, including a Clear.
- **Sizes:** the brief said to put sizes in `SystemEnums.UI`. I followed the per-OS private helper rule instead (`getItemSpacing`, `getVideoHeight`, `getStrokeWidth`, `getMaxZoom`); the new strings are in `SystemEnums.DefaultStrings`.

I checked the visuals by rendering each state in a temporary app-hosted test. That harness and its project entries are removed. One old test in ListCardModelTests now calls `media.capture(image:)`, because `capturedImage` can no longer be set directly; what it checks is unchanged.

Files: `/Users/mike/Development/Transsend-IOS/Transsend/ZinModel/AMSAttachment.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinModel/AMSTemplate.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinModel/ZinMessage.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/TranssendSwiftProtoIO.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUtil/ZinData.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUtil/ZinSetUp.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinMediaFieldView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinSignatureView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinCameraView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinFormCardView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinListCardView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinTemplateDetailView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/TranssendApp.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/TranssendData/SystemEnums.swift`, `/Users/mike/Development/Transsend-IOS/Transsend.xcodeproj/project.pbxproj`, `/Users/mike/Development/Transsend-IOS/TranssendTests/MediaSignatureTests.swift`, `/Users/mike/Development/Transsend-IOS/TranssendTests/ListCardModelTests.swift`

### `setvalue-toolbar`

All 16 findings in "setvalue-toolbar" are implemented. The build is green and all 271 unit tests pass (15 of them new).

A. Set-value (#2, #34, #35, #36, #191, #273). The set-value branch in `arrangeCMD` now calls a new, testable `@MainActor enum ZinMessageSend` at the bottom of `Transsend/ZinUIs/ZinTemplateDetailView.swift`. It follows Android's `processSetValueAndSendCommand` step by step:
1. If `validateOnSend` is set, it runs only the standard check on the current form. On failure it shows "Validation Error" and writes nothing.
2. It writes the value through the new `AMSTemplate.putString(_:atDataId:)`, which always stores a STRING:
   - text field: becomes its value
   - metadata: stored with valueType STRING, so a reply's INT metadata no longer goes out as INT
   - list and media fields: go through `applyValue`
   - date and range: held as a STRING `passthroughItem` and shown as no value
   - non-dynamic choice group: held as a STRING until something writes it or a view reads it (`markDataEntry`); user taps clear it
   - dynamic choice group: waits in `pendingItem`
   - undeclared id: saved as an extra item
3. If the message is editable, it saves a draft (`saveDraftItems` + `safeDraft` + `adoptStatus`). This comes **before** the JS runs, which is Android's order (EditMessageUtils.kt:1463-1466), not the order the brief gave.
4. It runs `valueWrittenByCode`, so the VALUE_CHANGE JS runs now and its result is in what gets sent. The old mark-then-`onJSvalue` sequence, which swallowed the JS, is gone.
5. Full send: `sendValidation` runs the root's performDone (with its value changes), the root's JS validation, then the current form's standard report. `sendFull` then queues the message and calls `adoptStatus`, so the form reads as not editable and the exit auto-save can't save the queued message again (#273). The view also sets `finalized` and goes back to the list.
6. Partial send: no JS and no validation.

Partial sends (#38, #173). `sendPartialCopy` sends a new `ZinMessage` instead of the original. The copy has a lowercased UUID, the same token, the same `replyToId`, the new defaulted flag `isPartialCopy = true`, and no resend flags. Its attachments are keyed to the copy's id. The original keeps its externalId, status and send state, stays editable, and the form stays open. `MainPageView.visibleRows` skips partial copies, and `purgeCompletedMessages` deletes a copy once its send is confirmed (queued or failed copies stay).

B. Entries (#17, #39, #40, #166).
- The root form sets a new weak `AMSTemplate.owningMessage` in onAppear. An entry form reaches the root message through `messageRoot.owningMessage`.
- The toolbar's card-command menu now shows whenever the current card has visible commands, so entry forms get it. Save Draft, Send, Reply, Resend and Retry appear only on the root form (`message != nil && parentTemplate == nil`).
- Set-value in an entry writes into the entry and runs the entry's own JS. It then saves the root message, runs the root-scope JS done and validate, and uses the entry form's standard check (CardManager.java:478-481). It sends or copies the root message.

C. Availability (#50, #198, #232).
- **Send:** always labelled "Send". It shows when the message is editable or queued (`queued`/`offlineQueued`), subject to `showsSend`. On a queued message it runs validation, then the new `ZinData.sendNow` sends that message as stored: no re-save, no new id.
- **Resend:** shows when `resendAllowed` and the message is sent, failed or sending. The resend copy also takes the failed original's queued attachment bytes.
- **Retry** and **Retry Skipping Attachments:** show on failed messages and go back to the list, as Android does. `retrySend(_:skipAttachments:)` resets the count and sends only that message.
- **Resend default:** `resendAllowed` is now true when the template has no settings block.
- **Send queue:** `flushOutbox(only:)` sends a single message. A single-message request made while another flush is running goes when that flush ends.
- **Skip attachments:** a new defaulted `ZinMessage.skipAttachments` makes `sendQueued` post without uploading anything.

D. Layout (#52). The toolbar now has a paperplane Send icon, a reply-arrow Reply icon, and Resend and Retry as text buttons. An ellipsis.circle menu holds Save Draft, Retry Skipping Attachments and the card commands, and only appears when it has something in it. Retry Skipping Attachments went into the overflow because Android's WITH_TEXT|IF_ROOM would put it there on a phone-width bar. Before/after renders on an iPhone 17 are in the scratchpad `shots/` folder: toolbar-before-{new,received,failed,sent}.png and toolbar-after-{new,received,failed,sent}.png. Show Mike these before this part is committed (UI-change-scope rule). The temporary render harness and its pbxproj entries have been removed.

Android behaviour deliberately copied, worth knowing:
- A full send from an entry checks only the entry form's required fields, not the root form's.
- Set-value or Send on an already-queued message sends the stored version; the in-memory value is dropped.

Nothing was committed.

Files: `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinTemplateDetailView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinModel/AMSTemplate.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinModel/ZinMessage.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUtil/ZinData.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/MainPageView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/TranssendSwiftProtoIO.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/TranssendData/SystemEnums.swift`, `/Users/mike/Development/Transsend-IOS/Transsend.xcodeproj/project.pbxproj`, `/Users/mike/Development/Transsend-IOS/TranssendTests/SetValueToolbarTests.swift`

### `remote-location-call`

I implemented all 19 findings in the "remote-location-call" package. The build is green, and the full TranssendTests run passed (290 test cases, TEST SUCCEEDED).

A. Remote load
- Request (#46): `ZinMessage.remoteLoadItems(of:zinData:)` builds the payload with the same `innerSave` serializer, using a new `ItemsPurpose` (.save/.record/.remoteLoad). It is sent through `commonData(fromDictionary:)` (the existing MessageItem→Ams_Protos_Data conversion the post already uses), so I didn't add a separate `protoData(fromItems:)`. The payload includes list-card entries, typed metadata, extraItems, passthrough values and list-field typed ids. Where I departed from the brief to match Android's `toProtoData(currentData())`, which never goes through the sender: dynamic choice groups are sent as their indices (unread pending values go as loaded), a photo or video that hasn't been uploaded is left out, a signature goes as its stable uuid, and no attachment bytes are sent. `AMSTemplate.currentData()` is deleted. `AMSListField.wireIdentity(zinData:)` is the list-id typing now shared by the save and the call command.
- Required check (#44, #194): `ZinRemoteLoad.validationReport` runs only when requiredDataIds is non-empty. It decides with `validationErrors(checkOnlyIfVisible:false, requiredDataIds:)` and builds the message with checkOnlyIfVisible:true, shown under "Validation Error". `missingRequiredLabels` and its metadata check are gone.
- Visibility (#45, #231): remote-load commands are parsed with `visibilityConfig: nil`, so they always show.
- Loading text (#51): a blank or missing loadingMessage is nil, and the overlay shows "Loading".
- Errors (#55): any failure to reach the server shows "Unable to contact Transsend server" (unreachableErrorMessage is never shown, as on Android). A non-OK status shows the server's errorMessage exactly, even when blank. Empty results show emptyResultsMessage or "No results returned.". The chooser title is resultsHeader unless empty, else "Results". Rows fall back to the template name or summary only when the command has no title/detail items; a title that renders blank stays blank. These are static helpers on `ZinRemoteLoadResultsView`.
- Merge (#47, #162, #4, #54): `mergeRemoteData` now puts every key. Fields go through applyValue and are marked with `willWriteProgrammatically` using the value after the write. Metadata is typed via `set(fromValue:)`. Rows at a list card's dataId replace its entries via load(rows:) + hydrateListCardEntries: fresh, parented children with no child defaults, or the raw rows held when the child template is missing. `listCardEntriesReplaced` then refreshes an embedded table. Keys nothing owns, and keys on separator/button/placeholder fields, become typed extraItems.
- Events: `ZinRemoteLoad.apply` merges, then runs dispatchValueChanges over every key (no dedupe, one visibility pass), then REMOTE_LOAD. It is not skipped when a list card is showing.

B. Location stamps (#14, #49, #176, #15, #48)
- The stamp no longer waits: it reads `LocationManager.currentFix` (last fix, else manager.location, nil without permission) or writes "unavailable".
- `ZinGeoStamp.format` mirrors Location.convert(FORMAT_DEGREES): a '-' prefix, then up to 5 decimals, half-even, trailing zeros dropped, no grouping, in the device locale; NaN or outside ±180 becomes "unavailable".
- `ZinGeoStamp.put` writes a STRING through `putString` whatever holds the target id (an undeclared id becomes an extra item) and marks the field. It no longer calls valueWrittenByCode, JS or reconcile.
- The "Nowhere to store the position" alert is removed, and the overlay reads "Getting current location…". The GEO_STAMP action still runs from a Task hop, so it lands after its batch, as Android's does from its location thread.

C. Message location (#205, #175)
- `ZinMessageSend.messageLocation(root:fix:)` gates the location on `settings.captureLocation` inside sendFull and sendPartialCopy, so set-value sends are covered too.
- The location is now a CLLocation read at send time, and `message(forMessage:)` sets latitude, longitude and altitude.
- `LocationManager.requestFix()` listens for one fix and then calls stopUpdatingLocation. It is started only by forms where the new `AMSTemplate.usesLocation` is true (captureLocation, a location command or a GEO_STAMP action) and by a stamp. Other forms never ask for permission.

D. Call (#57)
- `callNumber(at:in:zinData:)` reads only Android's STRING slot: a text value, a STRING list id, STRING metadata, a held STRING, or a STRING extra item. `storedString` now also reports a STRING list id.
- With no number the alert is "Call Failed" / "No number defined". ZinPhone sanitising and the iOS tel: confirmation stay.

Existing tests updated: calls to `currentData()` in 5 files now use a `remoteLoadPayload()` test extension. In DynamicListTests, callNumber on an INT-id list field now returns nil (Android reads only a STRING there, so the old "123" expectation no longer holds), and the empty-row test now uses `ZinRemoteLoad.validationReport`.

Behaviour to check:
- Stamps use Locale.current, so a decimal-comma device writes "36,84846, 174,76333". That matches Android but is ambiguous; switch to en_US_POSIX if you'd rather have a fixed format.
- Remote-loaded list-card rows go through the existing entry loader. In a draft that has never left the device, that loader drops a media uuid with no bytes behind it; Android would keep it as a STRING. I didn't change this.

Files: `/Users/mike/Development/Transsend-IOS/Transsend/TranssendData/SystemEnums.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/TranssendSwiftProtoIO.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinModel/AMSTemplate.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinModel/ZinMessage.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinRemoteLoadResultsView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinTemplateDetailView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUtil/ZinData.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUtil/ZinUrl.swift`, `/Users/mike/Development/Transsend-IOS/Transsend.xcodeproj/project.pbxproj`, `/Users/mike/Development/Transsend-IOS/TranssendTests/RemoteLocationCallTests.swift`, `/Users/mike/Development/Transsend-IOS/TranssendTests/CrashHardeningTests.swift`, `/Users/mike/Development/Transsend-IOS/TranssendTests/DynamicFieldsTests.swift`, `/Users/mike/Development/Transsend-IOS/TranssendTests/DynamicListTests.swift`, `/Users/mike/Development/Transsend-IOS/TranssendTests/ListFieldIdentityTests.swift`, `/Users/mike/Development/Transsend-IOS/TranssendTests/TextValuesTests.swift`

### `validation-rules`

I implemented all 16 findings in "validation-rules". The build is green and all 309 unit tests pass (TranssendTests only; TranssendUITests not run, as instructed).

A. Text validation
- Parser (TranssendSwiftProtoIO readTextFields, mirroring AMSIO.java:564-586):
  - RANGE is kept only when both bounds exist and min <= max; REGEX only with hasRegexValidation; JS only with hasJsFunction. Otherwise there is no method.
  - Bounds, pattern, function and errorMessage are read only inside hasValidationMethod.
- extraIsValid:
  - I kept text-values' `!hasValue` gate. It is Android's null value exactly, and more precise than the brief's "trimmed empty": a "" written by JS or a remote load is a value and is judged, as on Android.
  - RANGE now parses with `AMSTextField.javaDouble`, a port of Java `Double.parseDouble`. It trims per String.trim, accepts exponents and f/d suffixes, and rejects inf/nan/bare hex.
  - The numeric/decimal fallback uses `AMSTextField.isParsable`, a port of NumberUtils.isParsable. It rejects '5.', '+5', exponents, hex, NaN/Infinity, and accepts any BMP decimal digit. I checked every case against commons-lang3 3.13 with javac/java.
- invalidMessage is now a property:
  - It returns the errorMessage even when blank.
  - A numeric/decimal field with no message gets "Invalid value for <static label>."
  - Otherwise it returns nil, and the report appends only "\n".
- hasValidValue trims like Java String.trim.

B. Validity separate from the report text
- New Bool `AMSTemplate.isDataValid(onlyCard:requiredDataIds:zinData:)`, a port of isDataValidForForm. It always uses checkOnlyIfVisible false and always checks list cards.
- `validationErrors` now only builds the text:
  - names only the first invalid list card, in card order;
  - adds the max-entries block: a blank line whenever any card has maxEntries > 0, then '<name> allows at most N entry/entries.' for each card over its maximum;
  - the includeListCards parameter is removed.
- Callers switched to the Bool: send (sendValidation keeps Android's `valid && isDataValid` order), set-value validateOnSend, the remote-load required check, and listCardContainsInvalidData's entry check.
- New `ZinMessageSend.linkValidation(from:form:zinData:)` handles validateCurrentCard:
  - a form card checks its own fields (hidden VALIDATION_ALWAYS fields count) plus every list card, and reports that card's section and the list-card lines;
  - any other card passes.
- The removed validateFields(inCard:) caused the old bugs: a list card validated every form card, and hidden ALWAYS fields and list cards were skipped.
- Every validation alert is now titled 'Validation Error'.

C. Visibility parse
- grouping is `pb.grouping == .and ? .and : .or` (proto default OR); action is `.hide ? .hide : .show`.
- The code switches on r.type:
  - Status rules need hasStatus, and StatusVisibilityRule no longer has a comparison, so IS_NOT reads as IS.
  - Value rules need only hasDataID, use comparison default IS and valueType default STRING, and take the rule's own value for every comparison, HAS included.
- `action` and `Rule.type` are proto2-required, so a template with an untyped rule fails to decode on both clients. The brief's "untyped rule kept" test can't be written; the parser just uses r.type.

D. Typed rule values
- RuleValue cases:
  - `.missing` when absent.
  - `.string` for a text value, a STRING-identity list id, STRING metadata, and a received message's photo uuid (androidStatus .in, non-blank uploadedAttachmentId, no bytes).
  - `.list` for choice selections.
  - `.other` for a set date, a range with a value, captured/restored media, INT-identity or MAP list values, and metadata, held values and extra items that are neither STRING nor INT_LIST. Metadata is typed via messageItem().
- compareList compares IS/IS_NOT in order (no sort).
- compareString:
  - uses Java-exact equality for IS;
  - finds an empty rule value in any non-blank value for CONTAINS;
  - uses Java whitespace for blank.
- This deliberately copies Android's limitation: a 'date/photo/range has value' rule never passes, except for a received photo's STRING uuid. Check live templates for such rules.
- Beyond the brief: dynamic label/required/editable now follow Android exactly:
  - a STRING "" is a real label and means not required and not editable;
  - a non-STRING value keeps the static label and static required flag but locks the field.

Remaining iOS difference: a reply's copied photo uuid reads as `.other`, while Android keeps it as STRING. Per the brief, only androidStatus .in yields `.string`.

Existing tests I changed because the behaviour legitimately changed:
- TranssendTests.testStatusRulesUseAndroidStatuses: new StatusVisibilityRule init.
- TranssendTests.testRangeAndRegexTextValidation: a regex field with no message now adds no invented text; the test asserts validity instead.
- ItemRoundTripTests (2 places): INT and STRING_LIST held values read as `.other`, not `.missing`; both evaluate the same.

Note for later packages: iOS has no entry move-back validation yet. listcard-noedit should decide it with isDataValid() and build the text with validationErrors().

Files: `/Users/mike/Development/Transsend-IOS/Transsend/ZinModel/AMSTemplate.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/TranssendSwiftProtoIO.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUtil/ZinSetUp.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUtil/ZinText.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinModel/VisibilityConfig.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinTemplateDetailView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend.xcodeproj/project.pbxproj`, `/Users/mike/Development/Transsend-IOS/TranssendTests/ValidationRulesTests.swift`, `/Users/mike/Development/Transsend-IOS/TranssendTests/TranssendTests.swift`, `/Users/mike/Development/Transsend-IOS/TranssendTests/ItemRoundTripTests.swift`

### `autosave-settings`

All ten findings in the autosave-settings package are implemented. The build is green and the full TranssendTests suite passes (TEST SUCCEEDED, 336 test cases, 21 of them new).

A. Settings defaults (#268, #276). SystemEnums.Settings now holds each setting's key and a single default, and every @AppStorage reads from it. The main changes: AutoSaveMss is false in code, AutomaticSync is true, MessageLimit is "100" (was "500" in Settings), and DebugLogging is false (ZinUrl and TranssendApp defaulted it to true). CompressPercent now defaults to 75, Android's quality. Android's first-visit behaviour is mirrored: SettingView.onAppear calls ZinSettings.applyFirstVisitDefaults(), which writes AutoSaveMss = true and AutoDelMss = false only when those keys have never been stored.

B. Managed configuration (#275). New file Transsend/ZinUtil/ZinSettings.swift (registered in the pbxproj). It reads com.apple.configuration.managed before the preference, using Android's keys: host, port and SSL; sync on/off and interval (never under 15 minutes); auto-save; auto-delete with its type, expiry and limit; compression and quality; and the three logging keys. ZinUrl (new gatewayURL helper), ZinMessage compression, the ZinData purge and the push log all read through it. SettingView greys out only the rows Android greys out (host, port, SSL, sync, interval, logging) and shows the value in effect there. Auto Save, auto-delete and compression rows stay editable even when managed. SettingView and MainPageView listen for UserDefaults.didChangeNotification so a pushed config takes effect.

C. Automatic sync (#277). MainPageView.reconcileSync() runs on appear, on changes to the sync toggle or interval, and on defaults changes; the timer stops on disappear (logout). Each tick downloads messages and then lists, as Android's polling worker does (AMSPolllingSyncWorker). Background polling like Android's WorkManager would need BGAppRefreshTask and is out of scope.

D. Leaving a message (#188, #269, #270). The message's own form (message != nil, parentTemplate == nil) hides the system back button, which also stops swipe-back, and gets its own leading Back, rendered like the system chevron. The logic:
- A never-saved message asks "Discard Unsaved Message?" (Cancel / Ok), even with auto-save on; Ok pops without saving.
- An editable message with changes is saved and closed when auto-save is on; otherwise it asks "Discard Unsaved Changes?".
- Anything else just closes.
The onDisappear auto-save is gone, so opening a list-card entry no longer saves a new message. Change detection lives in a new class, ZinOpenMessage (in ZinTemplateDetailView.swift). It compares a snapshot of what a save would write, taken after load and before the card renders. A new message always counts as changed, and the snapshot is retaken after every save.

E. Periodic auto-save (#271). ZinOpenMessage runs a 120 s clock, started only if auto-save is on when the message opens. On each tick, if auto-save is still on, the message is editable and something changed, it saves the draft, sets the status to draft, retakes the snapshot and calls backToRoot(). The clock survives entry pushes. It stops on exit, Send, Save Draft and backToRoot, and stops for good (no restart) on the first background or sub-screen save.

F. Saves when covered or backgrounded (#272). ZinData.persistOpenMessage() saves the open root message as a draft whatever the auto-save setting (read-only messages are skipped) and stops the clock. It is called:
- when the app goes to the background (RootView);
- before the camera, photo picker (now a Button plus .photosPicker), photo viewer, scanner and signature pad;
- when the list chooser opens;
- when the call command's tel: URL is accepted.
Registering a second open message over another saves the covered one. It is not called for the date sheet, the remote-load chooser or list-card entries.

G. Template grouping (#233). ZinTemplate.tags is a new defaulted property, filled by storeTemplates. With GroupTemplates on, ZinTemplateView shows collapsed groups by tag: underscores become spaces, untagged templates go under "Other", groups sort in string order, and a template appears under each of its tags. Android's settings row for this is commented out in preferences.xml, so no Settings row was added; the setting stays off unless set another way. Adding the row is a one-line change if wanted.

Verification:
- A store written by the build before ZinTemplate.tags opened with the new build, kept its rows and read tags as [].
- Screenshots rendered in the app: the form's leading Back, and the collapsed grouped template list.
- All temporary harness code was removed; TranssendTests.swift is byte-identical to the baseline.

I did not edit CLAUDE.md, but its "Settings live in @AppStorage" note is now incomplete: settings are acted on through ZinSettings, which reads the managed config first.

Files: `/Users/mike/Development/Transsend-IOS/Transsend.xcodeproj/project.pbxproj`, `/Users/mike/Development/Transsend-IOS/Transsend/TranssendData/SystemEnums.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUtil/ZinSettings.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUtil/ZinData.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUtil/ZinUrl.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinTemplateDetailView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinTemplateView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinMediaFieldView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinFormCardView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinListIndexView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinModel/ZinTemplate.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinModel/ZinMessage.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/SettingView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/MainPageView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/RootView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/TranssendApp.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/LoginView.swift`, `/Users/mike/Development/Transsend-IOS/TranssendTests/AutoSaveSettingsTests.swift`

### `summary-parserutils`

I ported Android's ParserUtils.summaryForMessage (ParserUtils.java:37-155) once, into a new file, Transsend/ZinUtil/ZinSummary.swift. It is registered in project.pbxproj in all four places. It has three parts:
- `ZinSummaryData` turns stored items (and a remote-load `TranssendDictionary`) into Android's data map. It uses `isAndroidDataValue`, so FLOAT, DOUBLE, BOOLEAN, TIMESTAMP, BYTES, LIST, UNKNOWN, empty arrays and empty MAP shells count as no value. When an id repeats, the last value wins.
- `ZinSummaryPart` is one part type built from `AMSSummaryTemplateItem`, `SummaryPart` or `TitlePart`. An UNKNOWN stored part is skipped instead of printing 'UNKNOWN'.
- `ZinSummary.render(...)` does the rendering.

Rendering rules:
- **STRING part:** printed as is.
- **DATA part, date:** a DATE shows only at an AMSDateField, as unpadded d/M/yyyy, plus unpadded ' H:m' for dateTime only. A TIME field shows the date alone. A DATE anywhere else shows nothing.
- **DATA part, choice labels:** an INT_ARRAY shows only at a choice group, as labels joined with ', ' in stored order. Out-of-range indices are skipped. Dynamic choices come from the STRING at choicesDataId in the data being rendered, split on ',' with empty tokens dropped and no trimming. Anything else is nothing.
- **DATA part, list field:** the row is found by typed id through `zinData.listItem` (INT id on an INT list, STRING on a STRING list, anything else finds nothing). It renders `list.summaryParts` when the list template is not the current template and those parts are non-empty, otherwise the list template's summary. Template identity is stable because `ZinData.listTemplate(of:)` caches one decoded template per list; the cache is cleared on list sync and on reset.
- **Other values:** printed as Java's toString would. STRING as is, INT/LONG as digits, STRING_ARRAY as '[OK]' / '[a, b]'. In a DATA_ARRAY path, an INT_ARRAY prints as Trove '{1, 2}' (checked against the trove4j 3.0.3 source) and a DATE as `Date.toString()` 'EEE MMM dd HH:mm:ss zzz yyyy' in en_US_POSIX. The zone abbreviation comes from ICU, so it can read 'GMT+10' where Java prints 'AEST'.
- **DATA_ARRAY:** walks the path. A missing id stops it. A MAP steps into the map. A list field switches the template to the list template and the data to the row; if the list is missing, both are kept. After a row isn't found, nothing more renders. Any other value is printed raw.
- **Calendar:** dates use a Gregorian calendar in the device time zone, which matches `Calendar.getInstance()` for every locale except th_TH.

Where it is used:
- **(a) Message rows (MainPageView):**
  - Rows render through the port using the catalogue template's titleItems/summaryItems. The template is only read, never handed to a screen.
  - [#298] The title is the template name only when there are no title items; otherwise the rendered title is shown even when blank.
  - [#299] 'Sort by summary' now compares byte-wise over UTF-8, so upper case sorts before lower and an empty summary sorts first.
  - [#295] A message whose template is missing now shows a normal row: status icon, 'Error Template Missing', the time, and 'Template Missing' as the summary (iOS stores no summary). The row is a Button that alerts 'Template missing for message. Update your templates and try again.' Which views show it is unchanged. `openMessage` failures use the same text.
  - The body now reads `listsVersion`, so rows redraw after a list sync.
- **(b) List chooser rows (ZinListIndexView), #292:**
  - ZinList gains defaulted `hasItemLabelTemplate` and `hasSummaryTemplate`, set in `storeLists`. Computed `usesItemLabelTemplate` and `usesSummaryTemplate` also treat stored non-empty parts as present, so lists stored before this change work until the next sync.
  - Title: 'Error' when the row has no value at identityFieldId. Otherwise the item label template when present (even if it renders blank), else the identity value's toString.
  - Detail: summaryParts or tempSummaryParts, picked by presence and rendered once.
  - The tempItemLabelParts and filterText display fallbacks are gone. Search still uses `filterTargetText`.
- **(c) List-field selection text (ZinListDetailView), #293:** displayItems when non-nil, else the list's summary template when present, else the list template's summary. Rendered once with the cached list template. The filterText and all-columns fallbacks are removed.
- **(d) Initial filter, #294:** `resolveInitialFilter`, `liveValue` and `resolvePath` are replaced by `ZinListIndexView.initialFilter(for:zinData:)`. It renders `listField.initialFilterItems` over `listField.rootTemp` and the form's current data map (`ZinMessage.remoteLoadItems`), only when there is an initial filter template. The Yellow Card's {JobNo.JobDescription} path [3,3] now resolves to the picked job's description.
- **(e) Remote-load chooser, #291:** title and detail render through the port with a TranssendDictionary adapter and zinData. `ZinSetUp.summary`, `displayString` and `format` are deleted. `dictionaryFromProtoData` no longer requires the type to be set, so an item with no type reads as STRING, as on Android.
- **(f) Notifications:** `AMSTemplate.notificationText(for:zinData:)` renders through the port, and ZinData passes itself.
- **Part filtering, #300:** a new `TranssendSwiftProtoIO.keepsSummaryPart` drops STRING parts without stringPart, DATA parts without dataId and DATA_ARRAY parts without ids. It is used in `summaryItems(fromProto:)` and in every TitlePart/SummaryPart builder in `storeTemplates`/`storeLists`.

Removed and left alone:
- `ZinText.getTitlePartText` and `getSumPartText` are removed. `ZinText.getSummaryText` stays only for list-card entry rows, which belong to a later package.

Test changes:
- Two ReceivedMessagesTests notification tests used dataId 28 (the Plant list field). They now expect Android's output: 'Inspection Template ' with no Plant list on the device. The alert and title checks use the Operator text field (151) instead.

Build and tests:
- The full TranssendTests suite passed: 355 test cases, TEST SUCCEEDED, and the build is green.
- Not visually checked: I did not render the new missing-template row or the chooser rows in a screenshot harness, because MainPageView needs @Query and network sync. Their text logic is unit-tested through static helpers.
- No harness files were left behind.

Files: `/Users/mike/Development/Transsend-IOS/Transsend/ZinUtil/ZinSummary.swift`, `/Users/mike/Development/Transsend-IOS/Transsend.xcodeproj/project.pbxproj`, `/Users/mike/Development/Transsend-IOS/Transsend/MainPageView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinListIndexView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinListDetailView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinRemoteLoadResultsView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinTemplateDetailView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUtil/ZinData.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUtil/ZinSetUp.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUtil/ZinText.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinModel/ZinList.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinModel/AMSTemplate.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/TranssendSwiftProtoIO.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/TranssendData/SystemEnums.swift`, `/Users/mike/Development/Transsend-IOS/TranssendTests/SummaryRenderingTests.swift`, `/Users/mike/Development/Transsend-IOS/TranssendTests/ReceivedMessagesTests.swift`

### `form-structure-tabs`

All 13 findings in form-structure-tabs are implemented. The build is green and all 379 TranssendTests unit tests pass (23 of them new).

A. Tabs (#43, #10, #187, #189, #222)
- The card picker (new private ZinCardTabs view in ZinTemplateDetailView.swift) only appears when template.settings.showCardsAsTabs is set.
  - It lists visible cards that aren't embeddable list cards (new AMSTemplate.displayableCards, hasTab and tabCards).
  - Each entry, and the collapsed label, uses the card's titleItems rendered through ZinSummary against the form's current data (AMSTemplate.tabTitles). It falls back to card.name when there are no items or the result is blank. Because it is its own view, only the bar re-renders as values change.
- Navigation title: the template name with tabs, otherwise the current card's name (EditMessage.java:901-906).
- TAB_NAVIGATION: onChange(of: cardIndex) moved to the VStack and gated by ZinCardNavigation.raisesTabNavigation. It runs only for a real tab change (a user pick, or a link in a tab template).
  - Opening a form on its root card no longer fires it. Nor does the root reset when a reused view loads another message, an entry opening, or a link move in a template without tabs. Every assignment the form makes itself goes through showCard(), which sets a @State programmaticCardChange flag, and only when the value actually changes.
  - A user tab pick inside an entry form whose child template shows tabs still fires TAB_NAVIGATION, as on Android. The finding #10 fix proposed a message != nil check, which would have blocked this; only the entry's opening is excluded.
- Links to cards go through ZinCardNavigation.linkMove.
  - With tabs: nothing happens unless the target has a tab and isn't the current card.
  - Without tabs: any existing card can be reached, embeddable ones included. A link to the current card or to a missing card rebuilds the current card, as Android's moveToCardWithId plus renderCurrentCardFragment does. This replaces the old "Card not found" alert.
- Embeddable list cards reached that way render through ZinListCardView instead of the red "List card is embedded" text. iOS Back is unchanged.

B. Field sets (#159, #221)
- AMSFieldSet.layoutHorizontal is now parsed (defaults to false).
- New AMSFieldRun and AMSFormCard.fieldSet(of:) / fieldRuns() give buildLayout's grouping: consecutive fields in the same resolved set share a run, and an unknown set id counts as no set. This is exposed for the inline-embedded package.
- ZinFormCardView renders a horizontal run as one Section: an HStack of equal-width fields, with each label heading its column from the section header, so the labels keep the header's look and line up with their fields.
  - Outlined inputs get their own outline inside the run.
  - A run whose fields are all hidden draws no row. The set title is never shown.
- Vertical runs render exactly as before.
- New spacing knobs: SystemEnums.UI.FieldSetColumnSpacing and FieldSetOutlinePadding, as per-OS computed values. These are starting guesses for Mike to tune.

C. Order ties (#85, #236, #53)
- Form cards append fields in Android's order: text, range, date, choice, list, separator, media, embedded, button.
- Form cards and list cards append commands in Android's order: call, location, remoteLoad, setValue, link, action.
- Fields, commands and the template's cards are then sorted with a new TranssendSwiftProtoIO.stableSortedByOrder, which breaks ties by read position.

D. Text uiStyle (#72, #199, #228)
- New Transsend/ZinModel/AMSTextStyle.swift:
  - AMSTextStyle covers every UIStyle field.
  - AMSStyleCondition keeps only IS, IS_NOT and HAS_VALUE rules that have a comparison and a data item holding a non-blank STRING or non-empty INT_ARRAY. Unset grouping reads as OR. A rule on a missing value is false, IS compares type and value, and HAS_VALUE accepts any value.
  - AMSTextAppearance mirrors how TextStyleHelper leaves attributes on the TextView: alignment, text style and padding are always set, while colour, size, shadow and background carry over when a later style doesn't set them.
- AMSTextField gets uiStyle and conditionalUiStyles (parsed from tf.uiStyle / tf.conditionalUiStyle), plus shownStyle, styleContained and styleWatch.
- selectedStyle: with conditional styles, the first whose condition holds, otherwise no style (never the base). The base uiStyle applies only when there are no conditional styles.
- When a style is chosen:
  - Card, table-row and embedded-entry builds call buildStyle. The styled container, and following changes to the rule values, happen only if a style applied at build.
  - onInlineEntryBound mirrors the inline editor's two passes, and there the rule observer is always on.
  - reconcileVisibility re-selects when a rule value or the field's own value changes, and keeps the last applied style when nothing matches.
- ZinTextFieldView's read-only branch renders through the new ZinStyledText:
  - colour, alignment (centred when unset), size in dp, bold or italic
  - shadow and padding in pixels via displayScale
  - an oval badge of backgroundRadius dp, stroked when a stroke colour is set
  - the 8pt container padding (SystemEnums.UI.StyledTextVerticalPadding) only when contained
- Colours go through a new ZinColors.android(), which reads Android's #RRGGBB, #AARRGGBB and colour names. Unstyled text keeps its current cyan, now named ZinColors.displayText.
- ZinSetUp.RuleValue is now Equatable.

Screenshots were rendered in a temporary app-hosted harness; the harness file and its pbxproj entries are removed. The "before" shots were built from the baseline tree extracted into scratch, which has also been deleted. All four are in /private/tmp/claude-501/-Users-mike-Development-Transsend-IOS/597c42b0-c848-4cc0-9d2f-8c1a08b4bc38/scratchpad/shots/:
- fst-before-tabs.png and fst-before-notabs.png: the picker is always shown, all display text is cyan, and field sets are stacked.
- fst-after-tabs.png: tab bar titled "Job 4471", centred green bold text, a 7 badge, and right-aligned italic red text with a shadow chosen by a condition.
- fst-after-notabs.png: no picker, the title is the card name, and Qty/Unit/Weight sit in one row.

Files: `/Users/mike/Development/Transsend-IOS/Transsend/ZinModel/AMSTextStyle.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinModel/AMSTemplate.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/TranssendSwiftProtoIO.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinTemplateDetailView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinFormCardView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinTextFieldView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinColors.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/TranssendData/SystemEnums.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUtil/ZinSetUp.swift`, `/Users/mike/Development/Transsend-IOS/Transsend.xcodeproj/project.pbxproj`, `/Users/mike/Development/Transsend-IOS/TranssendTests/FormStructureTabsTests.swift`

### `template-links`

Template links now open the linked template as a sub-form, following Android's viewSiblingTemplate. The "Not available" alert is gone. The build is green and all 398 unit tests pass: 16 are new, and 5 existing tests were changed only to pass the new current-card argument.

**Parsing (#56, #230).** readLinkCommands now drops the same links Android drops:
- a CARD link with no cardId
- a TEMPLATE link missing its numericTemplateId or its dataId
- a CONDITIONAL link with no branches

A branch is dropped unless it has a condition with an explicit operation, a dataId and a value, plus a cardId (CARD) or a numericTemplateId and dataId (TEMPLATE). A conditional link whose branches all drop is still kept and goes nowhere. AMSLinkCommand.dataId is now a plain Int that reads 0 when unset, so LINK_NAVIGATION always fires. The proto marks the condition's dataId, operation and value as required, so a template missing one fails to decode on both clients; those guards mirror Android but can never be exercised.

**Conditions (#42, #114).** ZinSetUp.linkConditionMet now takes a currentCard and returns false when there is none. It reads the value the data map holds at the dataId (ruleValue):
- A STRING is compared exactly.
- An INT_LIST only counts through a choice group on the card showing (matched by dataId). Only its first selection that is a valid index into the template's choices is compared, by label.
- Anything else, and any missing value, is false for both operators.

The brief said "trimmed text" and "non-blank metadata". I kept Android's exact rule instead: compare whatever STRING is stored. iOS already stores typed text stripped and removes blank input, so this matches Android. The one visible difference is that a "" written by JS still compares, as it does on Android.

**Sub-form data (#37, #256).** AMSTemplate.linkedForm(templateId:at:zinData:) does the opening, and each form keeps its opened sub-forms in `linkedForms`, which reset on every repopulate.
- It reuses the sub-form already at that key. Otherwise it decodes a fresh one with templateFor, parents it and gives it the message's status and editability before any values go in.
- With a stored MAP it fills from that MAP only. Without one it seeds the linked template's default text and default data (applyCreationDefaults with newMessage false), with no CREATE event.
- The sub-form is stored at the key before its root card is checked. It returns nil when the template is missing, it has no root card, the slot holds something other than a MAP, or the key is one of the form's own field slots. The view then just rebuilds the current card, with no alert.
- Keys: a direct link uses cmd.dataId, which is where the gateway maps it (confirmed in AMS DataElements.scala:85/93). A conditional TEMPLATE branch uses the branch's targetDataId.
- ZinMessage.innerSave writes each opened sub-form as a MAP item at its key, with its attachments, even when empty. List-card entries nest the same way. A stored MAP no link has opened goes back unchanged. Root validation does not look inside MAPs.

**Status (#262).** inheritMessageState now also copies mssStat and passes state down to sub-forms as well as entries, and adoptStatus pushes it through. A received or sent message's sub-form opens read-only.

**Toolbar (#258).** A sub-form never offers Send or Save Draft. It offers Reply, Resend and Retry only when the linked template is itself a root template, using its own settings and the root message's status. These act on the root message, and Reply and Resend close every screen of the message: the root form records its path depth, and `closeMessageForms` pops back past it. The current card's commands are always listed.

**Back (#259).** From a sub-form opened on a form card, Back is the plain system pop and the sub-form stays kept. If the link was on a list card and the sub-form's card has not moved since opening, a custom Back runs ZinTemplateLinks.leavingReport on an editable message: the linked template's performDone and its value changes, then its performValidation, then its standard check. If that fails it shows "Validation Error" with OK, plus Ignore when the list card allows it.

**JS (#260).** combinedJS for a sub-form, and for entries inside it, is the message root's script only. The linked template's own functions are never in scope, a blank root script runs nothing, and no CREATE/REPLY or tab-navigation event fires on arrival. The parent's LINK_NAVIGATION runs before any rebuild, as on Android.

**Commands (#261).** Commands in a sub-form act on the sub-form. Set-value's validate-on-send checks the sub-form. A full send runs the root's done and validation plus the sub-form's own check, then saves and sends the whole root message with the MAP inside. A partial send sends a copy of the root message.

**Checked on screen.** I rendered four screens in a temporary app-hosted test (since removed): the root form shows Send and More; a sub-form shows neither; one opened from a list card shows the custom Back; a received message's sub-form is read-only.

**Decision for you.** When a received message has no MAP at cmd.dataId but has one at key 0 (what Android devices send), I do not read key 0 as a fallback. The brief said to confirm this with you or the server team first.

Files: `/Users/mike/Development/Transsend-IOS/Transsend/ZinModel/AMSTemplate.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinModel/ZinMessage.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUtil/ZinSetUp.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/TranssendSwiftProtoIO.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinTemplateDetailView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/TranssendData/SystemEnums.swift`, `/Users/mike/Development/Transsend-IOS/Transsend.xcodeproj/project.pbxproj`, `/Users/mike/Development/Transsend-IOS/TranssendTests/TemplateLinksTests.swift`, `/Users/mike/Development/Transsend-IOS/TranssendTests/DynamicFieldsTests.swift`, `/Users/mike/Development/Transsend-IOS/TranssendTests/DynamicListTests.swift`, `/Users/mike/Development/Transsend-IOS/TranssendTests/ListFieldIdentityTests.swift`, `/Users/mike/Development/Transsend-IOS/TranssendTests/TextValuesTests.swift`

### `list-chooser`

I ported Android's list chooser into the iOS app. The build is green and all TranssendTests unit tests pass (xcodebuild test -only-testing:TranssendTests: TEST SUCCEEDED, no failures), including the 16 new ListChooserTests cases.

What changed:

1. New list options are stored on ZinList. Each property has a default, so the store migrates implicitly. storeLists reads each proto field only when it is present, as AMSList.fromProto does:
   - orderFieldDataId (-1 when absent) and orderDesc
   - searchTypeValue, read through `searchType` (contains / startsWith / endsWith; contains when absent)
   - singleLine and processHtml
   - filterHint, and filterFieldId (the single filter field id; Android's search hint and keyboard use it even when there are several filter fields)
   - indexMap: [String]?. It is built from the rows at sync, the way DownloadListsAction builds it. It is nil for lists stored by older builds, and those are computed from their rows instead.

   The filter columns now follow Android: one id per multipleFilterField name. With no names, the single filterFieldId is used, and it is added even when it has no name.

2. New file Transsend/ZinModel/ZinListChooser.swift, registered in the pbxproj. It holds the rules as pure functions:
   - **Categories:** a row's category is a non-blank STRING at indexFieldID. A row is offered only if its id has the list's declared type, but its category still counts.
   - **Which screen opens:** a preselected category opens its rows; more than one category opens the category screen; exactly one opens its rows; none shows the alert.
   - **Category screen:** only categories with rows, sorted by name as Java compares strings (UTF-16), and the search matches names ignoring case.
   - **Preselection:** the Selected Category Template is rendered over the form and must equal a category name exactly.
   - **Order:** a stable merge sort. Only STRING/STRING and INT/INT pairs compare, which is what Android's AMSAbstractDataValue.compareTo actually does. The brief said LONG, DATE and DOUBLE should sort too, but on Android they compare equal and keep download order, so I followed Android.
   - **Search:** typed per column. A blank query keeps every row. A missing column never matches. A STRING column must be non-blank and match by the search type, ignoring case. An INT column matches only a query of digits (commons-lang isNumeric). Any other type always matches. A row matches if any of its filter columns does.
   - **Search hint and keyboard:** the hint is the filterHint, or "Filter by <label>", and appears only when the list template has a field at the filter id. The keyboard is .numbersAndPunctuation when the filter column is the list's INT id.
   - **Record detail:** each row gets its own freshly decoded, read-only template. It is loaded from the whole row, carries a status for the status rules, and has visibility primed.

3. The chooser screens:
   - ZinListIndexView is now the entry screen. It saves the open message once, works out the preselection and initial filter once, and shows either the new ZinListCategoriesView ("Name (count)") or the new ZinListItemsView.
   - A new id-based route, Route.listCategory, opens a category's items from the category screen. A pick there closes both screens, as Android's result passes back through the category activity.
   - The items screen title is "List - Category". A spinner shows only until the rows have loaded; after that, no rows or no matches is an empty list with the search field kept.
   - Row text is rendered once per load instead of on every keystroke.
   - Single-line lists show the title only.
   - processHtml lists convert title and detail through NSAttributedString HTML import into SwiftUI attributes (bold, italic, underline, strike-through, colour). Each row converts the first time it appears (not while the view is being drawn) and the result is cached.
   - Rows are full width and the whole row is tappable. There is no long-press preview, since Android has none.
   - ZinData caches each list's categories per list sync.

4. List field (ZinListFieldView):
   - Fallback prompt is "Select Item From List"; the list's own noSelectionMessage still comes first.
   - The Clear button reads "Clear <label>" and is full width.
   - A missing list shows "Associated list not found."
   - For a list with no categories, the field and the lists screen (ZinListView) show Android's alert "List contains no items. Contact your administrator." and do not navigate.

5. Record detail (ZinListDetailView):
   - The browse screen (isScreen) is a Form using ZinFormCardView with a new groupsFieldSets: false flag. Every field gets its own section, ignoring field sets, and uses each field's own visibility, as Android's listItemDetailView does. The title is the template's name.
   - Inside a list field, the record shows each visible field's label and read-only ZinFieldView. Buttons are borderless so each responds only to taps on itself.
   - Phone fields keep ZinFieldView's dial button, as an iOS extra.

Deliberate deviations:
- Rows Android drops are dropped only in the chooser. They are still stored, so list-field id resolution is unchanged.
- A list with no filter column keeps the iOS title-text fallback. On Android such a search matches nothing.
- The row identity check also accepts a column matched by the identity field's name. This only differs from Android when the server sends names, and the gateway strips them.
- I added a magnifying-glass icon in front of the search field. Otherwise, with no hint (always the case on the category screen), the field is invisible in the toolbar; Android's search view always shows its icon.
- I removed the now-unused ZinList.filterText and ListItem.filterShow, and some stale commented-out code in ZinListFieldView.

I checked the screens visually with a temporary render harness: category screen, HTML rows, single-line rows, a form with an inline record, an empty-list field and the record screen. The first shots showed rows drawn under the navigation bar, so I went back to the old Spacer-above-List layout; the reshoot shows them below the bar. I then removed the harness; it was a temporary test method, so no pbxproj entries were involved.

Files: `/Users/mike/Development/Transsend-IOS/Transsend/ZinModel/ZinListChooser.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinModel/ZinList.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUtil/ZinData.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinListIndexView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinListDetailView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinListFieldView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinListView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinFormCardView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/ZinUIs/ZinColors.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/TranssendData/SystemEnums.swift`, `/Users/mike/Development/Transsend-IOS/Transsend/MainPageView.swift`, `/Users/mike/Development/Transsend-IOS/Transsend.xcodeproj/project.pbxproj`, `/Users/mike/Development/Transsend-IOS/TranssendTests/ListChooserTests.swift`


## Appendix B — Reviewers' open items, by package

### `crash-hardening`

- Existing issue, not from this package: ZinTemplateDetailView.onAppear calls LocationManager.shared.checkLocationAuthorization() on the main thread every time a message opens. On this simulator the first call blocked the main thread for about 10 seconds, which I measured while investigating why the new navigation test took 13 seconds. It is worth checking on a device and moving off the synchronous path, but that is outside this package.
- Existing issue, owned by the sync-post package (#288): getLists calls modelContext.delete(model: ZinList.self) before checking the response. On a failed or offline sync, autosave can commit that delete and wipe every list. The list screens no longer crash when this happens; they show List Not Found.
- Minor: AMSRangeField.setValue is still a Float. A JS or remote Int32 above 2^24 loses precision, and Int32.max rounds to 2^31, which saveItems then replaces with the initial value. It no longer traps. Changing setValue to Int32 as #59 suggests would remove this.
- Owned by field-views (#83): the range label still prints a Float ('3.0'), still shows min/max labels, and a read-only range still shows a disabled Slider instead of only the value.
- The claim design depends on SwiftUI giving each pushed detail screen its own @State. If startReply/startResend's removeLast+append ever reused the old screen's state without firing onAppear, the original message would stay claimed, so it would not be purged, until that screen is popped. That delays a purge but cannot crash.

### `item-roundtrip`

- Checked and confirmed: fromWire guards and recursion match AMSIO.fromProtoData, including the unset type counting as STRING, key-only items and all six dropped types. MAP send and empty-MAPARRAY suppression match toProtoData. extraItems is reset in every repopulate, including list-card entries, so nothing leaks between messages. The didSet clearing of passthroughItem and rawItem covers user, JS, remote, set-value, clear and hide writes. The held-value JS types match AMSJsAPI.toJS, and hasValidValue matches the Android data-value classes.
- The scan-append fix has no unit test because it lives in a SwiftUI sheet closure.
- The brief deferred these to later packages: mergeRemoteData putting unknown ids into setExtraItem (named in finding #181's fix; remote-location-call's brief covers it), and the remote-load request payload (currentData) carrying passthrough and extra items. currentData still sends a held INT as the STRING "5" and leaves out a STRING held at a date.
- JS writing a number back into a text field that holds an INT stringifies it and sends it as STRING. Android writes only Strings to STRING fields, so the INT is kept there. The js-bridge brief restricts text writes to Strings.
- Other owned-id gaps belong to later packages: an empty STRING at a text field is not resent (text-values); a choice group given the wrong type is not replaced with an empty INT_LIST as Android does (dynamic-fields / field-views); a list-field selection missing from the local list is lost on reply or resend (listfield-identity); a non-STRING value at a media dataId is lost (media-signature).
- The DateFormatter time-zone abbreviation for a DATE held at a text field can differ from Java's (for example GMT+12 where Java prints NZST). A DATE held at epoch 0 shows no value on iOS, where Android shows 01/01/1970, and the Clear menu is not offered for it.
- MAP contents in messages downloaded before this build cannot be recovered. They are now dropped rather than sent as empty maps.
- Minor: popolateMeta and the list-card lookup take the first item for a repeated id, while fields and extraItems take the last, as Android's map put does. Left unchanged.

### `received-messages`

- Interaction of #274 with auto-save: autoSaveDraftIfNeeded saves on every onDisappear without Android's hasChanges() check, and safeDraft now bumps lastUpdated. Merely opening and closing a draft therefore moves it to the top of the list with a new time. Android only auto-saves when something changed (EditMessage.java:292, 1040). The autosave-settings package owns this (#269/#270: stop onDisappear auto-save, add a hasChanges baseline).
- A SetValue command on a now read-only received task still goes through sendDraft. That re-ids the received record and posts it itself with an empty replyToId, and the new externalId means a later cancellation or UPDATE can't find it. The setvalue-toolbar package owns this (#38/#173 partial copy).
- A cancellation of a displayed task calls backToRoot(), which pops the whole stack. That includes an unrelated draft pushed on top, e.g. from a notification tap over the task; with auto-save off those edits are lost. NavigationPath is type-erased, so popping only down to that screen isn't straightforward.
- Upgrade consequence of #278 (product decision): received tasks opened in older builds are now purgeable (IN), and their expiry clock falls back to openedDate. The first sync after upgrading can delete tasks opened longer ago than the expiry setting, including anything users typed into them back when received tasks were editable. Such edits can now only be sent via Reply, and only when replyAllowed.
- Pre-existing race, not introduced here: a getMessages still in flight across logout and a different identity's claimSession/resetLocalData inserts the previous user's messages into the new user's store once the response arrives.
- Server team: FCM data pushes must be silent content-available pushes (apns-push-type background). The reference gateway's push is data-only without content-available, so iOS won't wake for it in the background, and any alert payload would double up with the app's own notification.
- resetLocalData still does backToRoot and then deletes immediately. It is reached only from Settings or at sign-in, where no message screen is normally open.

### `sync-post`

- Android's automatic stuck-attachment fallback is not ported, and I kept it that way on purpose (see androidQuirks). The setvalue-toolbar brief covers only the manual 'Retry Skipping Attachments' and its skipAttachments flag, so nothing else carries this; it is a deliberate choice, not a gap waiting for another package.
- Retry (ZinData.retrySend), or enqueueMessage, during a flush that is already running: flushOutbox returns nil because isFlushing is set, and the pass's pending list was fixed at its start. The message stays `.queued` until the next trigger (foreground, push, network regained, next enqueue). This gap existed before this package. Android schedules a job per message straight away (processRetrySendMessageEvent). setvalue-toolbar's 'send only that message' for Retry should close it.
- Android also runs UnsentMessagesJobService every 5 minutes (AMSApplication.scheduleUnsentMsgsJob). iOS has no periodic flush: MainPageView's AutomaticSync timer calls only getMessages. A rejected message therefore waits for the next trigger. This gap is not part of these findings.
- Partial sends still post the original message, not a copy, until setvalue-toolbar lands. The modifiedData merge lands in the original, but the form stays open and messageEditable is still true, so the exit autosave (autoSaveDraftIfNeeded, then saveItems) overwrites the server-assigned values with the form's older ones. It goes away once partial sends post a hidden copy.
- A failed message's androidStatus (AMSTemplate.swift:215-217) still reads as outbox rather than SENT_FAILED. Resend and Send availability on failed messages belongs to setvalue-toolbar (#50).

### `listcard-model`

- Hydration at load still calls applyDateDefaults and primeVisibilityState on every entry. The brief keeps these until open-render-lifecycle. As a result, entries of a card nobody opened get date and popup/switch defaults, and their value-change JS runs, when the message opens. JS msgData and the next save therefore see values that Android only adds when a row's views are built (for example TSBreak ['0'] where Android has no key). This moves to render time in open-render-lifecycle (#13).
- Entries created by JS (#25) now hold only the values the script returned. Until render-time defaults land, an inline entry made by JS shows no popup/switch/date display defaults. Its visibility state is also not primed, so the first hide transition after an edit doesn't clear or reset a field (a later transition does). Both depend on open-render-lifecycle.
- The button and embedded-card parts of #196 (not disabling button fields and whole embedded cards on read-only messages) are left to text-values (#80) and inline-embedded (#154), as planned.
- The #264 view-identity fix (.id(ObjectIdentifier(listCard)) in ZinTemplateDetailView) has no automated test; the tests only cover the model side (each card holds its own entries from load).
- AMSListCard entries now get a weak `parentListCard`, but nothing reads it yet. It is a hook for listcard-noedit (pushed entry forms).
- Swipe-delete on row-style (allowEdit=false) cards, and on their held raw rows, is still ungated and has no confirmation. Android's long-press delete confirms and is also ungated, so the confirmation is left to listcard-noedit.

### `text-values`

- The keyboard toolbar Next (form card and inline entry) and Return-key focus chaining can't be checked at runtime here: simctl can't inject taps and the UITests runner doesn't start. Only compile and model tests cover them.
- UPC-A: AVFoundation reports it as a 13-digit EAN-13 with a leading 0, while ML Kit probably returns 12 digits (unconfirmed), so the same US barcode may be sent differently by iOS and Android.
- Next on the last text field of a card or entry dismisses the iOS keyboard; Android's IME_ACTION_NEXT does nothing there. Android's focus search also carries on from an embedded entry's last field into the next entry or form field; iOS stops at the end of the entry.
- Remote-load merges (mergeRemoteData then onJSvalues) set no programmatic marks, so each visible merged text field's onChange can fire its value-change JS a second time. This predates this package and belongs to remote-location-call (#4/#54).
- getSecColor keeps a white row background for editable-type fields on read-only messages. Android shows a plain TextView there. Left alone to keep the visual scope to what the brief asked.
- msgData presence (JS still sees "" for a text field with no value) and AMSMetaData presence are js-bridge's, as the brief says. The defaultText for non-STRING types is open-render-lifecycle's (#7).

### `dynamic-fields`

- Fields that share one value slot: two dynamic fields with the same valueDataId, or several dynamic fields with no valueDataId, which all live at -1. On Android that is one data-map slot that every such field shows. iOS keeps a separate value per field, loads the item into the first matching field only, and sends one item per field under the same id (duplicate ids). This needs a shared-slot model for fields and was not attempted.
- AMSTemplate.mergeRemoteData still drops remote values at dataIds nothing on the form owns, which now includes a dynamic field's own dataId. Android puts them in its data map and sends them. This is a pre-existing gap in the remote-load area, and currentData() also leaves such items out of the remote-load request.
- Pre-existing: plain metadata JS writes stay typed on iOS (numbers are stored through AMSMetaData.set(fromJS:)), while Android stores only Strings into metadata. Only the shared dynamic-slot path now follows Android.
- Pre-existing: for dynamic required and editable ids (AMSField.isRequired/isEditable), a present but empty STRING falls back to the static flag. Android compares it to "true" and so reads it as false (Field.java isRequired, AMSUI.kt:191-195).
- Pre-existing: ZinListIndexView.liveValue and ZinText summary rows don't read extraItems, so a STRING that JS put at a dynamic field's own dataId doesn't show in a row summary. Android's ParserUtils would show it.
- testAGroupWithNoChoicesRenders is only a smoke render. It does not assert that 'No choices available.' is drawn; the implementer confirmed that by screenshot.

### `open-render-lifecycle`

- #160, display side: inline, embedded and table rows (expandView) still hide fields whose field set is hidden. Android ignores field-set visibility there. This is tracked as #249 in the inline-embedded package; the clear, reset and default logic of #160 is done.
- iOS still fires TAB_NAVIGATION for the root card on open and on link moves (#10, #43, #189, form-structure-tabs package).
- Non-JS actions such as RESTORE_DEFAULT and GEO_STAMP still run for CREATE/REPLY/TAB/named events when the template tree has no script (#32, js-bridge package). Only the render-time events are gated here.
- Rows held without a child template that become entries while the card is already showing (a template sync mid-view) are not built with the embedded card until it next renders.
- An inline row hidden by a push that is not back in view after the pop keeps its covered state, and skips its bind the next time it scrolls in. This needs an unusual scroll change across a push/pop.
- Checked and holds: the implementer's #13 note. Android's form card fragment survives the list chooser, camera, signature and scanner (LifecycleStopEvent fires only on destroy), so those returns correctly don't rebuild the card. The #248 'List Card Change' re-bind of all rows has no trigger until showListSelection (#18/#149) is ported. #100 C5: the onAppear fitSelections call is a marked sizing write, kept for dynamic groups.

### `listfield-identity`

- Remote-load merge still runs VALUE_CHANGE JS twice for a merged field that is on screen. mergeRemoteData leaves its writes unmarked, and the views' onChange fire after onJSvalues. This already happened for text, date, range and choice fields. List fields are now affected too, because the merge writes them. Audit #4 and #54, owned by remote-location-call, which depends on this package.
- Deferred as the brief says. dynamic-lists: a TranssendDictionary (MAP) record in the applyValue list branch, and a MAP on a static list, which still restores as a row. remote-location-call: list-card entries and typed metadata in mergeRemoteData. summary-parserutils: the initial filter (ZinListIndexView.liveValue/resolvePath), which still reads the row's first column.
- Visibility rules treat typed metadata, such as an INT default now kept as INT, as a string. Android compares it by type. This pre-dates the package and belongs to validation-rules #201.
- dictionaryFromProtoData decodes LONG as Int, so a LONG default that fits in 32 bits comes back as INT for metadata and for keys nothing on the form owns. This pre-dates the package: the decoder loses the type.

### `dynamic-lists`

- Message summaries and list-card entry titles show "" at a dynamic list field until the summary-parserutils package lets ParserUtils look inside the MAP. Before this package they showed the id.
- Text fields in a JS-built dynamic row still turn numbers into strings. This is the shared apply/stringify path, so it keeps an INT column that Android's toJava drops, but as a STRING. The fix belongs to js-bridge findings #8/#87.
- After a remote load, the value-change JS for a list field can run twice: once from onJSvalues and once from the view's valueToken onChange, because mergeRemoteData leaves no programmatic-write marks. This affects every field type and is not new. What is new: a dynamic row gets a fresh UUID on every write, so even a remote record identical to the current row triggers the second run, where an unchanged static id would not.
- An id put at a dynamic list, whether by a remote record, default data or set-value, is re-typed to the list's identity type by `assign`. That copies listfield-identity's static-list rule. Android keeps the type it was given, so for a STRING "11" at an INT list Android sends a STRING and gives JS no row, while iOS sends an INT and gives JS the row.
- A dynamic row whose list is missing from the device keeps its data and is sent back as a MAP, but ZinListFieldView shows 'Error list not found' rather than the row. The implementer's quirk note says the row is shown, which is only true for JS and send, not display.
- Edge case: JS writes a row while the field's view is not on screen, so the mark is never consumed. If the user later picks a list row with identical column text, iOS treats the pick as that JS write and does not run its value-change JS. Android always raises the pick event.

### `js-bridge`

- #3's second call site: running the entry's performDone, dispatch and validation when leaving a list-card entry form is not built yet. It belongs to the listcard-noedit package (#16/#152/#195); dispatchValueChanges is ready for it.
- A set-value full send with validateOnSend=false runs no performDone and no validation on iOS. Android's SendMessageEvent always goes through processSendMessageEvent, which runs both. This belongs to setvalue-toolbar (#2/#34). Set-value metadata typing (#36) belongs there too.
- A non-dynamic choice group loaded with a STRING or STRING_LIST is treated as an empty entry straight away. Android keeps the raw value in its data map until the card is built: JS sees a STRING under the group label (a STRING_LIST isn't passed), and an unbuilt group resends the value as it came.
- mergeRemoteData writes a metadata stringValue but keeps the old valueType. Android puts the remote value with its own type. This belongs to the remote-location-call package.

### `media-signature`

- #125: video and file now match Android, so neither field ever takes a value, and a required video or file field can never be satisfied. This still needs Mike's sign-off, as the implementer said. Making video and file upload actually work would go beyond Android.
- Photos taken on the device, and captured signatures, are still thrown away once a send succeeds. That was the existing design. So a resend of a sent message sends only uuid references, while Android's resend marks its attachments PENDING again and re-uploads them (CardManager.java:145-146). This is not in this package's findings.
- Performance: storedAttachments keeps draft photo bytes inside the SwiftData row, as pendingAttachments already did. Opening the message list therefore loads those bytes for every draft. Storing them externally would be a schema change (@Attribute(.externalStorage)), so I left it.
- A received image uuid (a STRING at a media field) is not passed to JS msgData on iOS; Android passes the string. This was already the case before this package.
- iPhone Info.plist now lists landscape. If the phone is held sideways at launch, the launch screen might briefly show landscape before the app delegate's portrait mask applies. I did not verify this.
- Pinch-zoom in the photo viewer is not exercised by any test.

### `setvalue-toolbar`

- Decision for Mike: a full send started from a list-card entry runs only the entry form's standard validation, not the root form's. This is copied on purpose from Android (CardManager.java:478-481 uses currentForm/currentData), but it means a message with empty required root fields can be sent through an entry's set-value command.
- Not in this package's findings: Android's validation dialog offers 'Ignore' (which pops the entry) on list-entry forms when the list card has allowValidationIgnore and the message is editable (EditMessageUtils.kt:1076-1100). iOS has no allowValidationIgnore anywhere, so set-value and send failures inside an entry show only OK.
- A partial copy that reaches failed stays hidden with no Retry, same as Android's PARTIAL rows, and keeps its request and attachment bytes in the store for good. Queued copies still go; only copies past the retry cap are stuck.
- Before this toolbar change is committed, Mike needs to see and approve the before and after renders (UI-change-scope rule): scratchpad shots/toolbar-{before,after}-{new,received,failed,sent}.png. I checked the after images: a paperplane icon for Send, text Resend/Retry, and the ellipsis menu. They look right.
- Messages from older builds where a partial send turned the original into sendState .sent with fullySent false stay read-only with no Send, Resend or Retry. This is unchanged, not a regression, but those rows can't be recovered from the UI.

### `remote-location-call`

- applyValue's shared readings still differ from Android in the merge, and in default data and set-value too. An Int at a text field is stored as the STRING "5"; Android holds the INT, shows an input empty, and gives JS a number. A STRING ISO date at a date field is parsed into a DATE; Android shows nothing and sends the STRING back. These are pre-existing, deliberate readings in applyValue, so I left them.
- After a draft is saved and reopened, a remote-loaded media uuid with no bytes, at top level or in a row, is still dropped by the load's rule for drafts that never left the device. That rule is keyed on the message, not the value, so it belongs to the media-signature package.
- Nothing unit-tests ZinGeoStamp.stamp's live read or the CLLocationManager listen itself, only put(), format() and isNewFix(). The first stamp in a session with no cached fix writes "unavailable" instead of waiting, as the brief required. That includes a GEO_STAMP on CREATE_MSG that runs before the open-time fix arrives.
- A value at a list card's dataId that isn't a list of rows is ignored. Android's putAll would replace the card's MAP_LIST with it.

### `validation-rules`

- For listcard-noedit: Android's processValidationFailedEvent (EditMessageUtils.kt:1076-1087) adds an 'Ignore' button, which does cm.moveBack(), to every validation dialog shown on an entry's root card when the message is editable and the parent list card has allowValidationIgnore. That covers link validateCurrentCard, set-value validateOnSend and remote-load failures, not only leaving the entry. The planned item (6) covers only the back action, and iOS has no entry move-back validation yet. It should decide with isDataValid() and build the text with validationErrors(), and put Ignore on those other alerts too.
- Photo uuids in a fully sent reply: once the reply is sent, iOS can't tell a photo copied from the received message (Android: STRING, has a value) from one taken for the reply (Android: attachment). Both read as attachments there. A resend of a reply has the same ambiguity. A remote-loaded row photo also loses its STRING reading once the draft is saved and reopened.
- Choice-group INT_LIST order and range (item-roundtrip/choice model): iOS keeps selections as a bool array. A received or remote INT_LIST in non-ascending order is compared ascending, so IS [2,0] differs from Android's ordered Trove equality. An out-of-range index Android keeps (e.g. [5] on a 3-choice group) is dropped, so HAS_VALUE differs. iOS and Android produce ascending lists themselves, so this only affects server-sent values.
- An embedded list card's own dataId (a MAP_LIST on Android) reads as .missing rather than .other. That changes nothing for rules. It matters only if a template points an editableDataId at an embedded card: Android locks the field, iOS leaves it editable.

### `autosave-settings`

- Outside this package (form-structure-tabs, findings #10/#43/#189): iOS runs the root card's TAB_NAVIGATION JS every time a message opens. I confirmed this with a temporary app-hosted probe: a TAB_NAVIGATION script on card 1 wrote its value as the form opened. Android runs none on open, because its first TabSelectedEvent (initial=true) posts no DidNavigateToCardEvent (EditMessageUtils.kt:182, 357-366). Effect here: the change baseline is taken before that JS runs, so a template whose TAB_NAVIGATION script writes data makes every reopened draft look changed. With auto-save off, Back then asks 'Discard Unsaved Changes?' on an untouched draft. This goes away once #189 lands.
- CLAUDE.md's line 'Settings live in @AppStorage ... read inside functions' is now out of date: the code acts on settings through ZinSettings, which reads the managed configuration first. I did not edit CLAUDE.md.
- Background polling (BGAppRefreshTask, Android's WorkManager equivalent) is out of scope. The sync timer runs only in the foreground while signed in.
- Performance note, not a correctness bug: the draft save before the camera, picker, scanner, signature pad or photo viewer re-compresses every captured photo to JPEG on the main thread (innerSave with .save). A draft's sourceAttachment is reused only after the draft is reopened. On a form that already holds several photos, the camera may open noticeably later.
- Group Templates has no Settings row, as on Android (its preference is commented out in preferences.xml). The feature can only be switched on some other way, such as a launch argument.

### `summary-parserutils`

- Unsent drafts with a dynamic choice group in the summary. iOS stores such a group as the labels it sends (STRING_ARRAY), so the row shows '[a, b]'. Android keeps INT_LIST indices in the data map until the first send converts them in place (MessageSenderExtensions.kt:185-222, 342), so its summary shows 'a, b' until then. Sent messages match on both. Fixing it would mean tracking draft versus sent state in the renderer. It is only visible for summaries that name a dynamic group, on unsent drafts.
- Remote-load records round-trip through TranssendDictionary, where a LONG becomes Int and reads back as INT when it fits. A LONG id at a list field on an INT-keyed list therefore finds the row on iOS, while Android's typed lookup finds nothing. This is an edge case and was not changed.
- Rows render live against the current template and lists. Android shows the title and summary stored at save time (AMSMessage.update). The implementer already reported this. A row whose template has since gone shows 'Template Missing', and 'Sort by summary' sorts the text currently shown.
- Pre-existing and not caused by this package: views that call getListByNumeric on every render (ZinListFieldView, ZinListDetailView, the chooser's per-row model reads) pay the SwiftData re-decode of large lists after each fetch. The new ListFormat could be reused there in a later package.
- The missing-template row and the chooser rows were not checked in a screenshot. The row reuses the same label builder as normal rows, and its text logic is unit-tested through static helpers.

### `form-structure-tabs`

- Horizontal field-set visual: the fields share one white row with no divider between inputs that aren't outlined. In scratchpad/shots/fst-after-notabs.png, only the Unit field's own outline separates Qty, Unit and Weight. This is left for Mike to judge; the spacing is set by SystemEnums.UI.FieldSetColumnSpacing and FieldSetOutlinePadding.
- `.buttonStyle(.borderless)` does not govern NavigationLink. Two list fields in one horizontal set that both show 'Tab here to select' links would still share the row's link behaviour. Not verified, because taps can't be injected (simctl can't tap, and UI tests don't run on this machine).
- A separator or embedded list card field inside a horizontal run lays out awkwardly: the separator's containerRelativeFrame spans the whole row, and the embedded card's rows sit inside an HStack column. Android's Flexbox would also place them side by side. Rare in templates.
- Held tabs (every card hidden) re-render their titles on iOS; Android's held TabLayout keeps its old text. This is a cosmetic difference within an already degenerate case.
- The claim that a user tab pick after opening fires TAB_NAVIGATION is covered through ZinCardNavigation.raisesTabNavigation and the id-keyed onChange. No hosted test drives the Menu Picker itself, because unit tests can't operate it.
- The link-rebuild view refresh (cardRebuilds) is not covered by a test; its logic is a single counter bump.

### `template-links`

- #257 fallback, left for Mike or the server team: when a received message has no MAP at cmd.dataId but has one at key 0 (what Android devices send), iOS does not read key 0. The gateway maps LinkCommandDataElement(lc.getDataId), so iOS keys by cmd.dataId.
- Minor edge, not fixed: two links naming different templates at the same dataId. Opening the second one fills it from the first sub-form's record (the .record purpose). A photo taken in the first sub-form but not yet saved has no bytes in the root's messageAttachments, so on a never-sent message the second sub-form drops it. Android shares the attachment object in the MAP.
- Re-rendering the parent card on return from a sub-form relies on SwiftUI calling onAppear on the revealed form. An interactive swipe-back that is started and then cancelled could use up the flag early. No hosted UI test covers this path: the link buttons can't be tapped from a unit test.


## Appendix C — Android behaviours deliberately not copied (quirk notes), by package

Raw notes from implementers and reviewers; the same quirk is often noted by both.

### `crash-hardening`

- Invalid JS Date: Android's jsToJava turns it into Date(0) and sends 1970-01-01. iOS sets longValue to 0, its 'unset' value, so the field is cleared rather than sending a bogus date (per the brief).
- Range minValue (#84, androidBugCandidate): Android never sets SeekBar.min, so a positive minValue still lets the user send 0. iOS keeps the Slider starting at minValue.
- Android's ParserUtils uses choices[selection] with no bounds check. iOS iterates the choices and treats a missing selection slot as not selected, so it cannot index out of range.
- Metadata from JS: for a STRING data item Android drops any value that is not a String. This package only removes the traps: non-finite or oversized numbers are stored as DOUBLE in their string form, and an Invalid Date leaves the value unchanged. Making metadata String-only is the js-bridge package's job.
- Invalid JS Date: Android's Rhino jsToJava turns it into Date((long)NaN) = Date(0), so Android sends 1970-01-01. iOS sets longValue to 0, its 'unset' value, so the date is cleared instead of sending a bogus date. This follows the brief.
- Range minValue (#84, an Android bug candidate): Android never sets SeekBar.min, so a positive minValue still lets the user send 0. iOS keeps the Slider starting at minValue.
- Range bounds validation is iOS-only; Android never checks a range's bounds. iOS keeps its check for ranges the user can slide, and now skips it for min >= max, including the 0...0 case, so a value the user cannot change never blocks sending. The value is sent as Android would send it.
- Metadata and text from JS: for a STRING data item Android drops any value that is not a String. This package only removes the traps. Non-finite or oversized numbers become DOUBLE in their string form, an Invalid Date leaves metadata unchanged, and an Invalid Date written to a text field gives an empty string. Making these String-only is the js-bridge package's job (#8).
- Camera: Android gates Capture only on FEATURE_CAMERA_ANY. iOS also requires the camera to offer movie capture before showing video Capture. Without that check, presenting a video capture where the camera has none would throw NSInvalidArgumentException; the iOS 26.5 simulator's camera offers only public.image.

### `item-roundtrip`

- Android toProtoData has no LONG case (AMSIO.java:1558-1720 falls to 'default: don't add'), so a LONG that a message carried is silently dropped on every send. iOS keeps sending it as LONG (commonData .LONG), whether it sits at an unowned id, is held at a text or date field, or is metadata. Copying Android would lose server data.
- Android's editable text field shows blank for a non-STRING value, because `tf.dataValue(data)` is `as? AMSStringDataValue` (AMSUITextField.kt:236-239, AMSModel.kt:34-38), yet toProtoData still sends that hidden value. iOS shows the value's text form (for example '5') in both read-only and editable modes, so the user can see what will be sent. The wire behaviour is the same: the held INT is resent until the field is edited, then the text is sent as STRING.
- A MAP or MAP_ARRAY at a text field's dataId: Android's textForDataValue shows the value's Java toString, which for IntMapWrapper is Object.toString (class@hash) and unreadable. iOS shows blank. The value is still held and resent unchanged.
- Android's toProtoData has no LONG case (AMSIO.java:1558-1720 falls through to 'default: don't add'), so any LONG a message carried is dropped on every send. iOS keeps sending LONG, from unowned ids, from values held at text or date fields and from metadata, because copying Android would lose server data.
- An editable text field on Android shows blank for a non-STRING value (`tf.dataValue(data)` is `as? AMSStringDataValue`, AMSUITextField.kt:236-239; AMSModel.kt:34-38), yet toProtoData still sends that hidden value. iOS shows the value's text form (for example '5') in both editable and read-only modes, so the user can see what will be sent. The wire behaviour is the same: the held INT is resent until the field is edited, after which the text is sent as STRING.
- For a MAP or MAP_ARRAY at a text field's dataId, Android's textForDataValue shows toString(). For IntMapWrapper that is `partitionId + " -> " + data` with a random UUID (IntMapWrapper.java:350-351), not the class@hash the implementer described, and it is still unreadable. iOS shows blank. The value is still held and resent unchanged.

### `received-messages`

- Notifications for cancelled tasks: Android's completeAction posts a notification for every message readData inserted, including one the same response then cancels, and tapping it opens a deleted record. iOS posts nothing for a task cancelled in the same response.
- Cancelled task left open: Android deletes the row while an open EditMessage keeps its in-memory copy, so the user can keep working or reply from a task that no longer exists. iOS closes the screen (backToRoot) and deletes the task once the screen has let go of it.
- Empty tokens: Android always writes the token (AMSMessage.java:474) because it never has an empty one. For the few legacy iOS rows that still lack one, iOS leaves the token out rather than sending an empty string, which the gateway would store as Some("") and use to correlate all such messages together.
- Partial submits (not an Android quirk, a deliberate hold-back): Android shows the task's own icon, because its partial is a hidden copy. iOS still posts the record itself (setvalue-toolbar's #38 and #173 will change that), so that record keeps the 'in progress' gear icon rather than taking a status it doesn't have.
- DownloadMessagesAction.completeAction posts a notification for every message readData inserted, including one the same response then cancels, and tapping it opens a deleted record. iOS posts nothing for a task cancelled in the same response.
- Android deletes a cancelled task's row while an open EditMessage keeps its in-memory copy, so the user can keep working on or reply to a task that no longer exists. iOS closes the screen and deletes the task once the screen lets go; the deletion is now durable across app kills.
- Android always writes the token (AMSMessage.java:474) because it never has an empty one. For the few legacy iOS rows that still have none (already queued or sent), iOS omits it rather than sending "", which the gateway would store as Some("") and use to correlate all such messages together.
- MessageManager.messageExistsWithId uses `c.getCount() == 1`, so a download whose external id is already stored twice is treated as new and inserted again. iOS skips any id already stored.
- Not an Android quirk but a deliberate hold-back: on Android a partial submit is a hidden copy, so the task keeps its own icon. iOS still posts the record itself (until setvalue-toolbar's #38/#173), so that record keeps the gear 'in progress' icon.

### `sync-post`

- MessageSenderExtensions.kt:362-364 replaces msg.id whenever hasMessageId is true and the id differs, even when the server sends an empty string. iOS replaces externalId only when the new id is non-empty, because an empty id would blank the message's identity and its S3 key.
- When an exception escapes the attachment upload, Android counts that one pass twice: setMessageStatusAfterAttempt runs in the catch at MessageSenderExtensions.kt:299-301 and again in the !proceedWithSend branch at :321-322. This looks accidental and uses up two retries per pass, so iOS counts each pass once.
- Kept from the implementer: MessageSenderExtensions.kt:362-364 replaces msg.id with the server's id even when that id is an empty string. iOS replaces externalId only when the new id is non-empty and different, because a blank id would wipe the message's identity and its S3 key prefix.
- Kept from the implementer: when an exception escapes the attachment upload, Android counts the pass twice (setMessageStatusAfterAttempt in the catch at :299-301, then again in the !proceedWithSend branch at :321-322). That looks accidental and uses up two of the 10 attempts per pass. iOS counts each pass once.
- Not ported: Android's automatic skip of stuck attachments (MessageSenderExtensions.kt:312-316). Once retryCount >= maxUploadRetries (5), it sets skipAttachments and posts the message without the attachments that are still missing. On iOS the attachments are app-held Data in pendingAttachments, which is cleared on a confirmed send, so this would throw away photos for good after 5 transient S3, network or Cognito failures. Android's reason for it (a corrupt or unreadable file in the photo library) doesn't apply here. iOS never posts with missing attachments; the message reaches `.failed` after 11 passes with no progress and waits for the user's Retry, and setvalue-toolbar adds 'Retry Skipping Attachments' as the user's explicit choice.
- A 401 on a post: Android's sender runs one job per message, so each queued message posts, gets its own 401 and uses an attempt after the logout. iOS ends the flush after the first 401 (the device is already signed out), so the other messages don't use up attempts and don't drift toward `.failed`.
- Deleting a message while its send is in flight: Android's mm.update on the deleted row does nothing. iOS now matches this by skipping the settle, where before it crashed on the deleted SwiftData model.

### `listcard-model`

- Android's inline list-card editor gives entry fields status 0 (NEW) for status visibility rules (marked FIXME at ListCardRecyclerFragment.kt:566, 572). On iOS every entry inherits the message's real androidStatus, as Android's pushed and table entries already do.
- On Android, an inline list card whose child template has no root card crashes with a null pointer at `childTemplate.rootCard.isForm` (ListCardRecyclerFragment.kt:110). iOS shows its entries as plain title/summary rows instead, and Insert New adds nothing, matching addSubFormEntry's check for a missing root card.
- The other androidBugCandidates (#20, #21, #239, #267, #165, #241, #243, #245, #247, #257, #84) were not copied. In particular, the #165 validation fall-through for embedded non-table cards is not reproduced; iOS keeps its count-based check there.
- Android's inline list-card editor evaluates status visibility rules in entry fields with status 0 (NEW), marked FIXME at ListCardRecyclerFragment.kt:566 and 572. On iOS every entry inherits the message's real androidStatus, as Android's pushed and table entries already do.
- On Android, an inline (allowEdit) list card whose child template has no root card crashes with a null pointer at `childTemplate.rootCard.isForm` (ListCardRecyclerFragment.kt:110). iOS shows those entries as plain title/summary rows instead, and Insert New adds nothing, matching addSubFormEntry's check for a missing root card (CardManager.java:254-256).
- The #165 validation fall-through for embedded non-table cards (CardManager.java:596-598: any minEntries > 0 marks the card invalid whatever it holds) is not reproduced; iOS keeps its count-based check there. The other androidBugCandidates in this area (#20, #21, #239, #267, #243, #266, #245, #247, #241, #257, #84) were not copied either.
- Android keeps a detached list after JS removes a list card's data while that card's fragment is open (listCardItems still points at the old list, so later adds go nowhere). iOS reads the card's own entries, so it doesn't reproduce this.

### `text-values`

- A missing maxSize is 0 on both sides, but Android's LengthFilter(0) blocks all typing. iOS treats maxSize <= 0 as no limit, and the counter then shows just the count, the way Android's counter does with no maximum.
- Android's DigitsKeyListener uses the locale's decimal separator (',' in comma locales), and NumberUtils.isParsable then rejects that value. iOS always uses '.' and does not map ',' to '.'.
- Android sets PASSWORD by OR-ing TYPE_TEXT_VARIATION_PASSWORD into the input type. Combined with a NUMERIC, DECIMAL, PHONE or EMAIL constraint the password variation is lost, so the text shows unmasked. iOS always uses SecureField.
- Android's DecimalFilter throws IndexOutOfBoundsException when a replacement removes the '.' and leaves the text shorter than the old dot position, for example selecting '2.345' in '12.345' and typing '6'. iOS accepts that edit instead of crashing.
- Android's inline recycler editor has no scan icon and no button branch (#243). iOS keeps both in inline entries. Deciding the scan icon there belongs to inline-embedded.
- LengthFilter only avoids splitting surrogate pairs. The iOS port also never splits a grapheme cluster such as a flag emoji, so near the limit it can keep slightly less than Android.
- An absent maxSize is 0, and Android's LengthFilter(0) blocks all typing. iOS treats maxSize <= 0 as no limit, and the counter then shows only the count.
- Correction to the implementer's quirk note: with no IME hint locale, TextView.setInputType builds DigitsKeyListener with a null locale (getCustomLocaleForKeyListenerOrNull), which uses '.' and '-+'. So Android also uses '.' and this is not a divergence. iOS uses '.' and '-+' too.
- Android's DecimalFilter throws IndexOutOfBoundsException when a replacement leaves the text shorter than the old '.' position. iOS accepts the edit instead of crashing.
- Android loses password masking when PASSWORD is combined with a NUMERIC, DECIMAL, PHONE or EMAIL constraint (the password variation is OR'd into another class). iOS always uses SecureField.
- Android's inline recycler editor shows display text without Linkify and shows passwords unmasked (ListCardRecyclerFragment.kt:610-619). iOS inline entries keep the linkified, masked display text.
- Android's inline recycler editor has no scan icon or button branch (#243). iOS keeps both in inline entries.
- Android's AMSLinkCommandConditional.eval casts to AMSChoiceGroup for any INT_LIST value and would crash if it sits at a non-choice field. iOS returns false.
- LengthFilter only avoids splitting surrogate pairs. The iOS port never splits a grapheme cluster, so near the limit it can keep slightly less than Android.

### `dynamic-fields`

- Sending a dynamic choice group: Android converts the selection to a string list using the template's own choices (not the dynamic ones) and stops after the first index, because the Trove procedure returns false (MessageSenderExtensions.kt:185-222, AMSChoiceGroup.java:103-123). That sends the wrong label or none. iOS sends every selected label from the choices the user saw.
- Barcode scan into a dynamic text field: Android sends the scan to realDataId and then looks up fieldWithDataId(realDataId), which compares getDataId(), so the scan is silently dropped when valueDataId differs from dataId (AMSUITextField.kt:260, EditMessageUtils.kt:484-486). iOS writes the scan into the field's value (at valueDataId) and raises the change on dataId, like typing.
- Popup default on show: Android adds index 0 even when a dynamic choice list is empty (AMSUIChoiceGroup.kt:33-36), which later picks whatever becomes the first choice. iOS keeps its guard and selects nothing until choices exist.
- Link conditions on a dynamic choice group whose valueDataId differs from its dataId: Android can never match them, because it finds the group via fieldWithDataId(dataId) (AMSLinkCommandConditional.java:65-68). As the brief directs, iOS finds the group by its value id and compares the template's own choice labels.
- Switch view: Android decides showAsSwitch from the template's own choice count but indexes choices[0] and choices[1] of the dynamic list (AMSChoiceGroup.java:94-96, AMSUIChoiceGroup.kt:97-106), which crashes when fewer than two dynamic choices exist. iOS uses the dynamic count for the switch default and has no switch control that indexes blindly.
- Visibility refresh: Android re-checks a rule only when a change event's ids overlap the rule's source ids, so typing in a dynamic text field (event on dataId) does not re-check a rule on its valueDataId. iOS re-checks after every change, so the rule sees the value straight away. This keeps the existing iOS approach.
- Reset on hide: Android passes defaultValue = null to its visibility observer (AMSUI.kt:261), so resetValueOnHide never restores anything. The existing iOS reset (from an earlier package) is kept and now reads the default at realDataId.
- Sending a dynamic choice group: Android converts the selection using the template's own choices, not the dynamic ones, and stops after the first index because the Trove procedure returns false (MessageSenderExtensions.kt:185-222, AMSChoiceGroup.java:103-123). iOS sends every selected label from the dynamic choices the user saw, bounds-checked, at realDataId, both at top level and inside list-card entries.
- Barcode scan into a dynamic text field whose valueDataId differs from its dataId: Android looks the field up with fieldWithDataId(realDataId), which compares getDataId(), so the scan is silently dropped (AMSUITextField.kt:260, EditMessageUtils.kt:484-486). iOS stores the scan as the field's value and raises the change on dataId, like typing.
- Switch with exactly one dynamic choice: Android's switch view indexes choices[1] and crashes (AMSUIChoiceGroup.kt:97-106). iOS gives it no switch default and has no control that indexes blindly. With two template choices and zero or two-plus dynamic choices, iOS now defaults to index 1, as Android does.
- Link conditions on a dynamic choice group whose valueDataId differs from its dataId: Android finds the group with the card's fieldWithDataId(condition dataId), so the condition can never match (AMSLinkCommandConditional.java:61-68). As the brief directs, iOS finds the group by its value id and compares its template choice labels.
- Visibility refresh: Android re-checks a rule only when a change event's ids overlap the rule's source ids (AMSUI.kt:393-403). Typing in a dynamic text field raises the event on its dataId, so a rule on its valueDataId is not re-checked. iOS keeps its existing approach of reconciling after every change.
- Reset on hide: Android passes defaultValue = null to its visibility observer (AMSUI.kt:261), so resetValueOnHide never restores anything. The existing iOS reset is kept and now reads the default at realDataId.
- Read-only choice group: Android shows selectionsText, which uses the template's own choices and only the first selection (AMSUIChoiceGroup.kt:192-195, AMSModel.kt:97-100). For a dynamic group that shows the wrong label. iOS shows the disabled control with the dynamic choices and every selection.
- Inline list-card editor: Android builds choice groups from the template's own choices, getChoices(null) (ListCardRecyclerFragment.kt:1303), while the same entry opened as a form shows the dynamic ones. iOS uses the dynamic choices in both.
- Summaries: ParserUtils finds a choice group with fieldWithDataId(summary dataId), so a dynamic group whose valueDataId differs from its dataId contributes no label (ParserUtils.java:50, 74-88). ZinListIndexView labels it from its dynamic choices.

### `open-render-lifecycle`

- Render-time value changes for embedded or table entry fields that aren't text: Android routes them to the parent template's actions on parent data (bug candidates #21/#239). iOS builds each embedded or table entry as its own form, so the child's actions run on the entry, in the root's JS scope.
- Android processes build events synchronously while views are still being built (the popup's 'initial spinner value' runs before its default is set, and the relay subscription is racy). iOS, per the brief, applies each card's defaults field by field and then fires the events in field order, so each JS run sees the card's defaults.
- The inline recycler evaluates field visibility with msgStatus 0 (a FIXME at ListCardRecyclerFragment.kt:566-575). iOS evaluates own visibility against the real message status.
- ListCardTableFragment builds its rows twice on first show (onViewCreated and onResume), firing every render event twice. iOS builds a table card's rows once per appearance.
- Android's switchView crashes indexing choices[1] for a showAsSwitch group with a single dynamic choice. iOS skips the build-time switch default when fewer than 2 choices are offered.
- Inline editor defaults follow message editability only, not per-field editableDataId (#245), as Android's init functions do. Only the seeding copies this; rendering is unchanged.
- Render-time value changes for embedded or table entry fields that aren't text: Android routes them to the parent template's actions on parent data (bug candidates #21, #239). iOS builds each embedded entry and table row as its own form, so the child's actions run on the entry's data, in the root's JS scope.
- Android processes build events while views are still being built, and its relay subscription is racy. iOS builds all of a card's views first, embedded entries and table rows included, then fires the events in field order, so each JS run sees every default the build put in.
- The inline recycler evaluates field visibility with msgStatus 0 (FIXME at ListCardRecyclerFragment.kt:566-575). iOS uses the real message status.
- ListCardTableFragment builds its rows twice on first show (onViewCreated and onResume), firing every row's render events twice. iOS builds them once per show.
- Inline editor defaults follow message editability only, not per-field editableDataId (#245), as Android's init functions do.
- ListCardTableFragment.onResume rebuilds every table row, re-running each row's render JS, whenever the screen resumes: back from the camera, signature, scanner or photo picker, after a phone call, or on returning from the background. This is a UI refresh with an accidental JS side effect, so it was not ported. iOS rebuilds table rows when the table shows or navigation returns to it, after an add or a delete, and when JS replaces an embedded table's list.
- Viewing a received or sent message writes render defaults, and any render-JS results, into its data map, and Reply/Resend then copy that changed map (CardManager.java:92-164). iOS copies the message as stored, so viewing never changes a read-only message's data; the reply's or resend's own render puts the same defaults on the cards it shows.

### `listfield-identity`

- Android looks list rows up by type (ListsManager.dataForListWithItemId): a STRING id on a list with INT ids, or an INT id on a list with STRING ids, never finds a row and shows 'Item Missing From List.'. iOS matches by the id's text, as it always has, and sends the id typed by the list's own identity type, which is what the server joins on. So a remote or entry default of "123" on a list with INT ids resolves and is sent as INT 123, not as STRING.
- Android's applyListFieldDefaults changes the cached template's defaultData in place, so after one new message the typed values leak into later replies and RESTORE_DEFAULT on that template. iOS types list defaults only on the new-message path and never changes defaultData.
- JS '' for a list field: Android stores an empty STRING on a list with STRING ids, shows it as missing and posts an empty id, and ignores it on a list with INT ids, keeping the old row. iOS keeps its existing behaviour and clears the field in both cases. An empty default, remote value or stored value clears too.
- When the list is not on the device, Android's toJava throws a NullPointerException on list.getTemplate(), and the whole JS result is lost. iOS accepts a String as STRING or an integral number as INT, holds it unresolved, and applies the rest of the result.
- Android lists with an UNKNOWN identity class accept no JS value at all (getIdClass is null). iOS treats UNKNOWN as STRING ids, which matches ZinList.typedIdentity.
- When a field has showDetailForSelection and its item is missing, Android shows an empty detail container and hides the missing-item text. iOS shows 'Item Missing From List.' in both layouts.
- Android's Clear button is labelled 'Clear <label>'. iOS keeps its existing 'Clear List' label, to stay within the requested UI scope.
- Tapping a missing item on Android opens a view of the item, which has nothing to show. On iOS the missing text is not tappable; Clear is how the user picks another row.
- Android finds list rows by type (ListsManager.dataForListWithItemId): a STRING id on a list with INT ids, an INT id on a list with STRING ids, or a LONG never finds a row and shows 'Item Missing From List.'. iOS matches by the id's text and sends the id typed by the list's own identity type, which is what the server joins on. So a remote, entry, reply, set-value or received value of "123" on a list with INT ids resolves and is sent as INT 123. Copying Android would send ids that don't join on the server.
- Android's applyListFieldDefaults changes the cached template's defaultData in place. After a new message has been made, replies, drafts and resends on that template in the same app session also see the typed defaults. iOS applies the typed defaults only to the message being composed: the compose itself and RESTORE_DEFAULT on it. It never changes defaultData, so other messages get the raw defaults.
- JS '' for a list field: on a list with STRING ids, Android stores an empty STRING, shows it as missing and posts an empty id. On a list with INT ids it ignores it and keeps the old row. iOS clears the field in both cases. An empty default, remote value or stored STRING also clears.
- When the list is not on the device, Android's toJava throws a NullPointerException on list.getTemplate() and loses the whole JS result. iOS accepts a String as a STRING id or an integral number as an INT id, holds it unresolved, and applies the rest of the result. An object value for that field is ignored.
- Android lists with an UNKNOWN identity class accept no JS value at all, because getIdClass is null. iOS treats UNKNOWN as STRING ids, which matches ZinList.typedIdentity.
- Tapping a missing item on Android opens an item view with nothing to show. On iOS the missing text can't be tapped; Clear is how the user picks another row.
- In AMSLinkCommandConditional, an INT_LIST at a list field's dataId is cast to AMSChoiceGroup, which would crash with a ClassCastException. On iOS a held non-id value at a list field matches neither EQUAL nor NOT_EQUAL.

### `dynamic-lists`

- Android's toJS NPEs when a list field's list is missing (`list.getTemplate()` on null, AMSJsAPI.java:401-413). iOS leaves the key out, or names the row's columns by their own keys when it holds a row but has no list template.
- A MAP at a field whose list is not on the device: Android shows 'list missing' and toJS would crash. iOS keeps the row, shows it, gives it to JS by key, and sends the MAP back unchanged (the send matches Android).
- Android's toJava for a dynamic-list JS object only puts a String at a STRING-type (text) column. Rhino numbers are Doubles, and even an Integer passed through from msgData fails `instanceof String`, so `data.X = msgData.X` drops the mobile-account row's INT `id` column. iOS builds the row through its shared toJava port (`ZinJSON.apply`, the same path as list-card entries), which today turns numbers into strings, so the column is kept, as a STRING. The js-bridge package (#8/#87) will set text coercion for all of these paths together.
- Old iOS drafts for a dynamic list stored a STRING id plus the picked row. They now restore as the row (MAP), which is what Android stores for that pick, instead of as an id shown 'Item Missing'. This is migration of iOS-only data, not an Android behaviour.
- JS '' for a list field still clears it rather than storing an empty STRING id. This was listfield-identity's existing decision and now applies to dynamic lists too.
- Unbounded toJS recursion: Android looks up a list field's id inside a list row and recurses with no limit (AMSJsAPI.java:409-413). A self-referencing list, such as an employee who is their own manager, overflows the stack, and runScript catches Exception, not StackOverflowError. iOS stops nesting at 8 rows deep.
- Carried over from the implementer: Android's toJS NPEs when a list field's list is missing (AMSJsAPI.java:401-413). iOS leaves the key out, or names a held row's columns by their own keys.
- Carried over: a MAP at a field whose list is not on the device. Android shows 'list missing' and toJS would crash. iOS keeps the row, gives it to JS by key, and sends the MAP back unchanged, which matches Android's send.
- Carried over: Android's toJava for a dynamic-list JS object keeps a column only when it is a String at a STRING (text) column, so `data.X = msgData.X` drops an INT id column. iOS keeps it, currently as a STRING, until js-bridge #8/#87 settles coercion.
- Carried over: old iOS drafts that stored a STRING id plus the row snapshot for a dynamic list now reopen as the row (MAP), which is what Android stores for that pick. This is a migration of iOS-only data.

### `js-bridge`

- #20 (plan): Android runs no JS for events on the root form while a list card is the current card. Not copied: dispatchValueChanges always dispatches.
- #21/#239/#267 (plan): Android sends embedded-entry and table-cell JS to the parent form. Not touched; iOS behaviour is kept.
- #247 (plan): Android's inline range and list Clear raise no JS. Not touched.
- toJava hits a NullPointerException when a list field's list, or the list's template, isn't on the device (AMSJsAPI.java:236-237), and that loses the whole JS result. iOS skips only that key.
- Rhino hands integer-like object keys (e.g. data['123']) back as Integers, which never equal a label, so Android ignores them. iOS matches them against labels.
- Android getJS() has no cycle guard and recurses until the stack overflows when a template is its own descendant. It also appends a child's JS twice when two cards share it. iOS takes each template once.
- Range: Android stores only an Integer passed through unchanged from msgData; every number JS computes arrives as a Double and is ignored. JavaScriptCore can't tell the two apart, so iOS keeps crash-hardening's broader rule (finite, integral, non-boolean, fits Int32). The same applies to int-id list fields.
- An Invalid Date: Android stores Date(0) and sends 1970. iOS clears the field (crash-hardening decision).
- ConsString (a string built by concatenation): Android throws on one inside a choice-group array and ignores a delete list that starts with one. JavaScriptCore can't tell one from a plain string, so iOS treats it as a string.
- Top-level script errors: when the combined, done or validation script throws at the top level, Rhino's evaluateString throws. I confirmed this on Rhino 1.9.1: an EcmaError, with the hoisted functions defined but the scope then dropped. AMSJsAPI then nulls its scope, so no JS function runs and performValidation always fails, which means a broken validation script blocks every send. JavaScriptCore and browsers keep the function declarations, and iOS still runs them. Not copied: this is plainly accidental and would silently kill all JS or sending for a script the web runs fine.
- Several matches for an exclusive or popup group: JS returning ['C','A'] makes Android's toJava put every matched index, so an exclusive or popup group stores and sends both. iOS holds one index and takes the first match, as the brief says.
- LONG values on send: AMSIO.toProtoData has no LONG case (AMSIO.java:1557-1716), so Android silently drops LONG values, such as LONG metadata. iOS sends them. I didn't touch this; copying it would lose data.
- Implementer's quirks, confirmed: #20, #21/#239/#267 and #247 are left as iOS behaviour. A list field whose list or template isn't on the device throws an NPE in toJava and loses the whole result, while iOS skips only that key. Integer-like object keys come back from Rhino as Integers (verified) and never match a label on Android, while iOS matches them. getJS has no cycle guard and duplicates the JS of a child template shared by two cards; iOS takes each template once. A range field only takes an Integer passed through unchanged; iOS takes any integral number that fits Int32. An Invalid Date becomes Date(0) on Android and clears the field on iOS. A ConsString (a string built by concatenation) can't be detected in JavaScriptCore.

### `media-signature`

- AMSMessage.toProto (:519-521) labels every SIGNATURE attachment image/png, even a remote-load attachment the server sent with a different mime type. iOS keeps the attachment's own mime type (defaulting to image/png), because mislabelling the bytes is plainly accidental.
- Android shows Capture and Select on video fields but both do nothing: capture is a commented-out no-op (EditMessageUtils.kt:334-337) and no pick-video event is handled (:233-254). As the brief asks, iOS hides both rather than showing dead buttons. Video and file therefore never get a value on either platform, so a required video field can never be satisfied on either. Mike's sign-off is still needed.
- Android shows a received image's uuid (a plain string, not an attachment) as no value, with Capture and Select in a reply (AMSModel.kt:16-20). As the brief asks, iOS shows an 'Attached' placeholder with Clear. The uuid is resent in both cases.
- Android turns received SIGNATURE attachments with empty data into attachment values too (DownloadMessagesAction.java:275-283). toProto then sends those as S3 while no signature file exists on the device. iOS keeps only signatures that carry bytes.
- ViewPhotoActivity only fits the photo to the screen and has no zoom. As the brief asks, iOS adds pinch zoom and a Done button.
- SignatureActivity titles the pad with its activity label 'Capture Signature' (strings.xml signatureTitle) when there is no captureMessage. The brief said to use an empty title; I copied Android's label instead.
- Accept on an empty pad stores a blank white signature on Android (SignaturePad.getSignatureBitmap). iOS did the same before and still does; I kept this for parity rather than changing it.
- A draft uuid with no stored bytes cannot happen on Android, which serialises the whole attachment. iOS drops such a uuid (left by older builds) rather than send a reference to an S3 object that was never uploaded, unless the message was received, sent, or is a reply or resend.
- Android signature capture silently does nothing when the field already holds a value that isn't an attachment, such as a default-data STRING. EditMessage.java:660-662 guards with !currentData.containsKey(dataId), while the UI still shows Capture because that value isn't an attachment. iOS replaces the value with the new signature.
- A remote-load attachment on an IMAGE field is sent back on Android, but the field shows nothing: Glide loads the attachment's blank uri. Double-tap also opens no viewer, since the uri is blank. iOS shows the image and allows the viewer.
- (Verified from the implementer's list.) AMSMessage.toProto (:515) labels every SIGNATURE attachment image/png, even a remote attachment the server gave another type. iOS keeps the server's type and falls back to image/png only when there is none (my fix).
- (Verified.) Video Capture is a commented-out no-op on Android (EditMessageUtils.kt:334-337), and no PickVideoEvent is handled (:233-254). iOS hides both buttons instead of showing ones that do nothing.
- (Verified.) Android downloads SIGNATURE attachments with empty data as attachment values too (DownloadMessagesAction.java:275-283). toProto then declares them S3, with no file behind them. iOS keeps only signatures that carry bytes.
- (Verified.) Android shows a received image uuid as no value, with Capture and Select in a reply (AMSModel.kt:16-20). iOS shows an 'Attached' placeholder with Clear, as the brief asked. Both resend the uuid.
- (Verified.) ViewPhotoActivity has no zoom; iOS adds pinch zoom and Done. When the field has no captureMessage, the pad title is the activity label 'Capture Signature' (AndroidManifest.xml:105, strings.xml:107), not an empty title. Accept on an empty pad stores a blank white image on Android too, and iOS does the same.
- (Verified.) A draft uuid with no stored bytes can't happen on Android, which serialises the whole attachment. iOS drops such a uuid, left by older builds, unless the message was received, sent, or is a reply or resend.

### `setvalue-toolbar`

- Auto Delete On Reply triggered by a partial copy: Android's MessageManager.save deletes the replied-to task when any message with a reply link reaches SENT (MessageManager.java:473-479). A partial copy carries the reply link, so the received task would disappear while its reply is still being written. iOS counts only a confirmed full send (fullySent), so partial copies never delete the task.
- Full set-value send on a non-editable message (received IN, sent, or failed): Android's persist is a no-op and its sender only sends OUTBOX/SENDING messages (MessageSenderExtensions.kt:237-238). The value goes nowhere, yet the form closes as if it had sent. iOS keeps its existing behaviour: it saves the value into that message and queues it under a new id. Documented in ZinMessageSend.sendFull.
- Retry Skipping Attachments placement (a layout choice, not a quirk): Android marks Retry and Retry Skipping Attachments WITH_TEXT|IF_ROOM. iOS keeps Retry on the bar and puts Retry Skipping Attachments in the overflow menu, which is where Android's IF_ROOM puts it on a phone-width bar.
- Set-value whose dataId is a list card's dataId: Android's cd.put replaces the whole entries MAP_LIST with a STRING, which destroys the entries. iOS putString leaves the list card's entries as they are (ownedDataIds guard). Kept, because copying it would corrupt data.
- Set-value full send on a message that is SENDING: Android's persist does nothing, and sendMessage(msg.id) queues another job that sends the stored message again, so the message is posted twice while one post is still in flight (MessageSenderExtensions.kt:237-243). iOS now leaves it to the send already under way and doesn't post it again.
- Auto Delete On Reply triggered by a partial copy (the implementer's call; I agree): Android deletes the replied-to task as soon as any message with a reply link is SENT, partial copies included (MessageManager.java:473-479). iOS counts only a confirmed full send.
- Full set-value send on a received, sent or failed message (the implementer's call): Android saves nothing and sends nothing but still closes the form. iOS keeps its earlier behaviour and saves the value and queues the message under a new id. Queued and sending messages now take the send-as-stored path instead.

### `remote-location-call`

- #20 (plan androidBugCandidate): Android runs no VALUE_CHANGE JS after a remote-load merge while a list card is the current card (partition-id lookup accident). Not copied: iOS always dispatches the merged keys' VALUE_CHANGE, then REMOTE_LOAD.
- Call command on a device without telephony: Android silently does nothing (FEATURE_TELEPHONY check, EditMessageUtils.kt:1538-1539). iOS keeps its 'Call Failed' / "This device can't place calls." alert.
- Android's placeCall passes the raw string to ACTION_CALL. iOS keeps ZinPhone sanitising and the tel: confirmation; a value with fewer than 3 digits gets the same 'Call Failed' / 'No number defined' alert as a missing number.
- Remote-load failure text: Android shows 'Unable to contact Transsend server' only for its offline NetworkConnectException, and otherwise the throwable's own message (e.g. Retrofit 'HTTP 500 ...' or a timeout message). iOS shows 'Unable to contact Transsend server' for every failure to get a readable answer (offline, transport error, non-2xx, unparseable body). Server refusals and empty results match Android exactly.
- Location stamp decimal separator: Android uses the device locale, so a decimal-comma device writes '36,84846, 174,76333'. Ported as-is (Locale.current) for parity; flagging it because the output is ambiguous and a fixed en_US_POSIX format may be preferable.
- Message location timing: Android reads fused lastLocation when the background sender posts, on every attempt. iOS reads it once when the send is queued (the request is built then), so retries reuse that fix. Also, iOS has a fix only after this app has listened, so location-using forms request one fix on open, which Android doesn't need.
- Remote-loaded list-card rows are built through the existing entry loader (populateFields). In a never-sent draft that loader drops a media uuid with no bytes behind it, where Android keeps it as a STRING. Not changed here; flagged as a data-loss edge case.
- A non-rows value at a list card's dataId: Android's putAll would replace the card's MAP_LIST with it. iOS ignores it and keeps the entries, since the card can't hold it.
- #20 (plan androidBugCandidate): Android runs no VALUE_CHANGE after a remote-load merge while a non-embedded list card is the current card (the partition-id lookup finds no entry). Not copied: iOS always runs VALUE_CHANGE per merged key, then REMOTE_LOAD.
- Remote-load validation failure reuses ValidationFailedEvent. On an entry form whose list card has allowValidationIgnore, Android's dialog offers 'Ignore', which moves back out of the entry (EditMessageUtils.kt:1076-1103). That is accidental in a remote-load context. iOS shows 'Validation Error' with OK only; it has no Ignore anywhere yet.
- Remote-load failure text: Android says 'Unable to contact Transsend server' only when offline (NetworkConnectException). Otherwise it shows the throwable's own message, e.g. Retrofit's 'HTTP 500 ...' or a protobuf parse error. iOS says 'Unable to contact Transsend server' for every transport, HTTP or parse failure. Server refusals, shown verbatim even when blank, and empty results match Android.
- Call command on a device without telephony: Android silently does nothing (EditMessageUtils.kt:1538-1539). iOS keeps its 'Call Failed' / "This device can't place calls." alert.
- Android dials the raw string with ACTION_CALL. iOS keeps ZinPhone sanitising and the tel: confirmation, so a value with fewer than 3 digits gets 'Call Failed' / 'No number defined'.
- Location stamp: Android formats in the device locale, so a decimal-comma device writes '36,84846, 174,76333'. Ported as-is with Locale.current; en_US_POSIX would give a fixed format. Android writes '-0' for a -0.0 coordinate (DecimalFormat's negative zero); iOS writes '0'.
- Message location timing: Android reads fused lastLocation on every send attempt. iOS reads the fix once when the send is queued, and asks for one fix when a location-using form opens. Android instead asks for every permission on every form open.

### `validation-rules`

- #165 (plan.androidBugCandidates): CardManager.listCardContainsInvalidData treats any embedded non-table list card with a min-entries rule as invalid whatever it holds (CardManager.java:597-598), so such a message can never be sent. iOS keeps its count check (documented in listCardContainsInvalidData).
- AMSUI.kt:547 (errorFieldsForFormCard): when a remote load passes requiredDataIds, a visible field that is required on its own but not in the list, with no value, reaches `dv!!.type()` and crashes. When the same field's value is an empty INT_LIST, Android adds a text-only 'Please enter a value' line that its own validity check never asked for. Neither is copied: iOS neither crashes nor adds the line.
- commons-lang3 3.20 (the version Android pins) could not be checked locally. The isParsable port matches 3.13, verified with javac/java, which rejects a leading '+'. If 3.20 changed '+' handling, iOS would differ there.
- Not a quirk but a deliberate copy, stated for Mike: Android's ValueVisibilityRule never matches DATE, INT (range), ATTACHMENT (captured/restored photo, video or signature) or typed-metadata values. So a 'has value' rule on a date, range or photo never passes, and IS/CONTAINS on them are false. Only a received message's photo uuid (a STRING) has a value.
- #165 (plan.androidBugCandidates): CardManager.listCardContainsInvalidData treats any embedded non-table list card with a min-entries rule as invalid, whatever it holds (CardManager.java:597-598), so such a message can never be sent. iOS keeps its count check.
- AMSUI.kt:547 (errorFieldsForFormCard): when a remote load passes requiredDataIds, a field that is required on its own but not listed, with no value, reaches dv!!.type() and crashes Android. Not copied.
- VisibilityConfig.sourceDataIds() (VisibilityConfig.java:85-94) calls getType() on the null slots that readVisibilityConfig leaves for dropped rules (a STATUS rule with no status, a VALUE rule with no dataId). visibilityObserver (AMSUI.kt:393) and EditMessageUtils.kt:132 call it, so such a template crashes Android when the field is built. iOS drops the rule and evaluates the rest.
- Copied on purpose, for Mike: a text field with a JS validation method is invalid whenever it holds any value (AMSTextField.java:173-175, `else valid = false`; the JS is never run). Such a field blocks Send once filled. iOS already behaved this way; now an empty optional one no longer blocks.
- Copied on purpose, for Mike: Android's ValueVisibilityRule never matches a DATE, INT (range), ATTACHMENT (a photo, video or signature taken or restored here) or typed-metadata value. A 'has value' rule on a date, a range or a captured photo never passes, and IS/CONTAINS on them are false. A server-sent photo uuid (received, a reply's copy, a remote row) is a STRING and does have a value. Status rules ignore their comparison, so IS_NOT reads as IS. None of the fixture templates use date/photo/range rules or status rules.

### `autosave-settings`

- Back on a non-root card of the root form in a non-tab template: Android's cm().moveBack() pops the whole form stack (CardManager.popStacks, :670-685), then reads currentCard().getId() on the empty stack (EditMessage.java:323-327), which fails. iOS runs the root exit logic (discard dialog / auto-save / close) whatever card is showing.
- Managed logging keys: app_restrictions.xml declares AMSRemoteLogging / AMSRemoteLoggingDebug / AMSRemoteLoggingHttp, but AMSLibController reads AMRemoteLogging* (:70-72). iOS accepts both spellings.
- Android never greys out the logging rows when managed. getRestrictedPrefs keys them by title strings (R.string.pref_remote_log and so on) rather than the ams.* pref keys that SettingsFragment looks up. iOS disables them when managed, which is what getPrefNameArrayRes intends.
- A managed AMSAutoDeleteLimitExpiry is an integer restriction, but Android reads it with Bundle.getString, so it always falls back to 100. iOS accepts an integer or a string.
- Android enqueues polling with ExistingPeriodicWorkPolicy.KEEP, so a changed sync interval never reschedules the existing work. iOS restarts the timer when the effective interval changes.
- Android's compression is off in code (getCompression default false) until Settings is first opened, whose XML default then turns it on. Not copied: turning compression off for iOS users who never opened Settings would make them send full-size photos. iOS keeps compression on by default (Android's value once Settings has been seen) and adopts Android's 75% quality.
- Copied deliberately and flagged: the Group Templates row is commented out in Android's preferences.xml, so there is no Settings row on iOS either.
- Copied as the brief asks and flagged: Android's first Settings visit turns Auto Save on and Auto Delete off. An existing iOS user who never touched Auto Delete will have it switched off the next time Settings opens.
- Back on a non-root card of the root form in a template without tabs: Android's moveBack() pops the whole form stack and then reads currentCard() on an empty stack, which fails (CardManager.java:670-685; EditMessage.java:323-327). iOS applies the root exit logic whichever card is showing.
- Managed logging keys: app_restrictions.xml declares AMSRemoteLogging* but AMSLibController reads AMRemoteLogging* (:70-72). iOS reads both spellings.
- Android never greys out the logging rows when they are managed: getRestrictedPrefs keys them by title strings, not the ams.* preference keys SettingsFragment looks up. iOS greys them out, which is what getPrefNameArrayRes intends.
- A managed AMSAutoDeleteLimitExpiry is declared as an integer but read with Bundle.getString, so Android always falls back to 100. iOS accepts an integer or a string.
- Android enqueues polling with ExistingPeriodicWorkPolicy.KEEP, so changing the interval never reschedules it. iOS restarts the timer when the interval in effect changes.
- Android's compression is off in code until Settings is first opened, when the XML default turns it on. Not copied: iOS keeps compression on and uses Android's 75% quality.
- Copied deliberately: the Group Templates row is commented out in Android's preferences.xml, so iOS has no row either.
- Copied as the brief asks: Android's first visit to Settings turns Auto Save on and Auto Delete off. An existing iOS user who never touched Auto Delete finds it off after next opening Settings, so fewer messages get deleted; nothing is lost.
- Copied as the brief requires, but visible to users: every 2 minutes, if the message has changed and auto-save is on, the draft is saved and the form closes back to the message list, even mid-typing (DidSaveDraft ignores automaticSource, EditMessageUtils.kt:1315-1317). A NEW message always counts as changed, so an untouched new message also becomes an empty draft and closes after 2 minutes. No data is lost; the draft can be reopened.

### `summary-parserutils`

- ParserUtils.java:84 indexes choices[selection] without a bounds check, so a stored index past the end (a dynamic group whose choices shrank, for example) crashes Android. iOS skips out-of-range indices and joins the in-range labels with ', '.
- A MAP or MAP_LIST value at a DATA part, or as a DATA_ARRAY leaf, goes through toString on Android, which prints IntMapWrapper.toString(): a random partition UUID plus a dump of the map (IntMapWrapper.java:350-351). That is internal garbage, not a value. iOS renders nothing there, as it did before.
- A dynamic list field's value is a MAP. At a DATA part, Android passes it to ListsManager.dataForListWithItemId, which throws 'unknown id column type', catches it and renders nothing. As the brief asked, iOS renders the MAP row through the list's summary, the way the field itself shows it (AMSUIListField.kt:154-155). DATA_ARRAY paths still follow Android: the MAP branch runs first, so the walk steps into the map with the template unchanged.
- Nested list summaries recurse without a limit on Android, so lists whose summaries reference each other in a cycle overflow the stack. iOS stops the chain at depth 8.
- ListItemsAdaptor.java:89-92: for a row with no identity value, a single-line list calls detailLabel.setText on a null view (an NPE), and a multi-line list leaves the recycled view's old detail text. iOS shows 'Error' with a blank detail. iOS has no single-line item style.
- Android stores a message's summary and title when it is saved (AMSMessage.update). iOS stores neither and renders rows live against the current template and lists. As a result, a row whose template has since disappeared shows 'Template Missing' rather than its old stored summary, and 'Sort by summary' uses the text currently shown.
- ParserUtils.java:84 indexes choices[selection] without a bounds check, so Android crashes on an index past the end. iOS skips out-of-range indices.
- A MAP or MAP_LIST reached by toString prints IntMapWrapper internals (a partition UUID plus a dump of the map, IntMapWrapper.java:350-351). iOS renders nothing there.
- A dynamic list's MAP value at a DATA part: Android's typed lookup throws 'unknown id column type', catches it and renders nothing. That is plainly accidental. As the brief asked, iOS renders the row's summary the way the field shows it (AMSUIListField.kt:154-155).
- Android recurses through list summaries without a limit, so lists whose summaries name each other overflow the stack. iOS stops at depth 8.
- ListItemsAdaptor.java:89-92: for a row with no identity value, a single-line list calls setText on a null detail view (an NPE). iOS shows 'Error' with a blank detail.
- New: ListsManager.dataForListWithItemId (ListsManager.java:134-136) finds nothing when a list holds the same id twice (c.getCount() != 1), so the summary of that row renders blank. iOS uses the first matching row, as ZinData.listItem does everywhere else.

### `form-structure-tabs`

- Color.parseColor throws on a colour string it doesn't recognise, which crashes Android's form. iOS reads Android's grammar (#RRGGBB, #AARRGGBB, colour names) and otherwise leaves that attribute as it was.
- A background colour with backgroundRadius 0 makes Android's TextView 0x0, so the text disappears. iOS keeps the text visible and the oval takes the text's size.
- ruleSourceIds calls c.condition.rules without a null check, so a conditional style with no condition crashes Android once a style has applied (and in the inline editor, always). iOS treats that style as contributing no rule ids and never chooses it.
- The inline editor's recycled ViewHolders carry one entry's applied style attributes onto another entry's TextView. iOS keeps each entry's applied style its own.
- When the current card becomes hidden, Android's rebuilt TabLayout shows the first tab as selected while the old card is still on screen, and tapping that tab does nothing (onTabReselected). iOS keeps the current card's title on the menu label, and picking the first card moves to it.
- Kept iOS Back as the brief says: Android's popStacks after a link move would pop the whole root form.
- Finding #10's fix proposed skipping TAB_NAVIGATION whenever message is nil. Android does fire it for user tab picks inside an entry form whose child template shows tabs, so iOS keeps that. Only the entry's opening is excluded.
- New, not copied: Android styles editable inputs by accident. In the input branch, TextFieldChangeListener is built with the EditText (AMSUITextField.kt ~246), and its value-change subscriber (AMSUITextField.kt:420-448) runs selectUIStyle and TextStyleHelper.applyStyle on that EditText whenever JS, a remote load or a set-value writes the field. The result is centre gravity, padding reset to the style's value (often 0, which breaks the TextInputLayout), and, with a background colour, an oval background with fixed layout params. Build-time styling of inputs is deliberately commented out (AMSUITextField.kt ~241-250). iOS keeps inputs unstyled.
- Color.parseColor throws on an unrecognised colour string and crashes the form. iOS reads Android's grammar (#RRGGBB, #AARRGGBB, colour names). Anything else renders that attribute in the default colour: the implementer said it keeps the previous colour, which is not what the code does.
- A background colour with backgroundRadius 0 makes Android's TextView 0x0 and the text disappears. iOS keeps the text visible, with the oval taking the text's size.
- ruleSourceIds reads c.condition.rules without a null check, so a conditional style with no condition crashes Android: on form cards once a style has applied, and in the inline editor always. iOS treats that style as having no rule ids and never chooses it.
- The inline editor's recycled ViewHolders carry one entry's applied style attributes onto another entry's TextView. iOS keeps each entry's applied style separate.
- When the current card becomes hidden, Android's rebuilt TabLayout shows the first tab as selected while the old card stays on screen, and tapping that tab does nothing (onTabReselected). iOS keeps the current card's title on the menu label, and picking the first card moves to it.
- iOS Back is kept as the brief says. Android's popStacks after a link move would pop the whole root form.
- Finding #10's proposed fix would skip TAB_NAVIGATION whenever message is nil. Android does fire it for user tab picks inside an entry form whose child template shows tabs, so iOS keeps that and excludes only the entry's opening.

### `template-links`

- #257: Android keys every direct template link's MAP at 0, because it passes targetCardId, which the TEMPLATE constructor never sets (AMSLinkCommand.java:40-45, EditMessageUtils.kt:1425). iOS keys it at cmd.dataId, where the gateway's LinkCommandDataElement maps it. Whether to fall back to reading key 0 on received messages is left open for Mike or the server team.
- Android's sender never collects attachments inside a sub-form's MAP (attachmentsForMessageWithId has only a FIXME for AMSMapDataValue, MessageSenderExtensions.kt:168-170), so photos and signatures taken in a sub-form never upload. iOS saves and uploads them with the message.
- Android's sender doesn't turn a dynamic choice group's indices into labels inside a MAP (setDynamicChoiceGroupValues FIXME, MessageSenderExtensions.kt:225-227), so the server gets indices it can't read. iOS sends labels (STRING_LIST), as it does at the top level and in entries.
- Android's NavigateToTemplateEvent renders the current card twice: renderCurrentCardFragment, then again through ReloadUIEvent (EditMessageUtils.kt:389-394, EditMessage.java:962-984). iOS renders once: the sub-form's root card when it opens, or the parent's card once when the link fails.
- Android crashes with ClassCastException when a link's data slot holds something other than a MAP (CardManager.java:313), or when a conditional's INT_LIST dataId names a field that isn't a choice group (AMSLinkCommandConditional.java:69). It also indexes a negative selection and throws ArrayIndexOutOfBounds (:74-75). iOS opens nothing in the first case and returns false or skips negatives in the others. iOS also refuses to open a link whose key is one of the form's own field, metadata or list-card slots.
- When a send starts inside a sub-form, Android raises the root's jsDone changes with the root's partition, but processEvent resolves them against the current form. So the sub-form's events run on the sub-form's data (EditMessageUtils.kt:711-754), the same partition accident as bug candidate #20. iOS dispatches them on the root.
- The implementer's six quirks check out against the Android source: #257 key 0 (AMSLinkCommand.java:40-45, EditMessageUtils.kt:1425); the MessageSenderExtensions.kt FIXMEs for attachments and dynamic choice labels inside a MAP (168-170, 225-227); the double render (EditMessageUtils.kt:389-394); ClassCastException / ArrayIndexOutOfBounds on a non-MAP slot, a non-choice INT_LIST field, or a negative selection (CardManager.java:313, AMSLinkCommandConditional.java:69-75); and jsDone changes resolved against the current form.
- New, not copied: in a sub-form whose current card has a list card below it, Android's processValidationFailedEvent (EditMessageUtils.kt:1076-1107) offers Ignore on every validation dialog, not only the Back check. That includes a link's validateCurrentCard, a set-value validateOnSend and a send. Ignore then pops the whole sub-form (cm.moveBack), so tapping Ignore on a set-value error leaves the form without sending, which is plainly accidental. iOS offers Ignore only on the Back check.
- Kept as Android does it, noted for the record: a full send started inside a sub-form (set-value with sendFullMessage) runs the root's jsDone and jsValidation but only the sub-form's standard check (isDataValidForForm on currentForm, EditMessageUtils.kt:957). The root form's own required fields are not checked on that path, on either client.

### `list-chooser`

- ListItemsAdaptor.java:89-93: in a SINGLE_LINE list, a row with no identity crashes Android: it calls detailLabel.setText on a null view (NPE). In multi-line lists the same row keeps a stale detail from a recycled view. iOS shows 'Error' as the title with no detail.
- AMSAbstractDataValue.compareTo orders INTs by subtracting them, so values more than Int32.max apart sort backwards (overflow). iOS compares them directly.
- ListsManager.java:551-568: the order comparator treats a row missing the order column as equal to every row. That is not a consistent ordering, so where Java's TimSort puts such rows is an accident of its internal steps. iOS uses a stable merge sort with the same comparator, which leaves those rows in download order relative to their neighbours.
- When Android builds a row's record view, it writes the date field default (AMSUIDateField.kt:44-50) and the choice group's shown-default (AMSUI.kt:269-274) into the row's data. The record then displays values the list row does not have. iOS shows the row as it is.
- Bug candidate #241: in the record view, Android leaves nested list fields' pick and Clear live (listFieldView takes no isEditable). iOS keeps them disabled because the record is read-only.
- AMSList.java:92-97: when there are more multipleFilterField names than ids, Android throws IndexOutOfBounds in fromProto and the list becomes unusable. iOS keeps the extra name and matches that column by name.
- If no filter field is configured, Android's filterId is 0 and every non-blank search matches nothing. iOS keeps its title-text fallback so search still works.
- The form path's list field shows nothing at all when its list is missing, because listValueResult returns EmptyResult. iOS shows 'Associated list not found.', the text Android's inline editor uses.
- AMSList.fromProto throws for an unknown identity type, so Android never loads that list. iOS keeps the list but offers none of its rows.

