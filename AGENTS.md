# AGENTS.md

## Repo purpose
Project name: `netis-nx31-openwrt-toolkit`. Windows 11 batch/PowerShell toolkit for Netis NX31: stock firmware -> OpenWrt 25.12.5 plus automatic post-flash OpenWrt setup.

Project layout:
- Root `netis_nx31.bat` is the single entrypoint with the interactive menu.
- Root `netis_nx31_full_setup.bat` is a compatibility wrapper that delegates to `netis_nx31.bat full`.
- Root `config.bat` contains only user-facing settings. Secrets are never stored there.
- `config/defaults.bat` contains defaults and technical constants. `config/config.internal.bat` computes derived values and internal paths.
- `modules/` contains workflow modules grouped by function: `common`, `network`, `backup`, `firmware`, `system`, `diagnostics`.
- `resources/` contains `Data/`, `OpenSSH/`, `tftpd/`, `api/`, and API documentation. `tftpd/` and `Data/` must remain siblings under `resources/` because `tftpd32.ini` uses relative paths `.\Data` and `.\tftpd\` with working directory `resources/`.
- `backups/`, `logs/`, `logs/sessions/`, `temp/` are runtime directories created by `modules/common/init.bat`.

## Architecture
- `modules/common/init.bat` is the single initialization path: root paths, admin check, console, defaults -> user config -> internal config, logging, validation and core file checks. `NX_INIT_DONE` prevents repeated configuration load in one process.
- `modules/common/logging.bat` writes `logs/toolkit_YYYY-MM-DD.log` and `logs/sessions/session_YYYY-MM-DD_HH-MM-SS.log`. Only explicit sanitized messages and stage names are logged. Secrets, passwords, tokens and API session ids are never logged.
- `modules/common/errors.bat` provides failure logging and cleanup. Cleanup deletes DPAPI files and temporary files and stops only toolkit-started `tftpd64.exe`/`tftpd32.exe` processes.
- `modules/common/secrets.bat` and `secrets.ps1` use Windows DPAPI. Admin password uses `NETIS_SECRET_FILE` for API compatibility; separate files are used for Wi-Fi (`NETIS_WIFI_SECRET_FILE`), subscription URL (`NETIS_SUB_SECRET_FILE`) and OpenWrt root (`NETIS_ROOT_SECRET_FILE`). Secret values never pass in command-line arguments. `sshpass.bat` decrypts a secret to an ACL-restricted temporary file only for the duration of `sshpass -f`.
- Root `netis_nx31.bat` requires elevation, shows the menu, resets runtime state between scenarios, displays the result, clears secrets and returns to the menu. It never closes the console after a scenario.
- Menu items: 1 full complex, 2 Quick Setup + network setup, 3 backup submenu, 4 firmware, 5 OpenWrt LAN 112, 6 OpenWrt Wi-Fi, 7 Russian LuCI, 8 Podkop, 9 diagnostics, 0 exit.

## Stock preflash workflow
- Stock preflash LAN is fixed internally: `192.168.1.1/24`, DHCP `.100-.249`, lease 720 minutes, PC static `192.168.1.254`, gateway/DNS `192.168.1.1`. User-facing `CFG_LAN_IP` is the target OpenWrt LAN (`192.168.112.1`), not the stock LAN. API `SetLan` uses `CFG_PREFLASH_*` variables.
- `modules/network/network_setup.bat` implements the decision tree: detect Ethernet/router -> check stock target LAN/subnet -> verify real SSH auth with admin password -> if configured skip Quick Setup/SetLan; otherwise ask consent -> if `N` stop without API call; if `Y` require Reverse API (`CFG_API_READY=1`, module exists, `Check` returns 0), run `QuickSetup` and `SetLan`, wait link/DHCP, verify router and SSH -> assign PC static IP -> verify router, SSH and HTTP/LuCI.
- Stock SSH user is `admin`; OpenWrt SSH user is `root`. Workflow batch files use CP866 (`chcp 866`) and never restore an arbitrary code page. PowerShell calls are followed by `chcp 866` in batch callers where needed.
- Reverse API in `resources/api/router_api.ps1` implements `Check`, `QuickSetup`, `SetLan` for the captured Netis NX31 `/ubus` API. Admin password is read from DPAPI (`NETIS_SECRET_FILE`), Wi-Fi password from `NETIS_WIFI_SECRET_FILE`. Session id stays in memory and is never logged. Exit codes: `0` success, `3` API disabled/missing, other nonzero error. `Check` has no router side effects.

## Firmware workflow
- `modules/firmware/firmware_menu.bat` checks stock connectivity, PC static IP, SSH, `/proc/mtd` compatibility (`FIP`, `spi0.0`, `ubi`), required resource files and a verified backup. It runs:
  - `flash_fip_bl2.bat` — writes `fip.bin` to `FIP` and `bl2.bin` to `spi0.0`, requires typed `FLASH`;
  - `erase_ubi.bat` — copies BusyBox to `/tmp/busybox`, requires typed `ERASE`, erases `ubi` and reboots;
  - `tftp_recovery.bat` — runs `tftpd64` with working directory `resources/`, relative TFTP paths unchanged;
  - `sysupgrade.bat` — waits passwordless SSH recovery initramfs, uploads sysupgrade image, requires `Y` confirmation, runs `sysupgrade -F -n -v` through interactive login shell and stops toolkit-started tftpd;
  - waits for OpenWrt boot via DHCP, SSH and HTTP.
- Standalone firmware mode sets an individual root password. `chain` mode is used by the full complex; postflash sets the password at the end.
- Full complex mode in `modules/system/full_setup.bat`: network setup -> prompt Wi-Fi/subscription/new root password before destructive stages -> backup -> firmware chain -> postflash -> HTTP check.
- Do not reorder firmware/postflash steps. Recovery needs RESET timing (~10 seconds until LAN indicators blink together a second time) and manual web upload from `resources/Data/` if automatic recovery fails.

## OpenWrt modules
- `modules/common/openwrt_remote.ps1` holds shared SSH/DPAPI/remote-script/logging functions. `modules/system/openwrt_actions.ps1` implements actions `postflash`, `lan`, `wifi`, `russian`, `podkop`, `set-root`.
- `modules/network/lan_setup.bat` sets OpenWrt LAN to `CFG_LAN_IP` (`192.168.112.1`) and DHCP state via UCI, reconnects PC (DHCP or static fallback), verifies SSH/HTTP. WAN is not changed.
- Wi-Fi configuration deliberately keeps the proven hardcoded mapping `radio0` = 2.4 GHz, `radio1` = 5 GHz and the existing UCI paths/htmode/country values. Do not replace it with dynamic radio detection. Default encryption is `psk2`; `sae-mixed` is allowed by config validation. Disabled bands are not modified. SSID 5 GHz is `<SSID>-5G`.
- Russian language action checks `apk`/`opkg`, installs `luci-i18n-base-ru` only if needed and verifies actual package presence.
- Podkop action keeps the verified upstream installer URL, UCI settings, lists, updater script, `/root/sub_link` mode 600, dnsmasq settings and restarts. If Podkop is already present, the installer is skipped. Verification checks UCI `dns_type`, dnsmasq `noresolv`/server `127.0.0.42`, sub_link permissions, dnsmasq process and init script presence. Do not invent UCI parameters or service commands.
- Postflash order is fixed: DHCP reset -> passwordless root SSH -> LAN 112 -> DHCP/static reconnect -> internet prompt/check -> Russian -> Wi-Fi -> Podkop/updater/dnsmasq -> individual root password -> verify passwordless SSH closed and password login works.
- No default `root=root` password. Root password is prompted hidden, stored in DPAPI and never written to logs/arguments.

## Backup module
- `modules/backup/backup.bat` supports stock admin or OpenWrt root auth, checks `/tmp` free space, creates each partition on router (`cat /dev/mtdN | gzip -1 -c > /tmp/<name>`), downloads via SCP, verifies non-empty, removes remote temporary file and builds:
  `backups/Netis_NX31_YYYY-MM-DD_HH-MM-SS/` containing six `mtd*.bin.gz`, `backup.tar.gz` and `backup_info.txt` (sizes + SHA-256). Old backups are never deleted automatically.
- `modules/backup/backup_archive.ps1` creates tar.gz without external `tar` and verifies gzip, tar contents and hashes. `verify_backup.bat latest` also accepts legacy `src/Backup` files when present.
- `modules/backup/restore.bat` restores one explicitly selected partition, requires typed `RESTORE`, verifies local gzip, uploads, decompresses, checks partition exists in `/proc/mtd`, runs `mtd write` and `sync`, cleans remote files, does not reboot. Restoring `ubi` from a running system is forbidden.

## File handling and consistency
- All `.bat` files: `.bat`, CP866 without BOM, `chcp 866`, CRLF. `resources/tftpd/tftpd64.bat` remains the firewall helper.
- `.ps1` files: UTF-8 with BOM, CRLF. README/AGENTS/docs: UTF-8.
- Preserve `resources/Data/` binaries and `resources/OpenSSH/` binaries. Sysupgrade filename is `openwrt-mediatek-filogic-netis_nx31-squashfs-sysupgrade.itb`. OpenWrt backup filenames are `mtd0_spi0.0`..`mtd5_ubi`.
- There is one copy of each script; old `src/` workflow duplicates were removed. Trust scripts over docs if they conflict.

## Verification
No build, lint, CI or test manifest. Validate statically: PowerShell AST parse (`pwsh` available), helper tests for config/tar/gzip, CP866/BOM/CRLF checks, batch labels and call paths, config variable map, grep for obsolete paths/plaintext secrets/`root=root`/WMIC, menu call graph and resource resolution. Report that Windows/router testing was not performed unless actually run on Windows 11 and Netis NX31.
