using Navlight.Registration.App.Models;

namespace Navlight.Registration.App.Services;

internal static class DatabaseModeManager
{
    internal static void StartConfiguredMode(int appProcessId)
    {
        var options = DatabaseOptions.Load();
        StartConfiguredMode(options, appProcessId);
    }

    internal static void Update(NavlightConfiguration configuration, int appProcessId)
    {
        configuration.Validate();
        var currentOptions = DatabaseOptions.Load();
        MySqlAutoStarter.StopLocalForConfigurationChange(currentOptions);
        try
        {
            configuration.Save();
        }
        catch (Exception saveError)
        {
            try
            {
                StartConfiguredMode(currentOptions, appProcessId);
            }
            catch (Exception restartError)
            {
                throw new AggregateException(
                    "The configuration could not be saved, and Navlight could not restart the previous database mode.",
                    saveError,
                    restartError);
            }
            throw;
        }
        StartConfiguredMode(DatabaseOptions.Load(), appProcessId);
    }

    internal static void StartConfiguredMode(DatabaseOptions options, int appProcessId)
    {
        if (options.IsSingleUserInstallation)
        {
            MySqlAutoStarter.EnsureStartedIfNeeded(options, singleUserOnly: true);
            return;
        }

        if (options.IsHostInstallation)
        {
            MySqlAutoStarter.EnsureStartedIfNeeded(options);
            MySqlAutoStarter.EnsureHostNetworkListening(options);
            MySqlAutoStarter.EnsurePersistentRemoteRootAccount(options);
            HostFirewallSessionLauncher.Start(appProcessId);
            return;
        }

        var connectionError = MySqlAutoStarter.GetConnectionError(options);
        if (connectionError is not null)
        {
            throw new InvalidOperationException(
                $"Could not connect to the configured client database at {options.Server}:{options.Port}.",
                connectionError);
        }
    }
}
