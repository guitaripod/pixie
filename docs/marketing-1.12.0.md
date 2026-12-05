# PixiePocket 1.12.0: Movie Poster, store baseline and targets

App Review rejected 1.11.2 under Guideline 4.1(a) on 2026-12-05 because the Heist Poster's store art resembled GTA. 1.12.0 makes the feature a film poster (photographic film stills in fifteen film genres, film-poster lettering with a billing block) and moves the whole listing onto it, because the old listing was not working either: PixiePocket ranked on the first page only for its own name.

## Baseline before 1.12.0

App Store Discovery and Engagement Standard and App Downloads Standard, daily instances in `~/.local/share/midgar/apple/raw/analytics/{engagement,downloads}/6751730339` on arch (each date taken from its newest instance), 2026-11-09 to 2026-12-03, iPhone and iPad only, unique counts.

| | Count | Rate |
|---|---|---|
| Search impressions | 1,895 | |
| Search taps | 32 | 1.7% of search impressions |
| Search page views | 21 | 1.1% of search impressions |
| First downloads from search | 20 | |
| First downloads, all sources | 40 | about 45 per 28 days |

By storefront (search impressions, taps, first downloads): US 521, 9, 7; Russia 159, 1, 1; Thailand 144, 2, 1; Turkey 93, 2, 1; Japan 92, 1, 1; UK 88, 2, 1; Brazil 87, 3, 2; Canada 70, 0, 0. Two purchases in the 28 days to 2026-12-05.

Search ranks on 2026-12-05 (`tools/store/search_probe.py`, first page only, US): absent for "ai photo editor", "ai photo generator", "movie poster maker", "ai movie poster", "poster maker", "ai poster generator", "wanted poster", "wanted poster maker", "ai couple photo generator", "mugshot" and "crime poster"; first only for "pixiepocket". The film poster queries have weak leaders: "movie poster maker" is led by Movie Poster Maker (101 ratings), Movie Poster Creator (21) and Poster Boy (18), "ai movie poster" by Posterize AI Movie Posters (5) and AI Movie Generator & Maker (14). The generic "ai photo editor" and "ai photo generator" are held by Picsart, Grok, ChatGPT and ARTA with hundreds of thousands to millions of ratings.

## What 1.12.0 changes on the store

- Name "PixiePocket: AI Movie Poster" and subtitle "Photo Editor: Star in a Film" (local words in all 24 languages), so the name carries the queries with weak leaders and the subtitle keeps the photo editor long tail.
- Keywords drop every crime and gangster word and carry wanted poster, poster maker, couple, cinema and actor words.
- Description and promotional text lead with Movie Poster; the first screenshot in every language and device class is the localized "Into the Night" poster, the second the poster board, both from the 1.12.0 build.
- iOS 27 product page header and search results images show the poster board between the home screen and a headshot pack.
- In-app event "Star in Your Own Movie" (MAJOR_UPDATE, `pixie://poster`, 10 December to 9 January) replaces the Heist Poster event, which ended on 5 December.

## Targets for the four weeks after release

- Search taps per search impression (iPhone and iPad) from 1.7% to 4% or more.
- First downloads from about 45 to 100 or more per 28 days.
- First page in the US for "movie poster maker" and "ai movie poster", top five for "ai movie poster".
- Purchases from 2 to 10 or more per 28 days, with `poster_unlock` the largest store source in Lifestream.

## How to read it again

- Rerun the probe: `tools/store/search_probe.py 6751730339 "us:movie poster maker" "us:ai movie poster" "us:movie poster" "us:wanted poster maker" "us:ai couple photo generator" "gb:movie poster maker" "br:pôster de filme" "jp:映画ポスター"`.
- Sum the engagement and download instances the same way for the four weeks from the release day.
- `libra app pixiepocket` for purchases, and `midgar change list --app pixiepocket` for the release, listing and screenshot changes the journal records when 1.12.0 goes live.
