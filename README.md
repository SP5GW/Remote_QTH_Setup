# Remote QTH Setup

Remote operation of an amateur radio station based on the Yaesu FT-710, primarily for FT8 and FT4. The setup supports remote power control, desktop access, antenna selection, QSO logging and monitoring of the transceiver display.

## Documentation

The **Remote QTH Setup presentation** is the main technical reference, including hardware and software architecture diagrams, configuration screenshots and operating procedures.

- [PDF – Remote QTH Setup](./RemoteQTHSetup.pdf)
- [PowerPoint – Remote QTH Setup](./RemoteQTHSetup.pptx) (editable source)

## Hardware

| Component | Purpose |
| --- | --- |
| Yaesu FT-710 | HF/50 MHz transceiver |
| Lenovo ThinkCentre M93p | Remote station PC (Windows 10) |
| QJ-PS30 | Transceiver power supply |
| Wi-Fi smart plug | Remote station power control |
| DVI-to-HDMI adapter and UGREEN HDMI grabber | Transceiver display capture |
| Zintronic IP camera | Remote visual monitoring |
| Homebrew 1x4 antenna selector | Remote antenna switching |
| Network router | Station network connectivity |

## Software

| Application | Purpose |
| --- | --- |
| [Tailscale](https://tailscale.com/) | Private network connectivity |
| [RustDesk](https://rustdesk.com/) | Remote desktop access |
| [WSJT-X](https://wsjtx.github.io/wsjtx/index.html) | FT8/FT4 operation and CAT control |
| [GridTracker](https://gridtracker.org/) | QSO visualization and application integration |
| [Log4OM](https://www.log4om.com/) | QSO logging and external logbook integration |
| [VLC](https://www.videolan.org/vlc/) | Transceiver display monitoring |
| [Antenna Selector](https://github.com/SP5GW/RF_1x4_Antenna_Selector) | Antenna switching |

## Configuration overview

1. Configure the remote PC BIOS: **After Power Loss → Power On**.
2. Install Tailscale on both PCs and configure unattended operation on the remote PC.
3. Configure RustDesk for permanent-password access and automatic service startup.
4. Install the FT-710 USB drivers and configure WSJT-X CAT and audio interfaces.
5. Integrate WSJT-X, GridTracker and Log4OM using the UDP connections below.
6. Configure VLC for display capture and the antenna selector for remote switching.

Refer to the presentation for detailed configuration settings.

### Application integration

| Source | Destination | UDP endpoint | Message type |
| --- | --- | --- | --- |
| WSJT-X | GridTracker | `127.0.0.1:2237` | WSJT-X |
| GridTracker | Log4OM | `127.0.0.1:2236` | ADIF |
| GridTracker | Log4OM | `127.0.0.1:2238` | JT |

CAT control uses the FT-710 virtual COM ports and application-integrated Hamlib libraries. No standalone Hamlib server is required in this setup.

## Station operation

### Startup

1. Turn on station power using the Wi-Fi smart plug application.
2. Connect to the remote PC using RustDesk (Tailscale starts automatically).
3. Run `ham_apps_autostart.bat`.
4. Verify station readiness before starting QSOs.

### Shutdown

1. Run `ham_apps_shutdown.bat`.
2. Confirm via the IP camera that the remote PC has shut down.
3. Turn off station power using the Wi-Fi smart plug application.

## Automation scripts

Scripts are located on the remote PC in `C:\HamRadioAutomationScripts`.

| Script | Purpose |
| --- | --- |
| `ham_apps_autostart.bat` | Station application startup |
| `ham_apps_shutdown.bat` | Station application shutdown |
| `abnormal_events.bat` | Abnormal event handling |
| `time_resync.bat` | System time resynchronization |
