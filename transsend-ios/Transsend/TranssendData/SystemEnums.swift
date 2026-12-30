import CoreGraphics
import Foundation
//
//  Enums.swift
//  Transsend
//
//  Created by Michael Holley on 18/08/2026.
//

enum SystemEnums {
    enum API {
        static let baseURLGlobal = URL(string: "https://g.transsend.nz")!
        static let baseURLNz = URL(string: "https://nz-g.transsend.nz")!
        static let baseURLGlobalstr = "g.transsend.nz"
        static let baseURLNZstr = "nz-g.transsend.nz"
   }
    enum DefaultStrings {
        static let RequiredString = "(*)"
        /// Android `error_list_not_found`: a list screen whose list is gone.
        static let ListNotFound = "List Not Found"
        /// Title of Android's `Alerts.showAlert("Error", …)` dialogs.
        static let ErrorTitle = "Error"
        /// A list card whose child template isn't on the device, as it opens
        /// or on an add (ListCardRecyclerFragment.kt:211, ListCardFragment.kt:479).
        static let ChildTemplateMissing = "Child template missing. Contact your administrator."
        /// Each stored entry of a row-style list card with no child template
        /// (ListCardItemsAdaptor3.kt:111).
        static let EntryTemplateNotValid = "Error. Template not valid."
        /// A table list card whose child template isn't on the device, in
        /// place of the table (strings.xml `list_card_template_missing`,
        /// AMSUITable.kt:42-46).
        static let ListCardTemplateNotFound = "Child template for list card not found. Check it is assigned."
        /// A concertina section's title when the child's summary renders
        /// blank: numbered alone when the list card has no name, else after
        /// its name (strings.xml `embedded_list_entry_label`,
        /// `embedded_list_entry_numbered`; AMSUIConcertina.kt:235-250).
        static func ConcertinaEntryLabel(_ number: Int) -> String { "Entry \(number)" }
        static func ConcertinaEntryNumbered(_ name: String, _ number: Int) -> String { "\(name) \(number)" }
        /// Deleting a row-style list card's entry asks first (strings.xml
        /// `confirm`, `confirm_list_card_entry_msg`, `yes`, `no`;
        /// ListCardFragment.kt:368-399).
        static let DeleteEntryTitle = "Confirm"
        static let DeleteEntryMessage = "Are you sure you want to delete this entry?"
        static let DeleteEntryYes = "Yes"
        static let DeleteEntryNo = "No"
        /// The row menu item that stands for Android's long-press delete.
        static let DeleteEntryMenu = "Delete"
        /// The button at the foot of each entry of a list card that edits
        /// inline (strings.xml `delete`, ListCardRecyclerFragment.kt:355-380).
        static let InlineEntryDelete = "Delete"
        /// Accessibility name of a row-style list card's sort menu, which
        /// lists its sort options (ListCardFragment.kt:110-115).
        static let SortMenu = "Sort"
        /// What a password field shows when it can't be edited, whatever it
        /// holds (AMSModel.kt:41-43).
        static let PasswordMask = "*****"
        /// Keyboard toolbar button that moves to the next text field, for the
        /// keyboards that have no return key to carry it.
        static let KeyboardNext = "Next"
        /// A choice group with nothing to pick from — a dynamic one whose
        /// choices haven't arrived — shown in place of the control
        /// (strings.xml `no_choices_available`, AMSUIChoiceGroup.kt:197-200).
        static let NoChoicesAvailable = "No choices available."
        /// A list field holding an id the device's list has no row for
        /// (strings.xml `list_item_field_item_missing`, AMSUIListField.kt:46-48).
        static let ListItemMissing = "Item Missing From List."
        /// A list chooser row with no identity value (ListItemsAdaptor.java:89-90).
        static let ListRowError = "Error"
        /// A list with no category to offer, instead of opening its chooser
        /// (ListCardFragment.kt:526-528).
        static let ListNoItems = "List contains no items. Contact your administrator."
        /// An add from the list (showListSelection) whose list isn't on the
        /// device (ListCardFragment.kt:530-532).
        static let ListNotFoundAlert = "List not found. Contact your administrator."
        /// What each row tapped in an add from the list says, when the list
        /// has no item selected template: the prefix, the row's id, the
        /// suffix (ViewListItemsActivity.java:330-345).
        static let ListItemAddedTitle = "Added Item"
        static let ListItemAddedPrefix = "Item "
        static let ListItemAddedSuffix = " added."
        /// An empty list field's prompt when the list gives none (strings.xml
        /// `list_item_field_select_item`, AMSUIListField.kt:50-54).
        static let ListSelectItem = "Select Item From List"
        /// A list field whose list isn't on the device (strings.xml
        /// `list_item_field_list_missing_short_msg`, AMSUIListField.kt:57).
        static let ListMissing = "Associated list not found."
        /// A list field's Clear, which its label follows (AMSUIListField.kt:104).
        static let ListClear = "Clear"
        /// The list chooser's search hint, which the filter field's label
        /// follows (strings.xml `filter_by`, ViewListItemsActivity.java:191).
        static let ListFilterBy = "Filter by"
        /// A task row whose template isn't on the device: its title
        /// (strings.xml `error_template_missing`, MessageViewHolder.java:56-58),
        /// the summary ParserUtils gives a message with no template
        /// (ParserUtils.java:32-35), and what tapping it says
        /// (MessageListActivity.java:541-543).
        static let TemplateMissingTitle = "Error Template Missing"
        static let TemplateMissingSummary = "Template Missing"
        static let TemplateMissingAlert = "Template missing for message. Update your templates and try again."
        /// A media field's capture button when the template gives no
        /// captureMessage (strings.xml `capture`, AMSUIMediaField.kt:130-134).
        static let MediaCapture = "Capture"
        /// Pick from the photo library (strings.xml `select`).
        static let MediaSelect = "Select"
        /// Remove a media field's value (strings.xml `clear`).
        static let MediaClear = "Clear"
        /// Shown for a photo or signature already sent whose bytes aren't
        /// on this device — the reference is still there and is resent.
        static let MediaAttached = "Attached"
        /// The signature pad's title when the field has no captureMessage:
        /// SignatureActivity's label (strings.xml `signatureTitle`).
        static let SignatureTitle = "Capture Signature"
        /// Keep the signature (SignatureActivity.java:148).
        static let SignatureAccept = "Accept"
        /// Wipe the pad (SignatureFragment.java:74).
        static let SignatureClear = "Clear"
        /// Leave the pad without keeping anything.
        static let SignatureBack = "Back"
        /// Close the full-screen photo.
        static let PhotoViewerDone = "Done"
        /// Title of Android's validation dialog (strings.xml
        /// `validation_error_alert_title`, EditMessageUtils.kt:1092).
        static let ValidationErrorTitle = "Validation Error"
        /// Its buttons: close it, or — on a list-card entry's form, or a
        /// linked sub-form, whose card below is a list card that allows it,
        /// on an editable message — leave the form anyway (strings.xml `ok`,
        /// `ignore`; EditMessageUtils.kt:1076-1104).
        static let ValidationOk = "OK"
        static let ValidationIgnore = "Ignore"
        /// The message form's menu items (strings.xml:457-460, 471-472).
        static let SendMenu = "Send"
        static let SaveDraftMenu = "Save Draft"
        static let ResendMenu = "Resend"
        static let ReplyMenu = "Reply"
        static let RetryMenu = "Retry"
        static let RetrySkippingAttachmentsMenu = "Retry Skipping Attachments"
        /// Accessibility name of the overflow menu holding Save Draft and
        /// the card's commands.
        static let MoreMenu = "More"
        /// A remote load's progress when the command gives no
        /// loadingMessage, or a blank one (strings.xml `loading`,
        /// EditMessageUtils.kt:1374-1378).
        static let RemoteLoadLoading = "Loading"
        /// A remote load with the device offline, whatever the command's
        /// unreachableErrorMessage says (strings.xml
        /// `unable_to_contact_server`, EditMessage.java:201-203).
        static let RemoteLoadUnreachable = "Unable to contact Transsend server"
        /// protobuf-java's InvalidProtocolBufferException texts, which
        /// Android shows for a remote load's body that isn't a response
        /// (LoadRemoteData.java:55-63, EditMessage.java:204-205).
        static let ProtobufTruncated = "While parsing a protocol message, the input ended unexpectedly in the middle of a field.  This could mean either that the input has been truncated or that an embedded message misreported its own length."
        static let ProtobufInvalidTag = "Protocol message contained an invalid tag (zero)."
        static let ProtobufInvalidEndTag = "Protocol message end-group tag did not match expected tag."
        static let ProtobufInvalidWireType = "Protocol message tag had invalid wire type."
        static let ProtobufTooDeep = "Protocol message had too many levels of nesting.  May be malicious.  Use CodedInputStream.setRecursionLimit() to increase the depth limit."
        static let ProtobufInvalidUTF8 = "Protocol message had invalid UTF-8."
        static let ProtobufMissingRequired = "Message missing required fields"
        /// No records, and no emptyResultsMessage (strings.xml
        /// `no_results_returned`, EditMessage.java:200).
        static let RemoteLoadNoResults = "No results returned."
        /// The results chooser's title when resultsHeader is absent or
        /// empty (strings.xml `results`, EditMessageUtils.kt:1354-1358).
        static let RemoteLoadResults = "Results"
        /// A location command's progress (strings.xml
        /// `getting_current_location`, EditMessageUtils.kt:439-440).
        static let GettingLocation = "Getting current location…"
        /// What a location stamp writes with no fix to write (strings.xml
        /// `unavailable`, EditMessageUtils.kt:1185-1205).
        static let LocationUnavailable = "unavailable"
        /// A call command with nothing to dial (EditMessageUtils.kt:1109-1114).
        static let CallFailedTitle = "Call Failed"
        static let CallNoNumber = "No number defined"
        /// A message form's own Back, which asks before leaving unsaved work.
        static let MessageBack = "Back"
        /// Leaving a message never saved (EditMessage.java:277-290).
        static let DiscardMessageTitle = "Discard Unsaved Message?"
        /// Leaving a draft with changes while auto-save is off (:292-310).
        static let DiscardChangesTitle = "Discard Unsaved Changes?"
        static let DiscardCancel = "Cancel"
        static let DiscardOk = "Ok"
        /// The group of templates that carry no tag
        /// (TemplateExpandableListFragment.java:52-53).
        static let UntaggedTemplatesGroup = "Other"
        /// The two pages of a time field's picker, which opens on Time
        /// (strings.xml `date`, `time`; WheelComboPickerFragment.java:
        /// 142-166, DateTimeComboPickerFragment.java:118-146).
        static let DatePickerDatePage = "Date"
        static let DatePickerTimePage = "Time"
        /// The AM/PM wheel of a 12-hour interval time wheel
        /// (IntervalTimePickerDialog.java:170).
        static let TimeWheelAM = "AM"
        static let TimeWheelPM = "PM"
    }

