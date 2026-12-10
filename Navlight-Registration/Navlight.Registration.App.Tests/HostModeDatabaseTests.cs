using Navlight.Registration.App.Services;
using Xunit;

namespace Navlight.Registration.App.Tests;

public sealed class HostModeDatabaseTests
{
    [Fact]
    public void StartsHostMySqlWithoutTheSingleUserLoopbackRestriction()
    {
        var startInfo = MySqlAutoStarter.CreateStartInfo("mysqld.exe", "database", "mysql", "data", 3306, false);

        Assert.DoesNotContain("--bind-address=127.0.0.1", startInfo.ArgumentList);
        Assert.DoesNotContain("--mysqlx=OFF", startInfo.ArgumentList);
    }

    [Fact]
    public void CreatesPersistentRemoteRootWithDatabasePrivileges()
    {
        var commands = MySqlAutoStarter.BuildRemoteRootAccountCommands("a''b", accountExists: false);

        Assert.Contains(commands, command => command.Contains("CREATE USER 'root'@'%' IDENTIFIED BY 'a''b'", StringComparison.Ordinal));
        Assert.Contains(commands, command => command.Contains("GRANT ALL PRIVILEGES ON *.* TO 'root'@'%' WITH GRANT OPTION", StringComparison.Ordinal));
    }

    [Fact]
    public void PreservesAnExistingPersistentRemoteRootAccount()
    {
        var commands = MySqlAutoStarter.BuildRemoteRootAccountCommands("unused", accountExists: true);

        Assert.DoesNotContain(commands, command => command.Contains("CREATE USER", StringComparison.Ordinal));
        Assert.Contains(commands, command => command.Contains("GRANT ALL PRIVILEGES ON *.* TO 'root'@'%' WITH GRANT OPTION", StringComparison.Ordinal));
    }
}
