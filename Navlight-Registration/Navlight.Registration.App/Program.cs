using Navlight.Registration.App.Models;
using Navlight.Registration.App.Services;

namespace Navlight.Registration.App;

internal static class Program
{
    [STAThread]
    static void Main()
    {
        ApplicationConfiguration.Initialize();
        Application.SetDefaultFont(new Font("Segoe UI", 15f));
        try
        {
            EnsureLocalMySqlIsRunning();

            using var modeSelectionForm = new ModeSelectionForm();
            if (modeSelectionForm.ShowDialog() != DialogResult.OK)
            {
                return;
            }

            Application.Run(new NavlightApplicationContext(modeSelectionForm.SelectedMode));
        }
        finally
        {
            MySqlAutoStarter.StopIfStarted();
        }
    }

    private static void EnsureLocalMySqlIsRunning()
    {
        try
        {
            var databaseOptions = DatabaseOptions.Load();
            if (databaseOptions.IsHostInstallation)
            {
                var resolved = HostDatabaseFallback.ResolveAtStartup(
                    databaseOptions,
                    MySqlAutoStarter.GetConnectionError,
                    error => MessageBox.Show(
                        "Navlight could not connect to the host database:" + Environment.NewLine + Environment.NewLine +
                        error.Message + Environment.NewLine + Environment.NewLine +
                        "Start this PC's local database in single-user mode for this app session? " +
                        "Other PCs will not be able to connect to it. The saved host address will not be changed.",
                        "Database Connection Failed",
                        MessageBoxButtons.YesNo,
                        MessageBoxIcon.Warning,
                        MessageBoxDefaultButton.Button2) == DialogResult.Yes,
                    local => MySqlAutoStarter.EnsureStartedIfNeeded(local, singleUserOnly: true));

                if (!ReferenceEquals(resolved, databaseOptions))
                {
                    DatabaseOptions.UseLocalServerForSession();
                    MessageBox.Show(
                        "The local database is running in single-user mode. Restart Navlight to use the host connection again.",
                        "Single-User Mode",
                        MessageBoxButtons.OK,
                        MessageBoxIcon.Information);
                }
                return;
            }

            MySqlAutoStarter.EnsureStartedIfNeeded(databaseOptions);
        }
        catch (Exception ex)
        {
            MessageBox.Show(
                "Navlight could not start local MySQL automatically." + Environment.NewLine + Environment.NewLine +
                ex.Message + Environment.NewLine + Environment.NewLine +
                "If this computer should host MySQL, start it using the Navlight Start MySQL shortcut and retry.",
                "MySQL Startup Warning",
                MessageBoxButtons.OK,
                MessageBoxIcon.Warning);
        }
    }
}