    /// The app's settings: the UserDefaults key each lives under and the one
    /// value it has until someone sets it. Every `@AppStorage` for a key and
    /// `ZinSettings` read the default from here, so the screen showing a
    /// setting and the code acting on it can't disagree — Settings showed
    /// Auto Save and Automatic Syncing on while the form and the sync timer
    /// read them off. The values are Android's (AMSLibController.java,
    /// strings.xml, preferences.xml).
    enum Settings {

        enum Key {
            static let hostname = "Hostname"
            static let port = "PortNumber"
            static let ssl = "SSLSecurity"
            static let automaticSync = "AutomaticSync"
            static let syncInterval = "SyncInterval"
            static let autoSave = "AutoSaveMss"
            static let autoDelete = "AutoDelMss"
            static let autoDeleteType = "TypeOfAutoDel"
            static let expiryTime = "ExpiryTime"
            static let messageLimit = "MessageLimit"
            static let compressImage = "CompressImage"
            static let compressPercent = "CompressPercent"
            static let remoteLogging = "RemoteLogging"
            static let debugLogging = "DebugLogging"
            static let httpLogging = "HttpLogging"
            static let groupTemplates = "GroupTemplates"
            static let maxUploadRetries = "MaxUploadRetries"
            static let maxSendRetries = "MaxSendRetries"
            static let alwaysSkipAttachments = "AlwaysSkipAttachments"
            static let fullWidthPopups = "FullWidthPopups"
            static let listTableLayout = "ListTableLayout"
            static let concertinaOpenAll = "ConcertinaOpenAll"
        }

