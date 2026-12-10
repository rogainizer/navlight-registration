using System.Diagnostics;
using System.Net;
using System.Net.NetworkInformation;
using System.Net.Sockets;
using MySqlConnector;
using Navlight.Registration.App.Models;

namespace Navlight.Registration.App.Services;

internal static class MySqlAutoStarter
{
    private static string? _startedMysqlRoot;
    private static DatabaseOptions? _startedOptions;
    private static Process? _singleUserProcess;
    private static readonly object SyncRoot = new();

    public static void EnsureStartedIfNeeded(DatabaseOptions options, bool singleUserOnly = false)
    {
        lock (SyncRoot)
        {
            EnsureStartedIfNeededCore(options, singleUserOnly);
        }
    }

    private static void EnsureStartedIfNeededCore(DatabaseOptions options, bool singleUserOnly)
    {
        if (!ShouldAttemptLocalStart(options.Server))
        {
            if (singleUserOnly)
            {
                throw new InvalidOperationException("Single-user fallback requires a local database address.");
            }
            MySqlInteractionLogger.LogInfo($"Auto-start skipped for non-local server '{options.Server}'.");
            return;
        }

        if (singleUserOnly && _singleUserProcess is { } ownedProcess)
        {
            if (ownedProcess.HasExited)
            {
                ownedProcess.Dispose();
                _singleUserProcess = null;
                _startedMysqlRoot = null;
                _startedOptions = null;
            }
            else
            {
                if (_startedOptions?.Port != options.Port || _startedMysqlRoot is null)
                {
                    throw new InvalidOperationException("Navlight already started a single-user database with different settings.");
                }

                if (CanReuseOwnedSingleUserDatabase(ownedProcess, _startedOptions, _startedMysqlRoot, options, CanOpenDatabaseConnection))
                {
                    return;
                }

                var connectionError = GetConnectionError(options);
                throw new InvalidOperationException(
                    "Navlight's single-user MySQL process is running, but its local database could not be verified.",
                    connectionError);
            }
        }

        if (!singleUserOnly && CanOpenDatabaseConnection(options))
        {
            var existingDatabaseRoot = ResolveDatabaseRoot(AppContext.BaseDirectory);
            var existingDataRoot = Path.Combine(existingDatabaseRoot, "data");
            if (!CanOpenDatabaseConnection(options, existingDataRoot))
            {
                throw new InvalidOperationException(
                    $"MySQL is reachable on {options.Server}:{options.Port}, but it is not using Navlight's local data folder '{existingDataRoot}'. " +
                    "Stop the other database or verify the selected host before continuing.");
            }

            _startedMysqlRoot = Path.Combine(existingDatabaseRoot, "mysql");
            _startedOptions = options;
            MySqlInteractionLogger.LogInfo($"Auto-start skipped: MySQL already reachable on {options.Server}:{options.Port}.");
            return;
        }

        if (singleUserOnly
                ? IPGlobalProperties.GetIPGlobalProperties().GetActiveTcpListeners().Any(endpoint => endpoint.Port == options.Port)
                : IsPortListening(options.Port))
        {
            MySqlInteractionLogger.LogError(singleUserOnly
                ? $"Single-user start blocked: port {options.Port} is already in use."
                : $"Auto-start blocked: port {options.Port} is open but DB login failed for configured credentials.");
            throw new InvalidOperationException(singleUserOnly
                ? $"Port {options.Port} is already in use. Stop the existing database before starting single-user mode."
                : $"Port {options.Port} is already open, but Navlight could not connect to MySQL using the configured credentials. Stop the existing process on that port or update appsettings.json.");
        }

        var appRoot = AppContext.BaseDirectory;
        var databaseRoot = ResolveDatabaseRoot(appRoot);
        if (string.IsNullOrWhiteSpace(databaseRoot))
        {
            MySqlInteractionLogger.LogError($"Auto-start skipped: unable to resolve Database folder from app root '{appRoot}'.");
            if (singleUserOnly)
            {
                throw new InvalidOperationException("The local database folder could not be found.");
            }
            return;
        }

        var mysqlRoot = Path.Combine(databaseRoot, "mysql");
        var mysqldPath = Path.Combine(mysqlRoot, "bin", "mysqld.exe");
        var dataRoot = Path.Combine(databaseRoot, "data");

        if (!File.Exists(mysqldPath) || !Directory.Exists(dataRoot))
        {
            MySqlInteractionLogger.LogError($"Auto-start skipped: mysqld/data path missing. mysqld='{mysqldPath}', data='{dataRoot}'.");
            if (singleUserOnly)
            {
                throw new InvalidOperationException("The local MySQL executable or database files are missing.");
            }
            return;
        }

        MySqlInteractionLogger.LogInfo($"Auto-start launching mysqld at '{mysqldPath}' on port {options.Port}.");

        var startInfo = CreateStartInfo(mysqldPath, databaseRoot, mysqlRoot, dataRoot, options.Port, singleUserOnly);

        var process = Process.Start(startInfo) ?? throw new InvalidOperationException("Failed to start mysqld.exe.");
        try
        {
            if (!WaitForDatabaseConnection(options, TimeSpan.FromSeconds(25), singleUserOnly ? process : null, singleUserOnly ? dataRoot : null))
            {
                var connectionError = GetConnectionError(options);
                MySqlInteractionLogger.LogError($"Auto-start failed: MySQL not ready on port {options.Port} after timeout." +
                    (connectionError is null ? " Check that the server uses the expected data folder." : $" Connection error: {connectionError.Message}"));
                throw new InvalidOperationException($"MySQL did not become ready on port {options.Port} using the local database files.", connectionError);
            }

            _startedMysqlRoot = mysqlRoot;
            _startedOptions = options;
            if (singleUserOnly)
            {
                _singleUserProcess = process;
            }
            else
            {
                process.Dispose();
            }
        }
        catch (Exception startupError)
        {
            try
            {
                if (singleUserOnly && !process.HasExited)
                {
                    process.Kill();
                    if (!process.WaitForExit(10000))
                    {
                        throw new InvalidOperationException("The MySQL process started for single-user mode could not be stopped.");
                    }
                }
            }
            catch (Exception cleanupError)
            {
                throw new AggregateException("MySQL startup failed and its process could not be stopped.", startupError, cleanupError);
            }
            finally
            {
                process.Dispose();
            }
            throw;
        }

        MySqlInteractionLogger.LogInfo($"Auto-start success: MySQL is ready on {options.Server}:{options.Port}.");
    }

