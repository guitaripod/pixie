# PixiePocket App Privacy label

Answers for App Store Connect, App Privacy section. Apple does not expose this section through the API; `store/app-privacy.json` holds the same rows and is applied with `asc web privacy plan`, `apply` and `publish` (ops/runbooks/submissions-and-review.md). It matches `iOS/Pixie/Pixie/Resources/PrivacyInfo.xcprivacy` (the widget extension collects nothing and ships no manifest) and the policy at https://midgarcorp.cc/legal/pixiepocket/privacy (source: `web/midgarcorp/src/content/legal/pixiepocket/privacy.html`, last updated 23 October 2026). The Privacy Policy URL on the app info (`store/metadata/ios/app-info/*.json`) moves from `https://mako.midgarcorp.cc/privacy/pixiepocket` to that address with this release; `midgar listing` pushes it and, under the `metadata_edit` policy, only with the founder at a terminal. The old address redirects with a 301, so the live record keeps working until then.

This replaces whatever label the app carried before, which predates the Midgar ID and, if it said that images stay on the device, understated what mako keeps.

## Top-level answers

- Do you or your third-party partners collect data from this app: Yes.
- Data used to track you: none. No data type is used for tracking. The app asks for no tracking permission and `NSPrivacyTracking` is false with no tracking domains.
- Privacy policy URL: https://midgarcorp.cc/legal/pixiepocket/privacy

## Data types collected