        static let hostname = API.baseURLGlobalstr
        static let port = "443"
        static let ssl = true
        /// `getEnablePolling` (:215-224, strings.xml:207).
        static let automaticSync = true
        /// Minutes (`getPollingInterval`, :226-244), and never less than
        /// the floor below, whatever is stored or managed.
        static let syncInterval: Double = 30
        static let minimumSyncInterval: Double = 15
        /// `isEnableAutoSave` (:694-702): off until the settings screen is
        /// first shown, which saves its own default, on (`firstVisit…`).
        static let autoSave = false
        /// `isAutoDeleteEnabled` (:704-712): on until the settings screen
        /// is first shown, which saves its own default, off.
        static let autoDelete = true
        /// 1 time expiry, 2 numeric limit: Android's "time" and "limit".
        static let autoDeleteType = 1
        /// Days; 30 is "1 month", Android's "1m".
        static let expiryTime = 30
        /// strings.xml:82.
        static let messageLimit = "100"
        static let compressImage = true
        /// JPEG quality, percent (`getCompressionQuality`, :398-424).
        static let compressPercent: Double = 75
        static let remoteLogging = true
        /// `getDebugLogging` (:366-374): off, so the HTTP debug logs don't
        /// reach Loggly until someone turns them on.
        static let debugLogging = false
        static let httpLogging = false
        /// `getGroupTemplates` (:348-350).
        static let groupTemplates = false

