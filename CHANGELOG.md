# Changelog

All notable changes to MetriBar are documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/), and the project uses [Semantic Versioning](https://semver.org/). Versions before 1.0 may still change; they require a Glances 5 server.

## [Unreleased]

## [0.14.0] - 2026-12-23

Requires macOS 26 or later and a server running Glances 5.

### Added

- **Storage health:** RAID arrays with missing disks, the SMART values of the drives and the folders Glances watches, in the storage section.
- **Virtual machines and port checks** have their own sections. They appear only if the server has such data; the setup guide says which plugins are off by default.
- **Processor card** in the overview: every core and the time spent waiting for disks.
- **History** for file systems, disk I/O, containers and GPUs, the I/O wait in the CPU chart, and a time range (15 minutes to the entire history).
- **Menu bar window:** the active alerts with their start and the processes Glances saw at the top, and the fullest disk.
- **Container details** in an inspector on the Mac, as on the iPad (⌥⌘I).
- **Several windows on the iPad,** each with its own server and section.
- **Background refresh on iPhone and iPad:** with notifications or a widget, MetriBar looks at the servers now and then while it is not on screen. The system decides when, so a problem can be reported late.

### Changed

- The open alerts of Glances count for the status of a server and for notifications, so a full file system, a degraded RAID array or a full swap changes the menu bar icon.
- Sensors and GPUs follow the levels from `glances.conf` instead of the hardware limits.
- Interfaces, disks and file systems show the alias from `glances.conf`.
- Link speeds are shown in bits per second, for example 10 Gbit/s.
- Narrow tables on the iPad leave out columns instead of cutting off numbers, and the columns of the containers table are in a new order.

### Fixed

- A server with a plugin turned off in Glances, such as `load`, was shown as offline. Only the parts that need the plugin are left out now.
- The network rates of containers were eight times too low.
- The memory of a container included the file cache.
- The network sum in the menu bar and in rules counted the traffic of containers, bridges and tunnels several times.
- A stopped container with a health check was shown as running and unhealthy, and warned for good.
- After a restart of Glances, a new version or changed plugins were only noticed when MetriBar was restarted.

## [0.13.1] - 2026-12-09

Requires macOS 26 or later and a server running Glances 5.

### Fixed

- Clicking a widget, the control or a notification opens the dashboard and keeps it open; it closed again right away.

## [0.13.0] - 2026-12-09

Requires a server running Glances 5 and macOS 26 or later. Tested against the released Glances 5.0.0.

### Changed

- The overview's CPU trend shows the total CPU usage Glances keeps, the same value as the menu bar, instead of user plus system.
- The load history chart shows 1 and 15 minutes: Glances 5.0 keeps no history of the 5-minute load.
- Alerts show the highest level of an incident next to its current one. Glances 5.0 reports the current level of an ongoing incident, so a critical alert that has calmed down to a warning shows both.
- The setup guide uses the Glances 5.0 release (`pip install glances`, Docker tag `latest`) instead of the beta builds.
- The iPhone app follows the iOS 26 design: a server's page shows its overview and a list of its sections, which open as native lists; processes and containers open their own page. Section titles show the server below them.
- The app icon is a layered Liquid Glass icon from Icon Composer, with dark, clear and tinted variants on Mac, iPhone and iPad.
- The Alerts tab on iPhone groups what needs attention by server, including your rules that fire and servers that cannot be reached, and shows a badge.
- On iPad, the menu bar lists New Server, Settings, the sections and Refresh with their keyboard shortcuts. On the Mac, the View menu adds Show Sidebar and Show Process Details (⌥⌘I).
- Widgets keep their status symbols and gauges visible in the tinted and clear styles.

### Fixed

- On iPhone and iPad, new and edited rules can be saved: the editor sheet had no Cancel and Add buttons. Editing a server saves with the checkmark in the navigation bar instead of a separate bar at the bottom.
- The iPhone and iPad app has an app icon.
- The overview gauges fit on an iPhone, and gauges and numbers grow with larger text sizes.
- Cards on iPad are visible in light mode.
- The URL field on iPhone and iPad no longer capitalizes the first letter, and form fields show their labels.
- The iPhone and iPad app is translated into German completely.
- Removing a server on iPhone asks first, as on the Mac.
- A server with the process plugins turned off no longer makes the overview fail (quick look and swap were missing); the Processes section says that the plugin is not active.
- A server that keeps no history (`history_size=0` or `--disable-history`) shows a hint in the History section and the trend card instead of an error.
- The iPhone and iPad app now builds and runs in the simulator: it uses the App Group `group.<bundle id>` on iOS and no longer compiles Mac-only files.
- The iPad app now shows the Storage, Network, Processes, Containers and Alerts sections; their tables no longer collapse to zero height inside a scroll view.

## [0.12.0] - 2026-11-03

Requires a server running Glances 5 and macOS 26 or later.

### Added

- Widgets and a control (macOS 26): a small or medium widget for one server (CPU, memory, disk, temperature; you choose the server), a medium or large widget for all servers, and a control for the Control Center and the menu bar that shows the state of all servers and opens the dashboard. Clicking a widget opens the dashboard at that server. MetriBar writes a small summary (server names, state and four values, no addresses or credentials) into an App Group container while at least one widget or control exists, and deletes it afterwards; the widgets themselves have no network access. MetriBar has to be running to keep them current.
- The menu bar can show up to three values next to the status icon: CPU, memory, swap, load (5 minutes), the highest temperature, the fullest disk, network download or upload, and containers with problems (Settings › Display). They come with symbols, words or numbers only; an optional trend line follows the first value; and they can be limited to the times when something is wrong, so the menu bar shows the icon alone otherwise. The setting of 0.11.0 is carried over.
- Your own thresholds (Settings › Thresholds): rules such as CPU above 90 % for 5 minutes, a disk above 85 % or a temperature above 80 °C, for one server or all of them. They cover CPU, memory, swap, load (5 minutes), disks, temperatures and network throughput, with a level (warning or critical) and a hold time. A rule that fires changes the status icon like a warning from Glances and is reported by notifications, whatever their general level and hold time are. A rule ends when the value is back by a small margin, so a value at its limit does not flip. Templates help to start; nothing changes on your servers.
- Notifications, off by default (Settings › Notifications): MetriBar tells you when CPU, memory, load, a container, a temperature or a file system reaches warning or critical, and when a server cannot be reached or is back. A problem has to last (2 minutes by default) before it is reported, the same problem is reported at most every 15 minutes unless it gets worse, quiet hours hold notifications back until they end, and every server has its own switch. Clicking a notification opens the alerts of that server. The file systems are fetched in the background while notifications are on, so a full disk is noticed.
- Optional update check, off by default (Settings › General › Updates). When turned on, MetriBar asks GitHub once a day whether a newer release exists and points it out in the menu bar window and in the settings, with links to the release notes and the download. **Check for Updates…** in the app menu checks once on request. Nothing is installed automatically.

### Changed

- The menu bar shows its values as one image instead of text next to the icon, because the system keeps only one image and one text of a label. The image follows the colors of the menu bar like a symbol.
- The disk image has a new window in the style of Liquid Glass: a light background with glass panes behind MetriBar and Applications, an arrow between them and the app icon as volume icon.

## [0.11.0] - 2026-10-31

First regular release, no longer marked as a preview. Requires a server running Glances 5.

### Added

- The menu bar can show CPU and memory usage side by side.
- Temperatures above their hardware warning or critical threshold change the status icon like other alerts. The sensors feed is now fetched in the background for this.
- Sensors without thresholds, such as `cpu_thermal` on a Raspberry Pi, use the level Glances reports.

### Changed

- The menu bar window closes when you open the dashboard, the web UI, settings or About, instead of staying in front.
- The settings window has the same size for every pane and one sidebar that lists the servers, Display and General, like System Settings.

## [0.1.0-preview.1] - 2026-10-26

First preview. Requires a server running the Glances 5 beta.

### Added

- Menu bar icon with the combined status of all servers, optionally with the CPU or memory usage of one server.
- Popover with server switcher, CPU, memory, load, uptime and containers, and explanations with a matching fix when a server cannot be read.
- Dashboard window with the sections of every server in the sidebar: overview (usage rings, trend, network, sensors, storage, containers, system, alerts), history charts, storage, network, sensors and GPU, processes with an inspector, containers and alerts. Menu commands switch sections (⌘1–⌘8) and refresh (⌘R).
- Design that follows the macOS 26 guidelines: Liquid Glass from the system toolbar, sidebar and menu bar window, edge-to-edge tables, and the standard About window.
- Support for multiple Glances 5 servers, with detection of Glances 4 and other servers.
- Server settings with URL validation, passwords in the Keychain, a warning for passwords over plain HTTP, certificate inspection and pinning for self-signed certificates, and a step-by-step connection test.
- Detection of a missing local network permission, with a shortcut to the privacy settings.
- Polling that fetches only what is visible, backs off on errors, stops after rejected credentials to avoid lockouts, and pauses while the Mac sleeps.
- Demo data for trying MetriBar without a server.
- English and German localization.
