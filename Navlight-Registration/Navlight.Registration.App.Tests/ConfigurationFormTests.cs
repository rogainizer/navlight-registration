using System.Drawing;
using System.Reflection;
using System.Windows.Forms;
using Navlight.Registration.App.Models;
using Xunit;

namespace Navlight.Registration.App.Tests;

public sealed class ConfigurationFormTests
{
    [Theory]
    [InlineData(15f, 1f)]
    [InlineData(15f, 1.5f)]
    [InlineData(21f, 1f)]
    [InlineData(28f, 1f)]
    public void ControlsFitWithoutOverlappingInEveryMode(float fontSize, float scale)
    {
        Exception? failure = null;
        var thread = new Thread(() =>
        {
            try
            {
                using var form = new ConfigurationForm(new NavlightConfiguration());
                using var font = new Font("Segoe UI", fontSize);
                form.Font = font;
                form.StartPosition = FormStartPosition.Manual;
                form.Location = new Point(-10000, -10000);
                form.Show();
                if (scale != 1f)
                {
                    form.Scale(new SizeF(scale, scale));
                }
                var controls = Descendants(form).ToArray();
                var version = typeof(ConfigurationForm).Assembly.GetCustomAttribute<AssemblyInformationalVersionAttribute>()!.InformationalVersion;
                Assert.Contains(controls.OfType<Label>(), label => label.Visible && label.Text == $"Version: {version}");
                var role = controls.OfType<ComboBox>().Single();
                var status = controls.OfType<Label>().Single(label => label.Text == string.Empty);
                status.Text = "Updating settings and restarting the database...";

                for (var index = 0; index < role.Items.Count; index++)
                {
                    role.SelectedIndex = index;
                    form.PerformLayout();
                    AssertLayout(form);
                    Assert.Equal(index == 1, controls.OfType<Label>().Single(label => label.Text == "This computer").Visible);
                    Assert.Equal(index == 1, controls.OfType<Label>().Single(label => label.Text == Environment.MachineName).Visible);
                    Assert.Equal(index == 2, controls.OfType<Label>().Single(label => label.Text == "Host computer").Visible);
                    Assert.Equal(index == 2, controls.OfType<TextBox>().Single(textBox =>
                        textBox.PlaceholderText == "Enter the host computer name").Visible);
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
            throw new InvalidOperationException("Configuration form layout failed.", failure);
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

    private static void AssertLayout(Control parent)
    {
        var visible = parent.Controls.Cast<Control>().Where(control => control.Visible).ToArray();
        foreach (var child in visible)
        {
            Assert.True(parent.ClientRectangle.Contains(child.Bounds),
                $"{child.GetType().Name} '{child.Text}' is outside {parent.GetType().Name}: {child.Bounds} in {parent.ClientRectangle}");
            if (child is Label or Button)
            {
                var preferred = child.GetPreferredSize(Size.Empty);
                Assert.True(child.Width >= preferred.Width && child.Height >= preferred.Height,
                    $"{child.GetType().Name} '{child.Text}' is clipped: {child.Size}, preferred {preferred}");
            }
            AssertLayout(child);
        }
        for (var i = 0; i < visible.Length; i++)
        {
            for (var j = i + 1; j < visible.Length; j++)
            {
                Assert.False(visible[i].Bounds.IntersectsWith(visible[j].Bounds),
                    $"'{visible[i].Text}' overlaps '{visible[j].Text}'");
            }
        }
    }
}
