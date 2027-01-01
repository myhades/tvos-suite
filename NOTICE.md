# Third-party notices

The [license index](licenses/index.json) covers tvOS Suite and its distributed components, including the optional AirPlay package. The screen saver palettes draw on [Snoopy Screensaver](licenses/Snoopy-Screensaver-NOTICE.txt).

## Acknowledgements

Thanks to [Homebrew Channel](https://github.com/webosbrew/webos-homebrew-channel), [Home Chooser](https://github.com/webosbrew/home-chooser), [webOS Homebar](https://github.com/rawinek/webos-homebar), [Home Assistant](https://github.com/home-assistant/core), [QML webOS Framework](https://github.com/webosose/qml-webos-framework) and [GStreamer for webOS](https://github.com/lgstreamer/gstreamer-webos-25) for their work on these platforms. [SF Hello](https://github.com/JaceThings/SF-Hello) was a reference for handwriting. Copyright © 2020 Apple Inc. All rights reserved.

## Distributed components

| Component | Where | License |
| --------- | ----- | ------- |
| [ATLauncher 1.0.5](https://github.com/ratelimits/atlauncher/tree/v1.0.5) by ratelimits and contributors | Portions of the launcher and webOS integration | [MIT License](licenses/ATLauncher-MIT.txt) |
| [Unicode CLDR](https://cldr.unicode.org/) localized territory names | `app/locales/regions/` | [Unicode License v3](licenses/Unicode-v3.txt) |

This product uses the TMDB API but is not endorsed or certified by TMDB. Show data and images come from TMDB at run
time with the user's own API key and are not bundled.

The four static Top Shelf backgrounds in `assets/icon-packs/` identify Hulu, Max, Peacock and Xbox. Their names and logos are trademarks of their owners. The TV downloads additional App Store icons at run time.

The optional yard playback path uses FFmpeg 6.1.1 (libavcodec and libavutil) in the standalone `alpha64` decoder under the [GNU LGPL 2.1 or later](licenses/LGPL-2.1.txt). The decoder can be rebuilt and relinked with the [FFmpeg source](https://ffmpeg.org/releases/ffmpeg-6.1.1.tar.xz) using [build-yard.sh](native/snoopy/build-yard.sh) and [alpha.c](native/snoopy/alpha.c).

Qt and QtQuick are provided by the TV's firmware and are not distributed with tvos-suite.

## Project assets

| Asset | Repository and package |
| ----- | ---------------------- |
| Home Screen Settings tile | The supplied 1280 × 768 gear is bundled in `assets/ui/settings.png`. |
| Control Center artwork | The 4× control symbols use the bundled SF glyph outlines and shapes matched to the tvOS 27.2 simulator. The signed-out account artwork comes from the simulator. The TV speakers symbol follows [Apple’s audio controls guide](https://support.apple.com/en-ca/guide/tv/atvb50fb1c50/27/tvos/27). |
| Home and camera controls | The Home, accessories, camera grid and picture-in-picture marks follow [Apple’s tvOS 27 guide](https://support.apple.com/en-nz/guide/tv/atvb90537bb0/27/tvos/27). The camera identity symbol follows the stand-mounted camera in the [tvOS 27.2 hardware recording](https://youtu.be/GdrhL2fHya0?t=406). The scene and volume glyphs come from SF Symbols. |
| Navigation sounds | The five supplied focus and navigation recordings are bundled in `assets/sounds/`. |
| Siri Remote (3rd generation) button prompts | `assets/ui/remote/siri-3/` contains vector keycaps traced from the printed symbols in Apple’s [button overview](https://support.apple.com/guide/tv/button-overview-atvb39128c4f/tvos) and [remote support article](https://support.apple.com/en-gb/102569). The five clickpad prompts indicate the pressed region using the proportions in Apple’s [third-generation dimensional drawing](https://developer.apple.com/download/files/accessories/dimensional-drawings/siri-remote-3rd-generation.pdf). |
| LG AI Magic Remote button prompts | `assets/ui/remote/lg-magic/` uses the OLED77C5PCA’s Remote Control Guide artwork for Home, Back, AI voice, volume, mute, Settings, Home Hub, Guide, More Actions and channel selection. Power comes from its TV User Guide. Accessibility follows the printed TV/question-mark symbol on page 17 of [LG’s Chinese remote guide](https://gscs-b2c.lge.com/open/downloadFile?fileId=mHpCgFWPOSjT5Lh32NybA#page=17). Keycap outlines are drawn for the launcher. [MR25GA button map](https://www.lg.com/uk/care-accessories/tvs/remote-control/ebx30147101/) |
| Typefaces | `assets/fonts/` contains SF Pro Display and the Shelf UI SC/TC/JP families. Shelf UI SC/TC uses PingFang UI Text outlines from the tvOS 27.2 simulator in four weights and retains additional symbols from the previous PingFang collection. The file sharing sign-in page uses small WOFF2 subsets of SF Pro Display Medium and Shelf UI SC, TC and JP Medium. Shelf UI JP uses Hiragino Kaku Gothic Interface from the same simulator (W4, W5 and W6, with W6 shared by Semibold and Bold). |
| Default profile avatar | `assets/ui/profile-avatar.png` is a user-supplied image. This repository has no recorded redistribution license for this PNG. |
| App placeholder | `assets/ui/app-placeholder.png` is the flattened 2× AppPreloadGrid from TVSystemUI in the tvOS 27.2 simulator. |
| Application artwork | [The icon pack index](assets/icon-packs/index.json) describes the application tiles, layers, brand marks and static backgrounds. Each app's files live under `assets/icon-packs/<app-id>/`. Application logos identify their respective services. |
| Film metadata badges | The eight supplied badge images are in `assets/ui/media-badges/`. |
| Setup background | `app/setup/assets/himalaya.mp4` is a silent 60-second 1080p excerpt from the supplied Apple Himalayan Peaks aerial (ann0120). |
| Preview data | Device snapshots, downloaded artwork, and comparison posters stay in `.preview/`. |