        /// Message Sending Options (preferences.xml:221-251). Both retry
        /// counts are EditTextPreferences, so Android stores their text and
        /// parses it on every read; these are that text's defaults
        /// (strings.xml:395, 400). `getMaxUploadRetries`
        /// (AMSLibController.java:432-447): no-progress upload passes before
        /// the stuck attachments are skipped and the message posted.
        static let maxUploadRetries = "5"
        /// `getMaxSendRetries` (:451-466): attempts before a message is
        /// marked failed and left for the user's Retry.
        static let maxSendRetries = "10"
        /// `getSkipAttachments` (:470-472, strings.xml:405).
        static let alwaysSkipAttachments = false
        /// The retry fields' `android:maxLength`.
        static let retriesMaxLength = 3

        /// A popup choice group drawn across its row, as Android's spinner
        /// is (MATCH_PARENT, AMSUIChoiceGroup.kt:48-52), rather than as the
        /// compact iOS menu. iOS only (Mike, 2026-09-29: "build both, make it
        /// an option in the settings"); off, so nothing changes until it is
        /// switched on.
        static let fullWidthPopups = false

        /// Android's Display category (preferences.xml:59-78,
        /// strings.xml:407-425): how a list card whose template asks for a
        /// table is drawn, and whether a concertina opens every section.
        enum ListTableLayout: String, CaseIterable {
            /// The side-scrolling table (`ZinListCardTableView`).
            case table
            /// One collapsible section per entry (`ZinListCardConcertinaView`).
            case concertina

            /// Its row in the picker (`embedded_list_layout_options`).
            var title: String {
                switch self {
                case .table: return "Table"
                case .concertina: return "Concertina"
                }
            }
        }
        /// `embedded_list_layout_pref_default_value`.
        static let listTableLayout = ListTableLayout.table.rawValue
        /// `concertina_open_all_pref_default_value`: one section open at a
        /// time.
        static let concertinaOpenAll = false

        /// The Display section's titles and summaries.
        enum Display {
            static let sectionTitle = "Display"
            static let listTableLayoutTitle = "List Table Layout"
            static let listTableLayoutSummary = "How lists are shown when the template asks for a table layout."
            static let concertinaOpenAllTitle = "Open All Concertina Sections"
            static let concertinaOpenAllSummary = "Show every concertina section open and let several stay open at once. When off, one section is open at a time."
        }

