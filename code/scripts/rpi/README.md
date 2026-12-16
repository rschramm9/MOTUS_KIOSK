# MOTUS_KIOSK Raspberry Pi 5 — v022 installer — pre-release

December 16, 2026. **Pre-release for fresh-card qualification.** GitHub is the installation source; the archive is for release tracking. See the bundled Installation Guide v036 for the complete procedure. Do not install from an extracted ZIP or overwrite a working repository. The v022 changes must first be committed to GitHub.

## Repository layout

All `Rpi5-` installation and maintenance files are tracked in `code/scripts/rpi/`, including `soaktest/`. Windows scripts are managed separately. `Rpi5-BuildCache.sh` (v1.3) resolves the project root three levels above its script directory. Update old scheduled paths explicitly; no cron entry is installed automatically.

## Fresh installation sequence

### 1. Obtain the trusted installer from GitHub as admin

Use a fresh Raspberry Pi OS desktop installation and log in as `admin`, not root. GitHub is the installation source; commit the reviewed v022 files to `main` before starting. The bootstrap is the only script downloaded separately. If `curl` is unavailable, install it with `sudo apt-get -o APT::Update::Error-Mode=any update && sudo apt-get install -y curl` and stop if that fails.

```bash
cd "$HOME"
curl -fL -o Rpi5-Bootstrap.sh \
  https://raw.githubusercontent.com/rschramm9/MOTUS_KIOSK/main/code/scripts/rpi/Rpi5-Bootstrap.sh
```

Do not run the script if the download fails. Review the downloaded script before execution (for example, `less Rpi5-Bootstrap.sh`). Then run:

```bash
bash "$HOME/Rpi5-Bootstrap.sh"
```

The bootstrap verifies the account, Pi 5, ARM64 and Trixie, and refuses an existing checkout. After explicit approval it refreshes APT with strict error handling, installs and verifies Git, curl, ACL and Avahi, and checks Avahi is enabled and active. It creates the protected admin-owned sparse checkout, checks mode 700, required files, origin, branch, sparse paths, clean Git status and full commit ID, and compares the downloaded bootstrap to the checked-out copy. It reports elapsed time and the next command only on success. Record the commit ID and review the checkout before granting sudo access to subsequent scripts.

On failure, read the stage-specific ERROR and original command output. Do not proceed. For APT locks, allow active package transactions to finish; inspect `systemctl status packagekit.service` and stop PackageKit temporarily only if idle. Never delete lock files or kill an active package manager. APT messages about available upgrades are normal; full upgrades occur later. For Avahi errors, inspect `systemctl status avahi-daemon` and `sudo journalctl -u avahi-daemon`. For clone failures check network, GitHub access and disk space. Any partial checkout is preserved; inspect it manually before retrying, and never delete existing work blindly. A revision mismatch requires review of both checkouts, not an automatic pull. No Motus.org access is required for bootstrap.

### 2. Select the kiosk account and kiosk identity

From the admin terminal, run:

```bash
cd "$HOME/Projects/MOTUS_KIOSK/code/scripts/rpi"
bash Rpi5-SetupKioskAccount.sh
```

Press Enter for `MOTUS_USER`, or choose a distinct kiosk username (e.g. `FIELD_KIOSK` for qualification). The script creates the account if necessary, saves the root-owned `/etc/motus-kiosk/install.conf`, and installs the shared helper at `/usr/local/lib/motus-kiosk/Rpi5-InstallCommon.sh`. It does not rename an existing account. The password is set during `prepare`, not here.

Immediately after choosing the Linux account, enter the **kiosk name** (4–12 ASCII characters, only `A-Z`, `a-z`, `0-9`, `-`, `_`; case is preserved, no spaces or default). Next enter the **kiosk administrator email address twice**. The script explains the Motus.org contact requirement before prompting. Invalid names, invalid email formats and mismatched email entries are rejected and reprompted. Email confirmation is case-sensitive. The validator accepts common unquoted ASCII email addresses (letters, digits, dots, underscores, plus, percent and hyphen in the local part; a dotted domain); unusual quoted addresses and internationalized mailbox names are not supported. There is no network, DNS, SMTP or delivery verification.

The selection is stored in the root-owned, locally readable `/etc/motus-kiosk/install.conf` as three data fields: `KIOSK_USER`, `KIOSK_NAME`, and `KIOSK_ADMIN_EMAIL`. Do not commit this generated file or real contact details to GitHub. The kiosk name is independent of both the hostname and Linux username. Re-running account setup with an existing complete selection reuses it; it does not change that selection or prompt again. Legacy one-field configuration remains readable for maintenance, but v022 installation requires a fresh three-field setup and does not migrate an existing installation automatically.

