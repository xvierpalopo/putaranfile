using System.Windows;
using System.Windows.Controls;
using System.Windows.Markup;

namespace PutaranFile.App;

/// <summary>App-wide implicit styles, so no control falls back to the 2010 Aero chrome (white hover/pressed buttons, grey scrollbars): flat rounded buttons that dim on hover, thin scrollbars,
/// Segoe UI Variable text, whole-pixel layout. Controls that set their own Template (Ui.Button and friends) are untouched.</summary>
static class AppStyles
{
    const string NS = "xmlns=\"http://schemas.microsoft.com/winfx/2006/xaml/presentation\" xmlns:x=\"http://schemas.microsoft.com/winfx/2006/xaml\"";

    // One flat button for everything: hover wash and press-scale are event-driven storyboards (they run for ~100 ms and stop; nothing loops).
    static string ButtonXaml(int radius) => ButtonRaw.Replace("@NS@", NS).Replace("@R@", radius.ToString());
    const string ButtonRaw = """
<ControlTemplate @NS@ TargetType="Button">
  <Grid x:Name="root" RenderTransformOrigin="0.5,0.5" SnapsToDevicePixels="True">
    <Grid.RenderTransform><ScaleTransform x:Name="sc" ScaleX="1" ScaleY="1"/></Grid.RenderTransform>
    <Border x:Name="b" Background="{TemplateBinding Background}" BorderBrush="{TemplateBinding BorderBrush}" BorderThickness="{TemplateBinding BorderThickness}" CornerRadius="@R@" Padding="{TemplateBinding Padding}">
      <ContentPresenter HorizontalAlignment="{TemplateBinding HorizontalContentAlignment}" VerticalAlignment="{TemplateBinding VerticalContentAlignment}"/>
    </Border>
    <Border x:Name="hv" Background="#1F808088" CornerRadius="@R@" Opacity="0" IsHitTestVisible="False"/>
  </Grid>
  <ControlTemplate.Triggers>
    <Trigger Property="IsMouseOver" Value="True">
      <Trigger.EnterActions><BeginStoryboard><Storyboard><DoubleAnimation Storyboard.TargetName="hv" Storyboard.TargetProperty="Opacity" To="1" Duration="0:0:0.12"/></Storyboard></BeginStoryboard></Trigger.EnterActions>
      <Trigger.ExitActions><BeginStoryboard><Storyboard><DoubleAnimation Storyboard.TargetName="hv" Storyboard.TargetProperty="Opacity" To="0" Duration="0:0:0.14"/></Storyboard></BeginStoryboard></Trigger.ExitActions>
    </Trigger>
    <Trigger Property="IsPressed" Value="True">
      <Trigger.EnterActions><BeginStoryboard><Storyboard>
        <DoubleAnimation Storyboard.TargetName="sc" Storyboard.TargetProperty="ScaleX" To="0.98" Duration="0:0:0.07"/><DoubleAnimation Storyboard.TargetName="sc" Storyboard.TargetProperty="ScaleY" To="0.98" Duration="0:0:0.07"/></Storyboard></BeginStoryboard></Trigger.EnterActions>
      <Trigger.ExitActions><BeginStoryboard><Storyboard>
        <DoubleAnimation Storyboard.TargetName="sc" Storyboard.TargetProperty="ScaleX" To="1" Duration="0:0:0.12"><DoubleAnimation.EasingFunction><CubicEase EasingMode="EaseOut"/></DoubleAnimation.EasingFunction></DoubleAnimation>
        <DoubleAnimation Storyboard.TargetName="sc" Storyboard.TargetProperty="ScaleY" To="1" Duration="0:0:0.12"><DoubleAnimation.EasingFunction><CubicEase EasingMode="EaseOut"/></DoubleAnimation.EasingFunction></DoubleAnimation></Storyboard></BeginStoryboard></Trigger.ExitActions>
    </Trigger>
    <Trigger Property="IsEnabled" Value="False"><Setter TargetName="root" Property="Opacity" Value="0.4"/></Trigger>
  </ControlTemplate.Triggers>
</ControlTemplate>
""";

    static ControlTemplate? _button, _card;
    /// <summary>The template of every pill / chip / nav button (radius 8).</summary>
    public static ControlTemplate ButtonTemplate => _button ??= (ControlTemplate)XamlReader.Parse(ButtonXaml(8));
    /// <summary>The same for a whole clickable card (radius 14).</summary>
    public static ControlTemplate CardButtonTemplate => _card ??= (ControlTemplate)XamlReader.Parse(ButtonXaml(14));