| Data type (Apple) | Linked to the user | Used to track | Purpose | What it is in PixiePocket |
| --- | --- | --- | --- | --- |
| Contact Info, Name | Yes | No | App Functionality | Only when the person signs in with Apple, Google or GitHub: the name the provider shares, stored on the mako account. |
| Contact Info, Email Address | Yes | No | App Functionality | Only when the person signs in with Apple, Google or GitHub: the address the provider shares (Apple may share a private relay address), stored on the mako account. |
| Identifiers, User ID | Yes | No | App Functionality | The anonymous mako account id and API key that hold the credit balance and gallery, and the random Midgar ID. |
| Identifiers, Device ID | Yes | No | App Functionality | The app reads no advertising identifier and no vendor identifier and sends no attribution token (AICredits' ad attribution is never started). MidgarKit's App Attest key id, per app and per device, stored with the Midgar ID when the ID is created or joined. App Store and TestFlight builds use App Attest's production environment whether or not the app has the App Attest entitlement (Apple, App Attest Environment entitlement), so released builds create it. |
| Purchases, Purchase History | Yes | No | App Functionality | The App Store transactions of credit packs. mako verifies each one from the signed App Store transaction and records it against the account and the Midgar ID, so the purchase history stays linked. |
| Photos or Videos | Yes | No | App Functionality | The photos a person attaches for editing, sent to mako and on to Google Gemini or OpenAI (mako keeps no copy), and every image the app generates or edits, which mako stores in the person's private gallery until they delete it or the account. Since 1.9.0 also, once the person has agreed to photo ideas (the Suggest 3 Edits chip or the Photo Ideas switch in Settings), a copy of the picked photo downsized to 512 pixels, sent to mako and on to Anthropic for three edit ideas; mako keeps no copy and no record of the photo. New with the bug board: also the pictures a person attaches to a report, up to four at a time, without their metadata, linked to the Midgar ID and deleted after 180 days at the latest. |
| User Content, Other User Content | Yes | No | App Functionality | The text of every prompt, which mako keeps in its usage record of the request. |
| Usage Data, Product Interaction | No | No | Analytics | The anonymous More Apps events (opened, shown, tapped) sent by MidgarKit with no identifier. Through the same anonymous client the app also counts which of its features are used in a week, whether the install is free, on a trial, paying or lapsed, how soon after installing its main use was first reached and which version of a screen under test was shown, and, held back for six to forty-eight hours and counted one fact at a time, what led up to a purchase or to a renewal being turned off. Each is a word from a fixed list; none carries an identifier. |
| Diagnostics, Crash Data | No | No | App Functionality | When the app crashes or freezes, MidgarKit sends one crash card to `api.midgarcorp.cc/v1/signals/diagnostics`: the kind of fault, the code addresses on the stack, the app build, the OS version and the device model, at most five a day. It holds no memory, no message text, no file path, no Midgar ID and no device identifier, and the request carries no `Authorization` header. A TestFlight or development build sends none, and turning Usage Counts off in the app's settings stops it. |
| Diagnostics, Performance Data | No | No | App Functionality | Daily numbers from MetricKit, sent as anonymous counts through the same signals client: how long the app takes to start, how long it stopped responding, the memory it used and how often the system ended it. Usage Counts turns them off too. |
| User Content, Customer Support | Yes | No | App Functionality | New with the bug board (MidgarKit 4.28.0, decision D70): what a person writes in Report a Bug, the answers they get, and whether they pressed Me Too on a known problem, sent to `api.midgarcorp.cc/v1/board` with the Midgar ID and only when the person sends it. Kept until the person deletes it, or a year after the last thing that happened in it. A copy goes to a private GitHub repository under an id of its own, without the Midgar ID, and to Anthropic's Claude only after the person said yes to that on the board. Publish it before the first version that has the board goes on sale. |
| Diagnostics, Other Diagnostic Data | Yes | No | App Functionality | New with the bug board: the facts that go along with a report, shown to the person before they send it: the app's version and build, how it was installed, the system version, the device model, the language, the text size, the accessibility features in use, the kind of connection, Low Power Mode, what was bought in the app, how the person came to the page and, when they came from a crash's message, that crash's fingerprint. |

Everything else is "Data Not Collected".

## Data types answered "not collected", and why

- Contacts, Browsing History, Search History, Sensitive Info, Financial Info, Health & Fitness, Location: none. The photo picker hands over only the photos a person chooses; the recent-photos strip is read on the device and only a photo the person taps leaves it.
- Other Diagnostic Data beyond what goes along with a report (row above): none. Only that, the crash cards and the daily performance numbers in the table leave the device; MetricKit's full reports never do. The session log (`Library/Logs/pixie.log`) stays on the device.
- Other Data: none.

## Check before the label is entered

- The tenant's `apps.store_prompts` and `apps.store_images` are 1 by default (migration `020_tenant_privacy_flags.sql` switches them off only for `dreameater`), so mako keeps prompt text and stores generated images for `pixie`. This pass did not read the production `pixie` row; the policy and this label assume the defaults. If a flag was changed in production, the matching row above can stay (the data still leaves the device).
- mako stamps every stored image with an `expires_at` seven days out, but the worker has no job that deletes expired rows or R2 objects. The policy therefore says images stay "until you delete them or your account", which is what the code does. If expiry is enforced some other way (an R2 lifecycle rule), the policy can be made shorter.
- Account deletion in the app erases the mako account, its images, usage records and credit rows, but not the shared Midgar ID, which the other Midgar apps use; the policy says so and gives the support address.

## Third-party SDK notes

- Google Sign-In: used only when the person chooses Google; Google's SDK ships its own manifest. The server auth code and ID token go to mako, which stores the name and email address.
- MidgarKit: `MidgarPortal` ships a manifest that declares Product Interaction for Analytics, not linked, matching the row above.
- Google (Gemini) and OpenAI are reached only through mako, which is the service that sends them the prompt or photo.
- Anthropic (Claude Haiku) is reached only through mako, for photo ideas and only after the person agreed to them (`PhotoIdeasConsent`): mako's `photo.ideas.v1` alias sends the downsized copy of the picked photo and the name of the app's language, nothing else. No new data type: the photo is already in the Photos or Videos row. The policy must name Anthropic before 1.9.0 is released (branch `wt/policy-d39`).
- Cloudflare: hosts the gateway, the services behind it and the R2 storage of generated images, and may keep standard request logs (IP address) for a limited time; IP address is not a data type in the label.

## Required-reason APIs (in the manifest, not in the label)

- UserDefaults `CA92.1` (own settings, drafts and review state).
- File timestamp `C617.1` (the Live Activity thumbnails in the app group container are swept by modification date).
