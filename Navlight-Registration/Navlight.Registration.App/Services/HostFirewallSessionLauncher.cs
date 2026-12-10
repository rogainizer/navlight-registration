using System.Diagnostics;

namespace Navlight.Registration.App.Services;

internal static class HostFirewallSessionLauncher
{
    private static Process? _firewallProcess;

    internal static void Start(int appProcessId)
    {
        if (_firewallProcess is { HasExited: false })
        {
            return;
        }

        _firewallProcess?.Dispose();
        _firewallProcess = null;

        var databaseRoot = Path.GetFullPath(Path.Combine(AppContext.BaseDirectory, "..", "Database"));
        var scriptPath = Path.Combine(databaseRoot, "ManageFirewall.ps1");
        if (!File.Exists(scriptPath))
        {
            throw new FileNotFoundException("The host firewall script was not found.", scriptPath);
        }

        var powerShellPath = Path.Combine(
            Environment.SystemDirectory,
            "WindowsPowerShell",
            "v1.0",
            "powershell.exe");
        var startInfo = new ProcessStartInfo(powerShellPath)
        {
            UseShellExecute = true,
            Verb = "runas",
            WorkingDirectory = databaseRoot
        };
        var statusPath = Path.Combine(
            Path.GetTempPath(),
            $"navlight-firewall-{appProcessId}-{Guid.NewGuid():N}.status");
        startInfo.ArgumentList.Add("-NoProfile");
        startInfo.ArgumentList.Add("-ExecutionPolicy");
        startInfo.ArgumentList.Add("Bypass");
        startInfo.ArgumentList.Add("-File");
        startInfo.ArgumentList.Add(scriptPath);
        startInfo.ArgumentList.Add("-AppProcessId");
        startInfo.ArgumentList.Add(appProcessId.ToString());
        startInfo.ArgumentList.Add("-StatusFile");
        startInfo.ArgumentList.Add(statusPath);

        var process = Process.Start(startInfo)
            ?? throw new InvalidOperationException("Windows did not start the elevated host firewall session.");
        var deadline = DateTime.UtcNow + TimeSpan.FromSeconds(60);
        try
        {
            while (DateTime.UtcNow < deadline)
            {
                if (File.Exists(statusPath))
                {
                    var status = File.ReadAllText(statusPath);
                    if (status.StartsWith("READY", StringComparison.Ordinal))
                    {
                        _firewallProcess = process;
                        return;
                    }
                    if (status.StartsWith("ERROR", StringComparison.Ordinal))
                    {
                        throw new InvalidOperationException(
                            "The elevated host firewall session could not be opened: " +
                            status["ERROR".Length..].Trim());
                    }
                }

                if (process.HasExited)
                {
                    throw new InvalidOperationException(
                        $"The elevated host firewall script exited before opening the firewall (exit code {process.ExitCode}).");
                }
                Thread.Sleep(250);
            }

            _firewallProcess = process;
            throw new TimeoutException(
                "The elevated host firewall session did not report readiness within 60 seconds. Check its PowerShell window.");
        }
        catch
        {
            if (!ReferenceEquals(_firewallProcess, process))
            {
                process.Dispose();
            }
            throw;
        }
        finally
        {
            if (File.Exists(statusPath))
            {
                File.Delete(statusPath);
            }
        }
    }
}
