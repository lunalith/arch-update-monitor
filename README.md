# Arch Update Monitor — Arch Linux, Plasma 6

Check for updates from the official Arch repositories, the AUR, and both system
and user Flatpak installations. A failed check is reported separately from an
empty update list.
The package list uses local application icons when available and a generic
package icon otherwise.

By default the widget follows the Plasma session language, with English as the
fallback. To override it for a single widget, open **Configure → General →
Widget language**, select English, German, Spanish, French, or Polish, and
click **Apply**. This changes the widget and its update helper without
restarting Plasma. The settings dialog, widget picker, and raw output from
package managers and system services are not affected.

The widget also follows Plasma's accent color by default. To change it for one
widget, open **Configure → General → Accent color**, pick a color, and click
**Apply**. Use **Use Plasma color** to follow the system accent again.

Releases `0.x` are betas. The historical `2.x` releases were alphas and their
tags remain available. The first stable release will be `1.0.0`.

## Install

### Signed Arch packages

The `[lunalith-beta]` repository provides two packages signed by the maintainer.
Download the public key and inspect its full fingerprint:

```bash
curl -fLO https://lunalith.github.io/arch-update-monitor/lunalith-beta.gpg
gpg --show-keys --fingerprint lunalith-beta.gpg
```

The expected fingerprint is `CD51 FDA7 82BE 2171 D8DC F0B4 B160 F4C4 824C 83F0`.
Compare it with an independent, trusted source before trusting the key. After
verification:

```bash
sudo pacman-key --add lunalith-beta.gpg
sudo pacman-key --lsign-key CD51FDA782BE2171D8DCF0B4B160F4C4824C83F0
```

At the end of `/etc/pacman.conf`, **after the official repositories**, add:

```ini
[lunalith-beta]
SigLevel = Required TrustedOnly
Server = https://lunalith.github.io/arch-update-monitor/beta
```

