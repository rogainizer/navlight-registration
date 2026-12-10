using Navlight.Registration.App.Models;
using Navlight.Registration.App.Services;
using Xunit;

namespace Navlight.Registration.App.Tests;

public sealed class NewTeamDefaultsTests
{
    [Theory]
    [InlineData(1062, "Duplicate entry '1-2' for key 'Team.UQ_Team_Event_Number'", true)]
    [InlineData(1062, "Duplicate entry '1-2' for key 'UQ_Team_Event_Number'", true)]
    [InlineData(1062, "Duplicate entry '1-2' for key 'TagAssignment.UQ_TagAssignment_TagCode'", false)]
    [InlineData(1062, "Duplicate entry 'for key 'Team.UQ_Team_Event_Number'' for key 'other'", false)]
    [InlineData(1042, "for key 'Team.UQ_Team_Event_Number'", false)]
    public void OnlyTeamNumberDuplicateIsRetried(int errorNumber, string message, bool expected)
    {
        Assert.Equal(expected, RegistrationRepository.IsDuplicateTeamNumber(errorNumber, message));
    }

    [Fact]
    public void NewTeamWithTagsAndNoMembersIsRegisteredAndGetsTeamNameAsMember()
    {
        var team = new TeamRegistration
        {
            Name = "Team Alpha",
            TagCodes = ["TAG1"],
            Competitors = [new CompetitorRecord { Name = " " }]
        };

        team.ApplyNewTeamDefaults();

        Assert.True(team.Registered);
        Assert.Equal("Team Alpha", Assert.Single(team.Competitors).Name);
    }

    [Fact]
    public void NewTeamWithoutTagsPreservesRegistrationAndExistingMembers()
    {
        var team = new TeamRegistration
        {
            Name = "Team Alpha",
            Registered = true,
            TagCodes = [" ", ""],
            Competitors = [new CompetitorRecord { Name = "Member" }]
        };

        team.ApplyNewTeamDefaults();

        Assert.True(team.Registered);
        Assert.Equal("Member", Assert.Single(team.Competitors).Name);
    }

    [Fact]
    public void NewTeamWithoutTagsStaysUnregistered()
    {
        var team = new TeamRegistration { Name = "Team Alpha", TagCodes = [" ", ""] };

        team.ApplyNewTeamDefaults();

        Assert.False(team.Registered);
        Assert.Equal("Team Alpha", Assert.Single(team.Competitors).Name);
    }

    [Fact]
    public void ExistingTeamIsNotChanged()
    {
        var team = new TeamRegistration { TeamId = 42, Name = "Team Alpha", TagCodes = ["TAG1"] };

        team.ApplyNewTeamDefaults();

        Assert.False(team.Registered);
        Assert.Empty(team.Competitors);
    }
}
