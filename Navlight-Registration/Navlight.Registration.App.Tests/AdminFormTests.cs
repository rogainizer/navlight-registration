using System.Reflection;
using System.Runtime.ExceptionServices;
using System.Windows.Forms;
using Navlight.Registration.App.Models;
using Xunit;

namespace Navlight.Registration.App.Tests;

public sealed class AdminFormTests
{
    [Theory]
    [InlineData("ClientOnly", false)]
    [InlineData("clientonly", false)]
    [InlineData("HostAndClient", true)]
    [InlineData("SingleUser", true)]
    [InlineData("", true)]
    public void RestrictedActionsFollowModeAfterBusyStateChanges(string mode, bool allowed)
    {
        Exception? failure = null;
        var thread = new Thread(() =>
        {
            try
            {
                using var form = new AdminForm(new DatabaseOptions { InstallationMode = mode });
                var controls = Descendants(form).ToArray();
                var restricted = new[] { "Clear Database", "Navlight Export", "Entry Load" }
                    .Select(text => controls.OfType<Button>().Single(button => button.Text == text))
                    .ToArray();
                var print = controls.OfType<Button>().Single(button => button.Text == "Print");
                var toggle = typeof(AdminForm).GetMethod("ToggleBusyState", BindingFlags.Instance | BindingFlags.NonPublic)!;

                Assert.All(restricted, button => Assert.Equal(allowed, button.Enabled));
                Assert.Equal(!allowed, controls.OfType<Label>().Any(label => label.Text.Contains("available on the host")));

                toggle.Invoke(form, [true, null]);
                Assert.All(restricted, button => Assert.False(button.Enabled));
                Assert.False(print.Enabled);

                toggle.Invoke(form, [false, null]);
                Assert.All(restricted, button => Assert.Equal(allowed, button.Enabled));
                Assert.True(print.Enabled);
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

    private static IEnumerable<Control> Descendants(Control parent)
    {
        foreach (Control child in parent.Controls)
        {
            yield return child;
            foreach (var descendant in Descendants(child))
            {
                yield return descendant;
            }
        }
    }
}
