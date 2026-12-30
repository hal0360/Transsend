# Release Notes — Transsend iOS

App Store "What's New in This Version" text, newest first.

---

## Version 2.05 — September 2026

**Forms**
* Fixed a crash when tapping Insert New in some timesheet forms.
* Date and time fields have been redesigned: tap Set to choose a value, or press and hold to clear it.
* Next on the keyboard now moves through every field on the screen, including list entries.
* Text fields respect character limits, show a counter where one is set, and open the right keyboard for numbers, phone numbers and email.
* Forms set up with tabs now show as tabs, and grouped fields can sit side by side.
* Buttons that open a linked form now work.

**Lists**
* List cards can be shown as a table or as collapsible sections. Choose in Settings > Display.
* Add several entries at once by picking them from a list.
* List entries can now be edited in place.
* The list picker supports categories, searching by column, and sorting.

**Messages**
* Updates and cancellations sent from the office are now applied to your tasks automatically.
* Sending is more reliable. Unsent messages are retried every few minutes and when the app is in the background, and photos are kept so a resend includes them.
* New Message Sending Options in Settings, including skipping attachments that won't upload.
* A failed sync no longer clears your templates or lists.
* Messages keep their summary in the list even if their template is later removed.
* Photos are stored more efficiently, so the message list opens faster.

**Display**
* Full support for Dark Mode.
* The signature pad turns with your phone, so you can sign across the full width.
* New option for full-width drop-downs.
* The username field no longer capitalises the first letter.

---

## Version 2.04 — September 2026

**Forms**
* Fields that disappear because of an earlier answer now clear their value the way the form specifies, so a hidden answer is no longer sent with the message. For example, changing to a Job without schedules now clears the Job Schedule you had picked, and a meter reading is dropped when the selected plant has no meter.
* Drop-down and switch fields now start on their default choice when they first appear, matching the Android app.

---

## Version 2.03 — September 2026

**Form buttons**
* Location buttons now work — tap to record your current position into a form.
* Buttons now appear in the order they're configured, rather than grouped by type.
* Send and Save Draft were missing on some forms and now appear as intended.
* Answering a task that was sent to you is now labelled Reply.
* A failed send can be retried straight away instead of waiting for the next automatic attempt.

**List cards**
* Adding and deleting entries now follows what the form allows, and forms with a maximum number of entries now enforce it.

**Photos**
* Resending a message now keeps its photos attached.

**Auto Delete Messages**
* Now switched on by default, matching the Android app. Messages you've sent, and tasks you've opened, are removed automatically after the period set in Settings. Unopened tasks, drafts, and anything still sending are never removed. You can turn this off or change the period in Settings.

**List selections**
* Fixed selections from number-keyed lists — such as Plant, Job and Job Schedule — being submitted in a form the server couldn't match, so those fields arrived blank. They now send correctly.

**Settings**
* Removed the "Reset" item from the Settings menu, which could be mistaken for Reset Local Data.
