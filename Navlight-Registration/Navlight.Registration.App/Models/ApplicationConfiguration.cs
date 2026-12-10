using System.Net;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text;

namespace Navlight.Registration.App.Models;

internal enum DatabaseRole
{
    SingleUser,
    Host,
    Client
}

internal sealed class NavlightConfiguration
{
    public DatabaseRole Role { get; init; }
    public string ClientHost { get; init; } = string.Empty;
    public string NavlightFolder { get; init; } = string.Empty;
    public string EntryFolder { get; init; } = string.Empty;

    internal static NavlightConfiguration Load() => LoadFromPath(GetConfigPath());

    internal static NavlightConfiguration LoadFromPath(string configPath)
    {
        if (!File.Exists(configPath))
        {
            throw new InvalidOperationException($"Configuration file not found: {configPath}");
        }

        var root = JsonNode.Parse(File.ReadAllText(configPath)) as JsonObject
            ?? throw new InvalidOperationException($"Configuration file is not a JSON object: {configPath}");
        var database = root["Database"] as JsonObject
            ?? throw new InvalidOperationException("Database configuration section is missing.");
        var folders = root["Folders"] as JsonObject;
        var installationMode = GetString(root["InstallationMode"]);
        var server = GetString(database["Server"]) ?? string.Empty;
        var role = installationMode switch
        {
            "HostAndClient" or "Host" => DatabaseRole.Host,
            "ClientOnly" or "Client" => DatabaseRole.Client,
            _ => DatabaseRole.SingleUser
        };

        return new NavlightConfiguration
        {
            Role = role,
            ClientHost = role == DatabaseRole.Client ? server : string.Empty,
            NavlightFolder = GetFolderPath(folders?["NavlightFolder"], AppContext.BaseDirectory),
            EntryFolder = GetFolderPath(folders?["EntryFolder"], Path.Combine(AppContext.BaseDirectory, "EntryLists"))
        };
    }

    internal void Save() => SaveToPath(GetConfigPath());

    internal void SaveToPath(string configPath)
    {
        Validate();
        if (!File.Exists(configPath))
        {
            throw new InvalidOperationException($"Configuration file not found: {configPath}");
        }

        var root = JsonNode.Parse(File.ReadAllText(configPath)) as JsonObject
            ?? throw new InvalidOperationException($"Configuration file is not a JSON object: {configPath}");
        var database = root["Database"] as JsonObject
            ?? throw new InvalidOperationException("Database configuration section is missing.");

        database["Server"] = Role switch
        {
            DatabaseRole.SingleUser => "localhost",
            DatabaseRole.Host => Environment.MachineName,
            DatabaseRole.Client => ClientHost.Trim(),
            _ => throw new InvalidOperationException($"Unsupported database role: {Role}")
        };
        root["InstallationMode"] = Role switch
        {
            DatabaseRole.SingleUser => "SingleUser",
            DatabaseRole.Host => "HostAndClient",
            DatabaseRole.Client => "ClientOnly",
            _ => throw new InvalidOperationException($"Unsupported database role: {Role}")
        };

        var folders = root["Folders"] as JsonObject ?? new JsonObject();
        folders["NavlightFolder"] = Path.GetFullPath(NavlightFolder);
        folders["EntryFolder"] = Path.GetFullPath(EntryFolder);
        root["Folders"] = folders;

        var fullConfigPath = Path.GetFullPath(configPath);
        var temporaryPath = Path.Combine(Path.GetDirectoryName(fullConfigPath)!, $".appsettings-{Guid.NewGuid():N}.tmp");
        try
        {
            File.WriteAllText(temporaryPath, root.ToJsonString(new JsonSerializerOptions { WriteIndented = true }), new UTF8Encoding(false));
            File.Replace(temporaryPath, fullConfigPath, null);
        }
        finally
        {
            if (File.Exists(temporaryPath))
            {
                File.Delete(temporaryPath);
            }
        }
    }

    internal void Validate()
    {
        if (string.IsNullOrWhiteSpace(NavlightFolder) || !Directory.Exists(NavlightFolder))
        {
            throw new InvalidOperationException($"Navlight Folder does not exist: {NavlightFolder}");
        }
        if (string.IsNullOrWhiteSpace(EntryFolder) || !Directory.Exists(EntryFolder))
        {
            throw new InvalidOperationException($"Entry Folder does not exist: {EntryFolder}");
        }
        if (Role == DatabaseRole.Client && string.IsNullOrWhiteSpace(ClientHost))
        {
            throw new InvalidOperationException("Enter the host computer name for Client mode.");
        }
        if (Role == DatabaseRole.Client && IPAddress.TryParse(ClientHost.Trim(), out _))
        {
            throw new InvalidOperationException("Enter the host computer name, not an IP address, for Client mode.");
        }
    }

    private static string? GetString(JsonNode? node)
    {
        return node is JsonValue value && value.TryGetValue<string>(out var result)
            ? result
            : null;
    }

    private static string GetFolderPath(JsonNode? node, string defaultPath)
    {
        var path = GetString(node);
        return string.IsNullOrWhiteSpace(path) ? defaultPath : path;
    }

    private static string GetConfigPath() => Path.Combine(AppContext.BaseDirectory, "appsettings.json");
}
