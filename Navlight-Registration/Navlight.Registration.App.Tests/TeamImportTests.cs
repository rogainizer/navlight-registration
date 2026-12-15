using ClosedXML.Excel;
using Navlight.Registration.App.Models;
using Xunit;

namespace Navlight.Registration.App.Tests;

public sealed class TeamImportTests
{
    [Fact]
    public async Task Append_ReservesAvailableFileNumbersBeforeRenumberingDuplicates()
    {
        var saved = new Dictionary<string, string>(StringComparer.OrdinalIgnoreCase)
        {
            ["1"] = "Existing",
            ["3"] = "Existing three"
        };
        var teams = new[]
        {
            new TeamRegistration { TeamNumber = "1", Name = "Duplicate one" },
            new TeamRegistration { TeamNumber = "4", Name = "Available" },
            new TeamRegistration { TeamNumber = "3", Name = "Duplicate three" }
        };

        Task<bool> TrySave(TeamRegistration team)
            => Task.FromResult(saved.TryAdd(team.TeamNumber, team.Name));

        Task<bool> Retry(TeamRegistration team)
        {
            if (saved.TryAdd(team.TeamNumber, team.Name))
            {
                return Task.FromResult(false);
            }

            team.TeamNumber = (saved.Keys.Max(int.Parse) + 1).ToString();
            saved.Add(team.TeamNumber, team.Name);
            return Task.FromResult(true);
        }

        var renumbered = await AdminSpreadsheetImportDialog.SaveAddedTeamsAsync(teams, TrySave, Retry);

        Assert.Equal(2, renumbered);
        Assert.Equal("Existing", saved["1"]);
        Assert.Equal("Existing three", saved["3"]);
        Assert.Equal("Available", saved["4"]);
        Assert.Equal("Duplicate one", saved["5"]);
        Assert.Equal("Duplicate three", saved["6"]);
    }

    [Fact]
    public async Task Append_PropagatesSaveErrors()
    {
        var teams = new[] { new TeamRegistration { TeamNumber = "1" } };
        await Assert.ThrowsAsync<InvalidOperationException>(() =>
            AdminSpreadsheetImportDialog.SaveAddedTeamsAsync(
                teams,
                _ => Task.FromException<bool>(new InvalidOperationException("Save failed")),
                _ => Task.FromResult(true)));
    }

    [Fact]
    public void Spreadsheet_ReadsWorkbookOpenForWriting()
    {
        var path = Path.Combine(Path.GetTempPath(), $"{Guid.NewGuid()}.xlsx");
        try
        {
            using (var workbook = new XLWorkbook())
            {
                var sheet = workbook.AddWorksheet("Teams");
                sheet.Cell(1, 1).Value = "101";
                sheet.Cell(1, 2).Value = "XV";
                sheet.Cell(1, 3).Value = "Alex";
                sheet.Cell(1, 4).Value = "Team";
                sheet.Cell(1, 5).Value = "24 hour";
                workbook.SaveAs(path);
            }

            using var openWorkbook = new FileStream(path, FileMode.Open, FileAccess.ReadWrite, FileShare.ReadWrite);
            var team = Assert.Single(AdminSpreadsheetImportDialog.ReadSpreadsheet(path, false));
            Assert.Equal("101", team.TeamNumber);
        }
        finally
        {
            File.Delete(path);
        }
    }

    [Fact]
    public void NavlightCsv_MapsAndGroupsTeamRows()
    {
        const string csv = """
            "Team No"," ",Grade,Name,"Team Name","Event Code"
            101," ",XV,"Leon Perrie ",L2,"24 hour"
            101," ",XV,"Lara Shepherd ",L2,"24 hour"
            102," ",WO,"Anna Pellett ","Powered by Chocolate","24 hour"
            """;

        WithCsv(csv, path =>
        {
            var teams = AdminSpreadsheetImportDialog.ReadNavlightCsv(path, true);

            Assert.Equal(2, teams.Count);
            Assert.Equal("101", teams[0].TeamNumber);
            Assert.Equal("XV", teams[0].CategoryName);
            Assert.Equal("L2", teams[0].TeamName);
            Assert.Equal("24 hour", teams[0].CourseName);
            Assert.Equal(new[] { "Leon Perrie", "Lara Shepherd" }, teams[0].CompetitorNames);
            Assert.Equal("102", teams[1].TeamNumber);
            Assert.Equal("WO", teams[1].CategoryName);
            Assert.Equal("Powered by Chocolate", teams[1].TeamName);
            Assert.Equal(new[] { "Anna Pellett" }, teams[1].CompetitorNames);
        });
    }

    [Fact]
    public void NavlightCsv_HandlesQuotedFieldsAndNoHeader()
    {
        const string csv = """
            001, ,XV,"Alex ""Ace"" Example","Team, One","24, hour"
            001, ,xv,"alex ""ace"" example","team, one","24, hour"
            """;

        WithCsv(csv, path =>
        {
            var team = Assert.Single(AdminSpreadsheetImportDialog.ReadNavlightCsv(path, false));
            Assert.Equal("001", team.TeamNumber);
            Assert.Equal("Team One", team.TeamName);
            Assert.Equal("24, hour", team.CourseName);
            Assert.Equal(new[] { "Alex \"Ace\" Example" }, team.CompetitorNames);
        });
    }

