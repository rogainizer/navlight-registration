# Navlight Registration

Navlight is a Windows desktop registration system for a rogaine event. It uses a shared MySQL database on the local network so multiple client PCs can work against the same event data.

When a new team is saved with assigned tags, it is marked registered. If no team members are supplied, a member with the team name is added automatically.
If another user has already taken its team number, the Add Team dialog retries once with the next number and reports the change. If that number is also taken, the save fails so you can choose a number and retry.

In Registration and Tag Assignment, press **Alt+T** to activate **Assign Tag** when it is available.

## Install options

- `HostAndClient`: installs the desktop app and a local MySQL database on the host PC
- `SingleUser`: installs the desktop app and a local MySQL database on one PC with no router setup
- `ClientOnly`: installs only the desktop app and connects to the host PC over the local network

## Before you install

- Windows is required
- all PCs should be on the same local network
- all PCs should be able to resolve the host computer name to its current address on the local network
- a DHCP reservation is optional when hostname resolution updates reliably, but is recommended if the network does not provide dependable name resolution

Navlight does not change the PC network configuration during install. Hostname-based database connections do not require a fixed IP address, but the client PCs must resolve the configured host name to the host reliably.

The host firewall helper currently limits inbound MySQL traffic to `192.168.1.0/24` on the selected network interface. Ensure the host and client PCs use that subnet.

For `SingleUser` installs, no router or network host setup is required. The app and MySQL database are installed on the same PC and the app connects to `localhost`.

## Download the installer

Download the installer bundle from GitHub Releases:

- https://github.com/rogainizer/navlight-registration/releases

The release ZIP asset name includes the version, for example `navlight-registration-v1.0.0-win-x64.zip`.

Alternatively, run the downloader from this repository or an extracted release bundle:

```powershell
powershell -ExecutionPolicy Bypass -File .\Download-LatestInstall.ps1
```

It downloads the latest non-prerelease Windows installer EXE to the current working folder. Run the downloaded EXE to install Navlight. Use `-OutputDirectory "C:\some\folder"` to choose another folder. An existing file is not overwritten. Internet access is needed for the download, but not for running Navlight on the event network.

After extracting the ZIP, the preferred installer is `navreg-installer.exe`, which uses standard Windows dialogs and does not require running PowerShell during install.

The EXE and `install-navlight-gui.ps1` now install in SingleUser mode only. They ask only for the install folder; the local database settings and `root` password are fixed, and MySQL is installed automatically. To install `HostAndClient` or `ClientOnly`, use `install-navlight.ps1` directly with an explicit `-InstallMode`.

When replacing an existing installation, the installer asks for confirmation before deleting its application files, database, and saved event data. Back up any data you want to keep before confirming.

You can also build a single installer EXE from the ZIP:

```powershell
.\build-installer-exe.ps1
```

By default this finds the newest release ZIP in `dist\` and produces an EXE such as `dist\navreg-installer-v1.0.0-win-x64.exe`.

## Host install

Use this on the PC that will hold the shared MySQL database.

1. Download the latest release ZIP from:

	https://github.com/rogainizer/navlight-registration/releases
2. Extract it to a folder.
3. Ensure the client PCs can resolve the host computer name on the local network.
4. Open PowerShell.
5. Run the command-line installer (the EXE and GUI installer are SingleUser-only):

```text
.\install-navlight.ps1 -InstallMode HostAndClient
```

The installer will:

- prompt for the install folder
- use the host computer name by default, or allow you to enter the name clients should use
- show current network details and verify that the configured host name resolves to this PC
- use the embedded MySQL package automatically
- install the app and database files
- install the sample `Entries.xlsx` spreadsheet in the app folder and its `EntryLists` subfolder
- install the sample `entero.csv` import file in the app's `EntryLists` subfolder
- create shortcuts for the app, MySQL start/stop scripts, and **Manage Firewall**

After installing, open Navlight and select **Configuration** from the startup menu. Set the database mode to **Host** on the PC that holds the database, or **Client** on each additional PC. Client mode uses the host computer name you enter. Select **Update** to apply the mode and restart or connect to the database.
The host app connects to its own database through IPv4 loopback; clients continue to use the host computer name.
The Configuration dialog also displays the installed app version.

For older installations without an `InstallationMode` setting, the app defaults to Single User. Select the correct mode from the startup **Configuration** option after updating the app. Do not overwrite an existing installation unless you have backed up its database and event data; confirming an overwrite permanently removes them.

### Run an isolated multi-user host

With the app set to **Host**, Navlight starts the local database and opens a temporary, scoped firewall rule. Confirm the Windows administrator prompt and choose the host network interface if asked. The helper manages only the firewall rule; Navlight manages MySQL. The helper closes the rule when Navlight exits Host mode or closes. Normally, the app launches this helper automatically; run it directly only for troubleshooting while Navlight is open in Host mode.

```powershell
powershell -ExecutionPolicy Bypass -File "C:\path\to\NavlightRegistration\Database\ManageFirewall.ps1"
```

The helper leaves the network profile unchanged and allows TCP access only from `192.168.1.0/24` on the selected interface to the installed MySQL executable. Navlight creates or grants the persistent remote `root`@`%` account using the configured root password; the helper does not change MySQL accounts or app settings. Any device on the allowed subnet can attempt to connect.

Keep the elevated PowerShell window open while Navlight is in Host mode. When finished, exit Navlight or change its mode; the database is stopped by the app and the helper removes its temporary firewall rule. If the window is forcibly closed or the computer loses power, check for a leftover `NavlightMultiUserMySQL-*` firewall rule.

If an older version of the script left its port-named firewall rule behind, remove it from an Administrator PowerShell window, substituting your configured port if it is not 3306:

```powershell
Remove-NetFirewallRule -Name "NavlightMultiUserMySQL-3306"
```

On each client, set the mode to **Client** and enter the host computer name. The configured database port and name, user `root`, and host root password must match. The installer defaults the password to `root`. **Root has full database administration privileges, and connections are not encrypted.** Use only a trusted network, and do not forward the database port from the router. A previously created `navlight` account is not removed automatically.

The startup Configuration window also sets **Navlight Folder**, the default folder for Admin exports, and **Entry Folder**, the default folder for Admin imports. Both folders must exist when you apply the configuration.
In Client mode, Admin's **Clear Database**, **Navlight Export**, and **Entry Load** actions are disabled. Use the host or Single User mode for these actions.

### Diagnose a client connection

On the client PC, open PowerShell and run the installed diagnostic (replace the path with your installation folder):

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "C:\path\to\NavlightRegistration\Navlight.Registration.App\Diagnose-NavlightClient.ps1"
```

