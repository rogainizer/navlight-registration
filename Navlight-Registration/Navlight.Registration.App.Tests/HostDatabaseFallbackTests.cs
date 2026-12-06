using Navlight.Registration.App.Models;
using Navlight.Registration.App.Services;
using System.Reflection;
using System.Text.Json;
using System.Net;
using System.Net.Sockets;
using Xunit;

namespace Navlight.Registration.App.Tests;

public sealed class HostDatabaseFallbackTests
{
    [Theory]
    [InlineData("ClientOnly")]
    [InlineData("SingleUser")]
    [InlineData("")]
    public void DoesNotOfferFallbackForNonHostInstallations(string mode)
    {
        var options = CreateOptions(mode);

        var result = HostDatabaseFallback.ResolveAtStartup(options,
            _ => throw new Exception("Connection must not be checked"),
            _ => throw new Exception("Confirmation must not be shown"),
            _ => throw new Exception("Local database must not be started"));

        Assert.Same(options, result);
    }

    [Fact]
    public void ConnectedHostDoesNotOfferFallback()
    {
        var options = CreateOptions("HostAndClient");
        var result = HostDatabaseFallback.ResolveAtStartup(options, _ => null,
            _ => throw new Exception("Confirmation must not be shown"),
            _ => throw new Exception("Local database must not be started"));

        Assert.Same(options, result);
    }

    [Fact]
    public void DecliningFallbackKeepsHostConfiguration()
    {
        var options = CreateOptions("HostAndClient");
        var result = HostDatabaseFallback.ResolveAtStartup(options, _ => new Exception("unreachable"),
            _ => false, _ => throw new Exception("Local database must not be started"));

        Assert.Same(options, result);
        Assert.Equal("192.168.1.110", result.Server);
    }

    [Fact]
    public void ConfirmedFallbackStartsLocalDatabaseWithoutChangingSavedOptions()
    {
        var options = CreateOptions("HostAndClient");
        DatabaseOptions? started = null;
        var result = HostDatabaseFallback.ResolveAtStartup(options, _ => new Exception("unreachable"),
            _ => true, local => started = local);

        Assert.Same(result, started);
        Assert.Equal("127.0.0.1", result.Server);
        Assert.Equal("192.168.1.110", options.Server);
        Assert.Equal(options.Port, result.Port);
        Assert.Equal(options.Database, result.Database);
        Assert.Equal(options.User, result.User);
        Assert.Equal(options.Password, result.Password);
        Assert.True(result.IsHostInstallation);
    }

    [Fact]
    public void FailedLocalStartDoesNotReturnFallbackOptions()
    {
        var options = CreateOptions("HostAndClient");
        var error = Assert.Throws<InvalidOperationException>(() =>
            HostDatabaseFallback.ResolveAtStartup(options, _ => new Exception("unreachable"), _ => true,
                _ => throw new InvalidOperationException("port in use")));

        Assert.Equal("port in use", error.Message);
        Assert.Equal("192.168.1.110", options.Server);
    }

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

    private static DatabaseOptions CreateOptions(string mode) => new()
    {
        Server = "192.168.1.110",
        Port = 3306,
        Database = "navlight",
        User = "root",
        Password = "test",
        InstallationMode = mode
    };
}