Load account variables with:

```bash
source /usr/local/lib/motus-kiosk/Rpi5-InstallCommon.sh
motus_load_config && printf 'User=%s\nHome=%s\nProject=%s\nKiosk=%s\n' \
    "$KIOSK_USER" "$KIOSK_HOME" "$APP_DIR" "$KIOSK_NAME"
```

### 3. Verify the scripted application checkout

The account setup script now clones the full application as the configured kiosk user, checks that its commit exactly matches the admin checkout, checks ownership, required application files and clean status, grants admin traversal/read ACLs, and repeats the existing revision verification. It refuses an existing application directory and never deletes a partial clone. No manual clone is required on a successful fresh installation.

After `ACCOUNT AND APPLICATION SETUP SUCCESS`, verify the saved configuration and matching revisions:

```bash
source /usr/local/lib/motus-kiosk/Rpi5-InstallCommon.sh
motus_load_config && motus_check_install_revision "$PWD"
```

Expected: `Installer and application Git revision:` followed by the same full commit ID recorded in Section 2.1. If account setup failed after saving identity, rerunning it reuses the saved identity. If an application directory exists, it stops; inspect the checkout and ACLs manually. Only if it is a complete, clean checkout at the approved commit, verify ownership and required application files, then complete the original ACL steps and revision check as admin:

```bash
sudo setfacl -m u:admin:--x "$KIOSK_HOME" "$KIOSK_HOME/Projects" && \
sudo setfacl -R -m u:admin:rX "$APP_DIR" && \
motus_check_install_revision "$PWD"
```

Stop on any failure. If main moved between clones, review the revisions and reconcile both clean checkouts deliberately before proceeding. Do not overwrite local work or pull automatically during installation.

**Directory convention for every remaining admin installation command:** use the trusted admin checkout, not the kiosk-owned application checkout. After a reboot, a new SSH login or the manual Shiny test, restore the account variables and return to this directory:

```bash
source /usr/local/lib/motus-kiosk/Rpi5-InstallCommon.sh
motus_load_config && cd "$HOME/Projects/MOTUS_KIOSK/code/scripts/rpi"
```

The kiosk checkout already contains the RPi scripts at `$APP_DIR/code/scripts/rpi/`. Use that copy only for non-privileged kiosk-account tasks such as BuildCache and the OpenKiosk profile patch. No script staging or copying is needed. Keep the two checkouts separate.

## System and desktop phases

From the admin-owned Git installer directory:

```bash
bash Rpi5-InstallSystem.sh update
```

Before reboot, update attempts to disable the on-screen keyboard using the locally detected Always Off option. If a warning appears, use `sudo raspi-config` and select Always Off manually; confirm after reboot. On successful completion, reboot manually. Reconnect as `admin`, restore account variables and check the system update results as described in the guide. Return to the admin installer directory:

```bash
source /usr/local/lib/motus-kiosk/Rpi5-InstallCommon.sh
motus_load_config && cd "$HOME/Projects/MOTUS_KIOSK/code/scripts/rpi" && \
bash Rpi5-InstallSystem.sh prepare
```

Prepare clones DEFAULT to `$KIOSKS_DIR/$KIOSK_NAME`, replaces the new kiosk’s `AdminContact` placeholder with the confirmed email, and writes `StartKiosk` in `startup.cfg` using the supplied name. It verifies those values and preserves existing files, stopping on conflicts. Activate repeats identity and cache checks. No manual kiosk rename or contact edit is needed. Prepare also installs Firefox or ESR and creates Firefox desktop shortcuts for both accounts. Complete the guide's mandatory manual Shiny and Firefox test: load `motus_load_config` after sourcing the shared helper in each new terminal. Run Shiny as the configured kiosk account and stop the manual process. Return to the trusted admin checkout:

```bash
cd "$HOME/Projects/MOTUS_KIOSK/code/scripts/rpi" && \
bash Rpi5-InstallSystem.sh activate
```

Verify Shiny and LightDM (both installers now capture stderr/stdout and verify user, timeout and session). Do not reboot between activation and desktop configuration.

```bash
bash Rpi5-InstallDesktop.sh
```

