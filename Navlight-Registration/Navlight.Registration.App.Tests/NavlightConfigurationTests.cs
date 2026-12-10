using System.Text.Json;
using Navlight.Registration.App.Models;
using Xunit;

namespace Navlight.Registration.App.Tests;

public sealed class NavlightConfigurationTests
{
    [Fact]
    public void SavesRoleHostAndFolderSettingsWithoutChangingDatabaseCredentials()
    {
        var root = Path.Combine(Path.GetTempPath(), "navlight-config-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(root);
        var settingsPath = Path.Combine(root, "appsettings.json");
        var navlightFolder = Directory.CreateDirectory(Path.Combine(root, "exports")).FullName;
        var entryFolder = Directory.CreateDirectory(Path.Combine(root, "entries")).FullName;
        File.WriteAllText(settingsPath,
            """{"InstallationMode":"SingleUser","Database":{"Server":"localhost","Port":3306,"Database":"navlight","User":"root","Password":"root"}}""");

        try
        {
            new NavlightConfiguration
            {
                Role = DatabaseRole.Host,
                NavlightFolder = navlightFolder,
                EntryFolder = entryFolder
            }.SaveToPath(settingsPath);

            using var document = JsonDocument.Parse(File.ReadAllText(settingsPath));
            var rootElement = document.RootElement;
            Assert.Equal("HostAndClient", rootElement.GetProperty("InstallationMode").GetString());
            Assert.Equal(Environment.MachineName, rootElement.GetProperty("Database").GetProperty("Server").GetString());
            Assert.Equal("root", rootElement.GetProperty("Database").GetProperty("Password").GetString());
            Assert.Equal(navlightFolder, rootElement.GetProperty("Folders").GetProperty("NavlightFolder").GetString());
            Assert.Equal(entryFolder, rootElement.GetProperty("Folders").GetProperty("EntryFolder").GetString());

            var loaded = NavlightConfiguration.LoadFromPath(settingsPath);
            Assert.Equal(DatabaseRole.Host, loaded.Role);
            Assert.Equal(navlightFolder, loaded.NavlightFolder);
            Assert.Equal(entryFolder, loaded.EntryFolder);
        }
        finally
        {
            Directory.Delete(root, recursive: true);
        }
    }

    [Fact]
    public void SavesClientHostAndRejectsAnEmptyHost()
    {
        var root = Path.Combine(Path.GetTempPath(), "navlight-config-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(root);
        var settingsPath = Path.Combine(root, "appsettings.json");
        var folder = Directory.CreateDirectory(Path.Combine(root, "files")).FullName;
        File.WriteAllText(settingsPath,
            """{"InstallationMode":"SingleUser","Database":{"Server":"localhost","Port":3306,"Database":"navlight","User":"root","Password":"root"}}""");

        try
        {
            var configuration = new NavlightConfiguration
            {
                Role = DatabaseRole.Client,
                ClientHost = "RACE-HOST",
                NavlightFolder = folder,
                EntryFolder = folder
            };
            configuration.SaveToPath(settingsPath);

            var options = DatabaseOptions.LoadFromPath(settingsPath);
            Assert.Equal("RACE-HOST", options.Server);
            Assert.True(options.IsClientInstallation);

            foreach (var invalidHost in new[] { string.Empty, "192.0.2.10" })
            {
                var invalid = new NavlightConfiguration
                {
                    Role = DatabaseRole.Client,
                    ClientHost = invalidHost,
                    NavlightFolder = folder,
                    EntryFolder = folder
                };
                Assert.Throws<InvalidOperationException>(() => invalid.SaveToPath(settingsPath));
            }
        }
        finally
        {
            Directory.Delete(root, recursive: true);
        }
    }

    [Fact]
    public void DefaultsFolderSettingsForOlderConfigurationFiles()
    {
        var root = Path.Combine(Path.GetTempPath(), "navlight-config-" + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(root);
        var settingsPath = Path.Combine(root, "appsettings.json");
        File.WriteAllText(settingsPath,
            """{"InstallationMode":"ClientOnly","Database":{"Server":"RACE-HOST","Port":3306,"Database":"navlight","User":"root","Password":"root"}}""");

        try
        {
            var configuration = NavlightConfiguration.LoadFromPath(settingsPath);
            Assert.Equal(DatabaseRole.Client, configuration.Role);
            Assert.Equal("RACE-HOST", configuration.ClientHost);
            Assert.Equal(AppContext.BaseDirectory, configuration.NavlightFolder);
            Assert.Equal(Path.Combine(AppContext.BaseDirectory, "EntryLists"), configuration.EntryFolder);
        }
        finally
        {
            Directory.Delete(root, recursive: true);
        }
    }
}