    internal static bool CanReuseOwnedSingleUserDatabase(
        Process? process, DatabaseOptions? startedOptions, string? mysqlRoot, DatabaseOptions options,
        Func<DatabaseOptions, string, bool> verifyConnection)
    {
        if (process is null || process.HasExited || startedOptions?.Port != options.Port || mysqlRoot is null)
        {
            return false;
        }

        var dataRoot = Path.Combine(Directory.GetParent(mysqlRoot)!.FullName, "data");
        return verifyConnection(options, dataRoot) && !process.HasExited;
    }

    internal static void StopLocalForConfigurationChange(DatabaseOptions options)
    {
        if (_startedMysqlRoot is not null)
        {
            StopIfStarted();
            if (IsPortListening(options.Port))
            {
                throw new InvalidOperationException($"Navlight could not stop MySQL on port {options.Port}. Check navlight-mysql.log and the MySQL error log, then stop the database before changing modes.");
            }
            return;
        }

        if (!ShouldAttemptLocalStart(options.Server) || !IsPortListening(options.Port))
        {
            return;
        }

        var databaseRoot = ResolveDatabaseRoot(AppContext.BaseDirectory);
        var dataRoot = Path.Combine(databaseRoot, "data");
        if (!CanOpenDatabaseConnection(options, dataRoot))
        {
            var connectionError = GetConnectionError(options);
            throw new InvalidOperationException(
                $"Port {options.Port} is in use, but the running database could not be verified as Navlight's local database. It was not stopped. " +
                $"Connection details: {connectionError?.ToString() ?? "No connection error was returned."}");
        }

        StopMySql(Path.Combine(databaseRoot, "mysql"), options);
        var deadline = DateTime.UtcNow + TimeSpan.FromSeconds(10);
        while (IsPortListening(options.Port) && DateTime.UtcNow < deadline)
        {
            Thread.Sleep(250);
        }
        if (IsPortListening(options.Port))
        {
            throw new InvalidOperationException($"MySQL is still listening on port {options.Port} after the shutdown request.");
        }
    }

