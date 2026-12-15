using System.Runtime.ExceptionServices;
using ClosedXML.Excel;
using Navlight.Registration.App.Models;
using Xunit;

namespace Navlight.Registration.App.Tests;

public sealed class AdminSpreadsheetImportDialogTests
{
    [Fact]
    public void AppOutput_ContainsUsableSampleWorkbook()
    {
        var appFolder = Path.GetDirectoryName(typeof(AdminSpreadsheetImportDialog).Assembly.Location)!;
        var path = Path.Combine(appFolder, "Entries.xlsx");
        Assert.True(File.Exists(path), "The application output does not contain Entries.xlsx.");
        using var workbook = new XLWorkbook(path);
        Assert.NotEmpty(workbook.Worksheets);
    }

    [Fact]
    public void AppOutput_ContainsUsableEnteroSample()
    {
        var appFolder = Path.GetDirectoryName(typeof(AdminSpreadsheetImportDialog).Assembly.Location)!;
        var path = Path.Combine(appFolder, "EntryLists", "entero.csv");
        Assert.True(File.Exists(path), "The application output does not contain EntryLists\\entero.csv.");
        Assert.NotEmpty(AdminSpreadsheetImportDialog.ReadEnteroCsv(path, true));
    }

    [Fact]
    public void LoadDialog_FitsSmallWorkingAreaAndCanScroll()
    {
        Exception? failure = null;
        var thread = new Thread(() =>
        {
            try
            {
                using var dialog = new AdminSpreadsheetImportDialog(new DatabaseOptions());
                using var font = new Font("Segoe UI", 28f);
                dialog.Font = font;
                dialog.StartPosition = FormStartPosition.Manual;
                dialog.Location = new Point(400, 300);
                var workingArea = new Rectangle(100, 50, 640, 300);
                dialog.FitToWorkingArea(workingArea);
                dialog.CreateControl();
                dialog.PerformLayout();

                Assert.True(workingArea.Contains(dialog.Bounds), $"Dialog {dialog.Bounds} exceeds {workingArea}.");
                var viewport = Assert.IsType<Panel>(Assert.Single(dialog.Controls.Cast<Control>()));
                var root = Assert.IsType<TableLayoutPanel>(Assert.Single(viewport.Controls.Cast<Control>()));
                Assert.True(viewport.AutoScroll);
                var footer = Assert.IsType<FlowLayoutPanel>(root.GetControlFromPosition(0, 3));
                Assert.True(viewport.VerticalScroll.Visible, "The dialog cannot scroll to controls below the visible area.");
                Assert.True(root.ClientRectangle.Contains(footer.Bounds), $"The footer is outside the scrollable content: root {root.ClientRectangle}, footer {footer.Bounds}, viewport {viewport.ClientRectangle}, display {viewport.DisplayRectangle}.");
                Assert.True(viewport.DisplayRectangle.Contains(root.Bounds), "The content is outside the scrollable area.");
                var fields = Assert.IsType<TableLayoutPanel>(root.GetControlFromPosition(0, 1));
                var summary = Assert.IsType<Panel>(root.GetControlFromPosition(0, 2));
                foreach (Control control in fields.Controls)
                {
                    Assert.True(fields.ClientRectangle.Contains(control.Bounds), $"Field '{control.Text}' is clipped.");
                }
                Assert.True(summary.Height >= 80 && summary.Top >= fields.Bottom && footer.Top >= summary.Bottom,
                    "The fields, summary and actions overlap.");
                foreach (Control control in footer.Controls)
                {
                    Assert.True(footer.ClientRectangle.Contains(control.Bounds), $"Action '{control.Text}' is clipped.");
                }
            }
            catch (Exception ex)
            {
                failure = ex;
            }
        });
        thread.SetApartmentState(ApartmentState.STA);
        thread.Start();
        thread.Join();

        if (failure is not null)
        {
            ExceptionDispatchInfo.Capture(failure).Throw();
        }
    }

