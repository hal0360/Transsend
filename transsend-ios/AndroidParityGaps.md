# Android → iOS parity gaps

> **Superseded (2026-09-26):** see `ParityProgress.md` for the 301-finding audit of 2026-09-25 and the implementation status. The list below is the older 2026-09-16 gap list, kept for history.

Android (`/Users/mike/Development/AMS-Android`) is the behavioural source of truth. This is the
gap list from a seven-area comparison run on 2026-09-16. Items are removed as they are ported.
"Parsed but ignored" means the proto decodes into an `AMS*` property and nothing in `ZinUIs/`
reads it.

## Defects (fix first)

- **Message type UPDATE and `canceledMessageIds`** are not handled on download; the iOS protos
  predate both fields and need regenerating (no protoc / proto sources on this machine).

Done 2026-09-16: JS re-entry guard (`programmaticWrites`), download dedupe by external id,
swipe-delete on the filtered rows with Android's confirm dialog and `deleteEnabled`, config
parse without `[0]` traps plus multi-template views, message list sort (time / summary /
per-view field) and "show latest only", set-value-and-send writing to fields and raising the
value change, AWS token failure completing the task.

## JavaScript and events

Android: Rhino. iOS: JavaScriptCore. Both call `fn(msgData)` and honour `data` and `delete`.

- **Choice-group data values — open pending testing.** The Android client never reads
  `apiOptions.useChoiceGroupDataValues` or a field's `dataValues` (no reference outside the
  generated protos): it sends INT_LIST indices and passes labels to JS, and the gateway maps
  indices to data values after the post. iOS (commit c5323fe, June 2026) honours the option
  itself: STRING_ARRAY data values on the wire, data values in `msgData`. Left as is until it is
  tested against the gateway whether it applies the mapping to iOS posts too and whether any live
  script depends on iOS seeing data values. If it does, remove the iOS special case
  (`AMSTemplate.useChoiceGroupDataValues`, `ZinJSON.msgData`, `ZinMessage.saveItems`,
  `AMSTemplate.populateFields`) so both clients send indices and see labels.
- ADD/EDIT/DELETE_LIST_CARD_ENTRY and SAVE_MSG: registered on Android, never dispatched there
  either — no work.
- Text fields are STRING on Android too; the earlier "numeric text as numbers" gap was wrong.

Done 2026-09-16: dates as JS `Date` both ways; list-card entries marshalled in as arrays and
accepted back (MAP_LIST); child-template scripts concatenated and entries scoped to their
parent; list field settable from a row object; `merge` fallback; `valid` defaults false;
`delete` removes; CREATE_MSG, REPLY_TO_MSG, REMOTE_LOAD, TAB_NAVIGATION (new card) and button
field NAMED events; GEO_STAMP and RESTORE_DEFAULT actions; dispatch keyed on event type;
metadata kept typed (INT/LONG/DATE/BOOLEAN) through download, msgData and save.

## Commands

- Template link (direct and conditional) shows "Not available"; Android nests a child message
  under the dataId and pushes a form stack.
- Commands are hidden when the message is nil, so list-card entry forms show no menu, and list
  cards never render their own commands.
- `labelItems` / `showInToolbar` on link commands parsed but ignored.

## Fields (parsed but ignored unless noted)

- Text: `maxSize`, `maxDecimalPoints`, regex/range/JS validation and `errorMessage`,
  `isReadOnly`, numeric parse check, capitalisation and autocorrect (not parsed), per-field
  `UIStyle` (not parsed), signed number keyboard, `showCharactersRemaining` (not parsed).
- Choice: `displayHorizontal`, read-only rendering, dynamic `choicesDataId`, "No choices
  available". (`showAsSwitch` rendering still missing; its default-on-visible is done.)
- Date: `defaultDateTime`, display formats, 24-hour, `minuteInterval`, long-press clear; picker
  shows "now" even when `defaultToCurrentTime` is false.