    internal static void EnsureHostNetworkListening(DatabaseOptions options)
    {
        var listeners = IPGlobalProperties.GetIPGlobalProperties().GetActiveTcpListeners()
            .Where(endpoint => endpoint.Port == options.Port && endpoint.Address.AddressFamily == AddressFamily.InterNetwork)
            .ToArray();
        if (!listeners.Any(endpoint => !IPAddress.IsLoopback(endpoint.Address)))
        {
            var listeningAddresses = listeners.Length == 0
                ? "none"
                : string.Join(", ", listeners.Select(endpoint => endpoint.Address.ToString()));
            throw new InvalidOperationException(
                $"MySQL is not listening on a network interface for host mode. Port {options.Port} listeners: {listeningAddresses}. " +
                "Check the MySQL startup arguments and error log.");
        }
    }

    internal static void EnsurePersistentRemoteRootAccount(DatabaseOptions options)
    {
        var localOptions = options.WithServer("127.0.0.1");
        using var connection = new MySqlConnection(localOptions.ToConnectionString());
        connection.Open();

        using var checkCommand = new MySqlCommand(
            "SELECT COUNT(*) FROM mysql.user WHERE User = 'root' AND Host = '%'",
            connection);
        var accountExists = Convert.ToInt32(checkCommand.ExecuteScalar()) > 0;
        var escapedPassword = options.Password.Replace("'", "''", StringComparison.Ordinal);
        var commands = BuildRemoteRootAccountCommands(escapedPassword, accountExists);
        foreach (var sql in commands)
        {
            using var command = new MySqlCommand(sql, connection);
            command.ExecuteNonQuery();
        }

        MySqlInteractionLogger.LogInfo(
            accountExists
                ? "Persistent remote root account verified and granted database access."
                : "Persistent remote root account created and granted database access.");
    }

    internal static IReadOnlyList<string> BuildRemoteRootAccountCommands(string escapedPassword, bool accountExists)
    {
        var commands = new List<string>
        {
            "SET SESSION sql_mode = CONCAT(@@sql_mode, ',NO_BACKSLASH_ESCAPES')"
        };
        if (!accountExists)
        {
            commands.Add($"CREATE USER 'root'@'%' IDENTIFIED BY '{escapedPassword}'");
        }
        commands.Add("GRANT ALL PRIVILEGES ON *.* TO 'root'@'%' WITH GRANT OPTION");
        return commands;
    }

    internal static ProcessStartInfo CreateStartInfo(
        string mysqldPath, string databaseRoot, string mysqlRoot, string dataRoot, int port, bool singleUserOnly)
    {
        var startInfo = new ProcessStartInfo(mysqldPath)
        {
            UseShellExecute = false,
            CreateNoWindow = true,
            WorkingDirectory = databaseRoot
        };

        startInfo.ArgumentList.Add("--basedir=" + mysqlRoot);
        startInfo.ArgumentList.Add("--datadir=" + dataRoot);
        startInfo.ArgumentList.Add("--port=" + port);
        if (singleUserOnly)
        {
            startInfo.ArgumentList.Add("--bind-address=127.0.0.1");
            startInfo.ArgumentList.Add("--mysqlx=OFF");
            startInfo.ArgumentList.Add("--named-pipe=OFF");
        }

        return startInfo;
    }

