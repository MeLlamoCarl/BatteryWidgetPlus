<p align="center"><img src="docs/images/icon.png" width="128" alt="BatteryWidget+"></p>

# BatteryWidget+

<p align="center">
  <a href="https://mellamocarl.github.io/repo/add/sileo/"><img src="https://img.shields.io/badge/Add_to-Sileo-2F80ED?style=for-the-badge" alt="Add to Sileo"></a>
  <a href="https://mellamocarl.github.io/repo/add/zebra/"><img src="https://img.shields.io/badge/Add_to-Zebra-8E44AD?style=for-the-badge" alt="Add to Zebra"></a>
  <a href="https://mellamocarl.github.io/repo/add/cydia/"><img src="https://img.shields.io/badge/Add_to-Cydia-A0522D?style=for-the-badge" alt="Add to Cydia"></a>
</p>

A jailbreak tweak for iPhone and iPad that adds more of your Apple devices to the native iOS
**Batteries widget**: your Mac through AirBattery, AirPods, Beats and Bluetooth accessories, and,
optionally, your other iPhones and iPads with their Apple Watches over Wi‑Fi. They show up with their own icons, right
next to the devices iOS already lists.

<p align="center">
  <img src="docs/images/widget-small.png" height="200" alt="Small Batteries widget with iPad, Apple Watch, Mac and iPhone">
  <img src="docs/images/widget-medium.png" height="200" alt="Medium Batteries widget">
  <img src="docs/images/widget-large.png" height="200" alt="Large Batteries widget">
</p>
<p align="center"><img src="docs/images/lock-screen.png" width="700" alt="Lock Screen widgets with iPhone, Apple Watch, Mac and iPad"></p>
<p align="center"><img src="docs/images/widget-gallery.png" width="700" alt="Batteries widget gallery showing the Apple Watch"></p>
<p align="center"><img src="docs/images/settings.png" width="700" alt="BatteryWidget+ settings: sources, Mac (AirBattery), pair an iPhone and paired devices"></p>

- **Mac**: shows your Mac's battery if it runs [AirBattery](https://github.com/lihaoyun6/AirBattery)
  for macOS with Nearcast turned on.
- **AirPods and Beats**: read from their Bluetooth advertisements, with separate left, right and
  case levels. Only the ones paired with your device are shown, not your neighbors'. AirPods
  already connected to the device are left to iOS, so they never show up twice.
- **Bluetooth accessories** that expose the standard battery service.
- **Other devices over Wi‑Fi** (optional): pair another iPhone or iPad once with a cable from
  Settings, and from then on its battery and its Apple Watch's are read over the local network,
  including whether they're charging.
- **Native look**: devices appear in the stock widget with the right icon (iPhone, iPad, Apple Watch,
  Mac) and charging state.
- **Settings panel** to turn each source on or off, pair or unpair iPhones and set the AirBattery
  Group ID.

## Other devices over Wi‑Fi

This source is off by default. Turn on **Other Devices over Wi‑Fi** in the settings to show the
pairing options. It's useful to see, for example:

- on an iPad, your iPhone and its Apple Watch (an Apple Watch pairs only with an iPhone);
- on an iPhone, your iPad or another iPhone.

Your device's own Apple Watch is already shown by iOS, so you don't need this source for it.

## Installation

Add my repo to Sileo, Zebra or Cydia on your iPhone or iPad and install **BatteryWidget+**:

```
https://mellamocarl.github.io/repo/
```

You can also download the `.deb` from [Releases](https://github.com/MeLlamoCarl/BatteryWidgetPlus/releases): `iphoneos-arm64` for rootless, `iphoneos-arm` for rootful.

## Requirements

- iPhone or iPad with iOS 17 or later. Support for iOS 15 and 16 will come back in a later version.
- Rootless jailbreak (tested on an iPhone 11 with iOS 17.6.1 and an iPad with iPadOS 18.6, both with Dopamine) or rootful jailbreak (the
  rootful build is not tested on a device yet).
- Installed automatically as dependencies: `libimobiledevice6`, `usbmuxd2`, `preferenceloader`.

## Setup

### Other devices over Wi‑Fi

1. Open **Settings → BatteryWidget+** and turn on **Other Devices over Wi‑Fi**.
2. Connect the other iPhone or iPad with a cable and tap **Pair by Cable**.
3. On that device, tap **Trust** and enter its passcode. Pairing can take a couple of minutes.
4. Unplug the cable. The device and its Apple Watch show up in the widget within a few minutes,
   as long as both devices are on the same Wi‑Fi network.

An Apple Watch is read through its iPhone, so it only shows up while it's connected to it.

### Mac (AirBattery)

1. On the Mac, open AirBattery's settings, create a **Group ID** and turn on **Nearcast**.
2. Copy the Group ID and paste it in **Settings → BatteryWidget+ → Group ID** on your iPhone or iPad.

Only the Mac's own battery is taken from AirBattery; the tweak reads every other device itself.

## How it works

- **SpringBoard** publishes each battery as an IOPS power source, which is where the Batteries
  widget gets its list. It scans Bluetooth every minute and listens to AirBattery's Nearcast
  (Multipeer Connectivity, decrypted with the Group ID).
- **`abidevice`**, a small root service, reads paired iPhones and their watches every 2 minutes
  over Wi‑Fi with libimobiledevice (lockdownd and companion_proxy). It also handles pairing for the
  Settings panel and keeps the pairing working when the iPhone's private Wi‑Fi address changes.
- The **widget renderer** gets the right icon for iPhones, iPads, watches and Macs.

## Building

Requires [Theos](https://theos.dev).

```bash
make package FINALPACKAGE=1            # rootless (iphoneos-arm64)
make package FINALPACKAGE=1 ROOTFUL=1  # rootful (iphoneos-arm)
```

`vendor/` holds the libimobiledevice and libplist headers and libraries (LGPL‑2.1) that
`abidevice` links against; the device gets them from the `libimobiledevice6` package.

## Credits

- Battery reading logic ported from [AirBattery](https://github.com/lihaoyun6/AirBattery) by
  lihaoyun6 (AGPL‑3.0).
- [libimobiledevice](https://libimobiledevice.org) and the
  [comptest](https://gist.github.com/nikias/ebc6e975dc908f3741af0f789c5b1088) example by Nikias Bassen.

## Contact

- X: [@mellamocarl69](https://x.com/mellamocarl69)
- GitHub: [MeLlamoCarl](https://github.com/MeLlamoCarl)

## License

[AGPL‑3.0](LICENSE). © MeLlamoCarl.
