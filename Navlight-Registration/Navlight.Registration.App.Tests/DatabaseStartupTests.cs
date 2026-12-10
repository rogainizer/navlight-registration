using Navlight.Registration.App.Models;
using Navlight.Registration.App.Services;
using System.Reflection;
using System.Text.Json;
using System.Net;
using System.Net.Sockets;
using Xunit;

namespace Navlight.Registration.App.Tests;

public sealed class DatabaseStartupTests
{
    [Fact]
    public void SingleUserStartRestrictsMySqlToLoopback()
    {
        var startInfo = MySqlAutoStarter.CreateStartInfo("mysqld.exe", "database", "mysql", "data", 3306, true);

        Assert.Contains("--bind-address=127.0.0.1", startInfo.ArgumentList);
        Assert.Contains("--mysqlx=OFF", startInfo.ArgumentList);
        Assert.Contains("--skip-enable-named-pipe", startInfo.ArgumentList);
    }

    [Fact]
    public void SingleUserFallbackDoesNotUseAnExistingListener()
    {
        var listener = new TcpListener(IPAddress.Loopback, 0);
        listener.Start();
        try
        {
            var port = ((IPEndPoint)listener.LocalEndpoint).Port;
            var options = new DatabaseOptions { Server = "127.0.0.1", Port = port };
            var error = Assert.Throws<InvalidOperationException>(() =>
                MySqlAutoStarter.EnsureStartedIfNeeded(options, singleUserOnly: true));

            Assert.Contains("already in use", error.Message);
        }
        finally
        {
            listener.Stop();
        }
    }

    [Theory]
    [InlineData("HostAndClient")]
    [InlineData("ClientOnly")]
    public void CompiledInstallerRecordsInstallationMode(string mode)
    {
        var path = Path.Combine(Path.GetTempPath(), "navlight-settings-" + Guid.NewGuid().ToString("N") + ".json");
        try
        {
            var engine = Type.GetType("Navlight.Installer.InstallerEngine, navreg-installer", throwOnError: true)!;
            var modeType = Type.GetType("Navlight.Installer.InstallMode, navreg-installer", throwOnError: true)!;
            var method = engine.GetMethod("WriteAppSettings", BindingFlags.Static | BindingFlags.NonPublic)!;
            method.Invoke(null, new object[] { path, "192.168.1.110", 3306, "navlight", "root", "test", Enum.Parse(modeType, mode) });

            using var json = JsonDocument.Parse(File.ReadAllText(path));
            Assert.Equal(mode, json.RootElement.GetProperty("InstallationMode").GetString());
            Assert.Equal("192.168.1.110", json.RootElement.GetProperty("Database").GetProperty("Server").GetString());
            var options = DatabaseOptions.LoadFromPath(path);
            Assert.Equal(mode == "HostAndClient", options.IsHostInstallation);
        }
        finally
        {
            File.Delete(path);
        }
    }
}