    static string Xaml => XamlRaw.Replace("@NS@", NS);
    const string XamlRaw = """
<ResourceDictionary @NS@>
  <Style TargetType="Window"><Setter Property="FontFamily" Value="Segoe UI Variable Text, Segoe UI"/><Setter Property="UseLayoutRounding" Value="True"/><Setter Property="TextOptions.TextFormattingMode" Value="Ideal"/></Style>
  <Style TargetType="ScrollBar">
    <Setter Property="Width" Value="8"/><Setter Property="MinWidth" Value="8"/><Setter Property="Background" Value="Transparent"/>
    <Setter Property="Template"><Setter.Value>
      <ControlTemplate TargetType="ScrollBar">
        <Grid Background="Transparent" Width="8">
          <Track x:Name="PART_Track" IsDirectionReversed="True">
            <Track.DecreaseRepeatButton><RepeatButton Command="ScrollBar.PageUpCommand" Opacity="0" Focusable="False"/></Track.DecreaseRepeatButton>
            <Track.IncreaseRepeatButton><RepeatButton Command="ScrollBar.PageDownCommand" Opacity="0" Focusable="False"/></Track.IncreaseRepeatButton>
            <Track.Thumb><Thumb><Thumb.Template><ControlTemplate TargetType="Thumb"><Border Background="#70808088" CornerRadius="3" Margin="1,0"/></ControlTemplate></Thumb.Template></Thumb></Track.Thumb>
          </Track>
        </Grid>
      </ControlTemplate>
    </Setter.Value></Setter>
  </Style>
  <Style TargetType="Slider">
    <Setter Property="FocusVisualStyle" Value="{x:Null}"/>
    <Setter Property="Template"><Setter.Value>
      <ControlTemplate TargetType="Slider">
        <Grid Height="24" Background="Transparent">
          <Border Height="4" CornerRadius="2" Background="#44808088" VerticalAlignment="Center"/>
          <Track x:Name="PART_Track">
            <Track.DecreaseRepeatButton><RepeatButton Command="Slider.DecreaseLarge" Focusable="False"><RepeatButton.Template><ControlTemplate TargetType="RepeatButton"><Border Height="4" CornerRadius="2" VerticalAlignment="Center" Background="{Binding Foreground, RelativeSource={RelativeSource AncestorType=Slider}}"/></ControlTemplate></RepeatButton.Template></RepeatButton></Track.DecreaseRepeatButton>
            <Track.IncreaseRepeatButton><RepeatButton Command="Slider.IncreaseLarge" Focusable="False"><RepeatButton.Template><ControlTemplate TargetType="RepeatButton"><Border Background="Transparent"/></ControlTemplate></RepeatButton.Template></RepeatButton></Track.IncreaseRepeatButton>
            <Track.Thumb><Thumb Width="20" Height="20" Focusable="False"><Thumb.Template><ControlTemplate TargetType="Thumb"><Ellipse Fill="White" Stroke="{Binding Foreground, RelativeSource={RelativeSource AncestorType=Slider}}" StrokeThickness="2.5"/></ControlTemplate></Thumb.Template></Thumb></Track.Thumb>
          </Track>
        </Grid>
      </ControlTemplate>
    </Setter.Value></Setter>
  </Style>
</ResourceDictionary>
""";

    public static ResourceDictionary Dictionary()
    {
        var d = (ResourceDictionary)XamlReader.Parse(Xaml);
        d[typeof(System.Windows.Controls.Button)] = new Style(typeof(System.Windows.Controls.Button))  // every raw Button gets the flat template
        {
            Setters = { new Setter(FrameworkElement.FocusVisualStyleProperty, null), new Setter(System.Windows.Controls.Control.TemplateProperty, ButtonTemplate) },
        };
        return d;
    }
}

/// <summary>A small photo for "Uji Tampilan Donut", drawn on first use into %TEMP%.</summary>
static class SampleImage
{
    public static string Path()
    {
        var p = System.IO.Path.Combine(System.IO.Path.GetTempPath(), "PutaranFile-contoh-foto.jpg");
        if (File.Exists(p)) return p;
        using var bmp = new System.Drawing.Bitmap(640, 400);
        using (var g = System.Drawing.Graphics.FromImage(bmp))
        {
            using var br = new System.Drawing.Drawing2D.LinearGradientBrush(new System.Drawing.Rectangle(0, 0, 640, 400), System.Drawing.Color.FromArgb(255, 120, 60), System.Drawing.Color.FromArgb(30, 90, 200), 45f);
            g.FillRectangle(br, 0, 0, 640, 400);
            using var w = new System.Drawing.SolidBrush(System.Drawing.Color.FromArgb(200, 255, 255, 255)); g.FillEllipse(w, 240, 100, 160, 160);
        }
        bmp.Save(p, System.Drawing.Imaging.ImageFormat.Jpeg);
        return p;
    }
}