The desktop installer invokes v003 before deliberate reboot. After first successful OpenKiosk launch, use authenticated exit and run the following as the configured kiosk account (not root), after OpenKiosk has closed:

```bash
cd "$HOME/Projects/MOTUS_KIOSK" && \
bash code/scripts/rpi/Rpi5-PatchOpenKioskStatusPanel.sh
```

Restart OpenKiosk and verify status panel suppression. For BuildCache, use `bash code/scripts/rpi/Rpi5-BuildCache.sh` from the kiosk checkout. For optional soak setup and privileged security maintenance, use the trusted admin-owned checkout. See v036 for details.

### v022 desktop suppression, startup readiness and browser recovery

The kiosk account starts Labwc without PCManFM desktop icons or the wf-panel-pi taskbar; other accounts retain their normal desktop. System autostart retains kanshi and XDG startup. Three validated 1920 × 1080 PNGs are installed under `/usr/local/lib/motus-kiosk/splash/` (root:root, mode 644). The root-owned executable supervisor is installed at `/usr/local/lib/motus-kiosk/Rpi5-KioskAutostart.sh` (mode 755). The kiosk's Labwc autostart contains only the managed launcher wrapper invoking that supervisor in the background. The prepare phase installs swaybg; no Python image library is required at runtime. The initial splash remains behind the browser. A short black interval during rendering is possible.

The supervisor waits for a successful HTTP 200 from `http://127.0.0.1:8081/` before launching OpenKiosk, including after abnormal browser termination. It checks only local Shiny, not Motus.org. It continues retrying indefinitely, using elapsed time and changing splash only when needed. During browser operation, three consecutive HTTP failures or a change in the Shiny service InvocationID initiate automatic browser recovery. A runtime flock prevents duplicate supervisors. It logs transitions to journald (`motus-openkiosk`). A successful HTTP response is readiness evidence, not a full application health check.

#### Administrator timing configuration

The desktop installer creates root-owned `/etc/motus-kiosk/startup.conf` (mode 644) if absent; existing administrator settings are retained. Edit using `sudoedit /etc/motus-kiosk/startup.conf` and reboot deliberately to apply. Numeric values are integers 1–3600, without spaces or leading zeros; the failure count is a count rather than seconds. MonitorShinyInvocationID accepts true or false. Unknown keys are ignored; invalid recognized values are logged and retain their default (or earlier valid entry). Missing file uses defaults; conflicting message thresholds reset both to defaults. Keep extended threshold below out-of-service threshold.

| Setting | Production default | Development test |
|---|---:|---:|
| HttpCheckIntervalSec | 3 | 2 |
| HttpTimeoutSec | 3 | 2 |
| ExtendedLoadingThresholdSec | 30 | 10 |
| OutOfServiceThresholdSec | 120 | 40 |
| BrowserRestartDelaySec | 5 | 5 |
| ConsecutiveHttpFailures | 3 | 3 |
| MonitorShinyInvocationID | true | true |
| BrowserTerminationTimeoutSec | 10 | 10 |

The check interval is the sleep between failed requests; request duration can add to it. A successful HTTP check takes precedence over a splash threshold. The display starts with `MotusKioskLoading.png` (Loading...), changes to `MotusKioskConnecting.png` (Attempting to connect...), and finally `MotusKioskUnavailable.png` (Temporarily out of service; notify staff; automatic connection attempts continuing). The last screen persists until local readiness. No service restart or reboot is triggered by the supervisor.

Fresh installation only: the desktop installer accepts stock system autostart and an empty/simple direct-launch kiosk autostart or its own unchanged configuration. It refuses unexpected custom kiosk autostart configurations; it installs the validated root-owned runtime and artwork from the trusted checkout. Original backups use `autostart.pre-motus-v020` (the existing desktop suppression mechanism is retained). On failure do not reboot until reviewed; installation is not transactional.

#### Qualification and recovery checks

After boot, verify the splash and normal application, with no desktop icons or panel. From admin SSH:

```bash
source /usr/local/lib/motus-kiosk/Rpi5-InstallCommon.sh
motus_load_config
sudo journalctl -b -t motus-openkiosk --no-pager
pgrep -a -u "$KIOSK_USER" -x swaybg
pgrep -a -u "$KIOSK_USER" -x OpenKiosk
systemctl show motus-shiny.service -p MainPID -p ActiveState -p NRestarts
```