    [Theory]
    [InlineData("101, ,XV,Alex,Team", "exactly 6 columns")]
    [InlineData("101, ,XV,,Team,24 hour", "missing one or more required values")]
    [InlineData("101, ,XV,\"unclosed,Team,24 hour", "malformed")]
    [InlineData("101, ,XV,Alex,Team,24 hour\n101, ,WO,Sam,Team,24 hour", "inconsistent")]
    public void NavlightCsv_RejectsInvalidRows(string csv, string expectedMessage)
    {
        WithCsv(csv, path =>
        {
            var exception = Assert.Throws<InvalidOperationException>(
                () => AdminSpreadsheetImportDialog.ReadNavlightCsv(path, false));
            Assert.Contains(expectedMessage, exception.Message, StringComparison.OrdinalIgnoreCase);
        });
    }

    [Fact]
    public void EnteroCsv_MapsGroupsAndDefaultsCompetitors()
    {
        const string csv = """
            Team number,TAG ID,Category,Competitor name,Team name,Course,Handicap
            1,123,XO,"Alex, Example",TEAM Mountain & Sea,Christmas Rogaine (2Hr),10
            1,456,XO,Sam,TEAM Mountain & Sea,Christmas Rogaine (2Hr),20
            2,,MV,,Martin Freeman,Christmas Rogaine (2Hr),
            3,,WO, ,team Solo (One),Christmas Rogaine (4Hr),
            4,,WO,Pat,TEAMwork,Christmas Rogaine (4Hr),
            """;

        WithCsv(csv, path =>
        {
            var teams = AdminSpreadsheetImportDialog.ReadEnteroCsv(path, true);

            Assert.Equal(4, teams.Count);
            Assert.Equal("1", teams[0].TeamNumber);
            Assert.Equal("XO", teams[0].CategoryName);
            Assert.Equal("Mountain and Sea", teams[0].TeamName);
            Assert.Equal("2Hr", teams[0].CourseName);
            Assert.Equal(new[] { "Alex Example", "Sam" }, teams[0].CompetitorNames);
            Assert.Equal(new[] { "Martin Freeman" }, teams[1].CompetitorNames);
            Assert.Equal("Solo One", teams[2].TeamName);
            Assert.Equal(new[] { "Solo One" }, teams[2].CompetitorNames);
            Assert.Equal("4Hr", teams[2].CourseName);
            Assert.Equal("TEAMwork", teams[3].TeamName);
        });
    }

    [Fact]
    public void EnteroCsv_ReadsWithoutHeader()
    {
        WithCsv("01,,J,Alex,TEAM Example,Event (2Hr),", path =>
        {
            var team = Assert.Single(AdminSpreadsheetImportDialog.ReadEnteroCsv(path, false));
            Assert.Equal("01", team.TeamNumber);
            Assert.Equal("Example", team.TeamName);
            Assert.Equal("2Hr", team.CourseName);
        });
    }

    [Theory]
    [InlineData("1,,J,Alex,TEAM Example,Event (2Hr)", "exactly 7 columns")]
    [InlineData("1,,J,Alex,TEAM Example,Event,", "course in parentheses")]
    [InlineData("1,,J,Alex,TEAM Example,Event (),", "course in parentheses")]
    [InlineData("1,,J,Alex,TEAM Example,Event (2Hr,", "course in parentheses")]
    [InlineData("1,,J,Alex,TEAM Example,,", "missing one or more required values")]
    [InlineData("1,,J,Alex,TEAM Example,Event (2Hr),\n1,,WO,Sam,TEAM Example,Event (2Hr),", "inconsistent")]
    public void EnteroCsv_RejectsInvalidRows(string csv, string expectedMessage)
    {
        WithCsv(csv, path =>
        {
            var exception = Assert.Throws<InvalidOperationException>(
                () => AdminSpreadsheetImportDialog.ReadEnteroCsv(path, false));
            Assert.Contains(expectedMessage, exception.Message, StringComparison.OrdinalIgnoreCase);
        });
    }

    [Fact]
    public void Spreadsheet_StillGroupsAndSanitizesRows()
    {
        var path = Path.Combine(Path.GetTempPath(), $"{Guid.NewGuid()}.xlsx");
        try
        {
            using (var workbook = new XLWorkbook())
            {
                var sheet = workbook.AddWorksheet("Teams");
                sheet.Cell(1, 1).Value = "Team Number";
                sheet.Cell(2, 1).Value = "101";
                sheet.Cell(2, 2).Value = "XV";
                sheet.Cell(2, 3).Value = "Alex & Sam";
                sheet.Cell(2, 4).Value = "Team (One)";
                sheet.Cell(2, 5).Value = "24 hour";
                sheet.Cell(3, 1).Value = "101";
                sheet.Cell(3, 2).Value = "XV";
                sheet.Cell(3, 3).Value = "Jamie";
                sheet.Cell(3, 4).Value = "Team (One)";
                sheet.Cell(3, 5).Value = "24 hour";
                workbook.SaveAs(path);
            }

            var team = Assert.Single(AdminSpreadsheetImportDialog.ReadSpreadsheet(path, true));
            Assert.Equal("Team One", team.TeamName);
            Assert.Equal(new[] { "Alex and Sam", "Jamie" }, team.CompetitorNames);
        }
        finally
        {
            File.Delete(path);
        }
    }

    private static void WithCsv(string contents, Action<string> action)
    {
        var path = Path.GetTempFileName();
        try
        {
            File.WriteAllText(path, contents);
            action(path);
        }
        finally
        {
            File.Delete(path);
        }
    }
}
