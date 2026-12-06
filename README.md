# Navlight Registration

Navlight is a Windows desktop registration system for a rogaine event. It uses a shared MySQL database on the local network so multiple client PCs can work against the same event data.

## Install options

- `HostAndClient`: installs the desktop app and a local MySQL database on the host PC
- `SingleUser`: installs the desktop app and a local MySQL database on one PC with no router setup
- `ClientOnly`: installs only the desktop app and connects to the host PC over the local network

## Before you install

- Windows is required
- all PCs should be on the same local network
- if you are installing `HostAndClient`, the host PC should have a DHCP reservation configured on the router so its IP address stays stable
- `HostAndClient` and `ClientOnly` default to database host `192.168.1.110`; change it if the host uses a different reserved IP address or hostname

Navlight does not change the PC network configuration during install. For a host install, create the router DHCP reservation first and confirm it in the installer. Reserve `192.168.1.110` for the host only if it is valid and available on your router's subnet.

For host installs, the installer checks that the configured address belongs to this PC, without relying on ping. If it does not, choose the current address of the network used by the clients. The check cannot verify that a router reservation exists or that clients can reach the host.

For `SingleUser` installs, no router or network host setup is required. The app and MySQL database are installed on the same PC and the app connects to `localhost`.

To see the current host PC IPv4 and MAC address for the reservation, you can run:

```powershell
powershell -ExecutionPolicy Bypass -File .\get-dhcp-reservation-info.ps1
```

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

`install-navlight-gui.ps1` and `install-navlight.ps1` are still included for compatibility and command-line automation.

You can also build a single installer EXE from the ZIP:

```powershell
.\build-installer-exe.ps1
```

By default this finds the newest release ZIP in `dist\` and produces an EXE such as `dist\navreg-installer-v1.0.0-win-x64.exe`.

The ZIP also includes `get-dhcp-reservation-info.ps1`, which prints the current adapter, IPv4 address, gateway, and MAC address to use when creating the router DHCP reservation for the host PC.

## Host install

Use this on the PC that will hold the shared MySQL database.

1. Download the latest release ZIP from:

	https://github.com/rogainizer/navlight-registration/releases
2. Extract it to a folder.
3. Make sure the router DHCP reservation is already configured for this PC.
4. Open PowerShell.
5. Run:

```text
navreg-installer.exe
```

Alternative GUI script path:

```powershell
powershell -ExecutionPolicy Bypass -File .\install-navlight-gui.ps1
```

Or run directly in command-line mode:

```powershell
powershell -ExecutionPolicy Bypass -File .\install-navlight.ps1 -InstallMode HostAndClient
```

The installer will:

- prompt for the install folder
- prompt for the host IP address or hostname that other PCs should use
- show the current adapter, IPv4 address, and MAC address to help confirm the router reservation
- ask you to confirm that the DHCP reservation already exists
- verify that the configured host address belongs to this PC before continuing
- use the embedded MySQL package automatically
- install the app and database files
- install the sample `Entries.xlsx` spreadsheet in the app folder and its `EntryLists` subfolder
- install the sample `entero.csv` import file in the app's `EntryLists` subfolder
- create shortcuts for the app, MySQL start/stop scripts, and the multi-user host server

When the install completes, the host PC is the database server that all client PCs should use.

If the host app cannot connect to its database at startup, it offers to start the existing local database in single-user mode. This requires confirmation, uses the same local data, and accepts connections only from the host PC. Stop any database already using the configured port first. The saved host address is not changed; restart the app to try the host connection again. The database started by the app is stopped when the app exits.

Existing host installations created before this feature must have `"InstallationMode": "HostAndClient"` added as a top-level property in their app folder's `appsettings.json` after updating the app. Preserve the existing `Database` settings. Do not uninstall the existing database to enable this feature: the Windows installer's uninstall step removes database files.

### Run an isolated multi-user host

After installing `HostAndClient` and reserving the host's IP address on the router, close Navlight Registration and stop any existing MySQL server on the configured port. Launch **Navlight Start Multi-User Host** from the desktop or Start menu and confirm the Windows administrator prompt. Alternatively, open PowerShell as Administrator and run the script from the installed `Database` folder:

```powershell
powershell -ExecutionPolicy Bypass -File "C:\path\to\NavlightRegistration\Database\StartMultiUserHostServer.ps1"
```

The script selects the network matching the configured host address, or asks you to select one if it cannot identify it. It leaves the network profile unchanged, starts MySQL, creates a temporary remote `root` account using the host's root password, and temporarily allows TCP access from `192.168.1.0/24` on the selected interface to the installed MySQL executable. Any device on that subnet can attempt to connect. The script temporarily configures the host app to use `localhost`.

Keep the PowerShell window open while the apps are in use. When finished, close Navlight on both PCs and press Enter in that window. The script removes its firewall rule and temporary remote root account, stops its MySQL server, and restores the host app's original database server setting. Close the PowerShell window after the script finishes. Existing accounts and firewall rules are not changed; in particular, a rule created by the older `SetupMultiUserHost.ps1` must be removed separately. If a remote `root` account already exists, the script stops rather than changing it. Closing the window forcibly or a power failure can prevent cleanup; check the remote root account, firewall, and host app settings if that happens.

If you previously ran the older script, remove its rule from an Administrator PowerShell window, substituting your configured port if it is not 3306:

```powershell
Remove-NetFirewallRule -Name "NavlightMultiUserMySQL-3306"
```

Install the client as `ClientOnly`, using the host's reserved IP, configured database port and name, user `root`, and the host's root password. Update existing clients that use `navlight` to use these root credentials. **Root has full database administration privileges, and connections are not encrypted.** Use a strong root password, keep the router disconnected from the internet, and use only a trusted network. Do not forward the database port from the router. A previously created `navlight` account is not removed automatically.

### Diagnose a client connection

On the client PC, open PowerShell and run the installed diagnostic (replace the path with your installation folder):

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File "C:\path\to\NavlightRegistration\Navlight.Registration.App\Diagnose-NavlightClient.ps1"
```