    [Theory]
    [InlineData(15f)]
    [InlineData(20f)]
    [InlineData(28f)]
    [InlineData(34f)]
    public void LoadDialog_FieldsAndActionsFitAtLargerFonts(float fontSize)
    {
        Exception? failure = null;
        var thread = new Thread(() =>
        {
            try
            {
                using var dialog = new AdminSpreadsheetImportDialog(new DatabaseOptions());
                using var font = new Font("Segoe UI", fontSize);
                dialog.Font = font;
                dialog.CreateControl();
                dialog.PerformLayout();

                var viewport = Assert.IsType<Panel>(Assert.Single(dialog.Controls.Cast<Control>()));
                var root = Assert.IsType<TableLayoutPanel>(Assert.Single(viewport.Controls.Cast<Control>()));
                var fields = Assert.IsType<TableLayoutPanel>(root.GetControlFromPosition(0, 1));
                var footer = Assert.IsType<FlowLayoutPanel>(root.GetControlFromPosition(0, 3));
                if (fontSize == 15f)
                {
                    Assert.True(viewport.ClientRectangle.Contains(root.Bounds), "The default layout should fit without scrolling.");
                }
                foreach (Control control in fields.Controls)
                {
                    Assert.True(fields.ClientRectangle.Contains(control.Bounds), $"Field '{control.Text}' is clipped.");
                }

                Assert.True(root.ClientRectangle.Contains(footer.Bounds), $"The footer is clipped: root {root.ClientRectangle}, footer {footer.Bounds}, dialog {dialog.Size}.");
                foreach (Control control in footer.Controls)
                {
                    Assert.True(footer.ClientRectangle.Contains(control.Bounds), $"Action '{control.Text}' is clipped.");
                }
            }
            catch (Exception ex)
            {
                failure = ex;
            }
        });
        thread.SetApartmentState(ApartmentState.STA);
        thread.Start();
        thread.Join();

        if (failure is not null)
        {
            ExceptionDispatchInfo.Capture(failure).Throw();
        }
    }

    [Fact]
    public void ImportFailure_RemainsVisibleAfterControlsAreReenabled()
    {
        var path = Path.GetTempFileName();
        try
        {
            File.WriteAllText(path, "101, ,XV,Alex,Team");
            Exception? failure = null;
            var thread = new Thread(() =>
            {
                try
                {
                    using var dialog = new AdminSpreadsheetImportDialog(new DatabaseOptions());
                    var viewport = Assert.IsType<Panel>(Assert.Single(dialog.Controls.Cast<Control>()));
                    var root = Assert.IsType<TableLayoutPanel>(Assert.Single(viewport.Controls.Cast<Control>()));
                    var fileLayout = Assert.IsType<TableLayoutPanel>(root.GetControlFromPosition(0, 1));
                    var eventName = Assert.IsType<TextBox>(fileLayout.GetControlFromPosition(1, 0));
                    var fileType = Assert.IsType<ComboBox>(fileLayout.GetControlFromPosition(1, 2));
                    var filePath = Assert.IsType<TextBox>(fileLayout.GetControlFromPosition(1, 3));
                    var hasHeader = Assert.IsType<CheckBox>(fileLayout.GetControlFromPosition(1, 4));
                    var summary = Assert.IsType<Panel>(root.GetControlFromPosition(0, 2));
                    var summaryLabel = Assert.IsType<Label>(Assert.Single(summary.Controls.Cast<Control>()));
                    var footer = Assert.IsType<FlowLayoutPanel>(root.GetControlFromPosition(0, 3));
                    var status = Assert.Single(footer.Controls.OfType<Label>());
                    var loadButton = Assert.Single(footer.Controls.OfType<Button>(), button => button.Text == "Load");

                    eventName.Text = "Event";
                    fileType.SelectedIndex = 1;
                    filePath.Text = path;
                    hasHeader.Checked = false;
                    dialog.ImportButton_ClickAsync().GetAwaiter().GetResult();

                    Assert.Contains("exactly 6 columns", summaryLabel.Text);
                    Assert.Contains("Load failed", status.Text);
                    Assert.Equal(Color.Firebrick, summaryLabel.ForeColor);
                    Assert.True(loadButton.Enabled);
                }
                catch (Exception ex)
                {
                    failure = ex;
                }
            });
            thread.SetApartmentState(ApartmentState.STA);
            thread.Start();
            thread.Join();

            if (failure is not null)
            {
                ExceptionDispatchInfo.Capture(failure).Throw();
            }
        }
        finally
        {
            File.Delete(path);
        }
    }