Install the widget with `sudo pacman -Syu arch-update-monitor`. Include
`arch-update-monitor-system` in that command if you also want to run pacman
inside the widget or schedule unattended updates. Installation does not enable
the timer. Future betas arrive through `sudo pacman -Syu`. If you previously
installed from a ZIP, follow the [migration steps](#migrate-from-a-zip-installation).

### Widget only: ZIP or `.plasmoid`

Download the appropriate asset from
[GitHub Releases](https://github.com/lunalith/arch-update-monitor/releases).
Extract the ZIP, open the `arch-update-monitor-*` directory and run
`bash install.sh` **without `sudo`** from your Plasma account. Alternatively,
install the standalone `.plasmoid` through Plasma's widget picker or run
`kpackagetool6 -t Plasma/Applet -i ./arch-update-monitor-VERSION.plasmoid`.

The manual installation requires Arch Linux, Plasma 6, `kpackage`, `plasma5support`,
`kirigami`, `python`, `pacman-contrib`, `konsole`, `procps-ng`, `polkit` and
`util-linux`. To update pacman and AUR packages in Konsole, you also need `sudo`
and a configured Timeshift. `paru` and Flatpak are optional.

Add **System Updates** from Plasma's widget picker. New installations use
`org.lunalith.updatemonitor`; the ZIP installer keeps the legacy
`org.patryk.updatemonitor` ID if that's the one already installed.
`bash install.sh --new-widget` installs the new ID alongside the old one.
After updating, run `systemctl --user restart plasma-plasmashell.service`
to reload the widget. To remove a manually installed widget, run
`kpackagetool6 -t Plasma/Applet -r org.lunalith.updatemonitor` (use the legacy
ID instead if applicable).

**Neither asset installs system services.** The built-in GitHub updaters
and privileged ZIP installer have been retired. Updating the widget alone
does not replace legacy services or remove their old updater from disk.
Do not use **Update services** or automatic widget updates from older releases.

## Manual updates

Click a package row to see its available version and locally installed metadata.
The details for official Arch packages are read-only. For AUR and Flatpak,
**Update this package** targets the selected package or Flatpak ref. Updating
one AUR package still runs a full `pacman -Syu` before the AUR stage.

- **Update all** runs pacman and Flatpak in the widget if the system package
  is installed, or opens Konsole for a full update with AUR review.
- **Update source** updates the selected group. Official packages cannot be
  updated individually because Arch does not support partial upgrades.
- **Update Flatpak** covers system and user installations. You can update
  individual AUR packages or Flatpaks from their rows. AUR updates always
  follow a full `pacman -Syu`.

Flatpak progress appears in the widget. Updating pacman there requires the
system package and KDE authorization; this mode does not ask interactive
package questions. Choose Konsole to answer prompts, review AUR changes, or
update without the system service. **Journal** opens the scheduled update
log. Set `NO_COLOR=1` to disable the widget helper's terminal colors.

The updater requests a daily (`D`) Timeshift snapshot with no description
before updating pacman. If the snapshot fails, package installation does
not start. Set the retention in Timeshift under **Settings → Schedule →
Daily**. Older snapshots described as `auto-update …` or `manual-update …`
may be skipped by rotation.

A logind inhibitor blocks ordinary shutdown and restart while pacman runs
(including initramfs hooks) and during the AUR stage. It does not protect
against a forced reboot. The widget never removes `db.lck`: it warns when
the file exists but no pacman process was found.

Pacman runs with `LC_ALL=C` so the updater can detect its error messages
regardless of session language. A reported error counts as failure even when
pacman exits with status zero. Packages may already have been installed:
check the log and the initramfs build before restarting. The updater does
not reboot, remove orphaned packages, or merge `.pacnew` files. You can
review the latter with `sudo pacdiff`.

## Optional scheduling

Install `arch-update-monitor-system`, then set `UPDATE_UID` in
`/etc/arch-auto-update.conf` to the UID of the account that should run
scheduled updates (`id -u` on that account). Updates started inside the
widget do not need `UPDATE_UID`. Review and merge any `.pacnew` files pacman
creates. To let the widget read the in-panel pacman log, add your account to
the `arch-update-monitor` group and sign out and back in. Group membership
grants log access, not update authorization.

Choose **Enable…** and confirm the KDE authorization dialog. The timer runs
pacman and Flatpak daily between 13:00 and 13:45 and can catch up on a missed
run. AUR stays manual. Disabling the timer does not interrupt an active run
or disable manual updates.

The service skips a run if a manual widget update is already active for the
configured account. Timeshift preparation has a timeout, but there is no
service-wide timeout that can kill a running pacman transaction.

```bash
systemctl list-timers arch-auto-update.timer
journalctl -u arch-auto-update.service -n 200
```

## Migrate from a ZIP installation

Wait for all updates to finish. If migrating services, stop and disable the
old timer. Before installing the packages, move the old
`arch-auto-update.service`, `arch-update-panel.service`, and
`arch-auto-update.timer` out of `/etc/systemd/system/`; otherwise they will
override the packaged versions. Keep `/etc/arch-auto-update.conf`.
After installation, run `systemctl show -p FragmentPath` for each of those
units and check that they now come from `/usr/lib/systemd/system/`. Re-enable
the timer only if you want scheduled updates. Once the migration is verified,
an administrator can retire `/usr/local/lib/arch-update-monitor/system-update`,
its old `release-key.gpg`, and unused copies of legacy commands in
`/usr/local/bin/`.

Move the old `org.lunalith.updatemonitor` directory out of
`~/.local/share/plasma/plasmoids/` (or the equivalent under `$XDG_DATA_HOME`)
and restart Plasma. Keeping the same ID preserves the widget's placement and
settings. If your old widget used `org.patryk.updatemonitor`, add the new
widget to the panel manually; it is a separate ID.

## Contribute a translation

English is the source language. To add a language, copy `translations/pl.po`
to `translations/<locale>.po`, set its language and plural rules, and replace
the Polish `msgstr` entries with your translations. Leave untranslated entries
empty so they fall back to English. Keep KDE placeholders (`%1`, `%2`) and
Python placeholders (`{code}`, `{source}`, etc.) intact.

Translate the name and description in the widget's `metadata.json` as well,
using `Name[<locale>]` and `Description[<locale>]`. The build compiles every
PO catalog with `msgfmt --check` and includes it in the ZIP, `.plasmoid`, and
Arch widget package. Preview with your language selected in Plasma; sign out
and back in after changing the session language.

## Build and release

With Python and GNU gettext installed:

```bash
python3 -B -m unittest discover -s tests
python3 build_zip.py
python3 build_zip.py --plasmoid
```

The ZIP contains only the unprivileged installer and widget files for both
widget IDs. The standalone `.plasmoid` uses the current ID.

On Arch with `base-devel` and the build dependencies in
`packaging/arch/PKGBUILD`, run `bash packaging/arch/build.sh --sign`
(optionally add `--key KEY_ID`). `makepkg` verifies the local source archive,
runs the tests, and writes packages and `.sig` files to `dist/arch/`. To
build an already published version, run `makepkg` from its tagged checkout's
`packaging/arch/` directory. That recipe verifies the SHA-256 of the source
archive downloaded from GitHub.

`arch-update-monitor` installs the widget under `/usr/share/plasma/plasmoids/`.
`arch-update-monitor-system` installs optional systemd units without starting
or enabling them. Both use `epoch=1` so pacman upgrades historical `2.x`
alpha installations. Install local packages with `sudo pacman -U`. If pacman
does not trust the signature, verify the maintainer's key through an
independent channel before adding it to your keyring. Do not disable
signature verification.

For a release, update `KPlugin.Version` in `metadata.json` and `pkgver` in
`packaging/arch/PKGBUILD`. Generate the reproducible source TAR with
`bash packaging/arch/source.sh`, update the recipe's source checksum, and
regenerate `.SRCINFO` with `makepkg --printsrcinfo`. Push the matching tag
(for example, `v0.2.0`). GitHub Actions verifies the version and checksum
and publishes the ZIP, `.plasmoid`, and AUR source TAR. It marks `0.x`
releases as prereleases.

To publish a new beta to pacman, build and sign both packages from the same
release, then run:

```bash
bash packaging/arch/repo.sh OUTPUT_DIR KEY_FINGERPRINT WIDGET_PACKAGE SYSTEM_PACKAGE
```

The script verifies the package signatures and signs the repository database.
In a separate `gh-pages` worktree, copy the new packages, signatures, and
databases from `OUTPUT_DIR`. Keep the previous package files for clients
that still have an older database. Commit and push `gh-pages`. The private
key stays local.

License: GPL-3.0-or-later. See `LICENSE.txt`.
