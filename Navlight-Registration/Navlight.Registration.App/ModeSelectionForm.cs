using Navlight.Registration.App.Models;
using Navlight.Registration.App.Services;

namespace Navlight.Registration.App;

public enum AppMode
{
    Registration,
    TagAssignment,
    RegistrationAndTagAssignment,
    Admin
}

public sealed class ModeSelectionForm : Form
{
    public AppMode SelectedMode { get; private set; } = AppMode.Registration;

    public ModeSelectionForm()
    {
        Text = "Navlight";
        NavlightBranding.ApplyWindowIcon(this);
        StartPosition = FormStartPosition.CenterScreen;
        FormBorderStyle = FormBorderStyle.FixedDialog;
        MaximizeBox = false;
        MinimizeBox = false;
        ClientSize = new Size(630, 640);

        var layout = new TableLayoutPanel
        {
            Dock = DockStyle.Fill,
            ColumnCount = 1,
            RowCount = 8,
            Padding = new Padding(20)
        };
        layout.ColumnStyles.Add(new ColumnStyle(SizeType.Percent, 100));
        layout.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        layout.RowStyles.Add(new RowStyle(SizeType.AutoSize));
        layout.RowStyles.Add(new RowStyle(SizeType.Percent, 20f));
        layout.RowStyles.Add(new RowStyle(SizeType.Percent, 20f));
        layout.RowStyles.Add(new RowStyle(SizeType.Percent, 20f));
        layout.RowStyles.Add(new RowStyle(SizeType.Percent, 20f));
        layout.RowStyles.Add(new RowStyle(SizeType.Percent, 20f));
        layout.RowStyles.Add(new RowStyle(SizeType.AutoSize));

        var logoPictureBox = new PictureBox
        {
            Image = NavlightBranding.AppLogo,
            SizeMode = PictureBoxSizeMode.Zoom,
            Size = new Size(112, 112),
            Anchor = AnchorStyles.None,
            BackColor = Color.Black,
            Margin = new Padding(0, 0, 0, 12)
        };
        layout.Controls.Add(logoPictureBox, 0, 0);

        var headingLabel = new Label
        {
            Text = "Open Navlight in:",
            AutoSize = true,
            Font = new Font(Font, FontStyle.Bold),
            Margin = new Padding(0, 0, 0, 12)
        };
        layout.Controls.Add(headingLabel, 0, 1);

        var registrationButton = new Button
        {
            Text = "Registration",
            Dock = DockStyle.Fill,
            Height = 56,
            Margin = new Padding(0, 0, 0, 10)
        };
        registrationButton.Click += (_, _) => SelectMode(AppMode.Registration);

        var tagAssignmentButton = new Button
        {
            Text = "Tag Assignment",
            Dock = DockStyle.Fill,
            Height = 56,
            Margin = new Padding(0, 0, 0, 10)
        };
        tagAssignmentButton.Click += (_, _) => SelectMode(AppMode.TagAssignment);

        var combinedButton = new Button
        {
            Text = "Registration and Tag Assignment",
            Dock = DockStyle.Fill,
            Height = 56,
            Margin = new Padding(0, 0, 0, 10)
        };
        combinedButton.Click += (_, _) => SelectMode(AppMode.RegistrationAndTagAssignment);

        var adminButton = new Button
        {
            Text = "Admin",
            Dock = DockStyle.Fill,
            Height = 56,
            Margin = new Padding(0)
        };
        adminButton.Click += (_, _) => SelectMode(AppMode.Admin);

        var configurationButton = new Button
        {
            Text = "Configuration",
            Dock = DockStyle.Fill,
            Height = 56,
            Margin = new Padding(0)
        };
        configurationButton.Click += (_, _) => OpenConfiguration();

        var cancelButton = new Button
        {
            Text = "Cancel",
            AutoSize = true,
            Anchor = AnchorStyles.Right,
            DialogResult = DialogResult.Cancel,
            Margin = new Padding(0, 8, 0, 0)
        };

        layout.Controls.Add(registrationButton, 0, 2);
        layout.Controls.Add(tagAssignmentButton, 0, 3);
        layout.Controls.Add(combinedButton, 0, 4);
        layout.Controls.Add(adminButton, 0, 5);
        layout.Controls.Add(configurationButton, 0, 6);
        layout.Controls.Add(cancelButton, 0, 7);

        Controls.Add(layout);
        AcceptButton = registrationButton;
        CancelButton = cancelButton;
    }

    private void SelectMode(AppMode mode)
    {
        SelectedMode = mode;
        DialogResult = DialogResult.OK;
        Close();
    }

    private void OpenConfiguration()
    {
        try
        {
            using var form = new ConfigurationForm();
            form.ShowDialog(this);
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

            DatabaseErrorDialog.Show(
                this,
                "Configuration Could Not Be Opened",
                DatabaseFailureDetails.Create(ex, options, configurationError));
        }
    }
}
