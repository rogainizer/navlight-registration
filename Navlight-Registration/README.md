# Navlight Registration

Minimal WinForms registration app for a rogaine event using a shared MySQL database on a local network.

## Current scope

This first slice covers registration only:
- search preloaded teams by name
- load team details
- edit team name
- change category from valid event categories
- add or remove competitors
- mark a team as registered
- save changes back to MySQL

Tag assignment is intentionally not included yet.

## Project

- `Navlight.Registration.App` - WinForms desktop app
- `database/schema.sql` - MySQL schema for event, category, team, and competitor data

## Prerequisites

- Windows
- .NET 8 SDK
- MySQL Server reachable on the local network

This environment only has the .NET runtime installed, so the project files were created but not compiled here.

## Configuration

Copy `Navlight.Registration.App/appsettings.example.json` to `Navlight.Registration.App/appsettings.json`, then edit it with your database settings.

## Database setup

Run `database/schema.sql` on the MySQL host, then preload:
- event row
- categories for that event
- teams
- competitors

For local testing, you can also load `database/test-data.sql` after the schema to create a small sample event with categories, teams, and competitors.

## Importing teams

In the admin team import dialog, select **Spreadsheet** for an Excel workbook, or **Navlight** or **Entero** for a CSV file. Enter the event name and date and indicate whether the first row is a header. The file browser starts in the application's folder.

- Spreadsheet: the first worksheet contains Team Number, Category, Competitor Name, Team Name, and Course.
- Navlight CSV: columns are Team No, an unused column, Grade, Name, Team Name, and Event Code. Grade becomes the category and Event Code becomes the course.
- Entero CSV: columns are Team number, TAG ID, Category, Competitor name, Team name, Course, and Handicap. TAG ID and Handicap are ignored. A leading `TEAM ` is removed from the team name, the course is taken from the text in parentheses, and a blank competitor name defaults to the team name.

The installed app includes an Entero example at `EntryLists\entero.csv`. Reinstalling replaces this file, so save changes elsewhere.

Use one row per competitor. Rows with the same team number are grouped, and missing categories and courses are created for the selected event. By default, importing an existing team replaces its competitor list. Select **Add entries** to keep existing teams and add the imported teams instead. Duplicate team numbers are reassigned to the next number after the highest existing numeric team number, after reserving non-conflicting numbers from the file. For all formats, team and competitor names are trimmed, `&` becomes `and`, and parentheses and commas are removed.

Save any spreadsheet changes before importing. If loading fails, details appear in the import dialog. Database errors can occur after some data has been loaded; check the team list before retrying.

## Next step

After the .NET 8 SDK is installed, restore and run the app:

```powershell
dotnet restore .\Navlight.Registration.App\Navlight.Registration.App.csproj
dotnet run --project .\Navlight.Registration.App\Navlight.Registration.App.csproj
```

## Tests

Run the registration app tests with:

```powershell
dotnet test .\Navlight.Registration.App.Tests\Navlight.Registration.App.Tests.csproj
```
