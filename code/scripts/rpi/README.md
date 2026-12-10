# MOTUS_KIOSK Raspberry Pi 5 — v017 installer — pre-release

December 9, 2026. **Pre-release for fresh-card qualification.** GitHub is the installation source; the archive is for release tracking. See Installation Guide v031 for the complete procedure. Do not install from an extracted ZIP or overwrite a working repository. The v017 changes must first be committed to GitHub.

## Repository layout

All `Rpi5-` installation and maintenance files are tracked in `code/scripts/rpi/`, including `soaktest/`. Windows scripts are managed separately. `Rpi5-BuildCache.sh` (v1.3) resolves the project root three levels above its script directory. Update old scheduled paths explicitly; no cron entry is installed automatically.

## Fresh installation sequence

Boot Raspberry Pi OS 64-bit Trixie as `admin`. Confirm SSH and network access, and install the bootstrap dependencies:

```bash
sudo apt update
```

**APT success criteria (issues #001–002):** `sudo apt update` refreshes package metadata; a message such as `24 packages can be upgraded` is normal and is not a failure. It need not report zero upgrades. Continue with the dependency installation once the update has succeeded without repository errors. Do not manually run a full upgrade here; the installer `update` phase handles it.

If APT reports a lock held by `packagekitd`, inspect the reported PID and `systemctl status packagekit.service`. Allow any active package transaction to finish. If PackageKit is idle but holding the lists lock, temporarily stop it:

```bash
sudo systemctl stop packagekit.service
sudo apt update
```

Retry the bootstrap dependency installation after a successful update. Never delete lock files, kill an active package manager, or disable PackageKit permanently. If a different process holds the lock, wait for that process to finish. If the lock persists, stop and investigate rather than proceeding. The same procedure applies if the installer later encounters a lock. A reboot or desktop activation can start PackageKit again.

Then install the bootstrap tools and verify Avahi:

```bash
sudo apt install -y git curl acl avahi-daemon && \
sudo systemctl enable --now avahi-daemon && \
systemctl is-active avahi-daemon
```

Expected: `active`. Stop on package installation or service errors.

### 1. Obtain the trusted installer from GitHub as admin

GitHub is the source of the installer and application. The repository is public, and the default branch is `main`. No ZIP extraction, SCP transfer or manual staging of scripts is required. Use the revised v017 files after they have been committed to GitHub. A ZIP is retained only as a versioned archive and for transferring source updates to the repository maintainer.

Create a separate admin-owned sparse checkout (the RPi installer tree and Git’s cone-mode ancestor files are checked out; the full application is not duplicated). Run as `admin`, not root. This is a fresh-install procedure; if the destination already exists, stop and review it rather than overwriting it.

```bash
cd "$HOME"
mkdir -p "$HOME/Projects"
(umask 077; git clone --branch main --filter=blob:none --sparse \
    https://github.com/rschramm9/MOTUS_KIOSK.git \
    "$HOME/Projects/MOTUS_KIOSK") && \
chmod 700 "$HOME/Projects/MOTUS_KIOSK" && \
git -C "$HOME/Projects/MOTUS_KIOSK" sparse-checkout set code/scripts/rpi && \
cd "$HOME/Projects/MOTUS_KIOSK/code/scripts/rpi" && \
git log -1 --oneline
```

If any command fails, stop before continuing. Confirm the current directory is the admin checkout's `code/scripts/rpi/`, inspect the installer files and record the full commit ID for qualification. The directory must not be writable by the kiosk account. Do not use a kiosk-owned script for a privileged installation operation.

```bash
pwd
ls -l Rpi5-*.sh Rpi5-OpenKiosk.cfg
git status --short
git rev-parse HEAD
```

Expected: a clean Git status. Review the commit and scripts before granting sudo access. Invoke shell scripts with `bash`; this works whether or not the executable bit was set when the file was committed.

### 2. Select and create the kiosk account

In the same admin checkout directory, run:

```bash
bash Rpi5-SetupKioskAccount.sh
```

Press Enter for `MOTUS_USER`, or choose a distinct kiosk username (e.g. `FIELD_KIOSK` for qualification). The script creates the account if necessary, saves the root-owned `/etc/motus-kiosk/install.conf`, and installs the shared helper at `/usr/local/lib/motus-kiosk/Rpi5-InstallCommon.sh`. It does not rename an existing account. The password is set during `prepare`, not here.

Load account variables with:

```bash
source /usr/local/lib/motus-kiosk/Rpi5-InstallCommon.sh
motus_load_config && printf 'User=%s\nHome=%s\nProject=%s\n' \
    "$KIOSK_USER" "$KIOSK_HOME" "$APP_DIR"
```

### 3. Clone the complete application as the configured kiosk account

Only if the preceding commands succeeded, create a separate full checkout from GitHub under the kiosk account. Do not clone over an existing repository or run Git as root. Both accounts use the same repository and branch; neither copies installer files from the other.

```bash
sudo -H -u "$KIOSK_USER" mkdir -p "$KIOSK_HOME/Projects" && \
sudo -H -u "$KIOSK_USER" git -C "$KIOSK_HOME/Projects" \
    clone --branch main https://github.com/rschramm9/MOTUS_KIOSK.git \
    "$APP_DIR" && \
sudo setfacl -m u:admin:--x "$KIOSK_HOME" "$KIOSK_HOME/Projects" && \
sudo setfacl -R -m u:admin:rX "$APP_DIR"
```

Stop if the clone or ACL commands fail. Compare the two committed revisions and verify that the installer subdirectory is clean in both checkouts:

```bash
motus_check_install_revision "$PWD"
```

Expected: `Installer and application Git revision:` followed by one matching commit ID. The installer phases repeat this check. Local application data (including the subsequently generated `startup.cfg`) need not be clean; the check is scoped to the installation script directory. If `main` moved between clones, review the new revision, bring the two clean checkouts to the same approved revision using Git (fast-forward only), and repeat the check. Do not pull changes during an installation or overwrite uncommitted work. Record the approved full commit ID in the qualification log.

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

Prepare installs Firefox or ESR and creates Firefox desktop shortcuts for both accounts. Complete the guide's mandatory manual Shiny and Firefox test: load `motus_load_config` after sourcing the shared helper in each new terminal. Run Shiny as the configured kiosk account and stop the manual process. Return to the trusted admin checkout:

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

Restart OpenKiosk and verify status panel suppression. For BuildCache, use `bash code/scripts/rpi/Rpi5-BuildCache.sh` from the kiosk checkout. For optional soak setup and privileged security maintenance, use the trusted admin-owned checkout. See v031 for details.

## Security v003

Preserves the v002 keyboard code and baseline directory. Adds kiosk-account-specific panel configuration, removing `netman` and its following `spacing2` token from both widget lists. Missing/empty user configuration inherits the system defaults; other user settings are retained. Existing `.pre-motus` backup is adopted when available; original panel data is recorded in the root-owned baseline manifest. The system panel is untouched. The panel is replaced as the kiosk account; a reboot is still required to load the configuration. The script enumerates Wi-Fi profiles by UUID and type, changes retry count only for autoconnect-enabled Wi-Fi profiles, records previous retry values in `wifi-retries-baseline.tsv`, leaves disabled profiles and Ethernet alone, and never reads or changes passwords. Profiles added later require rerunning the configuration. No NetworkManager restart or reboot is initiated. If a step fails, earlier staged changes may remain; inspect output, correct the issue and rerun. This is not a transactional installer or account migration tool.

## Validation and limitations

See VALIDATION_RESULTS.txt (included in the versioned archive). Local syntax and mocked/fixture tests only; no actual system configuration was changed by the validation utility. The earlier manual Wi-Fi security tests on motus passed: netman absent, radio recovery in six seconds, invalid temporary profile failed without visual dialog or credential exposure, valid profile restored in five seconds, and reboot persistence. Integrated v003 configuration and reboot persistence passed on the v016 fresh-card installation using `motus-user`; physical security tests, external access-point interruption, banner recovery after apparent Motus outage, v017 fresh-card installation and extended soak remain open. Retry count zero removes the normal finite retry limit but is not a guarantee against all failure modes. See the v031 guide and changelog for outstanding qualification requirements.
