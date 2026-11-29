<div align="center">

```text
    ___    _     _       _______ __ 
   /   |  (_)___| |     / / ___// / 
  / /| | / / ___/ | /| / /\__ \/ /  
 / ___ |/ / /   | |/ |/ /___/ / /___
/_/  |_/_/_/    |__/|__//____/_____/
```

### Zero-Compile USB Wi-Fi Monitor Mode (`airmon-ng`) for WSL2

Plug in a USB Wi-Fi adapter on Windows, run **one PowerShell command**, and unlock native Linux monitor mode (`airmon-ng`, `airodump-ng`, `aireplay-ng`, `tshark`) inside any WSL2 distro — **no custom kernel compilation, no heavy VMs, no dual-booting**.

[![Platform](https://img.shields.io/badge/Platform-Windows%2010%2F11%20%2B%20WSL2-0078D6?style=for-the-badge&logo=windows&logoColor=white)](https://learn.microsoft.com/en-us/windows/wsl/)
[![Shell](https://img.shields.io/badge/CLI-PowerShell%20%2B%20Bash-5391FE?style=for-the-badge&logo=powershell&logoColor=white)](https://github.com/yeziforever/AirWSL)
[![License: MIT](https://img.shields.io/badge/License-MIT-22C55E?style=for-the-badge)](LICENSE)
[![PRs Welcome](https://img.shields.io/badge/PRs-Welcome-FF6B6B?style=for-the-badge)](https://github.com/yeziforever/AirWSL/pulls)

</div>

---

## Why AirWSL?

| Approach | Setup Time | Custom Kernel? | Overhead | Works Across All WSL Distros? |
| :--- | :---: | :---: | :---: | :---: |
| **VirtualBox / VMware Kali VM** | 30–60 min | No | High (4–8 GB RAM) | Separate VM |
| **Manual WSL2 Kernel Build** | 1–2 hours | Yes (breaks on updates) | Low | Manual config |
| **AirWSL** | **< 10 seconds** | **No** | **Zero** | **Yes (Arch, Kali, Ubuntu, Debian, Fedora)** |

Modern WSL2 kernels (`6.18+`) **already ship** `cfg80211`, `mac80211`, and major USB Wi-Fi drivers (`rtl8192cu`, `rtw88`, `ath9k_htc`, `mt76`, etc.) out of the box. Yet USB Wi-Fi adapters still fail silently in WSL2 because of three hidden traps:

1. **WSL2 Firmware Namespace Bug** — `request_firmware()` searches WSL2's root init mount namespace instead of `/lib/firmware` inside your distro (`Direct firmware load failed with error -2`).
2. **`.zst` Firmware Compression Trap** — Modern distros (like Arch) ship `.bin.zst` firmware, while WSL2's kernel does not enable `CONFIG_FW_LOADER_COMPRESS_ZSTD`.
3. **Manual `usbipd` Friction** — Hunting for changing BUSIDs, waking WSL2, reloading drivers, and toggling `airmon-ng` after every reboot.

**AirWSL solves all three automatically in one command.**

---

## Architecture

```mermaid
flowchart LR
    A["USB Wi-Fi Adapter"] --> B["usbipd-win (Auto-Detect & Attach)"]
    B --> C["WSL2 Kernel (mac80211 + In-Tree Driver)"]
    D["Distro /lib/firmware"] --> E["Auto-Decompress .zst -> /mnt/wsl/firmware"]
    E --> F["firmware_class.path"]
    F --> C
    C --> G["airmon-ng / airodump-ng (Monitor Mode)"]
```

---

## Quick Start

### Prerequisites
- **Windows 10 / 11** with **WSL2** (kernel `6.18+` recommended — check with `wsl uname -r`)
- Any WSL2 distro (**Arch**, **Kali**, **Ubuntu**, **Debian**, **Fedora**)
- **[usbipd-win](https://github.com/dorssel/usbipd-win)** *(AirWSL can install it automatically via `winget`)*
- A monitor-mode-capable USB Wi-Fi adapter

### Install & Run
```powershell
git clone https://github.com/yeziforever/AirWSL.git
cd AirWSL

# 1. Attach adapter, fix firmware, and enable monitor mode
.\airwsl.ps1 start

# 2. Launch airodump-ng straight from PowerShell
.\airwsl.ps1 scan

# 3. Stop monitor mode and return the adapter to Windows
.\airwsl.ps1 stop
```

> **First-time USB bind:** The very first time you pass a new adapter through `usbipd`, Windows requires Administrator privileges **once** to run `usbipd bind --busid <BUSID>`. After that, `.\airwsl.ps1 start` works from a normal PowerShell window—even after full reboots.

---

## Demo Output

```text
PS> .\airwsl.ps1 start
[*] Selected USB Wi-Fi adapter: Realtek RTL8192CU Wireless LAN 802.11n USB 2.0 [0bda:8178] on BUSID 2-1
[*] Ensuring WSL2 is running...
[*] Attaching BUSID 2-1 to WSL2...
[+] Attached BUSID 2-1 to WSL2.
[*] Configuring firmware and wireless interface inside WSL2...
[+] Configured kernel firmware_class.path -> /mnt/wsl/firmware
[*] Enabling monitor mode on 'wlu1'...

PHY   Interface   Driver      Chipset
phy4  wlu1        rtl8192cu   Realtek Semiconductor Corp. RTL8192CU 802.11n WLAN Adapter
      (monitor mode enabled)  |  type monitor  |  txpower 20.00 dBm

[+] Done! You can now run '.\airwsl.ps1 scan' or use 'airodump-ng' inside WSL.
```

---

## CLI Reference

| Command | Description |
| :--- | :--- |
| `.\airwsl.ps1 list` | List connected USB devices via `usbipd` |
| `.\airwsl.ps1 start` | Auto-detect adapter, attach to WSL2, fix firmware, enable monitor mode |
| `.\airwsl.ps1 start -NoMonitor` | Attach and load firmware in standard managed mode |
| `.\airwsl.ps1 start -Distro kali-linux -BusId 2-1` | Target a specific WSL2 distro and/or USB Bus ID |
| `.\airwsl.ps1 status` | Show `usbipd`, `lsusb`, `airmon-ng`, and `iw dev` status |
| `.\airwsl.ps1 scan` | Launch `airodump-ng` on the active WSL2 wireless interface |
| `.\airwsl.ps1 stop` | Disable monitor mode and detach the adapter back to Windows |
| `.\airwsl.ps1 stop -KeepAttached` | Disable monitor mode while keeping the USB device in WSL2 |

---

## Tested Hardware & Chipsets

| Adapter | Chipset | VID:PID | Driver | Status |
| :--- | :--- | :---: | :---: | :---: |
| Netis Dual-Antenna USB Wi-Fi | Realtek RTL8192CU | `0bda:8178` | `rtl8192cu` | Tested & Working (WSL2 6.18 + Arch) |

**Other in-tree chipsets supported by modern WSL2 kernels:** `RTL8812AU`, `RTL8821AU`, `RTL8822BU`, `RTL8822CU`, `AR9271` (`ath9k_htc`), `MT7612U` (`mt76`).  
*Tested AirWSL on another adapter? Open a PR to add it to the table!*

---

## Legal & Ethical Disclaimer

AirWSL is built strictly for **authorized wireless security auditing, home-lab testing, and educational research**. Only run monitor mode or capture tools against networks you own or have explicit written authorization to test.

## License

Released under the [MIT License](LICENSE).
