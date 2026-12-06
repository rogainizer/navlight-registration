using System.Reflection;
using Xunit;

namespace Navlight.Registration.App.Tests;

public sealed class InstallerShortcutTests
{
    [Theory]
    [InlineData(true)]
    [InlineData(false)]
    public void CreateShortcut_SetsElevationOnlyWhenRequested(bool elevated)
    {
        var directory = Path.Combine(Path.GetTempPath(), "Navlight shortcut test " + Guid.NewGuid().ToString("N"));
        Directory.CreateDirectory(directory);
        var shortcutPath = Path.Combine(directory, "test.lnk");
        var target = Path.Combine(Environment.SystemDirectory, "WindowsPowerShell", "v1.0", "powershell.exe");
        var arguments = $"-NoProfile -NoExit -ExecutionPolicy Bypass -File \"{Path.Combine(directory, "StartMultiUserHostServer.ps1")}\"";

        try
        {
            var engine = Type.GetType("Navlight.Installer.InstallerEngine, navreg-installer", throwOnError: true)!;
            var createShortcut = engine.GetMethod("CreateShortcut", BindingFlags.Static | BindingFlags.NonPublic)!;
            createShortcut.Invoke(null, [shortcutPath, target, directory, arguments, elevated]);

            var bytes = File.ReadAllBytes(shortcutPath);
            Assert.Equal(elevated, (BitConverter.ToUInt32(bytes, 20) & 0x2000) != 0);

            var shellType = Type.GetTypeFromProgID("WScript.Shell")!;
            dynamic shell = Activator.CreateInstance(shellType)!;
            dynamic shortcut = shell.CreateShortcut(shortcutPath);
            Assert.Equal(target, (string)shortcut.TargetPath, ignoreCase: true);
            Assert.Equal(directory, (string)shortcut.WorkingDirectory, ignoreCase: true);
            Assert.Equal(arguments, (string)shortcut.Arguments);
        }
        finally
        {
            File.Delete(shortcutPath);
            Directory.Delete(directory);
        }
    }
}
