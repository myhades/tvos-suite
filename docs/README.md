# tvOS Suite User Guide

[Before you install](#before-you-install) · [Installation](#install-tvos-suite) · [First-time setup](#set-up-tvos-suite) · [Using tvOS Suite](#using-tvos-suite) · [Updates and backups](#updates-and-backups) · [Help and removal](#help-and-removal)

## Before you install

tvOS Suite is designed for rooted LG TVs running webOS TV 25 or later. It’s been tested on an LG C5 running webOS TV 26 (SDK 11.2.0). Features may vary by model and software version.

### What you need

- **Homebrew Channel** with the webOSbrew startup hooks. The installation was tested with version 0.8.0.
- **An internet connection** to download tvOS Suite. Once it’s installed, you can finish setup offline.

If you’re checking another TV for compatibility, its firmware needs to include the system QML runtime, Python 3, and systemd.

### Decide which Home Screen to use

You can try tvOS Suite without changing what happens when you press Home. To use Control Center, the App Switcher, and custom remote shortcuts, choose tvOS Suite as your default Home Screen during setup.

**If you use Home Chooser**, we recommend removing it before you install tvOS Suite. While Home Chooser is installed, Control Center, the App Switcher, and remote shortcuts won’t be available, even if you’ve selected tvOS Suite in Home Chooser.

**If you’re upgrading from a development build** with a different app ID, [save a backup](#save-a-backup) and remove the old build first. The two versions share background services.

## Install tvOS Suite

If you’ve already installed the IPK, open **tvOS Suite** to begin.

### Install from Homebrew Channel

Once the first public release is available, you can install tvOS Suite from the project’s Homebrew Channel repository.

1. Open **Homebrew Channel** on your TV and add the repository below.

   `https://github.com/myhades/tvos-suite/releases/latest/download/repo.json`

2. Select **tvOS Suite** and choose **Install**.
3. Open **tvOS Suite**. The first time you open it, the app sets up its background services. Your Home Screen stays the same until you finish setup.

### If you see “Not Compatible with Home Chooser”

![Home Chooser alert with OK selected and Continue Anyway above it](images/home-chooser.png)

- **OK** closes tvOS Suite. Remove Home Chooser, then open tvOS Suite again to set up all available features.
- **Continue Anyway** keeps Home Chooser in charge. You can finish setup and use the tvOS Suite Home Screen. Setup Assistant skips the Home Screen choice and remote tutorial.

If Home Chooser already opens tvOS Suite, **Continue Anyway** is the only button. You can remove Home Chooser later, then choose **Settings > System > Manage Launcher > Set as Default Home Screen**.

## Set up tvOS Suite

Setup Assistant guides you through the choices below. You’ll only see options your TV supports.

### Language and region

When the prompt appears below the greeting, press the center button on your remote. On a Magic Remote, press the scroll wheel.

Choose your language, then your country or region. The region sets the initial time format. You can change all three later in **Settings > General**.

### Quick Start

![Quick Start with Set Up Manually selected and Restore from Backup below it](images/quick-start.png)

Choose **Set Up Manually** to continue with the steps below. If you have a backup, choose **Restore from Backup** and [select your backup](#restore-a-backup). When the restore finishes, you’ll go straight to the Home Screen.

### Home Screen

Choose **Use tvOS Suite** to open tvOS Suite when you press Home. Press and hold Home to open Control Center, or press it twice to switch apps.

Choose **Not Now** to keep your current Home Screen and remote controls. You can make tvOS Suite your default later in **Settings > System > Manage Launcher > Set as Default Home Screen**.

### Data & Privacy

**Reduce Tracking** limits the viewing data your TV collects and the diagnostic reports it sends. It also helps limit ad tracking. Choose **Not Now** to leave your current settings unchanged.

You can turn off Reduce Tracking in **Settings > General**. Your TV keeps the privacy settings already applied.

### Home Controls

If you use [tvOS Suite Companion](https://github.com/myhades/ha-tvos-suite), choose **Set Up Home Assistant** to add cameras and scenes to Control Center. Otherwise, choose **Not Now**. You can connect later in **Settings > General > Home Assistant Integration**.

### Automatic Updates

Choose **Update Automatically** to download updates when they’re available and install them while your TV is in standby. Choose **Update Manually** to decide when to download and install each update.

### Remote and Welcome

If the remote tutorial appears, choose **Continue** to see how to open Control Center and the App Switcher, or **Skip** to go straight to Welcome.

On the Welcome screen, press the center button to apply your choices and open the Home Screen. If you leave before finishing, Setup Assistant starts over the next time you open tvOS Suite. A completed Home Assistant pairing is kept.

## Using tvOS Suite

[Home Screen and remote](#home-screen-and-remote) · [Home controls](#customize-home-controls) · [Audio](#audio) · [Screen savers](#screen-savers)

### Home Screen and remote

#### Use the Home button

When tvOS Suite manages your Home Screen, you can use these shortcuts from inside an app.

| To | Do this |
| --- | --- |
| Return to the Home Screen | Press Home once. |
| Open Control Center | Press and hold Home. |
| Switch apps | Press Home twice, move left or right, then press the center button. |
| Close an app | Press Home twice, highlight the app, then press Up. |

In Control Center, you can choose where audio plays, set a sleep timer, or control playback in supported apps. Open the Home tab to see the [cameras and scenes you’ve shared](#customize-home-controls).

To change a shortcut, go to **Settings > Remote**. Under **Home Button** or **Settings Button**, turn on **Override Button** and choose an action for each type of press. You can also change the button hints, replace the TV’s volume slider, or turn off the Magic Remote pointer.

#### Arrange apps and inputs

Highlight an app and press and hold the center button.

- Choose **Edit Home Screen**, move the app with the arrow buttons, then press Back to finish.
- Choose **Move to…** to put the app in a folder. To take it out, open the folder, highlight the app, press and hold the center button, then choose **Move to… > Home Screen**.
- Choose **Quit App** to close a running app.

Move an app to the top row to see its featured content above the Home Screen. This area is called the Top Shelf. What you see depends on the app. When the swipe-up hint appears, press Up to browse.

To rename an input, change its icon, or choose when it appears, go to **Settings > Input Sources** and select the input.

#### Find Settings

Throughout this guide, **Settings** means the settings in tvOS Suite. If the Settings app opens your TV’s settings instead, highlight it on the Home Screen, press and hold the center button, then choose **Launcher Settings**. To change what opens next time, go to **Settings > Apps > Settings App**.

To open your TV’s settings or visit its Home Screen once, go to **Settings > General** and choose **Open System Settings** or **Open System Home**. Your default Home Screen stays the same.

### Customize Home controls

To customize the Home tab in Control Center, go to **Settings > General > Integration Settings > Cameras and Scenes**.

- Select a camera to change its name, icon, or room. Its nearby accessories use the same room name. Select an accessory to change its name, type, or icon.
- Select a scene to change its name, icon, or color.

For pairing and choosing what to share with your TV, see [tvOS Suite Companion](https://github.com/myhades/ha-tvos-suite).

### Audio

Go to **Settings > Video and Audio > Audio Output** to choose your TV speakers or a connected sound system.

#### Play audio in another room

1. In **Settings > System > Manage Launcher**, choose **AirPlay Speakers > Download Component**. Skip this step if the component is already installed.
2. Make sure the speaker and TV are on the same network. Press and hold Home and choose **Audio** in Control Center.
3. Select a speaker to play audio there and on your TV. A checkmark appears when the speaker connects. To cancel while it’s connecting, select it again.
4. To listen only on the AirPlay speaker, select the checked TV output to turn it off. Select it again to bring the sound back to the TV.

When two or more outputs are playing, use the volume buttons to adjust them together. To change just one, highlight the volume slider below its name and press Left or Right.

You can also select **AirPlay** in **Settings > Video and Audio > Audio Output**, then choose **Speakers**. AirPlay selections are temporary. Your default audio output stays the same.

If you hear an echo, try listening on one output at a time. Timing can vary between speakers and sound systems.

### Screen savers

Go to **Settings > Screen Saver**. Choose **Current Selection** to pick a screen saver and **Start After** to set how long the TV waits. Choose **Never** to keep the screen saver from starting automatically.

- **Aerials**. Open **Choose Aerials** to select the views you’d like to see. Use **Download Frequency** to choose how often to get new ones.
- **Memories & Slideshows**. Copy JPEG, PNG, or WebP images to the location shown under **Photo Folder**.
- **Snoopy**. Download **Base Scenes** first. You can add **Voiced Theater** and **Additional Scenes** later. Choose **Sound** to adjust the volume or turn it off.
- **Shuffle**. Rotate through the screen savers you have ready to play.

To let the screen saver start while you listen, turn on **Show During Music and Podcasts**. When the TV reports that music is playing, Snoopy plays silently.

#### How Snoopy follows your day

With tvOS Suite Companion, Snoopy follows the daylight and seasons where you live. Home Assistant shares local sunrise and sunset times and which hemisphere you’re in. If you share a weather source, current conditions can also influence which scenes and colors you see.

## Updates and backups

### Updates

Go to **Settings > System > Software Updates**. Use this screen for future updates so the launcher and its background services are updated together.

1. Choose **Update Software**. When an update is available, choose **Download and Install**.
2. You can leave Settings while the update downloads. To see the time remaining or cancel the download, return to **Update Software**.
3. When you’re back on the Home Screen, choose **Update Now** to install the downloaded update or **Update Later** to keep watching. The launcher restarts to finish installing.

If automatic updates are off, you can choose **Update Automatically** at the prompt to install this update and turn on future automatic updates.

**Automatically Update** lets tvOS Suite install updates while the TV is in standby. If the TV goes into deep standby, an update may stay queued. Turning off the screen or starting a screen saver doesn’t put the TV in standby.

Turn on **Beta Updates** to include prerelease versions. Turning it off affects future checks and downloads. An update already in progress continues.

### Back up and restore

#### Save a backup

1. Go to **Settings > System > Manage Launcher > Export Settings**.
2. Enter a password and confirm it. To save an unencrypted backup, leave both fields blank.
3. Copy the `.tvossuite` file from `/media/internal/Backups` on the TV to a safe place.

A backup can contain account credentials and your Home Assistant pairing. Anyone with an unencrypted copy can read it. If you move a pairing to another TV, use it on only one TV at a time.

**What’s included**

Your Home Screen layout, folders, custom icons, preferences, remote shortcuts, input names, and the TV’s Home Assistant pairing.

**What stays on the original TV**

Screen saver settings and media, cached artwork, AirPlay components and calibration, and the TV’s own system settings.

#### Restore a backup

Place the file in `/media/internal/Backups` on the TV. During setup, choose **Restore from Backup** in Quick Start. If you’ve already set up tvOS Suite, go to **Settings > System > Manage Launcher > Import Settings**.

Choose the backup and enter its password. Leave the field blank if you saved it without a password. Restoring replaces your current launcher settings and pairing.

The Home Screen opens when the restore finishes. Apps that aren’t installed are skipped. Other apps on the TV appear after the restored apps.

## Help and removal

### If a shortcut stops working

Check **Settings > Remote** to see which action is assigned to the button. If you can’t change it, [check which app manages your Home Screen](#decide-which-home-screen-to-use).

If your shortcuts or Control Center still don’t respond, choose **Settings > System > Manage Launcher > Repair Services**. This restores the services and system settings tvOS Suite needs and keeps your data.

To restart just tvOS Suite, choose **Settings > System > Restart**. To restart the TV, choose **Settings > General > Restart Device**.

### Free up space

Choose **Settings > System > Manage Launcher > Clear Cache** to remove cached media information, posters, and automatically downloaded aerials. You’ll keep manual downloads and optional components. To remove those, open the screen saver or component where you downloaded them.

### Go back to the system Home Screen

Choose **Settings > System > Reset > Restore System Home**. This restores the system Home Screen and the usual behavior of your remote. Your apps, layout, and tvOS Suite settings are kept.

### Start over or remove tvOS Suite

[Save a backup](#save-a-backup) first if you want to use your settings again.

- To set up tvOS Suite again, choose **Settings > System > Reset > Reset All Settings**. This erases your tvOS Suite data, including pairings, downloads, and optional components. Setup Assistant opens again.
- To remove tvOS Suite, choose **Settings > System > Manage Launcher > Uninstall tvOS Suite**. This restores the system Home Screen and removes the app, its background services, settings, pairings, and downloads.

Your exported backups and personal photos are kept.
