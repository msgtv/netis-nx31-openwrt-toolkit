# AGENTS.md

## Repo purpose
Project name: `netis-nx31-openwrt-toolkit`. Windows 11 batch/PowerShell toolkit for Netis NX31: stock -> OpenWrt 25.12.5 plus automatic post-flash OpenWrt setup.

Project layout:
- Root `netis_nx31_full_setup.bat` is the only entrypoint; it checks elevation, loads `config.bat`, prompts for credentials/settings and runs the OpenWrt chain from `src/`.
- Root `config.bat` holds all editable non-secret settings for the single OpenWrt profile.
- `src/` contains all workflow scripts and resources: `Data/`, `OpenSSH/`, `tftpd/`, `Backup/`, `api/`, `README.md`, `.bat`/`.ps1` modules. There is no `config.bat` inside `src/`.
- Scripts use `BASE_DIR` for the `src/` folder and derive `ROOT_DIR` for the root `config.bat`.

## Architecture
- Root `netis_nx31_full_setup.bat` is a merged entrypoint: elevation check, `ROOT_DIR`/`BASE_DIR` setup, `config.bat` load, file checks, admin password prompt, consent prompt (`Выполнить автоматическую первоначальную настройку роутера? [Y/N]`), Wi-Fi/VLESS prompt (`wifi_name`, `wifi_pass`, `sub_link`), ordered chain with confirmation prompts, and DPAPI cleanup at completion/abort.
- Admin password handling: `src/credentials.ps1 -Mode prompt` uses masked input with non-empty/confirmation loop and DPAPI encryption to a per-user file whose path is stored in `NETIS_SECRET_FILE`. `src/sshpass.bat` decrypts to an ACL-restricted temporary file for `sshpass -f` and deletes it. The password is never stored in `config.bat`, logs, console output, or command history. `netis_nx31_full_setup.bat` clears the DPAPI file at chain end/abort.
- Post-flash Wi-Fi/VLESS settings are prompted at the start of `netis_nx31_full_setup.bat` via `src/openwrt_postflash_secrets.ps1`: `wifi_name` and `sub_link` use visible `Read-Host` input with paste support, `wifi_pass` uses hidden `-AsSecureString`. Values are stored only in a temporary DPAPI file whose path is in `NETIS_POSTFLASH_SECRET_FILE`, and cleared at completion/abort. Values are passed to the router through SSH stdin, not command-line arguments or logs; updater output is sanitized before display.
- `src/add_ip.bat` implements the decision tree after password and consent: `network_detect.bat` -> check target LAN IP `192.168.1.1` in `192.168.1.0/24` -> real SSH auth via `ssh_check.bat` with saved password -> if both pass skip Quick Setup/LAN -> else if consent `N` stop with clear error without API call -> else if consent `Y` run `initial_setup.bat` (API `Check` + `QuickSetup`) -> `network_reconfigure.bat` (API `Check` + `SetLan`, link wait, DHCP renew/subnet/router checks, SSH auth) -> `net.ps1` static IP/verification -> router reachability and SSH auth check. Batch files use CP866 (`chcp 866`); all modules keep the console code page at 866 and never restore an arbitrary previous page. `sshpass.bat` restores 866 immediately after `sshpass.exe` (which switches the console to 65001), and `console.bat` enforces 866 before output.
- `src/ssh_check.bat` verifies real SSH authentication (not just TCP port 22) using `sshpass` + `ssh ... "exit 0"` with `CFG_SSH_USER`, `CFG_SSH_PORT`, `CFG_SSH_OPTS` and the DPAPI-stored password; quick mode uses `CFG_MAX_RETRIES`, wait mode uses `CFG_SSH_WAIT_RETRIES`/`CFG_POLL_INTERVAL`.
- `src/net.ps1` implements Ethernet detection (PowerShell `Get-NetAdapter`/`Get-NetIPConfiguration`/IP cmdlets, localized filtering excluding Wi-Fi/Bluetooth/VPN/virtual adapters, user selection when multiple candidates, `netsh`/route fallback), DHCP reset/renew/check, static IP/DNS set/verify, link wait, subnet comparison, router/web reachability. No WMIC dependency.
- `src/api/router_api.ps1` implements actions `Check`, `QuickSetup` and `SetLan` for the captured Netis NX31 web API; admin password is read only from DPAPI, session id stays in memory and is never logged. Explicit readiness: `CFG_API_READY=1` (default `0`) + module exists + `-Action Check` returns `0`. Batch callers stop the chain on code `3` with warning `Автоматическая настройка роутера недоступна: Reverse API не реализован или не настроен.` before LAN changes, static IP changes, and all flashing operations; other API errors print diagnostics without secrets and stop. With consent `N`, API is never called; only an already-target LAN+SSH router proceeds.
- `src/openwrt_postflash.bat` and `src/openwrt_postflash.ps1` run after `sysupgrade`:
  - reset PC adapter to automatic DHCP (`net.ps1 -Mode reset-dhcp`) and wait for gateway;
  - connect to gateway via SSH `root` without password (`BatchMode=yes`, no `sshpass`);
  - set LAN `192.168.112.1/24` (configurable `CFG_POSTFLASH_*`), renew PC DHCP, reconnect SSH;
  - show prompt to connect router to internet, verify internet;
  - install `luci-i18n-base-ru`;
  - configure Wi-Fi 2.4/5 GHz with `sae-mixed` and SSID suffix `-5G`;
  - install podkop, apply UCI settings (list options via `uci add_list`), write `/root/sub_link` with mode 600, run subscription updater;
  - configure dnsmasq (`uci commit dhcp` before restart);
  - at the very end set `root` password to `root` and verify passwordless SSH is closed.
