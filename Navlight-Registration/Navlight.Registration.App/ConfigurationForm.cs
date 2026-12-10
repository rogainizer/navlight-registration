using System.Reflection;
using Navlight.Registration.App.Models;
using Navlight.Registration.App.Services;

namespace Navlight.Registration.App;

internal sealed class ConfigurationForm : Form
{
    private readonly ComboBox _roleComboBox = new() { DropDownStyle = ComboBoxStyle.DropDownList };
    private readonly Label _hostNameValue = new() { AutoSize = true, Text = Environment.MachineName };
    private readonly TextBox _clientHostTextBox = new();
    private readonly Label _hostLabel = new() { Text = "This computer", AutoSize = true };
    private readonly Label _clientHostLabel = new() { Text = "Host computer", AutoSize = true };
    private readonly TextBox _navlightFolderTextBox = new();
    private readonly TextBox _entryFolderTextBox = new();
    private readonly Button _navlightBrowseButton = new() { Text = "Browse..." };
    private readonly Button _entryBrowseButton = new() { Text = "Browse..." };
    private readonly Button _updateButton = new() { Text = "Update" };
    private readonly Button _cancelButton = new() { Text = "Cancel", DialogResult = DialogResult.Cancel };
    private readonly Label _statusLabel = new() { AutoSize = true };

    public ConfigurationForm() : this(NavlightConfiguration.Load())
    {
    }

    internal ConfigurationForm(NavlightConfiguration configuration)
    {
        Text = "Navlight Configuration";
        NavlightBranding.ApplyWindowIcon(this);
        StartPosition = FormStartPosition.CenterParent;
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = false;
        MinimizeBox = false;
        AutoSize = true;
        AutoSizeMode = AutoSizeMode.GrowAndShrink;

        _roleComboBox.Items.AddRange(["Single User", "Host", "Client"]);
        _roleComboBox.SelectedIndex = configuration.Role switch
        {
            DatabaseRole.Host => 1,
            DatabaseRole.Client => 2,
            _ => 0
        };
        _clientHostTextBox.Text = configuration.ClientHost;
        _navlightFolderTextBox.Text = configuration.NavlightFolder;
        _entryFolderTextBox.Text = configuration.EntryFolder;

        var layout = new TableLayoutPanel
        {
            AutoSize = true,
            AutoSizeMode = AutoSizeMode.GrowAndShrink,
            ColumnCount = 1,
            Dock = DockStyle.Fill,
            Padding = new Padding(20)
        };
        layout.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
        Controls.Add(layout);

        var heading = new Label
        {
            Text = "Database and folder settings",
            AutoSize = true,
            Font = new Font(Font, FontStyle.Bold),
            Margin = new Padding(0, 0, 0, 12)
        };
        layout.Controls.Add(heading);

        var version = typeof(ConfigurationForm).Assembly.GetCustomAttribute<AssemblyInformationalVersionAttribute>()?.InformationalVersion
            ?? typeof(ConfigurationForm).Assembly.GetName().Version?.ToString()
            ?? "unknown";
        layout.Controls.Add(new Label { Text = $"Version: {version}", AutoSize = true, Margin = new Padding(0, 0, 0, 12) });

        var modeLayout = new TableLayoutPanel { AutoSize = true, AutoSizeMode = AutoSizeMode.GrowAndShrink, ColumnCount = 2 };
        modeLayout.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
        modeLayout.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
        modeLayout.Controls.Add(MakeLabel("Database mode"), 0, 0);
        _roleComboBox.AutoSize = true;
        _roleComboBox.MinimumSize = new Size(240, 0);
        _roleComboBox.SelectedIndexChanged += (_, _) => UpdateRoleControls();
        modeLayout.Controls.Add(_roleComboBox, 1, 0);
        layout.Controls.Add(modeLayout);

        var hostLayout = new TableLayoutPanel { AutoSize = true, AutoSizeMode = AutoSizeMode.GrowAndShrink, ColumnCount = 2 };
        hostLayout.Controls.Add(_hostLabel, 0, 0);
        hostLayout.Controls.Add(_hostNameValue, 1, 0);
        layout.Controls.Add(hostLayout);

        var clientLayout = new TableLayoutPanel { AutoSize = true, AutoSizeMode = AutoSizeMode.GrowAndShrink, ColumnCount = 2 };
        clientLayout.Controls.Add(_clientHostLabel, 0, 0);
        _clientHostTextBox.MinimumSize = new Size(300, 0);
        _clientHostTextBox.PlaceholderText = "Enter the host computer name";
        clientLayout.Controls.Add(_clientHostTextBox, 1, 0);
        layout.Controls.Add(clientLayout);

        var foldersGroup = new GroupBox
        {
            Text = "Folders",
            AutoSize = true,
            AutoSizeMode = AutoSizeMode.GrowAndShrink,
            Dock = DockStyle.Fill,
            Padding = new Padding(12),
            Margin = new Padding(0, 12, 0, 12)
        };
        var foldersLayout = new TableLayoutPanel
        {
            AutoSize = true,
            AutoSizeMode = AutoSizeMode.GrowAndShrink,
            ColumnCount = 3,
            Dock = DockStyle.Fill
        };
        foldersLayout.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
        foldersLayout.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
        foldersLayout.ColumnStyles.Add(new ColumnStyle(SizeType.AutoSize));
        foldersGroup.Controls.Add(foldersLayout);
        layout.Controls.Add(foldersGroup);

        foldersLayout.Controls.Add(MakeLabel("Navlight Folder"), 0, 0);
        _navlightFolderTextBox.MinimumSize = new Size(300, 0);
        foldersLayout.Controls.Add(_navlightFolderTextBox, 1, 0);
        _navlightBrowseButton.AutoSize = true;
        _navlightBrowseButton.Click += (_, _) => BrowseForFolder(_navlightFolderTextBox);
        foldersLayout.Controls.Add(_navlightBrowseButton, 2, 0);

        foldersLayout.Controls.Add(MakeLabel("Entry Folder"), 0, 1);
        _entryFolderTextBox.MinimumSize = new Size(300, 0);
        foldersLayout.Controls.Add(_entryFolderTextBox, 1, 1);
        _entryBrowseButton.AutoSize = true;
        _entryBrowseButton.Click += (_, _) => BrowseForFolder(_entryFolderTextBox);
        foldersLayout.Controls.Add(_entryBrowseButton, 2, 1);

        layout.Controls.Add(_statusLabel);
        var buttons = new FlowLayoutPanel
        {
            AutoSize = true,
            AutoSizeMode = AutoSizeMode.GrowAndShrink,
            Anchor = AnchorStyles.Right,
            WrapContents = false,
            Margin = new Padding(0, 12, 0, 0)
        };
        _updateButton.AutoSize = true;
        _cancelButton.AutoSize = true;
        _updateButton.Click += async (_, _) => await UpdateConfigurationAsync();
        buttons.Controls.Add(_updateButton);
        buttons.Controls.Add(_cancelButton);
        layout.Controls.Add(buttons);

        AcceptButton = _updateButton;
        CancelButton = _cancelButton;
        UpdateRoleControls();
    }