        /// What Android's settings screen saves the first time it is built:
        /// androidx persists a preference's XML default when it first
        /// attaches, and these two differ from the code defaults above
        /// (preferences.xml:126-143; strings.xml:67, 353).
        static let firstVisitAutoSave = true
        static let firstVisitAutoDelete = false

        /// How often an open message auto-saves while it has changes:
        /// Android's GroundhogClock, two minutes (GroundhogClock.java:11).
        static let autoSaveInterval: TimeInterval = 120

        /// The UserDefaults key iOS delivers a managed app configuration
        /// under.
        static let managedConfigurationKey = "com.apple.configuration.managed"

        /// The managed configuration's keys: Android's restriction keys
        /// (AMSLibController.java:52-72, app_restrictions.xml), each read
        /// before the preference. The three logging keys are declared
        /// AMSRemoteLogging… in app_restrictions.xml but read as
        /// AMRemoteLogging… by the code, so neither spelling alone reaches
        /// every configuration an administrator might write; both are read.
        enum ManagedKey {
            static let hostname = ["AMSGatewayHost"]
            static let port = ["AMSGatewayPort"]
            static let ssl = ["AMSGatewaySSL"]
            static let automaticSync = ["AMSSync"]
            static let syncInterval = ["AMSSyncInterval"]
            static let autoSave = ["AMSAutoSave"]
            static let autoDelete = ["AMSAutoDelete"]
            static let autoDeleteType = ["AMSAutoDeleteType"]
            static let expiryTime = ["AMSAutoDeleteTimeExpiry"]
            static let messageLimit = ["AMSAutoDeleteLimitExpiry"]
            static let compressImage = ["AMSSendingCompressImages"]
            static let compressPercent = ["AMSSendingCompressImagesPercentageQuality"]
            static let remoteLogging = ["AMSRemoteLogging", "AMRemoteLogging"]
            static let debugLogging = ["AMSRemoteLoggingDebug", "AMRemoteLoggingDebug"]
            static let httpLogging = ["AMSRemoteLoggingHttp", "AMRemoteLoggingHttp"]
            /// iOS's own: Android has no such setting to restrict.
            static let fullWidthPopups = ["AMSFullWidthPopups"]
        }
    }

    enum Attachments {
        /// The folder under Application Support that holds the bytes behind
        /// messages' photos and signatures, one file each (`ZinAttachmentFiles`).
        static let directoryName = "Attachments"
        /// Its quarantined copy, set aside with an unopenable store
        /// (`ZinStore.quarantineStore`).
        static let quarantinedSuffix = ".quarantined"
    }

    enum Notifications {
        /// userInfo key carrying the external id of the message a local
        /// notification announces, so a tap can open that message.
        static let messageIdKey = "amsMessageExternalId"
    }

    /// Android's two periodic jobs (AMSApplication.java:164-234): the
    /// unsent-message job every five minutes, and the polling sync at the
    /// Sync Interval. The task identifiers must also be listed under
    /// BGTaskSchedulerPermittedIdentifiers in Info.plist, or iOS traps when
    /// they are registered.
    enum BackgroundSync {
        static let unsentMessagesTask = "com.exodesk.transsend.Transsend.unsentMessages"
        static let pollingSyncTask = "com.exodesk.transsend.Transsend.pollingSync"
        /// `setPeriodic(1000 * 60 * 5)` (AMSApplication.java:210).
        static let unsentMessagesInterval: TimeInterval = 5 * 60
    }

    /// Read from the built Info.plist rather than hard-coded, so they track
    /// the target's build settings instead of drifting from them.
    enum App {
        /// "Version" in the target's Identity section (MARKETING_VERSION).
        static let version = infoString("CFBundleShortVersionString")

        /// "Build" in Identity (CURRENT_PROJECT_VERSION).
        static let build = infoString("CFBundleVersion")

        /// "Minimum Deployments -> iOS" (IPHONEOS_DEPLOYMENT_TARGET). Xcode
        /// injects this key when it builds, which is why it is absent from
        /// the Info.plist in the project.
        static let minimumOSVersion = infoString("MinimumOSVersion")

