# Device lifecycle

Use `python tools/device/dev.py COMMAND` from the repository. Device commands use a trusted SSH destination from `git config tvos-suite.tv` or `--tv`. The device needs Python 3, root access, webOSbrew startup hooks and systemd. The developer transport trusts the operator and the local checkout. Hashes detect inconsistent files. They do not authenticate an Internet release.

## First installation

1. Run `build`. This builds and verifies the IPK locally. Install the matching base IPK through Homebrew Channel on a new TV. An existing installation with the same ID and package version can be adopted in place.
2. Run `status` and `plan`. Check the foreground app, change list and transfer size. Schedule an interruption before continuing.
3. Run `install`. This verifies the first frame and leaves the existing Home selected during initial setup. Run `verify` to compare the live files with the installed manifest.

A fresh installation can also start on the TV with `python3 /media/developer/apps/usr/palm/applications/com.myhades.tvossuite/bootstrap/lifecycle.py install-local`. Installation and updates of the core are independent of any AirPlay runtime.

The installer and repair command reconcile the public QML service role before launching the UI. The build generates webOSbrew service hooks from the registry in `tools/device/lifecycle.py`. Recovery and privacy use separate one-shot scripts in `tools/device/hooks/`. Home Core and Shell run only when tvOS Suite is selected as Home. The maintenance scheduler runs independently of that choice. A missing Magic Remote leaves input to webOS.

## First-run interface

Call home.setup.load(callback) and read status when ready is true. The first frame can precede installation completion. Reload after installation before accepting changes. The controller opens no view and stores preview state only in memory.

- save(step, useHome, callback) stores a page identifier and the pending Home choice. Use lowercase letters, digits and hyphens, beginning with a letter, up to 48 characters.
- restore(file, password, resumeStep, callback) reuses the backup importer. A successful import restarts the app with imported set and resumes at the supplied step. Offer only files in status.backups.
- setAutomatic(enabled, callback) changes the existing update preference. Use the existing Home preferences, remote mappings, privacy and companion controls for other choices.
- finish(useHome, callback) commits the choice after checking the Home session. On failure the new selection is undone. Callbacks receive success and an error string. Re-read state after a lost reply.
- The checkpoint is local to the device. Reset clears it. Ordinary updates and backup transfers leave it alone.

## Updates

| Command | Behavior |
| --- | --- |
| `plan` | Compare the local build against the actual device files. |
| `deploy` | Transfer changes and activate immediately. This opens Home. |
| `deploy --stage` | Upload and validate only. Use `activate` later or `cancel` to discard. |
| `deploy --on-standby` | Queue a launcher update for the next eligible power transition. |
| `status` | Inspect the installed, staged and trial states and running services. |
| `verify` | Check the installed files independently of the current checkout. |
| `repair` | Reconcile the runtime and recheck the QML service registration even if the files match. |
| `recover` | Roll back an interrupted activation or unconfirmed trial. |
| `reload` | Restart the launcher and check its first frame. |

Standby activation requires an explicit Active Standby event. The worker rechecks power before closing a resident launcher and again before replacing files. Screen Off and the screensaver do not qualify. If the launcher cannot close or the device powers off completely, the update can remain queued. Use manual activation when convenient. A standby trial keeps its undo data until Home presents a frame and passes health checks. A cold boot with an unfinished transaction attempts recovery.

The app and assets keep stable paths. The build identifier combines the source revision and a runtime fingerprint. Only changed files are staged. During activation the suite stops its services, records a journal and replaces files atomically one at a time. Temporary undo data covers changed files only. A successful commit removes it. Obsolete files are removed only if the previous manifest owned them and their contents still match. The installer does not replace package registration across IPK versions.

## Removal

`disable` restores the previous Home selection and retains the installation. Use `install` to enable it again. `uninstall --confirm` first verifies the replacement Home can open, then stops the suite, removes the IPK and cleans up managed helpers. It permanently deletes suite settings, pairings, credentials, caches, managed media and optional components. Personal photos, exported backups and system privacy preferences are left alone.

If removal was interrupted, repeat the same uninstall command. A pending removal blocks updates. The worker checks audio restoration before discarding the adapter and verifies ownership of any remaining Luna registration files.

## Optional AirPlay output

The core owns local output selection. The sender in `components/airplay` owns discovery, audio transport, capture, volume synchronization and video timing. The two sides exchange requests over a Unix socket. Both package a copy of the small audio bus client so the sender does not load launcher code from the settings directory. LG's built-in AirPlay receiver is independent.

Use `python tools/device/dev.py airplay` followed by one of these operations.

- `status` reports the interpreter and installed adapter build.
- `deploy` checks the existing ARM64 runtime, stages the adapter, then restarts the inventory and audio worker to switch it.
- `verify` compares the installed adapter against this checkout.
- `remove` removes the adapter and retains the interpreter and calibration.

For adapter-only updates, the Python 3.12 ARM64 environment with pyatv and srptools must already be available in `/mnt/lg/appstore/tvos-suite-airplay`. See [audio setup and calibration](airplay-audio.md). Do not switch adapters during playback.

