# MetriBar

[![CI](https://github.com/schnabstar/MetriBar/actions/workflows/ci.yml/badge.svg)](https://github.com/schnabstar/MetriBar/actions/workflows/ci.yml)

**Glances 5 in your Mac menu bar, on iPhone and iPad.**

MetriBar is a native macOS menu bar app and includes a dedicated iPhone and iPad app target for servers running [Glances](https://github.com/nicolargo/glances) 5. See the status of your Raspberry Pi, NAS or Docker host at a glance, and open a native dashboard for the details.

No agent to install, no cloud, no account, no telemetry. An optional update check is off until you turn it on.

![MetriBar dashboard showing CPU, memory, swap and load, trends, network, sensors and storage of a demo server](Docs/images/dashboard-overview.png)

> **Status:** MetriBar uses the REST API of Glances 5 (`/api/5`) and is tested against the released Glances 5.0. Glances 4 is not supported. MetriBar itself is still before version 1.0, so details may change.

## Features

- **Menu bar:** one icon for the combined status of all servers; its shape changes on warnings, critical values or when a server is offline. Optionally shows up to three values of a server next to it (CPU, memory, swap, load, highest temperature, fullest disk, network download or upload, containers with problems), with symbols, words or numbers only, optionally with a trend line, and optionally only while something is wrong.
- **Popover:** CPU, memory, the fullest disk, load, uptime, active alerts and containers of the selected server, with a server switcher. When a server cannot be read, MetriBar explains why and offers the fix.
- **Dashboard window** with the sections of every server in the sidebar (⌘1–⌘0):
  - Overview with usage rings, trend, processor cores, network, sensors (temperatures, fans), storage, containers, system information and active alerts
  - History charts (CPU, memory, load, network, disks, containers, GPU) from the history Glances keeps, with a selectable time range
  - File systems, disk I/O, RAID arrays, SMART values and watched folders
  - Network interfaces and port checks
  - Sensors and GPU
  - Processes with search, sorting and an inspector; command lines only on request
  - Containers with CPU and memory limits, network, I/O, uptime and ports, and an inspector
  - Virtual machines
  - Glances alerts and incidents, with the current and the highest level of each incident
- **iPhone and iPad app** (iOS 26): on iPhone, tabs for servers, alerts and settings; a server opens its overview and its sections as native lists, with a page for every process and container. On iPad, a split view with sortable tables, inspectors, several windows and menu bar commands with keyboard shortcuts.
- **Your own thresholds:** rules such as "CPU above 90 % for 5 minutes" or "a disk above 85 %" for one server or all, for CPU, memory, swap, load, disks, temperatures and network throughput, with a hold time and a hysteresis. A rule that fires changes the status icon like a warning from Glances and is reported by notifications. Rules only change what MetriBar shows; nothing changes on your servers.
- **Notifications** (off by default): a macOS or iOS notification when a value reaches warning or critical, a container becomes unhealthy, or a server cannot be reached, with a hold time against short spikes, quiet hours and a switch per server. They are created on your device; nothing is sent anywhere. On iPhone and iPad, the system lets MetriBar look at the servers only now and then while it is not open, so a problem can be reported late, and an unreachable server only while the app is open.
- **Widgets and a control** (iOS 26 and macOS 26): Home Screen widgets for one server or all servers, Lock Screen widgets for a server, and a control for Control Center. On Mac the control is also available in the menu bar. Add them from the widget gallery; On the Mac, MetriBar has to be running to keep them current; on iPhone and iPad, it updates them while it is open and now and then in the background.
- **Multiple servers**, each polled independently. Only the data that is visible is fetched.
- **Secure by default:** passwords in the Keychain, TLS validation with optional pinning of self-signed certificates, warnings for passwords over plain HTTP, strictly read-only access.
- **Helpful diagnostics:** a step-by-step connection test, detection of a missing local network permission, and copyable diagnostic details without secrets.
- English and German.

![Processes of a demo server, sorted by CPU](Docs/images/dashboard-processes.png)

The screenshots show the built-in demo data, not a real server.

## Requirements

- macOS 26 or later, on Apple silicon or Intel (the app is universal)
- iOS 26 or later for the iPhone and iPad app
- A server running **Glances 5.0 or later** as a web server (`glances -s`), installed with `pip install glances` or the Docker image `nicolargo/glances:latest`. See [Setting up Glances 5](Docs/glances-setup.md).

## Installation

1. Download the disk image (`MetriBar-<version>.dmg`) from the [latest release](https://github.com/schnabstar/MetriBar/releases).
2. Open the disk image and drag **MetriBar** to your Applications folder.

The app is signed with a Developer ID and notarized by Apple. Each release also lists a SHA-256 checksum (`MetriBar-<version>.sha256`) if you want to verify the download.

To try MetriBar without a server, choose **Try with Demo Data** after the first launch.

### Updating

MetriBar does not install updates by itself. To update, download the new version from the [releases page](https://github.com/schnabstar/MetriBar/releases) and replace the app in your Applications folder. Your servers and settings are kept; passwords stay in the Keychain.

To be told about new versions, turn on **Check for updates automatically** in Settings › General. MetriBar then asks GitHub once a day whether a newer release exists (GitHub sees your IP address, nothing else is sent) and points it out in the menu bar window. The setting is off by default, and **Check for Updates…** in the app menu checks once on request. You can also watch the repository (*Watch › Custom › Releases*).

You can also [build MetriBar from source](#building-from-source).

## Documentation

- [Setting up Glances 5](Docs/glances-setup.md): Docker and pipx, password, HTTPS, allowed host names, history
- [Security](Docs/security.md): what MetriBar protects and what the server operator should do
- [Troubleshooting](Docs/troubleshooting.md): connection problems and their fixes
- [Decisions](Docs/decisions.md): technical decisions and findings during development

## Building from source

Requirements: Xcode 27 or later, XcodeGen 2.44 or later, and macOS 26 or later.

```sh
git clone https://github.com/schnabstar/MetriBar.git
cd MetriBar
xcodegen generate                  # project.yml is the source of truth
swift test --package-path Packages/MetriBarKit   # core library tests
open MetriBar.xcodeproj
```

The live tests run against a real Glances server when you point them at one, for example `METRIBAR_LIVE_URL=http://127.0.0.1:61208 swift test --package-path Packages/MetriBarKit --filter LiveServerTests` (optionally with `METRIBAR_LIVE_USER` and `METRIBAR_LIVE_PASSWORD`). A nightly workflow runs them against the latest Glances 5 release and against its `develop` branch.

Build the macOS app with the **MetriBar** scheme or the iPhone/iPad app with **MetriBar-iOS**. The iOS scheme also builds and embeds its WidgetKit extension. Both app targets need a valid signing identity and the App Group configured in `Config/Shared.xcconfig` for widgets and shared credentials to work. On iOS the App Group is `group.<bundle id>` (`METRIBAR_IOS_APP_GROUP`); automatic signing registers it with your developer account on the first build.

The project signs with the maintainer's team by default. To build and run it yourself, copy `Config/Local.xcconfig.example` to `Config/Local.xcconfig` (ignored by git) and enter your own team ID and bundle identifier.

The widgets read MetriBar's data from an App Group, which is part of the signing as well. Builds without a provisioning profile can use the widget entitlements without the App Group (see the example file); the widgets then ask you to open MetriBar.

MetriBar stores passwords in the data protection keychain, which requires a provisioning profile. If your account cannot create one (for example a free Apple ID), the example file shows how to switch your local builds to the file-based keychain.

More in [CONTRIBUTING.md](CONTRIBUTING.md).

## Privacy

MetriBar talks to the Glances servers you add and, only if you turn it on, to GitHub for the update check. It collects no data and has no telemetry. See [PRIVACY.md](PRIVACY.md).

## Contributing

Bug reports, ideas, translations and pull requests are welcome. Please read [CONTRIBUTING.md](CONTRIBUTING.md) and the [Code of Conduct](CODE_OF_CONDUCT.md). Report security issues privately as described in [SECURITY.md](SECURITY.md).

## License

MetriBar is licensed under the [Apache License 2.0](LICENSE).

MetriBar is an independent project and is not affiliated with or endorsed by the Glances project. See [NOTICE](NOTICE).