        private static func infoString(_ key: String) -> String {
            Bundle.main.infoDictionary?[key] as? String ?? "unknown"
        }
    }

    enum UI {

        /// Text weight for a heading, lightest to heaviest.
        /// `semibold` is demi-bold; `bolder` is a step above bold.
        enum Weight {
            case normal, medium, semibold, bold, bolder
        }

        /// The title on a list card concertina's section ("Consignment List
        /// 1"), bold as Android's is (AMSUIConcertina.kt:196-197).
        static let ListCardHeadingWeight: Weight = .bold
        /// The field labels inside that entry ("Send Individual", "Qty").
        static let ListCardSubheadingWeight: Weight = .bold

        /// A colour for each appearance, as hex without a leading "#":
        /// `light` is the app's look in light mode, `dark` in dark mode. The
        /// app follows the system's appearance, as Android's AppTheme does
        /// with its values-night theme (res/values-night/themes.xml). Empty
        /// is the system's own colour for that role (`ZinColors`), which is
        /// already right in both.
        struct Hex {
            let light: String
            let dark: String
        }

        /// A field's row, and an outlined input's box, in a form: white in
        /// light; in dark the system's grouped row colour, as the form's own
        /// rows have. Its text is the system's, which a fixed white row put
        /// white on white in dark mode.
        static let FormRowBackgroundHex = Hex(light: "ffffff", dark: "")

        /// The border round a settings text box: black in light, the
        /// system text colour in dark.
        static let SettingsBoxBorderHex = Hex(light: "000000", dark: "")

        /// Empty uses the system text colour.
        static let ListCardHeadingHex = Hex(light: "", dark: "")
        /// Dark grey in light; in dark the system text colour, as the grey
        /// can't be read on a dark row.
        static let ListCardSubheadingHex = Hex(light: "4b4b4b", dark: "")

        /// The title line of a row-style list card's entry, over its
        /// summary: Android's is bold (list_card_item.xml:21-28).
        static let ListCardRowTitleWeight: Weight = .bold

        /// A row-style list card's completion marker, on an entry whose
        /// completedDataId value is "true". Empty falls back to the system
        /// green.
        static let ListCardCompletedHex = Hex(light: "", dark: "")

        /// Tint for a text field's leading icon. The SVGs in LeadingIcons are
        /// solid black as drawn, which is heavier than the label beside them;
        /// they are rendered as template images so this recolours them.
        /// Empty falls back to the system secondary colour.  6190c5  2b98d6
        /// The blue reads on a dark row too, so dark keeps it.
        static let LeadingIconHex = Hex(light: "6190c5", dark: "6190c5")

        /// A text field's `n/maxSize` counter under the box. Empty falls
        /// back to the system secondary colour.
        static let CharacterCounterHex = Hex(light: "", dark: "")

        /// The list chooser's search box: its hint and magnifying glass.
        /// Dark falls back to the system secondary colour, as the grey
        /// can't be read on a dark bar.
        static let ListFilterPromptHex = Hex(light: "585858", dark: "")

        /// The rule under each entry of a list card that edits inline:
        /// Android's 1-pixel 0xFF909090 view (ListCardRecyclerFragment.kt:
        /// 382-388). Pixels, not points, as Android sizes it. Android sets it
        /// in code, the same in night mode, and it reads on either.
        static let InlineEntrySeparatorHex = Hex(light: "909090", dark: "909090")
        static let InlineEntrySeparatorPixels: CGFloat = 1

        /// Seconds after a screen pushed over a list card's inline entries
        /// has gone by which the entries coming back into view have shown:
        /// longer than the pop's transition. One not back by then is bound
        /// when it next scrolls in (`ZinEntryPresence`).
        static let CoveredEntryReturnSettle: TimeInterval = 0.6

        /// Leading icon size as a percentage of the body text size, so it
        /// tracks Dynamic Type instead of being pinned to a point size. 100
        /// matches the text height. Values well above 100 are fine — the icon
        /// sits in the row rather than in a safe-area inset, so the row grows
        /// to take it instead of clipping it at the text height.
        static let LeadingIconSizePercent: Double = 160

        /// Gap between the icon and the start of the field.
        static let LeadingIconGap: CGFloat = 6