    public static void StopIfStarted()
    {
        lock (SyncRoot)
        {
            StopIfStartedCore();
        }
    }

    private static void StopIfStartedCore()
    {
        if (_startedMysqlRoot is null || _startedOptions is null)
        {
            return;
        }

        var mysqlRoot = _startedMysqlRoot;
        var options = _startedOptions;
        var singleUserProcess = _singleUserProcess;
        _startedMysqlRoot = null;
        _startedOptions = null;
        _singleUserProcess = null;

        if (singleUserProcess is not null)
        {
            using (singleUserProcess)
            {
                if (singleUserProcess.HasExited)
                {
                    MySqlInteractionLogger.LogInfo("Single-user MySQL has already exited.");
                    return;
                }
                if (!CanOpenDatabaseConnection(options, Path.Combine(Directory.GetParent(mysqlRoot)!.FullName, "data")))
                {
                    MySqlInteractionLogger.LogError("Auto-stop skipped: the local database could not be verified. Stop the MySQL process manually.");
                    return;
                }
                StopMySql(mysqlRoot, options);
            }
            return;
        }

        StopMySql(mysqlRoot, options);
    }

    private static void StopMySql(string mysqlRoot, DatabaseOptions options)
    {
        var mysqladminPath = Path.Combine(mysqlRoot, "bin", "mysqladmin.exe");
        if (!File.Exists(mysqladminPath))
        {
            MySqlInteractionLogger.LogError($"Auto-stop skipped: mysqladmin.exe not found at '{mysqladminPath}'.");
            return;
        }

        try
        {
            MySqlInteractionLogger.LogInfo($"Auto-stop shutting down mysqld on port {options.Port}.");

            var startInfo = new ProcessStartInfo(mysqladminPath)
            {
                UseShellExecute = false,
                CreateNoWindow = true,
                RedirectStandardError = true
            };
            startInfo.ArgumentList.Add("--protocol=TCP");
            startInfo.ArgumentList.Add($"--port={options.Port}");
            startInfo.ArgumentList.Add("-u");
            startInfo.ArgumentList.Add(options.User);
            startInfo.ArgumentList.Add($"--password={options.Password}");
            startInfo.ArgumentList.Add("shutdown");

            using var process = Process.Start(startInfo);
            if (process is null)
            {
                MySqlInteractionLogger.LogError("Auto-stop failed: could not start mysqladmin.exe.");
                return;
            }

            if (!process.WaitForExit(10000))
            {
                MySqlInteractionLogger.LogError("Auto-stop timed out waiting for mysqladmin shutdown.");
                return;
            }

            if (process.ExitCode != 0)
            {
                var stderr = process.StandardError.ReadToEnd();
                MySqlInteractionLogger.LogError($"Auto-stop: mysqladmin shutdown exited with code {process.ExitCode}. {stderr}");
                return;
            }

            MySqlInteractionLogger.LogInfo("Auto-stop success: MySQL stopped.");
        }
        catch (Exception ex)
        {
            MySqlInteractionLogger.LogError($"Auto-stop failed: {ex.Message}");
        }
    }

    internal static bool ShouldAttemptLocalStart(string server)
    {
        if (string.IsNullOrWhiteSpace(server))
        {
            return false;
        }

        var normalized = server.Trim();
        if (string.Equals(normalized, "localhost", StringComparison.OrdinalIgnoreCase) ||
            string.Equals(normalized, "127.0.0.1", StringComparison.OrdinalIgnoreCase) ||
            string.Equals(normalized, "::1", StringComparison.OrdinalIgnoreCase))
        {
            return true;
        }

        var machineName = Environment.MachineName;
        if (string.Equals(normalized, machineName, StringComparison.OrdinalIgnoreCase))
        {
            return true;
        }

        var hostName = Dns.GetHostName();
        if (string.Equals(normalized, hostName, StringComparison.OrdinalIgnoreCase))
        {
            return true;
        }

        var shortHostName = hostName.Split('.').FirstOrDefault();
        return !string.IsNullOrWhiteSpace(shortHostName) &&
               string.Equals(normalized, shortHostName, StringComparison.OrdinalIgnoreCase);
    }

