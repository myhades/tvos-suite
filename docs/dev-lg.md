# LG development checkout

Development takes place on `main`. The [asset inventory](../NOTICE.md#project-assets) lists the artwork, fonts and audio. See [Top Shelf providers](top-shelf.md) for feed types and limits.

## Preview on Windows

Open `tools/preview/preview.cmd` from the repository root. It runs the working tree's QML using the project's assets and a snapshot of the TV's layout, settings, app inventory and cached recommendations. The fullscreen preview fits a 16:9 picture up to 2560 × 1440 physical pixels. Use the arrow keys to move, Enter to select, hold Enter for the app menu and Esc to go back. F5 reloads your edits and returns to the focused app. F11 switches between fullscreen and a window. F2, holding Home with the default mapping, or clicking the clock opens Control Center. The middle mouse button simulates Home, and F1 simulates the remote’s Settings button. Use Left and Right on the tab strip, Down to enter a module, and Esc to go back. Pass `--control-center` to the preview to start with it open. The control center, notifications and volume track share the right-hand sampling field. Home applies the graphics sampling grid directly to its clean artwork. Over a simulated app the sparse decoder reconstructs the background from the composited graphics plane. F4 on Home exercises the latter path over moving artwork. Add `--sampled-overlay` to use it for each opening on Home as well. F7/F8 and volume steps can start the sampler independently of Control Center. The preview starts at 168 × 270 and 36 Hz. F12 cycles through 168 × 270, 112 × 180 and 56 × 90 in the open panel. Ctrl+F3 toggles 30 and 36 Hz. F3 selects 20 Hz and Shift+F3 selects 24 Hz. The `--sample-width` and `--sample-hz` arguments also accept these values. The 30 and 36 Hz modes replay timing measured from buffer submission to a completed sample on the C5 during Kodi page changes. The timing includes time waiting for the worker. The foreground animates at the window refresh rate.

F6 opens the focused tile in the local preview. Settings uses its live interface and external apps use their startup artwork. Esc returns to the tile. F10 replays the launcher’s black-to-Home animation. F7 shows the screenshot notification. F8 shows the doorbell card using `.preview/doorbell.jpg` or a still specified by `TVOS_SUITE_PREVIEW_DOORBELL`. F9 toggles a sample media session. Shift+F9 simulates a player with only an app name and playback state. Open Control Center to see its Now Playing tab. These shortcuts work in the desktop preview.

Initial setup requires Python 3.12+, uv and the Git setting `tvos-suite.tv` (for example, `git config --local tvos-suite.tv root@YOUR_TV`). To refresh the snapshot:

    python tools/preview/preview_sync.py

Sync reads the TV and downloads the images in its TMDB recommendation cache for offline use. A native or custom Top Shelf can reference network images. Local layout and settings changes persist within each snapshot. Private data under .preview stays outside Git and the IPK. See the [Top Shelf provider format and preview options](top-shelf.md).

## Check the finished change on webOS

### Navigation sounds

The TV and desktop preview both read the five stereo WAV files from `assets/sounds/`.

### Runtime files

The preview and TV use SDL2_mixer on a worker thread, with one stereo output and preloaded samples. Six voices handle focus and four handle navigation. Each accepted movement starts a one-shot on a free voice. A full group skips the new cue and lets audible tails finish. After focus leaves the launcher for 1.2 seconds, the worker releases the output device.

Faster focus changes have a quieter onset, and focus position controls stereo balance. The local gain curve ranges from −5 dB for intervals up to 65 ms to the authored level at 420 ms. Events closer than 45 ms are coalesced by discarding the extra onset. Navigation cues use the authored stereo balance. Apple documents the speed and location behavior in [Focus Interaction in tvOS 11, slide 40](https://devstreaming-cdn.apple.com/videos/wwdc/2017/224sn8vw625k1e86/224/224_focus_interaction_in_tvos_11.pdf#page=40).

The bundled `app/platform/webos/audio/libnavigationaudio.so` targets the LG's 32-bit ARM soft-float Qt 5.12 runtime. To rebuild with a matching target SDK, run its qmake on `native/navigation-audio/navigationaudio.pro` and run make in the project directory. It dynamically links the firmware's SDL2, SDL2_mixer and Qt. Deploying `NavigationSoundBank.qml` also stages the corresponding plugin binary and its qmldir.

Use the LG for hardware performance, remote input and webOS service actions. Review the [deployment lifecycle](deployment.md) before the first installation. For a managed device, inspect the full delta before applying it.

    python tools/device/dev.py plan
    python tools/device/dev.py deploy
    python tools/device/dev.py verify

Activation brings Home to the foreground. Use `deploy --stage` to prepare an update without activating it.

### External Control Center

On an external open gesture the shell starts the app-scoped capture check while the overlay is opening. After validating the foreground app and request token it sends a 168 × 270 colour patch at a target interval of 28 ms through a per-session Unix socket. The graphics capture surface is 1280 × 720. The overlay stays transparent while the controls load and the first live graphics patch seeds the glass. The panel opens with its sampled tint and drives the blur radius from its own presentation progress. If capture is unavailable, the panel opens with its translucent material. Subsequent samples update the glass while the panel is open. The GPU reads the overlay’s premultiplied RGBA values while the worker captures the graphics plane for the same presentation. A ticket pairs the two results. The render thread timestamps each submission on the same monotonic clock as the worker. The worker accounts for queue time before reading the graphics plane and stages the required pixel centres in ordinary RAM for reconstruction. The next presentation can start once both parts of its predecessor have been submitted. The worker completes them in order and allows at most two pending presentations. All three resolutions use the same physical sample positions. The 56 × 90 and 112 × 180 grids average 16 and four taps respectively. The 168 × 270 grid weights four neighbouring taps by area. The blur retains the sampling grid at every pass. It subtracts the premultiplied foreground and weights each observation by the amount of background that was visible. A spatial pyramid fills unreadable cells from this capture. Small phase markers identify the submitted frame. Isolated missed or near-black samples keep the previous patch. Sampling stops when the overlay, foreground app or power state changes. For external overlays the desktop preview composites its local graphics plane with the same probe shader, then runs the same sparse C decoder (built as `tools/preview/probe.wasm`). The preview schedules new requests at the selected rate and uses recorded C5 capture delays and missed phases for delivery. Colours and changes always come from the current preview scene.

The two projects in `native/center-sampler/` build the Qt Quick texture item and the graphics sampler. Build each with the TV SDK’s qmake and make, with Qt 5.12 and libhalgal available. Both libraries ship in `app/platform/webos/center/`. After rebuilding, update the reviewed hashes in `native/artifacts.json`. Deployment checks the sampler libraries and includes the matching shell files.

Standalone passive HUDs keep their noninteractive floating window on LG. The shell selects one sampling owner from foreground window events, prioritizing the interactive control center, and revokes its socket when the foreground card, window role or power state changes. Merely showing a floating launch cover does not trigger capture. A passive HUD connects on demand and receives paired samples after the app-scoped permission check. A protected or unavailable source clears the texture and falls back to the neutral material. Near-black graphics alone cannot identify DRM. Home can sample its own scene before compositing, using the same tap positions, weights, field and target cadence.

### Home cameras and volume

Start the desktop preview with `--home-assistant`, pair it in Home Assistant, and expose a camera or a scene. Open Control Center with F2 and move to Home. Open **System → Home → Integration Settings** in Launcher Settings to manage discovery, the TCP port, and local names and icons. Set the port before pairing. Scenes also support a local colour. Discovery is SSDP over UDP 1900 and advertises the configured TCP port. A still image never receives the Live badge.

#### Manual doorbell event

The shell entry point is `home.ringDoorbell(event)`. In the Windows preview, save the following JSON in `.preview/doorbell-event.json` and press **F8**. F8 reads the file again on each press. Omit `id` while repeatedly testing the same event; a retry with the same last event ID is ignored. With no fixture, F8 uses the preview camera settings.

```json
{
  "name": "Front Door",
  "thumbnail": "file:///D:/Pictures/doorbell.jpg",
  "stream": {
    "transport": "jpeg-websocket",
    "url": "wss://camera.example/live"
  }
}
```

A producer can supply a small JPEG inline as `data:image/jpeg;base64,…`, a local file, or an image URL. An inline JPEG or already-local file avoids a second network request at ring time. An HTTP URL incurs the provider's response time. The shell starts loading the thumbnail as soon as it accepts the event, even while the Home status capsule is leaving. A later event replaces the pending image.

The optional stream describes the transport independently of Home Assistant or the camera brand. Use `{"transport":"native","url":"…"}` for a URL supported by the installed player. A doorbell player must report a presented frame before the notice uses it. The current LG Qt Multimedia backend does not provide that signal. A JPEG WebSocket accepts one complete JPEG per binary message, decodes one image at a time and admits up to 12 frames per second. For a server that needs a subscription, pass its initial text in `stream.subscribe`. For example, a go2rtc MJPEG bridge expects `"{\"type\":\"mjpeg\"}"`. No subscription is sent by default. A WebRTC signaling endpoint needs its own player adapter. [Home Assistant camera streaming](https://developers.home-assistant.io/docs/core/entity/camera/)

The thumbnail stays on screen until a decoded frame is ready. The image and Live badge then fade in together over 160 ms. A still-only event holds for about 2.9 seconds. With a pending stream, the card allows up to 7.5 seconds for the first frame; once it arrives, the normal hold starts again. Closing the card releases its decoder and socket. An already-open feed in the same window can supply the texture. The Home Assistant companion sends the selected camera's event image and a device-scoped playback URL.

Use the bracket keys for regular volume and Ctrl with either bracket for HDMI-CEC. One step shows the wide HUD. A second step within 450 ms narrows it. CEC adds a moving highlight over the last confirmed level. The preview simulates the receiver reply after 230 ms. On webOS the HUD observes the audio service and remote events, leaving volume changes to the TV and receiver.

## Build an installable package

    python tools/device/dev.py build

Requires Python, Git, Node.js and npm on the laptop. The first build downloads the pinned LG CLI. Output is in dist/. Local keys, preview.qml and on-TV settings are excluded. The package uses the installed application's ID and version. Installing a full IPK can replace its QML service registration. For animation edits use the deploy command above.

## Interface language

General → Language & Region → Language follows the TV by default. English, German, Simplified Chinese and Traditional Chinese are available. Top Shelf uses the launcher language and the region selected under General. Its display settings are grouped under Apps. Translate launcher strings in `app/data/Messages.js` and keep application IDs, names and user-entered text as data.

Use `UiText` for labels and `UiTextInput` for editable text. They share the same four bundled weights on the TV and in the preview. Qt uses SF Pro Display for Latin letters and digits and the regional Shelf UI face for Han characters, including dynamic titles and application names. Adding a translation does not require regenerating a font. Run `uv run --with PyQt5==5.15.11 python tests/settings/test_settings_fonts.py` to check coverage and actual glyph selection.

## Screen saver handoff

The shell owns an independent one-shot LG no-operation timer and re-arms it after expiry. At expiry it checks the foreground media state and video windows. An allocated decoder can belong to a paused movie. Confirmed audio-only playback uses the user preference, and playing video or an unresolved session prevents automatic presentation. The launcher can still explicitly preview its saver.

On the C5, `option.screenSaverTimer` reports minutes. A confirmed native saver window or `Screen Saver` power state closes our surface immediately and returns input ownership to LG. This path never launches Home or responds to the system's saver request. Verify handoff on the TV with each saver renderer, especially when the LG video pipeline is in use.

The inventory setup starts `tvos-suite-snoopy.service`. On LG firmware that exposes the V4L2 decoder, Snoopy tries the NV12 capture queue first. The color and alpha channels are matched by media timestamp. Source sizes outside the driver's raw capture range and unavailable hardware channels fall back to FFmpeg 6. PulseAudio, NumPy and Pillow support the shared 24 fps timeline. The player receives composed frames over loopback.

Downloads store the original assets under `/media/internal/.tvos-suite/screensavers`. The service checks free space on that partition before downloading a pack. The C5 driver accepts raw capture for the tested 1440×1080 sprites and 1920×1080 masks. Its 2880×1620 playback path works through the LG display pipeline, while the raw NV12 capture queue rejects that source size.

To rebuild the TV decoder adapter, run `sh native/snoopy/build.sh /path/to/configured-ffmpeg-6.1` with the 32-bit ARM soft-float cross compiler. The build uses the FFmpeg headers. The adapter resolves the codec libraries from the TV at runtime. Desktop playback uses PyAV and the same asset manifests and timeline.
