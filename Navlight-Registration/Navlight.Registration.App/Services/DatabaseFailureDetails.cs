using System.Net;
using System.Net.Sockets;
using System.Text;
using Navlight.Registration.App.Models;

namespace Navlight.Registration.App.Services;

internal static class DatabaseFailureDetails
{
    internal static string Create(Exception exception, DatabaseOptions? options, Exception? configurationError = null)
    {
        var details = new StringBuilder();
        details.AppendLine("Database startup or connection failed.");
        details.AppendLine();
        details.AppendLine("Exception details:");
        details.AppendLine(exception.ToString());
        if (configurationError is not null)
        {
            details.AppendLine();
            details.AppendLine("Additional configuration-reading error:");
            details.AppendLine(configurationError.ToString());
        }

        if (options is not null)
        {
            details.AppendLine();
            details.AppendLine($"Mode: {options.InstallationMode}");
            details.AppendLine($"Database server: {options.Server}");
            details.AppendLine($"Database port: {options.Port}");
            details.AppendLine($"Database name: {options.Database}");
            details.AppendLine($"Database user: {options.User}");
            AppendNetworkDiagnostics(details, options);
        }

        AppendLog(details, Path.Combine(AppContext.BaseDirectory, "navlight-mysql.log"), "Navlight MySQL log");
        var dataRoot = Path.GetFullPath(Path.Combine(AppContext.BaseDirectory, "..", "Database", "data"));
        try
        {
            if (Directory.Exists(dataRoot))
            {
                var errorLog = Directory.GetFiles(dataRoot, "*.err")
                    .Select(path => new FileInfo(path))
                    .OrderByDescending(file => file.LastWriteTimeUtc)
                    .FirstOrDefault();
                if (errorLog is not null)
                {
                    AppendLog(details, errorLog.FullName, "Latest MySQL server error log");
                }
            }
        }
        catch (Exception ex)
        {
            details.AppendLine();
            details.AppendLine($"Could not inspect MySQL error logs in '{dataRoot}': {ex}");
        }

        details.AppendLine();
        details.AppendLine("Check the host name, port, database credentials, MySQL files and error logs, and firewall access.");
        return details.ToString();
    }

    private static void AppendNetworkDiagnostics(StringBuilder details, DatabaseOptions options)
    {
        details.AppendLine();
        details.AppendLine("Network diagnostics:");
        try
        {
            var addresses = Dns.GetHostAddresses(options.Server);
            details.AppendLine($"Resolved addresses: {(addresses.Length == 0 ? "none" : string.Join(", ", addresses.Select(address => address.ToString())))}");
            foreach (var address in addresses.Take(8))
            {
                details.AppendLine($"TCP {address}:{options.Port}: {Probe(address, options.Port)}");
            }
        }
        catch (Exception ex)
        {
            details.AppendLine($"Name resolution failed: {ex}");
        }
    }

    private static string Probe(IPAddress address, int port)
    {
        try
        {
            using var client = new TcpClient(address.AddressFamily);
            var connection = client.ConnectAsync(address, port);
            if (!connection.Wait(TimeSpan.FromSeconds(1)))
            {
                return "timed out";
            }
            return client.Connected ? "reachable" : "not reachable";
        }
        catch (Exception ex)
        {
            return $"failed: {ex.GetBaseException().Message}";
        }
    }

    internal static void AppendLog(StringBuilder details, string path, string title)
    {
        details.AppendLine();
        details.AppendLine($"{title}: {path}");
        if (!File.Exists(path))
        {
            details.AppendLine("Log file not found.");
            return;
        }

        try
        {
            using var stream = new FileStream(path, FileMode.Open, FileAccess.Read, FileShare.ReadWrite | FileShare.Delete);
            using var reader = new StreamReader(stream);
            var lines = new Queue<string>();
            while (reader.ReadLine() is { } line)
            {
                lines.Enqueue(line);
                if (lines.Count > 60)
                {
                    lines.Dequeue();
                }
            }
            details.AppendLine(string.Join(Environment.NewLine, lines));
        }
        catch (Exception ex)
        {
            details.AppendLine($"Could not read log: {ex.Message}");
        }
    }
}

internal static class DatabaseErrorDialog
{
    internal static void Show(IWin32Window? owner, string title, string details)
    {
        using var form = new Form
        {
            Text = title,
            StartPosition = owner is null ? FormStartPosition.CenterScreen : FormStartPosition.CenterParent,
            MinimumSize = new Size(640, 420),
            Size = new Size(900, 680),
            FormBorderStyle = FormBorderStyle.Sizable,
            MinimizeBox = false
        };

        var textBox = new TextBox
        {
            Dock = DockStyle.Fill,
            Multiline = true,
            ReadOnly = true,
            ScrollBars = ScrollBars.Both,
            WordWrap = false,
            Font = new Font(FontFamily.GenericMonospace, 9f),
            Text = details
        };
        var copyButton = new Button { Text = "Copy details", AutoSize = true };
        copyButton.Click += (_, _) => Clipboard.SetText(details);
        var closeButton = new Button { Text = "Close", AutoSize = true, DialogResult = DialogResult.OK };
        var buttons = new FlowLayoutPanel
        {
            Dock = DockStyle.Bottom,
            AutoSize = true,
            FlowDirection = FlowDirection.RightToLeft,
            Padding = new Padding(8)
        };
        buttons.Controls.Add(closeButton);
        buttons.Controls.Add(copyButton);

        form.Controls.Add(textBox);
        form.Controls.Add(buttons);
        form.AcceptButton = closeButton;

        if (owner is null)
        {
            form.ShowDialog();
        }
        else
        {
            form.ShowDialog(owner);
        }
    }
}