For an existing installation without the script, copy `Diagnose-NavlightClient.ps1` to the client and pass `-SettingsPath "C:\path\to\NavlightRegistration\Navlight.Registration.App\appsettings.json"`. It checks the configured server, network profile, DNS and TCP port without displaying the password. If `mysql.exe` is available on the client, it also tests authentication and database access; otherwise it explicitly reports that login was not tested. Supply `-MySqlClientPath "C:\path\to\mysql.exe"` to use a specific client. Review IP addresses and usernames before sharing the output.

## Single user install

Use this when the app and database will both run on one PC and no other client PCs need to connect.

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

## Client install

Use this on every additional PC that should connect to the host database.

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
powershell -ExecutionPolicy Bypass -File .\install-navlight.ps1 -InstallMode ClientOnly
```

The installer will prompt for:

- the install folder
- the host PC's reserved IP address or hostname, defaulting to `192.168.1.110`
- the embedded MySQL package is used automatically

The sample `Entries.xlsx` spreadsheet is installed in the app folder, and `entero.csv` is installed in its `EntryLists` subfolder.

## Notes

- the default install folder is `.\NavlightRegistration`
- elevation is only needed if you choose a protected folder such as `Program Files`
- the app creates shortcuts in the current user's Desktop and Start Menu
- an existing `Entries.xlsx` in the app folder is preserved during reinstall; the Windows installer first removes the old installation and must then be run again
- `EntryLists\entero.csv` is replaced on reinstall; save any changes elsewhere
- the installer asks Windows to refresh its icon cache after updating shortcuts

## Build a release package

If you are building the installer bundle locally from source, run this from the repository root:

```powershell
.\build-release.ps1 -Configuration Release
```

This creates a versioned ZIP such as `dist\navlight-registration-v1.0.0-win-x64.zip`.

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