    private static bool WaitForPort(int port, TimeSpan timeout)
    {
        var deadline = DateTime.UtcNow + timeout;
        while (DateTime.UtcNow < deadline)
        {
            if (IsPortListening(port))
            {
                return true;
            }

            Thread.Sleep(250);
        }

        return false;
    }

    private static bool WaitForDatabaseConnection(DatabaseOptions options, TimeSpan timeout, Process? process = null, string? expectedDataRoot = null)
    {
        var deadline = DateTime.UtcNow + timeout;
        while (DateTime.UtcNow < deadline)
        {
            if (process is not null && process.HasExited)
            {
                throw new InvalidOperationException($"MySQL exited before it became ready (exit code {process.ExitCode}).");
            }
            if (CanOpenDatabaseConnection(options, expectedDataRoot) && (process is null || !process.HasExited))
            {
                return true;
            }

            Thread.Sleep(300);
        }

        return false;
    }

    internal static Exception? GetConnectionError(DatabaseOptions options)
    {
        try
        {
            var builder = new MySqlConnectionStringBuilder(options.ToConnectionString()) { ConnectionTimeout = 2 };
            using var connection = new MySqlConnection(builder.ConnectionString);
            connection.Open();
            return null;
        }
        catch (MySqlException ex)
        {
            return ex;
        }
    }

    private static bool CanOpenDatabaseConnection(DatabaseOptions options, string? expectedDataRoot = null)
    {
        try
        {
            var builder = new MySqlConnectionStringBuilder(options.ToConnectionString())
            {
                ConnectionTimeout = 2
            };

            using var connection = new MySqlConnection(builder.ConnectionString);
            connection.Open();
            if (expectedDataRoot is not null)
            {
                using var command = new MySqlCommand("SELECT @@datadir", connection);
                var actualDataRoot = command.ExecuteScalar() as string;
                if (string.IsNullOrWhiteSpace(actualDataRoot) ||
                    !string.Equals(Path.TrimEndingDirectorySeparator(Path.GetFullPath(actualDataRoot)),
                        Path.TrimEndingDirectorySeparator(Path.GetFullPath(expectedDataRoot)), StringComparison.OrdinalIgnoreCase))
                {
                    return false;
                }
            }
            return true;
        }
        catch
        {
            return false;
        }
    }

    private static bool IsPortListening(int port)
    {
        return CanConnect(IPAddress.Loopback, port) || CanConnect(IPAddress.IPv6Loopback, port);
    }

    private static bool CanConnect(IPAddress ipAddress, int port)
    {
        try
        {
            using var client = new TcpClient(ipAddress.AddressFamily);
            var connectTask = client.ConnectAsync(ipAddress, port);
            return connectTask.Wait(250) && client.Connected;
        }
        catch
        {
            return false;
        }
    }

    private static string ResolveDatabaseRoot(string appRoot)
    {
        var fullAppRoot = Path.GetFullPath(appRoot);
        var parent = Directory.GetParent(fullAppRoot)?.FullName;

        var candidates = new List<string>
        {
            Path.Combine(fullAppRoot, "..", "Database"),
            Path.Combine(fullAppRoot, "Database")
        };

        if (!string.IsNullOrWhiteSpace(parent))
        {
            candidates.Add(Path.Combine(parent, "Database"));
        }

        foreach (var candidate in candidates)
        {
            var resolved = Path.GetFullPath(candidate);
            var mysqlBin = Path.Combine(resolved, "mysql", "bin", "mysqld.exe");
            var dataPath = Path.Combine(resolved, "data");
            if (File.Exists(mysqlBin) && Directory.Exists(dataPath))
            {
                return resolved;
            }
        }

        return Path.GetFullPath(candidates[0]);
    }
}