## Portable user data

Use Python with `cryptography` on the workstation. The TV uses its system Python. Choose a unique password when prompted and keep it separately. Confirming an empty password twice allows anyone with the file to open the backup. Leave the password blank again when importing it. The archive contains the paired device identity, including the TLS key, and configured provider credentials. Treat it as private. Only restore archives you trust.

    python tools/device/dev.py export living-room.tvossuite
    python tools/device/dev.py import living-room.tvossuite --confirm

Export reads the launcher's SQLite records and selected files over SSH. Import requires a launcher that has opened once. It replaces the portable records, stops the services and brings Home to the foreground. IDs resolve against the destination inventory. Missing apps and empty folders are skipped. New apps follow imported tiles, subject to normal system app visibility.

Portable data includes preferences, remote mappings, input customization, app arrangement, folders, custom icons, the profile, provider configuration, privacy switch and TV-side Companion pairing and catalog. Only one active TV should use that identity. Home Assistant's own configuration and automations remain on the server. Privacy service boot preferences apply at the next boot. Screensaver data and settings, poster art and caches, camera snapshots, transient tasks and timers, LG system settings and AirPlay binaries and calibration stay on the destination.


## Local maintenance

System → Manage Launcher exports encrypted backups to `/media/internal/Backups`. Import lists local `.tvossuite` files and checks the password before stopping services. Keep a separate copy of the password. Uninstall preserves exported files. Reset All Settings clears layout and launcher preferences, leaving pairing files and downloaded assets in place.

Clear Cache counts disposable files and the size of the corresponding SQLite values. It removes automatic aerials, staged rotation downloads, poster and artwork files, feed indexes and resolved media records. Manual downloads, photos, component files and pairing data stay in place. If a provider or the aerial downloader is busy, try again after it finishes.

## Complete AirPlay package

Prepare a trusted relocatable runtime directory with `python/bin/python3.12` for ARM64, its Python libraries including pyatv 0.18.0 and srptools 1.x, and `libgcc_s.so.1` at the root. Package only runtime files. Keep the SHA-256 printed by the pack command.

    python tools/device/dev.py airplay pack --runtime RUNTIME --file airplay.zip
    python tools/device/dev.py airplay install-package --file airplay.zip --sha256 HASH
    python tools/device/dev.py airplay remove-package

The SSH installer checks the upload and each file, then tests imports on the TV before replacing the component. Full replacement and removal require a managed package directory. The hash checks integrity only. Use a package built from trusted sources.

## Signed stable releases

The base IPK registers the application with webOS. After initial setup, the installed manifest records both the registered base version and the active runtime version shown in Settings. Runtime updates keep the registered ID and base version intact. A change to registration metadata needs a new base package.

Build on Ubuntu 24.04 with Node 20, Python 3, cryptography and uv 0.12.16. Use a clean checkout and a tag matching app/appinfo.json. The build script recreates dist.

    sh tools/release/build.sh
    bash tools/release/airplay.sh
    python3 tools/release/sign.py --key ~/.config/tvos-suite/signing.pem

Keep the Ed25519 private key outside the checkout and store an encrypted backup offline. The tag workflow expects its PEM in the TVOS_SUITE_SIGNING_KEY Actions secret. The signer checks the pinned public key and the IPK build before signing. Publish the IPK, runtime.zip, airplay.zip, icons.zip and release.json together on the matching stable vX.Y.Z release.

Software Updates verifies the catalog against the bundled public key. It uses fixed release URLs and verifies the byte length and SHA-256 before staging. The first IPK must come from a trusted source. AirPlay and icon updates use the same signed catalog. Cancellation stops a download before installation begins.

Automatic updates default to off. When enabled the maintenance scheduler checks after startup and at most once per local night (20:00–06:00), including failed attempts. It stages a newer runtime and waits for standby. Turning the switch off discards only an automatically queued deployment. Manual software updates restart the launcher.

## Screen saver catalogs

The screen saver catalog is independent of the launcher version. Edit `app/screensaver/aerials/catalog.json`
or the Snoopy `source.json`, `pack.json` and `extra.json` together when the upstream archive changes.
Keep the archive size, ZIP member offsets and checksums from the same immutable snapshot.
Run `python3 tools/release/screen_resources.py validate` before committing.

On main, changes to those files trigger a preflight and publish one signed `resources.json` to
the `screensaver-catalog` prerelease. Manual dispatch checks only unless Publish is selected.
The weekly Tuesday check also probes App Store parsing and the public Spotify and TMDB endpoints.
A successful API probe does not establish access to a user's account. No movie files are published.

The inventory service checks independently of software updates, at most once per 24 hours.
A verified newer revision replaces the last catalog atomically. The bundled catalog is the offline default.
New downloads use one index throughout each transfer. Existing Snoopy installations keep their file metadata
and are not redownloaded. Reopen the Aerials chooser to reload a changed catalog.
