using Navlight.Registration.App.Models;
using Navlight.Registration.App.Services;
using System.Reflection;
using System.Text.Json;
using System.Net;
using System.Net.Sockets;
using System.Text;
using System.Diagnostics;
using MySqlConnector;
using Xunit;

namespace Navlight.Registration.App.Tests;

public sealed class DatabaseStartupTests
{
    [Theory]
    [InlineData("SingleUser", "localhost", "127.0.0.1")]
    [InlineData("SingleUser", "::1", "127.0.0.1")]
    [InlineData("", "localhost", "127.0.0.1")]
    [InlineData("ClientOnly", "localhost", "localhost")]
    [InlineData("HostAndClient", "localhost", "127.0.0.1")]
    [InlineData("HostAndClient", "other-host", "other-host")]
    [InlineData("SingleUser", "other-host", "other-host")]
    public void ConnectionStringMatchesSingleUserIpv4Listener(string mode, string server, string expectedServer)
    {
        var options = new DatabaseOptions { InstallationMode = mode, Server = server };

        Assert.Equal(expectedServer, new MySqlConnectionStringBuilder(options.ToConnectionString()).Server);
    }

    [Fact]
    public void FailureDetailsCanReadLogHeldOpenByServer()
    {
        var path = Path.Combine(Path.GetTempPath(), "navlight-error-" + Guid.NewGuid().ToString("N") + ".log");
        try
        {
            File.WriteAllText(path, "MySQL is ready");
            using var serverLog = new FileStream(path, FileMode.Open, FileAccess.Write, FileShare.ReadWrite);
            var details = new StringBuilder();

            DatabaseFailureDetails.AppendLog(details, path, "MySQL log");

            Assert.Contains("MySQL is ready", details.ToString());
        }
        finally
        {
            File.Delete(path);
        }
    }

    [Fact]
    public void SingleUserStartRestrictsMySqlToLoopback()
    {
        var startInfo = MySqlAutoStarter.CreateStartInfo("mysqld.exe", "database", "mysql", "data", 3306, true);

        Assert.Contains("--bind-address=127.0.0.1", startInfo.ArgumentList);
        Assert.Contains("--mysqlx=OFF", startInfo.ArgumentList);
        Assert.Contains("--named-pipe=OFF", startInfo.ArgumentList);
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

    [Fact]
    public void SingleUserReusesOnlyTheVerifiedOwnedProcessOnTheConfiguredPort()
    {
        using var process = Process.GetCurrentProcess();
        var options = new DatabaseOptions { Server = "localhost", Port = 3306 };
        var otherPort = new DatabaseOptions { Server = "localhost", Port = 3307 };
        var mysqlRoot = Path.Combine(Path.GetTempPath(), "navlight-test", "mysql");
        var expectedDataRoot = Path.Combine(Path.GetTempPath(), "navlight-test", "data");
        var checks = 0;
        bool Verify(DatabaseOptions actual, string dataRoot)
        {
            checks++;
            Assert.Same(options, actual);
            Assert.Equal(expectedDataRoot, dataRoot);
            return true;
        }

        Assert.True(MySqlAutoStarter.CanReuseOwnedSingleUserDatabase(process, options, mysqlRoot, options, Verify));
        Assert.False(MySqlAutoStarter.CanReuseOwnedSingleUserDatabase(null, options, mysqlRoot, options, Verify));
        Assert.False(MySqlAutoStarter.CanReuseOwnedSingleUserDatabase(process, otherPort, mysqlRoot, options, Verify));
        Assert.False(MySqlAutoStarter.CanReuseOwnedSingleUserDatabase(process, options, null, options, Verify));
        Assert.False(MySqlAutoStarter.CanReuseOwnedSingleUserDatabase(process, options, mysqlRoot, options, (_, _) => false));
        Assert.Equal(1, checks);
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
