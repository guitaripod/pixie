# First Night

A first-run level, not a tutorial. The person is handed a studio for a week, makes one real picture, finishes it, sends it, and meets the first commission before they ever see a price. It replaces the three onboarding pages as the thing after consent, and it is the shape of the free week rather than a wrapper around it.

## The rule it is built on

One real generation per person. Everything else in the level happens on that picture, on the device, for nothing. The free runway is served by FLUX.2 klein 4B at $0.0011 a picture, so a level costs about a tenth of a cent a person; a level that also "just showed" an edit or a poster panel would cost nine cents each and undo the reason the free chain exists.

## Beats

1. **The key.** The studio is dark with one lamp. "The studio's yours for a week. One picture a night, on me." One action: *Unlock the studio*. A strip of seven beads sits under the lamp; the first lights.
2. **The words.** Three starter prompts as cards — a fox in snowfall, a lighthouse at dusk, a paper lantern on a windowsill — chosen because klein renders animals, weather and objects well and people and lettering badly. Typing is free and always open. Copy: "Say it however you like."
3. **The make.** The portal opens, breathes, blooms. A real picture arrives through the real runway, charged nothing. Copy: "That's yours. Night one." Bead one fills.
4. **The finish.** A darkroom on the device: three frames, a caption set in the app's own type (the lettering the poster already draws), three graded moods. Instant, free, no model. Copy: "Dress it. This part's on the house." A seam under it: "Want the model to repaint it? That's what credits are." It opens the store and charges nothing.
5. **The nights.** The framed picture drops into the gallery as Night 1 and the strip shows six unlit beads. Copy: "Six more nights, one picture each." This is the real Pixie Week, not a metaphor for it.
6. **The send.** The share sheet with the framed picture. On return the level stamps itself complete. Copy: "Send it somewhere."
7. **The commission.** The client wants a set: the Movie Poster board with every panel sealed over a blur of their own Night 1, one price and one honest alternative — "Finish the set — ten pictures for $2.99", or "or one panel a night, free, all week". The last bead becomes a coin. The same proof sheet the store opens (`TierProofViewController`) can be handed in here with the starter pack already in hand, so the level ends on the picture the money buys rather than on a price tag.

## Real and staged

Real: the picture in beat 3 (klein, through the runway, exactly one allowance unit), the gallery entry, the share, the week strip and its dates (server truth), the sealed poster board and the store behind it.

Staged, and said out loud where it matters: the finish in beat 4 (Core Graphics on device), the poster panels in beat 7 (the existing `PosterRenderer.teaser` blur), and the repaint seam (a store link, nothing generated). A level that faked these silently would be a lie about what the app does; one that paid for them would be a 90-cent onboarding.

## Economics

One person: one klein image, $0.0011, absorbed by the account's free neurons for the first ~96 pictures of any day. A thousand people: $1.10, and the share sheet costs nothing. The same level on nano banana would be $90 to $104 for a thousand people. October's eight pack buyers would have paid for this level for nine years.

## The upgrade moment

Beat 7, after they have a picture they like and have sent it. The pack is ten standard pictures for $2.99, which is the real unit of the product, and the alternative is free and honest, so the offer reads as a shortcut rather than a wall. Nothing before beat 7 asks for money.

## What must be built

- `Features/Onboarding/FirstNight/` — `FirstNightViewController` (one state machine for the seven beats), `NightStripView`, `DarkroomViewController` (frames, caption, moods), `LevelStampView`.
- `Features/Onboarding/OnboardingViewController.swift` hands off to it after consent instead of dropping into the app.
- Reuse `PortalView` / `PortalBloom`, `GalleryCache`, the poster board and `PosterOffer`, `CreditStoreViewController`, `PixieWeek.promise()`.
- `PX_DEMO=firstnight` renders every beat from demo art so the level can be recorded without a server.
- mako: no change. The free chain already serves runway-funded generations, and the level asks for exactly one.

## The edge that breaks it

A returning identity has no free start (`returning_devices`), and the level cannot open with a picture it will not deliver. When the runway is not open, beat 3 is replaced by the commission with the pack, and beat 1 says so plainly. Never show an empty portal.

## The risk

Klein is good at some subjects and bad at others, and the level's promise is made by its starter prompts. If the first card produces something muddy, the rest of the level is read as a cheap app rather than a free week, and the repaint seam has to show the real gap rather than a flattering filter.

## The decision that is not mine to make

The pack sells 21 credits an edit, about $0.30 of sticker, against roughly $0.10 of Gemini. At that ratio the level's upgrade pays for its own pictures but not much else. Either the free chain serves more of the paid path, or an edit costs about 35 credits; the level works either way, but it should not be built on the current number by accident.
