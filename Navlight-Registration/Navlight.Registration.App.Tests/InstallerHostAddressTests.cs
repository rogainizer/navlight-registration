using System.Net;
using System.Reflection;
using Xunit;

namespace Navlight.Registration.App.Tests;

public sealed class InstallerHostAddressTests
{
    [Theory]
    [InlineData("192.0.2.10", "192.0.2.10", true)]
    [InlineData("192.0.2.11", "192.0.2.10", false)]
    [InlineData("127.0.0.1", "127.0.0.1", false)]
    public void OnlyNonLoopbackLocalAddressesMatch(string server, string local, bool expected)
    {
        var engine = Type.GetType("Navlight.Installer.InstallerEngine, navreg-installer", throwOnError: true)!;
        var method = engine.GetMethod("IsConfiguredHostLocal", BindingFlags.Static | BindingFlags.NonPublic)!;

        var result = method.Invoke(null, new object[] { new[] { IPAddress.Parse(server) }, new[] { IPAddress.Parse(local) } });

        Assert.Equal(expected, result);
    }

    [Fact]
    public void InvalidHostIsRejectedBeforeApplicationFilesAreCopied()
    {
        var root = Path.Combine(Path.GetTempPath(), "Navlight host test " + Guid.NewGuid().ToString("N"));
        var bundle = Path.Combine(root, "bundle");
        var source = Path.Combine(bundle, "payload", "Navlight.Registration.App");
        var destination = Path.Combine(root, "install");
        Directory.CreateDirectory(source);
        File.WriteAllText(Path.Combine(source, "app.txt"), "app");

        try
        {
            var engine = Type.GetType("Navlight.Installer.InstallerEngine, navreg-installer", throwOnError: true)!;
            var optionsType = Type.GetType("Navlight.Installer.InstallOptions, navreg-installer", throwOnError: true)!;
            var modeType = Type.GetType("Navlight.Installer.InstallMode, navreg-installer", throwOnError: true)!;
            var options = Activator.CreateInstance(optionsType)!;
            optionsType.GetProperty("Mode")!.SetValue(options, Enum.Parse(modeType, "HostAndClient"));
            optionsType.GetProperty("InstallRoot")!.SetValue(options, destination);
            optionsType.GetProperty("DatabaseServer")!.SetValue(options, "127.0.0.1");
            optionsType.GetProperty("DhcpReservationConfirmed")!.SetValue(options, true);

            var run = engine.GetMethod("Run", BindingFlags.Static | BindingFlags.Public)!;
            var failure = Assert.Throws<TargetInvocationException>(() =>
                run.Invoke(null, new object[] { bundle, options, new Progress<string>() }));

            Assert.Contains("not an address of this PC", failure.InnerException!.Message);
            Assert.False(Directory.Exists(destination));
        }
        finally
        {
            Directory.Delete(root, true);
        }
    }
}