- `CFG_QUICK_*`, `CFG_DHCP_ENABLED`, `CFG_API_READY`, `CFG_API_MODULE` are validated and used by the API/postflash flow; `CFG_WORKFLOW` is displayed as metadata. Timeouts/retries live in `CFG_*_TIMEOUT`, `CFG_POLL_INTERVAL`, `CFG_SSH_WAIT_RETRIES`, and `CFG_MAX_RETRIES`.

## Router workflow constraints
- Prerequisites: elevated cmd, Windows 11 with built-in PowerShell 5.1, physical Ethernet cable to router LAN, Windows firewall/AV disabled during flashing then re-enabled, valid router admin password entered interactively (no default `12345678` in scripts), router discovered by gateway (do not assume `192.168.1.1` before detection), PC static IP applied only to selected Ethernet adapter by `add_ip.bat`.
- OpenWrt chain: root `netis_nx31_full_setup.bat` runs `src/add_ip.bat` -> `src/backup.bat` -> `src/flash_fip_bl2.bat` -> `src/erase_ubi_reboot.bat` -> `src/start_tftpd.bat` -> `src/sysupgrade.bat` -> `src/openwrt_postflash.bat` -> `src/test_http.bat`.
- Do not reorder steps. `erase_ubi_reboot.bat` erases `ubi`. Recovery needs RESET timing (~10 seconds until LAN indicators blink together a second time) and web upload from `src/Data/`.
- `flash_fip_bl2.bat` writes `fip.bin` to `FIP` and `bl2.bin` to `spi0.0`.
- Pre-flash scripts use SSH user `admin` (`CFG_SSH_USER=admin`); `sysupgrade.bat` uses `root` (`CFG_SYSUPGRADE_USER`) without `sshpass`; postflash uses passwordless `root` until the final step sets password `root`.
- `src/start_tftpd.bat` exists only in `src/`; `src/sysupgrade.bat` runs `sysupgrade -F -n -v` via interactive login shell and kills `tftpd` processes.
- `src/backup.bat` creates each partition archive on the router (`cat /dev/mtdN | gzip -1 -c > /tmp/<name>`), downloads it to local `.bin.gz` via `scp` with DPAPI `sshpass`, checks the non-empty local file, removes the remote `/tmp` archive, adds SSH keepalive options, and enforces `chcp 866` after `secret.bat`/SSH calls.

## File handling and consistency
- Preserve CRLF line endings. Do not normalize encodings.
- All batch files use the `.bat` extension and are CP866 without BOM with `chcp 866` (including `src/tftpd/tftpd64.bat`). Root `config.bat` is CP866 without BOM with Russian comments. `.ps1` files are UTF-8 with BOM. README files and `AGENTS.md` are Russian UTF-8.
- There is a single copy of every script in `src/`; no duplicate workflow folders.
- Keep `src/Data/` and `src/Backup/` contents. OpenWrt backup filenames: `mtd0_spi0.0`..`mtd5_ubi` (6 partitions). OpenWrt sysupgrade filename is `openwrt-mediatek-filogic-netis_nx31-squashfs-sysupgrade.itb`.
- All workflow batch scripts use `.bat`; `src/tftpd/tftpd64.bat` remains as a tftpd firewall helper. `!readme.txt` was migrated into `README.md` and removed. Trust scripts over docs if they conflict.

## Verification
No build, lint, test, package manifest, CI, or git metadata. Validate with static audits only: PowerShell AST parse, helper-function tests, encoding/BOM/CRLF/CP866 byte checks, grep for obsolete paths/hardcoded credentials/WMIC/legacy files, inspection of root `netis_nx31_full_setup.bat` paths and chain order, config load via `cmd /c call config.bat`, and checks that `src/` resources resolve. Report that Windows/router testing was not performed.