For an existing installation without the script, copy `Diagnose-NavlightClient.ps1` to the client and pass `-SettingsPath "C:\path\to\NavlightRegistration\Navlight.Registration.App\appsettings.json"`. It checks the configured server, network profile, DNS and TCP port without displaying the password. If `mysql.exe` is available on the client, it also tests authentication and database access; otherwise it explicitly reports that login was not tested. Supply `-MySqlClientPath "C:\path\to\mysql.exe"` to use a specific client. Review IP addresses and usernames before sharing the output.

## Single user install

Use this when the app and database will both run on one PC and no other client PCs need to connect.

The installer uses the local database account `root` with password `root`. Keep this setup local to the PC and do not expose its MySQL port to the network.
Single-user connections use IPv4 loopback even when the configured server is `localhost`, matching the local MySQL listener.
Navlight reuses the single-user MySQL instance it started; an unrelated process using the database port is still rejected.

1. Download the latest release ZIP from:

	https://github.com/rogainizer/navlight-registration/releases
2. Extract it to a folder.
3. Open PowerShell.
4. Run:

```text
navreg-installer.exe
```

Alternative GUI script path:

```powershell
powershell -ExecutionPolicy Bypass -File .\install-navlight-gui.ps1
```

Or run directly in command-line mode:

```powershell
powershell -ExecutionPolicy Bypass -File .\install-navlight.ps1 -InstallMode SingleUser
```

The installer will:

- prompt for the install folder
- install the app and local MySQL database on the same PC
- configure the app to connect to `localhost`
- use the embedded MySQL package automatically
- install the sample `Entries.xlsx` spreadsheet in the app folder and its `EntryLists` subfolder
- install the sample `entero.csv` import file in the app's `EntryLists` subfolder
- create shortcuts for the app and MySQL start/stop scripts
- create a **Manage Firewall** shortcut

## Client install

Use this on every additional PC that should connect to the host database.

1. Download the latest release ZIP from:

	https://github.com/rogainizer/navlight-registration/releases
2. Extract it to a folder.
3. Open PowerShell.
4. Run the command-line installer (the EXE and GUI installer are SingleUser-only):

```text
.\install-navlight.ps1 -InstallMode ClientOnly
```

The installer will prompt for:

- the install folder
- the host computer name
- the embedded MySQL package is used automatically

The sample `Entries.xlsx` spreadsheet is installed in the app folder, and `entero.csv` is installed in its `EntryLists` subfolder.
The installer also creates a **Manage Firewall** shortcut.

## Notes

- the default install folder is `.\NavlightRegistration`
- elevation is only needed if you choose a protected folder such as `Program Files`
- the app creates shortcuts in the current user's Desktop and Start Menu
- replacing an installation permanently deletes its application files, database, and saved event data after confirmation; back up anything you want to keep
- `EntryLists\entero.csv` is replaced on reinstall; save any changes elsewhere
- the installer asks Windows to refresh its icon cache after updating shortcuts

## Build a release package

If you are building the installer bundle locally from source, run this from the repository root:

```powershell
.\build-release.ps1 -Configuration Release
```

This creates a versioned ZIP such as `dist\navlight-registration-v1.0.0-win-x64.zip`.
The app's Configuration dialog displays the same release version.

## Build a single installer EXE

After the ZIP exists, build the EXE wrapper:

```powershell
.\build-installer-exe.ps1
```

Optional parameters:

- `-BundleZipPath` to choose a specific ZIP
- `-OutputExePath` to set the EXE output path

The EXE launches `navreg-installer.exe` first and falls back to script installers if needed. All paths support `ClientOnly`, `HostAndClient`, and `SingleUser` modes, and the installer uses the embedded MySQL package automatically.

## Create a GitHub release

This repository includes a manually triggered GitHub Actions workflow named `Release Package`.

From GitHub Actions:

1. open `Release Package`
2. click `Run workflow`
3. enter a tag such as `v1.0.0`
4. enter a release name such as `Navlight v1.0.0`

That workflow builds a versioned ZIP such as `navlight-registration-v1.0.0-win-x64.zip` and attaches it to the GitHub release.