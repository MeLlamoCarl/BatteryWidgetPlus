<p align="center"><img src="docs/images/icon.png" width="128" alt="BatteryWidget+"></p>

# BatteryWidget+

A jailbreak tweak that adds more of your Apple devices to the native iOS **Batteries widget**:
your iPhone and Apple Watch over Wi‑Fi, AirPods, Beats and Bluetooth accessories, and your Mac
through AirBattery. They show up with their own icons, right next to the devices iOS already lists.

<p align="center">
  <img src="docs/images/widget-small.png" height="200" alt="Small Batteries widget with iPad, Apple Watch, Mac and iPhone">
  <img src="docs/images/widget-medium.png" height="200" alt="Medium Batteries widget">
  <img src="docs/images/widget-large.png" height="200" alt="Large Batteries widget">
</p>
<p align="center"><img src="docs/images/settings.png" width="700" alt="BatteryWidget+ settings: sources, Mac (AirBattery), pair an iPhone and paired devices"></p>

- **iPhone and Apple Watch over Wi‑Fi**: pair an iPhone once with a cable from Settings, and from
  then on its battery (and its paired Apple Watch's) is read over the local network, including
  whether it's charging.
- **AirPods and Beats**: read from their Bluetooth advertisements, with separate left, right and
  case levels. Only the ones paired with your device are shown, not your neighbors'.
- **Bluetooth accessories** that expose the standard battery service.
- **Mac**: shows your Mac's battery if it runs [AirBattery](https://github.com/lihaoyun6/AirBattery)
  for macOS with Nearcast turned on.
- **Native look**: devices appear in the stock widget with the right icon (iPhone, iPad, Apple Watch,
  Mac) and charging state.
- **Settings panel** to turn each source on or off, pair or unpair iPhones and set the AirBattery
  Group ID.

## Requirements

- iOS 15 or later, rootless jailbreak (tested on iOS 18.6 with Dopamine).
- Installed automatically as dependencies: `libimobiledevice6`, `usbmuxd2`, `preferenceloader`.

## Setup

### iPhone and Apple Watch

1. Connect the iPhone to the iPad with a cable.
2. Open **Settings → BatteryWidget+** and tap **Pair iPhone by Cable**.
3. On the iPhone, tap **Trust** and enter its passcode. Pairing can take a couple of minutes.
4. Unplug the cable. The iPhone and its Apple Watch show up in the widget within a few minutes,
   as long as both devices are on the same Wi‑Fi network.

The Apple Watch is read through the iPhone, so it only shows up while it's connected to it.

### Mac (AirBattery)

1. On the Mac, open AirBattery's settings, create a **Group ID** and turn on **Nearcast**.
2. Copy the Group ID and paste it in **Settings → BatteryWidget+ → Group ID** on the iPad.

Only the Mac's own battery is taken from AirBattery; the iPad reads every other device itself.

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
