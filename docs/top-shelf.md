# Top Shelf providers

tvos-suite uses a versioned JSON model based on the [TVServices content types](https://developer.apple.com/documentation/tvservices). This is the launcher's own wire format. An adapter owns the items, their order, section titles and activation parameters. Artwork enrichment may fill missing fields on an existing item.

## Content

A published snapshot is `{"version":1,"apps":{"application.id": feed}}`. A custom HTTPS endpoint returns just its application's feed.

```json
{
  "kind": "sectioned",
  "mediaType": "music",
  "sections": [{
    "id": "recent-albums",
    "title": "Recently played",
    "items": [{
      "id": "album-42",
      "name": "Example album",
      "shape": "square",
      "card": "https://example.org/album-42.jpg",
      "displayAction": {"contentTarget": "spotify:album:example"}
    }]
  }]
}
```

| Feed kind | Fields and behavior |
| --- | --- |
| `sectioned` | Ordered `sections` with a title and items. A single horizontal strip changes its heading at group boundaries. Each item can be `hdtv` (16:9), `poster` (2:3) or `square`. Optional `playbackProgress` is a fraction from 0 to 1. |
| `carousel` | Ordered `items` with optional `backdrop`, `logo` and `style` of `details` or `actions`. Details can include `overview`, `year`, `genre`, `runtime` in minutes, `episodeMinutes`, and `formats`. Up to ten items are presented. |
| `inset` | Ordered `items` with wide banner artwork in `card`. The banner rotates on the Dock and pauses in focused navigation. |

Each item provides a stable string `id`, a display `name`, and `card` or `backdrop`. Remote feeds should use HTTPS artwork URLs. Use separate `displayAction` and `playAction` objects for distinct destinations. Each object contains only the owning application's webOS launch parameters. tvos-suite supplies the application ID itself. A card that opens details should provide only `displayAction`; the carousel then offers both Play and More Info using that destination. An explicit play action always takes priority. Technical format badges and progress should only be supplied if known. A static app banner or layered brand background continues to work without a dynamic feed. Preview and trailer video playback are outside this version.

### How many items to provide

| Presentation | Authoring guidance | Observed on the tvOS 27.2 simulator Home Screen |
| --- | --- | --- |
| Full-screen carousel | Apple suggests 5–10 works. tvos-suite presents up to ten items and keeps the full source feed. | Navigated from item 1 to 24. The page control showed eight dots at a time, with smaller dots toward the hidden pages. Manual navigation stopped at the last item. |
| Inset banners | Apple recommends at least three banners and advises against more than eight. tvos-suite displays up to four in provider order. | Navigated through 24 banners, then forward to the first and second banners again. |
| Sectioned row | Provide enough cards to fill the width and at least one section label. Apple publishes no numeric group or per-group ceiling in the cited API or design guidance. | Reached card 24 of group 1, crossed into group 2 and reached the end of group 12. Adjacent group headings can appear together. Square albums use this same layout. |

The observed counts are lower bounds on what Home can present. See Apple's [Top Shelf design guidance](https://developer.apple.com/design/human-interface-guidelines/top-shelf), [carousel presentation at WWDC](https://developer.apple.com/videos/play/wwdc2019/211/) and [sectioned content API](https://developer.apple.com/documentation/tvservices/tvtopshelfsectionedcontent).

## Sources

The inventory watcher runs `app/shelf/providers.py` approximately every five minutes. It coordinates the providers, handles HTTPS JSON requests, and publishes the cache atomically in `/var/lib/tvos-suite/shelf-content.json`. The snapshot contains personalized titles and may contain signed launch parameters. Keep it private.

- `provider_webos.py` reads native content cards and normalizes app launch actions.
- `provider_spotify.py` handles authorization refresh and library sections.
- `provider_kodi.py` reads the active media library. The foreground watcher invokes it separately with `--play` for a pending playback request.

When a refresh fails, the same source can reuse its last successful result for the configured retention period (seven days by default). Changing the source identity invalidates the previous result.

Native film and TV recommendations supply the order, identity hints and launch action. The displayed title, overview, artwork and metadata come from TMDB after a verified match. The matcher checks movie versus series, release or season year, localized titles, translations and aliases. Ambiguous titles and titles without a backdrop are skipped. A sectioned shelf presents up to eight distinct matches per group and up to four nonempty groups. Inset shelves show up to four banners. The carousel shows up to ten items. The caps never require padding. Music and YouTube clips retain provider artwork.

The Kodi adapter reads the active profile's SQLite video, texture and PlexKodiConnect mapping databases in read-only mode. **Continue Watching** mixes movies and episodes by last played time (date added when missing). **Recently Added** uses the date the movie or episode was added. Each group shows at most eight 2:3 portrait posters and keeps one card per series, targeting the episode that earned its position. The shelf excludes music, music videos and Plex personal-media items. Native Kodi items without Plex mappings need a recognized IMDb, TMDB or TVDB ID to distinguish scraped works from personal videos. Posters use the local Kodi cache first. Remote art URLs and credentials stay on the TV.

Selecting a Kodi card launches Kodi and sends a single local JSON-RPC `Player.Open` for its movie or episode ID after Kodi is in the foreground and accepting requests. Continue Watching resumes the bookmark. Recently Added starts at the beginning. This needs the inventory helper running and Kodi's local TCP JSON-RPC server available (default loopback port 9090). Preview only simulates the click.

To select custom providers, create `/var/lib/tvos-suite/shelf-providers.json` on the TV:

```json
{
  "spotify-beehive": {"type": "spotify-recent-albums"},
  "example.native.films": {"type": "webos-film", "layout": "sectioned"},
  "example.video.app": {"type": "json", "url": "https://your-service.example/shelf"}
}
```

### Spotify

The launcher’s Spotify shelf uses three account collections. Each section shows up to eight square covers in Spotify’s response order. Missing artwork, duplicate URIs within a group and empty groups are skipped.

| Section | Spotify data | Read permission |
| --- | --- | --- |
| Recently Played | The last 50 played tracks, grouped by album at its most recent appearance. This endpoint excludes podcast episodes. | `user-read-recently-played` |
| Saved Albums | Albums saved to the listener’s library. | `user-library-read` |
| Playlists | Playlists owned or followed by the listener, including accessible private playlists. | `playlist-read-private` |

These sections belong to tvos-suite. In an October 2025 photo of the redesigned Spotify app selected on the Apple TV Home Screen, the shelf shows the Spotify wordmark alone. Inside the app, the heading reads **Recently played** and covers several types of listening activity. tvos-suite borrows that heading for albums derived from track history. [Home Screen photo](https://ca.v-cdn.net/6038735/uploads/images/201203i5BF7F0215E18EBC0/IMG_6928.jpeg) · [Tester’s account](https://community.spotify.com/forum/en/discussion/comment/7182707#Comment_7182707) · [In-app Home screenshot](https://cdn.macstories.net/002/screenshot-2019-10-07-08-49-381570531545104.png) · [Spotify’s Chinese terminology](https://support.spotify.com/hk-zh/article/recent-activity/)

Spotify API references: [Track history](https://developer.spotify.com/documentation/web-api/reference/get-recently-played) · [Saved albums](https://developer.spotify.com/documentation/web-api/reference/get-users-saved-albums) · [Playlists](https://developer.spotify.com/documentation/web-api/reference/get-a-list-of-current-users-playlists)

With an existing private desktop snapshot, run either command from the repository root:

```sh
python tools/preview/preview_spotify.py --ha-ssh YOUR_HA_SSH_HOST
python tools/preview/preview_spotify.py --client-id YOUR_SPOTIFY_CLIENT_ID
```

The SSH option is a local testing convenience for a Home Assistant host with Python 3 and one enabled Spotify integration. It reads that integration’s current access token on the host and returns only shelf data. Home Assistant retains its refresh token and handles renewal. With multiple accounts configured in Home Assistant, use the browser option to choose an account.

For browser sign-in, add `http://127.0.0.1:8765/spotify/callback` to the existing app’s redirect URIs in Spotify Developer Dashboard. Keep Home Assistant’s callback. Sign into the intended account and grant the three read permissions. For a family member, use their own browser session and existing dashboard allowlist entry. The preview uses PKCE and keeps authorization in memory for one fetch. A client secret is unnecessary. [Spotify PKCE](https://developer.spotify.com/documentation/web-api/tutorials/code-pkce-flow) · [Redirect URIs](https://developer.spotify.com/documentation/web-api/concepts/redirect_uri)

Each run fetches a fresh shelf and opens the preview focused on Spotify. Private preview documents live in `.preview/spotify/`, with covers in the existing artwork cache. The original device snapshot remains available. Preview clicks are simulated. The provider retains each album or playlist URI as a display target; opening these URIs inside the LG Spotify client still needs device verification.

For a separately provisioned device, `spotify-library` selects all three sections and the existing `spotify-recent-albums` selects only history. Both read an externally managed, owner-readable access token from `/var/lib/tvos-suite/spotify-access.token`.

For desktop development with an existing private preview snapshot:

```sh
python tools/preview/preview_shelf_cache.py
uv run --script tools/preview/preview.py
```

The cache command reads native recommendations and the Kodi library on the TV, retains configured custom feeds, and uses the same TMDB matcher as the launcher to build the offline preview. It replaces deep links with local preview actions and downloads the card images, backdrops and logos present in the feed. The previous snapshot stays available if a required image fails to download. An unavailable higher-resolution card can use the provider thumbnail. To select another document for a preview run:

```sh
uv run --script tools/preview/preview.py --shelf-feed path/to/shelf-content.json
```

A device snapshot takes precedence over hand-picked reference posters for the apps it contains, including apps whose feed is empty. An explicit document overrides the device snapshot. Reference shelves in `.preview/custom/shelves/index.json` use the same feed format. Private content and artwork live under `.preview/`.
