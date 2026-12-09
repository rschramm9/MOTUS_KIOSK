# MOTUS_KIOSK Raspberry Pi 5 — v015 installation bundle — pre-release

December 8, 2026. **Pre-release for fresh-card qualification.** Based on development checkpoint 2; no deployed Pi or Git repository modified. See the accompanying v029 installation guide in `docs/`.

## Repository layout

The contents of this folder belong in `MOTUS_KIOSK/code/scripts/rpi/`, including the `soaktest/` subfolder. Windows scripts are managed separately by the repository maintainer. The BuildCache wrapper is now `Rpi5-BuildCache.sh` (header v1.3), and resolves the project root three levels above its script directory. Existing cron entries referencing the old wrapper path must be updated explicitly; this bundle does not install cron entries.

## Fresh installation sequence (draft)

Extract the archive in an admin-owned directory, not over an existing checkout. Review the files. From the extracted `MOTUS_KIOSK/code/scripts/rpi/` directory, as admin without sudo, execute `bash Rpi5-SetupKioskAccount.sh` before Git bootstrap. Press Enter for MOTUS_USER, or choose a distinct kiosk username. The root-owned `/etc/motus-kiosk/install.conf` and installed common helper record and resolve the identity. Do not rename an existing kiosk through this procedure.

Load account variables with:

```bash
source /usr/local/lib/motus-kiosk/Rpi5-InstallCommon.sh
motus_load_config && printf 'User=%s\nHome=%s\nProject=%s\n' "$KIOSK_USER" "$KIOSK_HOME" "$APP_DIR"
```

Only if that succeeds, install Git and ACL utilities and clone the repository as the configured account:

```bash
sudo apt install -y git acl
sudo -H -u "$KIOSK_USER" mkdir -p "$KIOSK_HOME/Projects"
# Only on a fresh checkout, when APP_DIR does not yet exist:
sudo -H -u "$KIOSK_USER" git clone https://github.com/rschramm9/MOTUS_KIOSK.git "$APP_DIR"
sudo setfacl -m u:admin:--x "$KIOSK_HOME" "$KIOSK_HOME/Projects"
sudo setfacl -R -m u:admin:rX "$APP_DIR"
```

Until the new repository layout is committed, stage the reviewed installer files in the checkout using the kiosk account; keep the trusted admin-owned extraction for executing installer phases. From the extracted rpi directory:

```bash
sudo -H -u "$KIOSK_USER" mkdir -p "$APP_DIR/code/scripts/rpi/soaktest"
# The archive should remain readable to admin; stream files without requiring
# kiosk access to admin's parent directories.
for f in Rpi5-*.sh Rpi5-OpenKiosk.cfg Rpi5-ValidateDevelopment.py README.md; do
    sudo -H -u "$KIOSK_USER" tee "$APP_DIR/code/scripts/rpi/$f" < "$f" >/dev/null || break
done
for f in soaktest/*; do
    sudo -H -u "$KIOSK_USER" tee "$APP_DIR/code/scripts/rpi/$f" < "$f" >/dev/null || break
done
sudo -H -u "$KIOSK_USER" chmod +x "$APP_DIR"/code/scripts/rpi/*.sh "$APP_DIR"/code/scripts/rpi/soaktest/Rpi5-InstallSoakTest.sh "$APP_DIR"/code/scripts/rpi/soaktest/Rpi5-SoakTest.sh "$APP_DIR"/code/scripts/rpi/soaktest/Rpi5-SoakDiagnostics
```

Review staging results before continuing. This is a fresh-install-only procedure: do not overwrite a newer checkout's files. If the exact v015 files are already committed, staging is unnecessary; verify the checkout matches this bundle. Continue the existing update/reboot, prepare/manual Shiny checkpoint, activate and desktop/reboot sequence, running the trusted extracted admin-owned copies of the installers. The desktop installer invokes v003 as root before deliberate reboot. After first OpenKiosk launch, use authenticated exit and run `bash code/scripts/rpi/Rpi5-PatchOpenKioskStatusPanel.sh` from the project root as the configured kiosk user (not root). Restart OpenKiosk. Do not patch a live profile.

## Security v003

Preserves the v002 keyboard code and baseline directory. Adds kiosk-account-specific panel configuration, removing `netman` and its following `spacing2` token from both widget lists. Missing/empty user configuration inherits the system defaults; other user settings are retained. Existing `.pre-motus` backup is adopted when available; original panel data is recorded in the root-owned baseline manifest. The system panel is untouched. The panel is replaced as the kiosk account; a reboot is still required to load the configuration. The script enumerates Wi-Fi profiles by UUID and type, changes retry count only for autoconnect-enabled Wi-Fi profiles, records previous retry values in `wifi-retries-baseline.tsv`, leaves disabled profiles and Ethernet alone, and never reads or changes passwords. Profiles added later require rerunning the configuration. No NetworkManager restart or reboot is initiated. If a step fails, earlier staged changes may remain; inspect output, correct the issue and rerun. This is not a transactional installer or account migration tool.

## Validation and limitations

See VALIDATION_RESULTS.txt. Local syntax and mocked/fixture tests only; no actual system configuration was changed by the validation utility. The earlier manual Wi-Fi security tests on motus passed: netman absent, radio recovery in six seconds, invalid temporary profile failed without visual dialog or credential exposure, valid profile restored in five seconds, and reboot persistence. Those tests do not qualify the new v003 implementation. External access-point interruption, Wi-Fi-only offline banner recovery, fresh SD card alternate account installation, and extended soak remain open. Retry count zero removes the normal finite retry limit but is not a guarantee against all failure modes. See the v029 guide and changelog for outstanding qualification requirements.
