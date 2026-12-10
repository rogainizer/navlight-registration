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
            DatabaseOptions? databaseOptions = null;
            try
            {
                databaseOptions = DatabaseOptions.Load();
                DatabaseModeManager.StartConfiguredMode(databaseOptions, Environment.ProcessId);
            }
            catch (Exception ex)
            {
                DatabaseErrorDialog.Show(
                    null,
                    "Database Startup Failed",
                    DatabaseFailureDetails.Create(ex, databaseOptions));
            }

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
}