On a controlled test kiosk, use the development values above and reboot with Shiny disabled (`sudo systemctl disable --now motus-shiny.service`). Observe all three screens. Restore normal boot and start Shiny with `sudo systemctl enable --now motus-shiny.service`; verify HTTP 200 precedes automatic browser launch. Confirm `systemctl is-enabled motus-shiny.service` returns enabled. Identify the main browser PID and send `sudo kill -TERM PID`, then repeat with `sudo kill -KILL PID` using the new PID. Expect exit statuses 143 and 137, five-second delay, HTTP readiness check and automatic launch. Shiny PID should remain unchanged during browser-only tests; splash PID can change when the image changes. Verify F9 authenticated exit restores the desktop, removes the splash and does not relaunch the browser; verify admin desktop, security and manual relaunch. Test missing configuration and invalid values on a controlled kiosk; restore production values afterward.

For a runtime Shiny interruption, stop the service with `sudo systemctl stop motus-shiny.service` while the supervised kiosk is running, then start it with `sudo systemctl start motus-shiny.service`. Expect the connecting splash, browser termination, readiness wait and automatic browser relaunch. Firefox (manual diagnostics) is not supervised: it may show a grey page after Shiny stops, and requires manual refresh after restart. Existing systemd Restart=always / RestartSec=10 handles unexpected process exits, not deliberate stops or hangs. No separate recovery server, port 8082, redirect changes, proxy or automatic reboot is installed. The browser-native error page can still appear in exceptional cases.

For rollback, inspect the original `autostart.pre-motus-v020` backups in `/etc/xdg/labwc/` and the kiosk user's `.config/labwc/`; restore only reviewed backups with `sudo cp -a`. If no prior kiosk file existed, inspect and remove only the newly installed kiosk autostart or restore direct `/bin/OpenKiosk &`. Check shell syntax before rebooting. A zero exit indicates normal termination, not proof of authentication. Manually relaunched browsers are not supervised. HTTP unavailability triggers browser recovery but does not restart Shiny. A browser hang or application failure that still returns HTTP 200 is not independently detected. SSH remains the administrative recovery path.

## Shared R library and power management (v022)

The prepare phase creates the `motus-r` group with admin and the configured kiosk account, and applies group write access, setgid and default ACL inheritance on `/opt/motus/R-library`. Both accounts use the same first R library; packages are installed as admin without root privileges. Re-login or reboot to obtain new group membership in existing sessions. Both accounts remain trusted maintenance accounts; neither account nor the shared library should be accessible to the public. Do not run root R against this shared library. Stop Shiny before package maintenance and restart after changes. RStudio is mandatory and has a desktop shortcut for each account.

The activate phase keeps OpenKiosk 115.20.0, corrects vendor package ownership to root:root, checks for writable installation entries, and masks all five systemd sleep targets. Normal shutdown and reboot remain available. No GNOME-specific configuration is applied.

## Security v003

Preserves the v002 keyboard code and baseline directory. Adds kiosk-account-specific panel configuration, removing `netman` and its following `spacing2` token from both widget lists. Missing/empty user configuration inherits the system defaults; other user settings are retained. Existing `.pre-motus` backup is adopted when available; original panel data is recorded in the root-owned baseline manifest. The system panel is untouched. The panel is replaced as the kiosk account; a reboot is still required to load the configuration. The script enumerates Wi-Fi profiles by UUID and type, changes retry count only for autoconnect-enabled Wi-Fi profiles, records previous retry values in `wifi-retries-baseline.tsv`, leaves disabled profiles and Ethernet alone, and never reads or changes passwords. Profiles added later require rerunning the configuration. No NetworkManager restart or reboot is initiated. If a step fails, earlier staged changes may remain; inspect output, correct the issue and rerun. This is not a transactional installer or account migration tool.

## Validation and limitations

See VALIDATION_RESULTS.txt (included in the versioned archive). Local syntax and mocked/fixture tests only; no actual system configuration was changed by the validation utility. The earlier manual Wi-Fi security tests on motus passed: netman absent, radio recovery in six seconds, invalid temporary profile failed without visual dialog or credential exposure, valid profile restored in five seconds, and reboot persistence. Integrated v003 configuration and reboot persistence passed on the v016 fresh-card installation using `motus-user`; physical security tests, external access-point interruption, banner recovery after apparent Motus outage, v022 fresh-card installation and extended soak remain open. Retry count zero removes the normal finite retry limit but is not a guarantee against all failure modes. See the v036 guide and changelog for outstanding qualification requirements.
