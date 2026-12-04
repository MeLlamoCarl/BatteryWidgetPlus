<p align="center"><img src="docs/images/icon.png" width="128" alt="BatteryWidget+"></p>

# BatteryWidget+

A jailbreak tweak for iPhone and iPad that adds more of your Apple devices to the native iOS
**Batteries widget**: your Mac through AirBattery, AirPods, Beats and Bluetooth accessories, and,
on an iPad, your iPhone and its Apple Watch over Wi‑Fi. They show up with their own icons, right
next to the devices iOS already lists.

<p align="center">
  <img src="docs/images/widget-small.png" height="200" alt="Small Batteries widget with iPad, Apple Watch, Mac and iPhone">
  <img src="docs/images/widget-medium.png" height="200" alt="Medium Batteries widget">
  <img src="docs/images/widget-large.png" height="200" alt="Large Batteries widget">
</p>
<p align="center"><img src="docs/images/settings.png" width="700" alt="BatteryWidget+ settings: sources, Mac (AirBattery), pair an iPhone and paired devices"></p>

- **Mac**: shows your Mac's battery if it runs [AirBattery](https://github.com/lihaoyun6/AirBattery)
  for macOS with Nearcast turned on.
- **AirPods and Beats**: read from their Bluetooth advertisements, with separate left, right and
  case levels. Only the ones paired with your device are shown, not your neighbors'. AirPods
  already connected to the device are left to iOS, so they never show up twice.
- **Bluetooth accessories** that expose the standard battery service.
- **iPhone and Apple Watch over Wi‑Fi** (mainly for iPad): pair an iPhone once with a cable from
  Settings, and from then on its battery and its Apple Watch's are read over the local network,
  including whether they're charging.
- **Native look**: devices appear in the stock widget with the right icon (iPhone, iPad, Apple Watch,
  Mac) and charging state.
- **Settings panel** to turn each source on or off, pair or unpair iPhones and set the AirBattery
  Group ID.

## On iPhone and on iPad

| Source | iPhone | iPad |
|---|---|---|
| Mac (AirBattery) | ✓ | ✓ |
| AirPods, Beats and Bluetooth accessories | ✓ | ✓ |
| iPhone and its Apple Watch over Wi‑Fi | Not needed | ✓ |

An iPhone already shows its own Apple Watch in the Batteries widget, so on an iPhone you can turn
off **iPhone & Apple Watch (Wi‑Fi)** in the settings. On an iPad, that source is the only way to
see your iPhone and your Apple Watch, which pairs only with the iPhone.

## Requirements

- iPhone or iPad with iOS 15 or later and a rootless jailbreak (tested on an iPad with iOS 18.6
  and Dopamine).
- Installed automatically as dependencies: `libimobiledevice6`, `usbmuxd2`, `preferenceloader`.

## Setup

### iPhone and Apple Watch (on iPad)

1. Connect the iPhone to the iPad with a cable.
2. Open **Settings → BatteryWidget+** and tap **Pair iPhone by Cable**.
3. On the iPhone, tap **Trust** and enter its passcode. Pairing can take a couple of minutes.
4. Unplug the cable. The iPhone and its Apple Watch show up in the widget within a few minutes,
   as long as both devices are on the same Wi‑Fi network.

The Apple Watch is read through the iPhone, so it only shows up while it's connected to it.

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
make package FINALPACKAGE=1
```

`vendor/` holds the libimobiledevice and libplist headers and libraries (LGPL‑2.1) that
`abidevice` links against; the device gets them from the `libimobiledevice6` package.

## Credits

- Battery reading logic ported from [AirBattery](https://github.com/lihaoyun6/AirBattery) by
  lihaoyun6 (AGPL‑3.0).
- [libimobiledevice](https://libimobiledevice.org) and the
  [comptest](https://gist.github.com/nikias/ebc6e975dc908f3741af0f789c5b1088) example by Nikias Bassen.

## License

[AGPL‑3.0](LICENSE). © MeLlamoCarl.