- Media: `showCaptureBtn` / `showSelectBtn` ignored, no full-screen viewer, no resize on
  compression (Android caps at 800×600), signature renders the whole view including nav bar.
- Field sets: visibility only, no grouping or horizontal layout.
- List cards: `displayAsTable`, `sortOptions`, `showListSelection`, `allowValidationIgnore`
  ignored; no delete confirmation; entry rows show card name rather than `titleItems`.

## Validation and visibility

- Conditional UI styles (`Condition` / `Rule`) not parsed — styling, handled with the field work.
- `allowValidationIgnore` (Android's "Ignore" button when saving an invalid list-card entry):
  iOS edits entries inline and validates them at send, so there is no entry-save dialog to put
  it on. Noted, not ported.

Done 2026-09-17: Android rule semantics (case-insensitive contains / startsWith / endsWith,
whole-string regex, blank-pattern false, type checks, missing value ⇒ negatives true, list IS /
IS_NOT); status rules on Android's NEW / DRAFT / IN / OUTBOX / SENT (`AMSTemplate.androidStatus`);
`validationErrors()` porting `isDataValidForForm` + `invalidErrorMsg` (ALWAYS / IF_VISIBLE rules,
required vs invalid, Android's message text, remote-load `requiredDataIds`); text RANGE / REGEX /
JS / numeric-decimal checks with the field's `errorMessage`; date required check; list-card min /
max / child-entry validation on send; dynamic label / required / editable dataIds; received and
sent messages read-only; Reply and Resend create a new message (Android `replyToCurrentMessage`
/ `resendCurrentMessage`); `autoReply`; auto-delete-on-reply deletes the original.

## Message list

- `grouping` (field-value sections per view) absent from iOS protos — needs regeneration, as
  does `TextField.strict` (decimal validation leniency; defaulted to Android's `true`).
- No grouping sections, no unread rendering despite `openedDate`, no unread count.
- Summary parts render dates, choice groups and list fields blank or as raw ids
  (`getPartStr` only formats numerics). No weekday tier in row timestamps.
- Notification tap only logs; no badge; nothing cleared on open.
- Templates not grouped by tag; header images never requested (`includeAssets`).

## Networking and background

- No retry cap or terminal failed state (a failed send retries forever); no `retryCount`;
  no skip-attachments fallback; no periodic 5-minute unsent job.
- Attachments: no per-attachment status, no list+eTag reconcile, one failure aborts the send.
  (Android does single `putObject`, 3 parallel, batches of 20 — not S3 multipart. iOS already
  uses multipart.)
- `RequestInfo` sends the iOS OS version where Android sends app version code and protocol 1.
  No `User-Agent` / `x-ams-version` headers.
- Push registration only at login; FCM token rotation never re-registered; no background fetch
  on silent push.
- Polling covers messages only, no 15-minute floor, starts only when the toggle changes.
- `modifiedData` in the post response ignored.
- Loggly: app version reports OS version; device key reports identifierForVendor; HTTP body
  logging ships the protobuf decoded as UTF-8.
- SSO (MSAL) login and lockout headers (`X-Account-Locked`, remaining attempts) absent.

## Lists and settings

- `AMSList` domain class is dead code; `ZinList` lacks `searchType`, `orderField`, `itemStyle`,
  `processHtml`, `filterHint`, dynamic-list support.
- No category drill-down with counts; `selectedCategoryTemplate` preselection ignored.
- List cards lack table layout, in-card search, sort menu, `showListSelection` multi-add and the
  itemSelected alert.
- Settings lack font size, group-templates, retry counts, skip-attachments, re-register-push.

## At parity

Remote load, call command, action command, auto-delete incl. `autoDeleteReply`, resend with
`resendOfId`, draft save, outbox flush on reconnect, list-field display precedence and
`noSelectionMessage`, visibility config parsing and AND/OR evaluation, command menu plus
`showAsButton`, RS512 device JWT, delete-all-then-reinsert sync. iOS is stricter in one place:
it wipes local data when a different device identity signs in.
