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

    public ConfigurationForm()
    {
        var configuration = NavlightConfiguration.Load();
        Text = "Navlight Configuration";
        NavlightBranding.ApplyWindowIcon(this);
        StartPosition = FormStartPosition.CenterParent;
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = false;
        MinimizeBox = false;
        ClientSize = new Size(760, 390);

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

        var heading = new Label
        {
            Text = "Database and folder settings",
            AutoSize = true,
            Font = new Font(Font, FontStyle.Bold),
            Location = new Point(20, 18)
        };
        Controls.Add(heading);

        Controls.Add(MakeLabel("Database mode", 20, 60));
        _roleComboBox.SetBounds(190, 56, 240, 28);
        _roleComboBox.SelectedIndexChanged += (_, _) => UpdateRoleControls();
        Controls.Add(_roleComboBox);

        _hostLabel.Location = new Point(20, 98);
        _hostNameValue.Location = new Point(190, 98);
        Controls.Add(_hostLabel);
        Controls.Add(_hostNameValue);

        _clientHostLabel.Location = new Point(20, 98);
        _clientHostTextBox.SetBounds(190, 94, 420, 26);
        _clientHostTextBox.PlaceholderText = "Enter the host computer name";
        Controls.Add(_clientHostLabel);
        Controls.Add(_clientHostTextBox);

        var foldersGroup = new GroupBox
        {
            Text = "Folders",
            Location = new Point(20, 138),
            Size = new Size(720, 142)
        };
        Controls.Add(foldersGroup);

        foldersGroup.Controls.Add(MakeLabel("Navlight Folder", 12, 31));
        _navlightFolderTextBox.SetBounds(160, 27, 445, 26);
        foldersGroup.Controls.Add(_navlightFolderTextBox);
        _navlightBrowseButton.SetBounds(612, 26, 92, 28);
        _navlightBrowseButton.Click += (_, _) => BrowseForFolder(_navlightFolderTextBox);
        foldersGroup.Controls.Add(_navlightBrowseButton);

        foldersGroup.Controls.Add(MakeLabel("Entry Folder", 12, 78));
        _entryFolderTextBox.SetBounds(160, 74, 445, 26);
        foldersGroup.Controls.Add(_entryFolderTextBox);
        _entryBrowseButton.SetBounds(612, 73, 92, 28);
        _entryBrowseButton.Click += (_, _) => BrowseForFolder(_entryFolderTextBox);
        foldersGroup.Controls.Add(_entryBrowseButton);

        _statusLabel.SetBounds(20, 300, 720, 24);
        Controls.Add(_statusLabel);

        _updateButton.SetBounds(548, 342, 92, 30);
        _cancelButton.SetBounds(648, 342, 92, 30);
        _updateButton.Click += async (_, _) => await UpdateConfigurationAsync();
        Controls.Add(_updateButton);
        Controls.Add(_cancelButton);

        AcceptButton = _updateButton;
        CancelButton = _cancelButton;
        UpdateRoleControls();
    }

    private static Label MakeLabel(string text, int x, int y)
    {
        return new Label
        {
            Text = text,
            AutoSize = true,
            Location = new Point(x, y)
        };
    }

    private void UpdateRoleControls()
    {
        var role = GetSelectedRole();
        _hostLabel.Visible = role == DatabaseRole.Host;
        _hostNameValue.Visible = role == DatabaseRole.Host;
        _clientHostLabel.Visible = role == DatabaseRole.Client;
        _clientHostTextBox.Visible = role == DatabaseRole.Client;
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
