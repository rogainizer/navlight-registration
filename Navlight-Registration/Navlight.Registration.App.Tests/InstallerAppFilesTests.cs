using System.Reflection;
using Xunit;

namespace Navlight.Registration.App.Tests;

public sealed class InstallerAppFilesTests
{
    [Theory]
    [InlineData(false)]
    [InlineData(true)]
    public void ReplaceApplicationFiles_InstallsSampleAndPreservesExistingWorkbook(bool existingWorkbook)
    {
        var root = Path.Combine(Path.GetTempPath(), "Navlight install test " + Guid.NewGuid().ToString("N"));
        var source = Path.Combine(root, "payload");
        var target = Path.Combine(root, "Navlight.Registration.App");
        Directory.CreateDirectory(source);
        File.WriteAllText(Path.Combine(source, "Entries.xlsx"), "bundled sample");
        Directory.CreateDirectory(Path.Combine(source, "EntryLists"));
        File.WriteAllText(Path.Combine(source, "EntryLists", "entero.csv"), "entero sample");
        File.WriteAllText(Path.Combine(source, "app.txt"), "new app");

        try
        {
            if (existingWorkbook)
            {
                Directory.CreateDirectory(target);
                File.WriteAllText(Path.Combine(target, "Entries.xlsx"), "user edits");
                File.WriteAllText(Path.Combine(target, "old.txt"), "old app");
            }

            ReplaceApplicationFiles(source, target, root);

            Assert.Equal(existingWorkbook ? "user edits" : "bundled sample", File.ReadAllText(Path.Combine(target, "Entries.xlsx")));
            Assert.Equal("entero sample", File.ReadAllText(Path.Combine(target, "EntryLists", "entero.csv")));
            Assert.Equal("new app", File.ReadAllText(Path.Combine(target, "app.txt")));
            Assert.False(File.Exists(Path.Combine(target, "old.txt")));
            Assert.Empty(Directory.GetFiles(root, ".navlight-entries-*.bak"));
        }
        finally
        {
            Directory.Delete(root, true);
        }
    }

    [Fact]
    public void ReplaceApplicationFiles_RestoresWorkbookWhenAppCopyFails()
    {
        var root = Path.Combine(Path.GetTempPath(), "Navlight install test " + Guid.NewGuid().ToString("N"));
        var target = Path.Combine(root, "Navlight.Registration.App");
        Directory.CreateDirectory(target);
        File.WriteAllText(Path.Combine(target, "Entries.xlsx"), "user edits");

        try
        {
            var failure = Assert.Throws<TargetInvocationException>(() =>
                ReplaceApplicationFiles(Path.Combine(root, "missing"), target, root));

            Assert.IsType<DirectoryNotFoundException>(failure.InnerException);
            Assert.Equal("user edits", File.ReadAllText(Path.Combine(target, "Entries.xlsx")));
            Assert.Empty(Directory.GetFiles(root, ".navlight-entries-*.bak"));
        }
        finally
        {
            Directory.Delete(root, true);
        }
    }

    [Fact]
    public void UninstallThenReinstall_PreservesWorkbookWithoutBlockingReinstall()
    {
        var root = Path.Combine(Path.GetTempPath(), "Navlight install test " + Guid.NewGuid().ToString("N"));
        var target = Path.Combine(root, "Navlight.Registration.App");
        var source = Path.Combine(root, "payload");
        Directory.CreateDirectory(target);
        Directory.CreateDirectory(source);
        File.WriteAllText(Path.Combine(target, "Entries.xlsx"), "user edits");
        File.WriteAllText(Path.Combine(target, "app.txt"), "old app");
        File.WriteAllText(Path.Combine(source, "Entries.xlsx"), "bundled sample");
        File.WriteAllText(Path.Combine(source, "app.txt"), "new app");

        try
        {
            var engine = Type.GetType("Navlight.Installer.InstallerEngine, navreg-installer", throwOnError: true)!;
            var hasInstallation = engine.GetMethod("HasExistingInstallation", BindingFlags.Static | BindingFlags.Public)!;
            Assert.True((bool)hasInstallation.Invoke(null, [root])!);

            ReplaceApplicationFiles(null, target, root);

            Assert.Equal("user edits", File.ReadAllText(Path.Combine(target, "Entries.xlsx")));
            Assert.False(File.Exists(Path.Combine(target, "app.txt")));
            Assert.False((bool)hasInstallation.Invoke(null, [root])!);

            ReplaceApplicationFiles(source, target, root);

            Assert.Equal("user edits", File.ReadAllText(Path.Combine(target, "Entries.xlsx")));
            Assert.Equal("new app", File.ReadAllText(Path.Combine(target, "app.txt")));
        }
        finally
        {
            Directory.Delete(root, true);
        }
    }

    private static void ReplaceApplicationFiles(string? source, string target, string root)
    {
        var engine = Type.GetType("Navlight.Installer.InstallerEngine, navreg-installer", throwOnError: true)!;
        var method = engine.GetMethod("ReplaceApplicationFiles", BindingFlags.Static | BindingFlags.NonPublic)!;
        method.Invoke(null, [source, target, root]);
    }
}
