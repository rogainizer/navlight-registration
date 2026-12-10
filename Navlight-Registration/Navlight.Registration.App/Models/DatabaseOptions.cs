using System.Net;
using System.Text.Json;
using MySqlConnector;

namespace Navlight.Registration.App.Models;

public sealed class DatabaseOptions
{
    public string Server { get; init; } = string.Empty;
    public int Port { get; init; } = 3306;
    public string Database { get; init; } = string.Empty;
    public string User { get; init; } = string.Empty;
    public string Password { get; init; } = string.Empty;
    public string InstallationMode { get; init; } = string.Empty;

    internal bool IsHostInstallation => string.Equals(InstallationMode, "HostAndClient", StringComparison.OrdinalIgnoreCase);
    internal bool IsClientInstallation => string.Equals(InstallationMode, "ClientOnly", StringComparison.OrdinalIgnoreCase);
    internal bool IsSingleUserInstallation => !IsHostInstallation && !IsClientInstallation;

    internal DatabaseOptions WithServer(string server) => new()
    {
        Server = server,
        Port = Port,
        Database = Database,
        User = User,
        Password = Password,
        InstallationMode = InstallationMode
    };

    internal static bool IsLocalServer(string server)
    {
        if (string.IsNullOrWhiteSpace(server))
        {
            return false;
        }

        var normalized = server.Trim();
        if (string.Equals(normalized, "localhost", StringComparison.OrdinalIgnoreCase) ||
            string.Equals(normalized, "127.0.0.1", StringComparison.OrdinalIgnoreCase) ||
            string.Equals(normalized, "::1", StringComparison.OrdinalIgnoreCase) ||
            string.Equals(normalized, Environment.MachineName, StringComparison.OrdinalIgnoreCase))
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

    public string ToConnectionString()
    {
        var builder = new MySqlConnectionStringBuilder
        {
            Server = (IsSingleUserInstallation &&
                (string.Equals(Server, "localhost", StringComparison.OrdinalIgnoreCase) || Server == "::1")) ||
                (IsHostInstallation && IsLocalServer(Server))
                ? "127.0.0.1"
                : Server,
            Port = (uint)Port,
            Database = Database,
            UserID = User,
            Password = Password,
            AllowUserVariables = true,
            AllowPublicKeyRetrieval = true,
            SslMode = MySqlSslMode.None
        };

        return builder.ConnectionString;
    }

    public static DatabaseOptions Load()
    {
        var configPath = Path.Combine(AppContext.BaseDirectory, "appsettings.json");
        return LoadFromPath(configPath);
    }

    internal static DatabaseOptions LoadFromPath(string configPath)
    {
        if (!File.Exists(configPath))
        {
            throw new InvalidOperationException($"Configuration file not found: {configPath}");
        }

        using var document = JsonDocument.Parse(File.ReadAllText(configPath));
        if (!document.RootElement.TryGetProperty("Database", out var databaseSection))
        {
            throw new InvalidOperationException("Database configuration section is missing.");
        }

        return new DatabaseOptions
        {
            Server = databaseSection.GetProperty("Server").GetString() ?? string.Empty,
            Port = databaseSection.GetProperty("Port").GetInt32(),
            Database = databaseSection.GetProperty("Database").GetString() ?? string.Empty,
            User = databaseSection.GetProperty("User").GetString() ?? string.Empty,
            Password = databaseSection.GetProperty("Password").GetString() ?? string.Empty,
            InstallationMode = document.RootElement.TryGetProperty("InstallationMode", out var mode)
                ? mode.GetString() ?? string.Empty
                : string.Empty
        };
    }
}
