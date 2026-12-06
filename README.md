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

For host installs, the installer also checks that the configured database host responds to ping. This check does not verify that the address belongs to the host PC or that a reservation exists.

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
- verify that the configured host responds to ping before continuing
- use the embedded MySQL package automatically
- install the app and database files
- install the sample `Entries.xlsx` spreadsheet in the app's `EntryLists` folder
- create shortcuts for the app, MySQL start/stop scripts, and the multi-user host server

When the install completes, the host PC is the database server that all client PCs should use.

### Run an isolated multi-user host

After installing `HostAndClient` and reserving the host's IP address on the router, close Navlight Registration and stop any existing MySQL server on the configured port. Launch **Navlight Start Multi-User Host** from the desktop or Start menu and confirm the Windows administrator prompt. Alternatively, open PowerShell as Administrator and run the script from the installed `Database` folder:

```powershell
powershell -ExecutionPolicy Bypass -File "C:\path\to\NavlightRegistration\Database\StartMultiUserHostServer.ps1"
```

The script starts MySQL, temporarily allows TCP access from the local subnet on the Windows Private network profile, creates or updates the `navlight` client account, and temporarily configures the host app to use `localhost`. Enter a client password using printable ASCII characters when prompted; rerunning the script resets that account's password.

Keep the PowerShell window open while the apps are in use. When finished, close Navlight on both PCs and press Enter in that window. The script stops its MySQL server, removes its firewall rule, and restores the host app's original database server setting. Close the PowerShell window after the script finishes. The client account remains available for the next session. Existing firewall rules are not changed; in particular, a rule created by the older `SetupMultiUserHost.ps1` must be removed separately. Closing the window forcibly or a power failure can prevent cleanup; check the firewall and host app settings if that happens.

If you previously ran the older script, remove its rule from an Administrator PowerShell window, substituting your configured port if it is not 3306:

```powershell
Remove-NetFirewallRule -Name "NavlightMultiUserMySQL-3306"
```

Install each other PC as `ClientOnly`, using the host's reserved IP, configured database port and name, user `navlight`, and the password entered above. Keep the router disconnected from the internet and use a trusted network: connections are not encrypted, and anyone with the client credentials can modify event data. Set the host's network profile to Private and do not forward the database port from the router.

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
- install the sample `Entries.xlsx` spreadsheet in the app's `EntryLists` folder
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

## Notes

- the default install folder is `.\NavlightRegistration`
- elevation is only needed if you choose a protected folder such as `Program Files`
- the app creates shortcuts in the current user's Desktop and Start Menu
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