        /// Line weight of the icon, on the font's `wght` axis: 100 is hairline,
        /// 400 regular, 700 heaviest. Continuous — 350 and 425 are both valid.
        static let LeadingIconWeight: Double = 300

        /// `FILL` axis: 0 draws the icon as an outline, 1 as a solid shape.
        /// Fractions morph between the two.
        static let LeadingIconFill: Double = 0

        /// `GRAD` axis, -50…200. Adjusts stroke emphasis without changing the
        /// glyph's width, which weight does. Useful for holding a light icon
        /// together on a dark background; leave at 0 otherwise.
        static let LeadingIconGrade: Double = 0

        /// The leading icons a template can name: Android's fixed alias
        /// vocabulary (`leadingIconDrawable`, AMSUITextField.kt:268-344),
        /// each mapped to the Material Symbols ligature of the drawable
        /// Android draws for it (`person_24px` → "person"). Matched exactly,
        /// as Kotlin's `when` does; any other name has no icon. Many aliases
        /// aren't ligatures of the font at all ("truck", "clock", every
        /// hyphenated one), and some ligate to a different glyph ("phone" is
        /// not `phone_enabled`), so the server's string is never drawn as it
        /// comes.
        static let LeadingIconLigatures: [String: String] = [
            // Existing
            "user": "person",
            "truck": "local_shipping",
            "forklift": "forklift",
            "clock": "schedule",
            "receipt": "receipt",
            "shelves": "shelves",
            "assignment": "assignment",
            "ac-unit": "ac_unit",
            "height": "height",
            "thermostat": "device_thermostat",
            "location": "location_on",
            "map": "map",
            "package": "package",
            "pallet": "pallet",
            "pindrop": "pin_drop",
            "scale": "scale",
            "speed": "speed",
            "straighten": "straighten",
            "thermometer": "thermometer",
            "weight": "weight",
            "settings": "settings",
            // Documents & Info
            "description": "description",
            "inventory": "inventory_2",
            "qr-code": "qr_code",
            "attach": "attach_file",
            "notes": "notes",
            // Transport & Logistics
            "flight": "flight",
            "boat": "directions_boat",
            "train": "train",
            "warehouse": "warehouse",
            "conveyor": "conveyor_belt",
            // People & Contacts
            "group": "group",
            "phone": "phone_enabled",
            "email": "alternate_email",
            "badge": "badge",
            "company": "corporate_fare",
            // Measurements & Status
            "calendar": "calendar_today",
            "calendar-month": "calendar_month",
            "timer": "timer",
            "currency": "currency_exchange",
            "money": "attach_money",
            "payments": "payments",
            "credit-card": "credit_card",
            "tag": "sell",
            "priority": "priority_high",
            "verified": "verified",
            "calculate": "calculate",
            // Hazards & Conditions
            "warning": "warning",
            "fire": "local_fire_department",
            "water": "water_drop",
            "lock": "lock",
            "thermometer-gain": "thermometer_gain",
            "thermometer-loss": "thermometer_loss",
            // Location & Navigation
            "globe": "globe",
            "globe-pin": "globe_location_pin",
            "home-pin": "home_pin",
            "my-location": "my_location",
            // Orders & Shipping
            "orders": "orders",
            "box": "box",
            "fingerprint": "fingerprint",
        ]

        /// Space above and below read-only text that has a template style:
        /// Android's styled container pads 8dp (AMSUITextField.kt:157-158).
        static var StyledTextVerticalPadding: CGFloat {
            if #available(iOS 26.0, *) {
                return 8
            } else {
                return 8
            }
        }

        /// Gap between the fields of a horizontal field set, which share
        /// one row, and between their labels above it.
        static var FieldSetColumnSpacing: CGFloat {
            if #available(iOS 26.0, *) {
                return 8
            } else {
                return 10
            }
        }

        /// Padding inside an outlined text field's border when it sits in a
        /// horizontal field set's row and can't outline the whole row.
        static var FieldSetOutlinePadding: CGFloat {
            if #available(iOS 26.0, *) {
                return 6
            } else {
                return 8
            }
        }
    }
}

