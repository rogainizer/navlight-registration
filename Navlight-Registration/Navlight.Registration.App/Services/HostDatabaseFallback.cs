using Navlight.Registration.App.Models;

namespace Navlight.Registration.App.Services;

internal static class HostDatabaseFallback
{
    internal static DatabaseOptions ResolveAtStartup(
        DatabaseOptions options,
        Func<DatabaseOptions, Exception?> connectionError,
        Func<Exception, bool> confirm,
        Action<DatabaseOptions> startLocal)
    {
        if (!options.IsHostInstallation)
        {
            return options;
        }

        var error = connectionError(options);
        if (error is null || !confirm(error))
        {
            return options;
        }

        var localOptions = options.WithServer("127.0.0.1");
        startLocal(localOptions);
        return localOptions;
    }
}