    private static Label MakeLabel(string text)
    {
        return new Label
        {
            Text = text,
            AutoSize = true,
            Anchor = AnchorStyles.Left
        };
    }

    private void UpdateRoleControls()
    {
        var role = GetSelectedRole();
        _hostLabel.Parent!.Visible = role == DatabaseRole.Host;
        _clientHostLabel.Parent!.Visible = role == DatabaseRole.Client;
    }

    private DatabaseRole GetSelectedRole()
    {
        return _roleComboBox.SelectedIndex switch
        {
            1 => DatabaseRole.Host,
            2 => DatabaseRole.Client,
            _ => DatabaseRole.SingleUser
        };
    }

    private void BrowseForFolder(TextBox folderTextBox)
    {
        using var dialog = new FolderBrowserDialog
        {
            SelectedPath = folderTextBox.Text,
            ShowNewFolderButton = true
        };
        if (dialog.ShowDialog(this) == DialogResult.OK)
        {
            folderTextBox.Text = dialog.SelectedPath;
        }
    }

    private async Task UpdateConfigurationAsync()
    {
        var configuration = new NavlightConfiguration
        {
            Role = GetSelectedRole(),
            ClientHost = _clientHostTextBox.Text.Trim(),
            NavlightFolder = _navlightFolderTextBox.Text.Trim(),
            EntryFolder = _entryFolderTextBox.Text.Trim()
        };

        ToggleBusyState(true, "Updating settings and restarting the database...");
        try
        {
            await Task.Run(() => DatabaseModeManager.Update(configuration, Environment.ProcessId));
            MessageBox.Show(
                this,
                "The configuration was updated and the database is ready for the selected mode.",
                "Configuration Updated",
                MessageBoxButtons.OK,
                MessageBoxIcon.Information);
            DialogResult = DialogResult.OK;
            Close();
        }
        catch (Exception ex)
        {
            DatabaseOptions? options = null;
            Exception? configurationError = null;
            try
            {
                options = DatabaseOptions.Load();
            }
            catch (Exception loadError)
            {
                configurationError = loadError;
            }

            var details = DatabaseFailureDetails.Create(ex, options, configurationError);
            _statusLabel.Text = "Update failed. Review the diagnostic details.";
            DatabaseErrorDialog.Show(this, "Database Configuration Failed", details);
        }
        finally
        {
            if (!IsDisposed)
            {
                ToggleBusyState(false, _statusLabel.Text);
            }
        }
    }

    private void ToggleBusyState(bool busy, string status)
    {
        _roleComboBox.Enabled = !busy;
        _clientHostTextBox.Enabled = !busy;
        _navlightFolderTextBox.Enabled = !busy;
        _entryFolderTextBox.Enabled = !busy;
        _navlightBrowseButton.Enabled = !busy;
        _entryBrowseButton.Enabled = !busy;
        _updateButton.Enabled = !busy;
        _cancelButton.Enabled = !busy;
        UseWaitCursor = busy;
        _statusLabel.Text = status;
    }
}