    [Theory]
    [InlineData(820, 650)]
    [InlineData(780, 600)]
    public void FileSelector_IsVisibleWithinDialogLayout(int width, int height)
    {
        Exception? failure = null;
        var thread = new Thread(() =>
        {
            try
            {
                using var dialog = new AdminSpreadsheetImportDialog(new DatabaseOptions());
                using var font = new Font("Segoe UI", 15f);
                dialog.Font = font;
                dialog.Size = new Size(width, height);
                dialog.CreateControl();
                dialog.PerformLayout();

                var viewport = Assert.IsType<Panel>(Assert.Single(dialog.Controls.Cast<Control>()));
                var root = Assert.IsType<TableLayoutPanel>(Assert.Single(viewport.Controls.Cast<Control>()));
                var fileLayout = Assert.IsType<TableLayoutPanel>(root.GetControlFromPosition(0, 1));
                var fileType = Assert.IsType<ComboBox>(fileLayout.GetControlFromPosition(1, 2));
                var append = Assert.IsType<CheckBox>(fileLayout.GetControlFromPosition(1, 6));
                var filePath = Assert.IsType<TextBox>(fileLayout.GetControlFromPosition(1, 3));
                var browse = Assert.IsType<Button>(fileLayout.GetControlFromPosition(2, 3));
                var instructions = Assert.IsType<Label>(fileLayout.GetControlFromPosition(0, 5));
                var summary = Assert.IsType<Panel>(root.GetControlFromPosition(0, 2));
                var footer = Assert.IsType<FlowLayoutPanel>(root.GetControlFromPosition(0, 3));

                Assert.Equal("Spreadsheet", fileType.SelectedItem);
                Assert.False(append.Checked);
                Assert.Contains("Add entries", append.Text);
                filePath.Text = "old.xlsx";

                foreach (var index in new[] { 0, 1, 2 })
                {
                    fileType.SelectedIndex = index;
                    if (index == 1)
                    {
                        Assert.Empty(filePath.Text);
                        Assert.Contains("CSV", filePath.PlaceholderText);
                    }
                    else if (index == 2)
                    {
                        Assert.Equal("Entero", fileType.SelectedItem);
                        Assert.Contains("Entero CSV", filePath.PlaceholderText);
                        Assert.Contains("Handicap", instructions.Text);
                    }

                    Assert.True(fileLayout.ClientRectangle.Contains(fileType.Bounds), "The file type selector is clipped.");
                    Assert.True(fileLayout.ClientRectangle.Contains(filePath.Bounds), "The file path field is clipped.");
                    Assert.True(fileLayout.ClientRectangle.Contains(browse.Bounds), "The browse button is clipped.");
                    Assert.True(fileLayout.ClientRectangle.Contains(instructions.Bounds), "The instructions are clipped.");
                    Assert.True(root.ClientRectangle.Contains(fileLayout.Bounds), "The file selector layout is clipped.");
                    Assert.True(root.ClientRectangle.Contains(summary.Bounds), "The summary is clipped.");
                    Assert.True(root.ClientRectangle.Contains(footer.Bounds), "The action buttons are clipped.");
                    Assert.True(summary.Height >= 30 && footer.Top >= summary.Bottom, "The summary and action buttons overlap.");
                    Assert.True(filePath.Width >= 100, "The file path field is too narrow.");
                    Assert.True(filePath.Height > 0 && browse.Height > 0, "The file selector has no height.");
                }

                filePath.Text = "new.csv";
                fileType.SelectedIndex = 0;
                Assert.Empty(filePath.Text);
                Assert.Contains("Excel", filePath.PlaceholderText);
            }
            catch (Exception ex)
            {
                failure = ex;
            }
        });
        thread.SetApartmentState(ApartmentState.STA);
        thread.Start();
        thread.Join();

        if (failure is not null)
        {
            ExceptionDispatchInfo.Capture(failure).Throw();
        }
    }

    [Fact]
    public void EnteroSelection_UsesEnteroParser()
    {
        var path = Path.GetTempFileName();
        try
        {
            File.WriteAllText(path, "1,,J,Alex,TEAM Example,Event (2Hr)");
            Exception? failure = null;
            var thread = new Thread(() =>
            {
                try
                {
                    using var dialog = new AdminSpreadsheetImportDialog(new DatabaseOptions());
                    var viewport = Assert.IsType<Panel>(Assert.Single(dialog.Controls.Cast<Control>()));
                    var root = Assert.IsType<TableLayoutPanel>(Assert.Single(viewport.Controls.Cast<Control>()));
                    var fields = Assert.IsType<TableLayoutPanel>(root.GetControlFromPosition(0, 1));
                    var summary = Assert.IsType<Panel>(root.GetControlFromPosition(0, 2));
                    var summaryLabel = Assert.IsType<Label>(Assert.Single(summary.Controls.Cast<Control>()));
                    Assert.IsType<TextBox>(fields.GetControlFromPosition(1, 0)).Text = "Event";
                    Assert.IsType<ComboBox>(fields.GetControlFromPosition(1, 2)).SelectedIndex = 2;
                    Assert.IsType<TextBox>(fields.GetControlFromPosition(1, 3)).Text = path;
                    Assert.IsType<CheckBox>(fields.GetControlFromPosition(1, 4)).Checked = false;

                    dialog.ImportButton_ClickAsync().GetAwaiter().GetResult();

                    Assert.Contains("exactly 7 columns", summaryLabel.Text);
                }
                catch (Exception ex)
                {
                    failure = ex;
                }
            });
            thread.SetApartmentState(ApartmentState.STA);
            thread.Start();
            thread.Join();

            if (failure is not null)
            {
                ExceptionDispatchInfo.Capture(failure).Throw();
            }
        }
        finally
        {
            File.Delete(path);
        }
    }
}
