using System.Windows;
using System.Windows.Controls;
using System.Windows.Controls.Primitives;
using System.Windows.Input;
using System.Windows.Interop;
using System.Windows.Media;
using PutaranFile.Core;
using Shapes = System.Windows.Shapes;

namespace PutaranFile.App;

/// <summary>Pintasan & Gestur: how the Donut is opened (modifier, mouse button, Hold-to-Open, drag distance, a global shortcut) and how it is turned. Every control edits <see cref="AppSettings"/>;
/// the drag hook reads them at every event, so a change applies to the very next drag.</summary>
sealed partial class ControlCenterView
{
    static Border Dim(UIElement content, bool on) => new() { Child = content, Opacity = on ? 1 : 0.45, IsEnabled = on };

    void Gestures(Panel into)
    {
        var s = _m.Settings; var drag = s.DragTriggerEnabled;

        // 1. the drag itself
        var modifiers = Ui.Chips(Enum.GetValues<DragModifier>().Select(d => (d.Title(), d)), s.DragModifier, v => _m.Edit(x =>
        {
            x.DragModifier = v;
            if (v == DragModifier.None && x.DragButton == DragButton.Left) x.HoldToOpenEnabled = true;  // no key and the left button would be every drag: Hold-to-Open takes over
        }), 104);
        var buttons = Ui.Chips(Enum.GetValues<DragButton>().Select(b => (b.Title(), b)), s.DragButton, v => _m.Edit(x =>
        {
            x.DragButton = v;
            if (v == DragButton.Left && x.DragModifier == DragModifier.None) x.HoldToOpenEnabled = true;
        }), 104);
        var modNote = !s.ModifierWorks()
            ? Note("Tanpa tombol pendamping dengan klik kiri akan membuka Donut di setiap seretan file, jadi hanya mode \"Tahan untuk membuka\" yang aktif. Pakai klik tengah atau kanan untuk membuka tanpa tombol.", Theme.Warn)
            : Note("Bentrok dengan pintasan lain? Pilih kombinasi lain, atau pakai klik tengah / kanan.");
        into.Children.Add(Card("Membuka Donut saat menyeret",
            Ui.Switch("Donut muncul saat menyeret file", "Mati = tidak ada seretan yang membuka Donut. Pintasan keyboard di bawah tetap bisa.", drag, v => _m.Edit(x => x.DragTriggerEnabled = v)),
            Dim(Ui.Stack(Ui.Text("Tombol pendamping (seret dulu, lalu tahan)", 11.5).Pad(0, 8, 0, 6), modifiers, modNote,
                Ui.Text("Tombol mouse untuk menyeret", 11.5).Pad(0, 6, 0, 6), buttons, Note(s.DragButton.Hint())), drag)));

        // 2. hold to open
        into.Children.Add(Card("Tahan untuk membuka (Hold-to-Open)",
            Dim(Ui.Stack(
                Ui.Switch("Buka otomatis saat seretan ditahan diam", "Mulai menyeret file lalu tahan kursor diam sebentar: Donut terbuka sendiri, tangan kiri tidak perlu menekan keyboard.", s.HoldToOpenEnabled, v => _m.Edit(x => x.HoldToOpenEnabled = v)),
                Dim(SliderRow("Lama menahan", "ms", 250, 1000, 50, s.HoldToOpenMs, v => _m.Edit(x => x.HoldToOpenMs = v), "Makin pendek makin cepat terbuka, tapi jeda alami saat menyeret ikut memicunya."), s.HoldToOpenEnabled)), drag)));

        // 3. drag distance
        into.Children.Add(Card("Sensitivitas jarak seret",
            Dim(SliderRow("Jarak minimum sebelum dianggap menyeret", "px", 8, 40, 4, s.DragDistance, v => _m.Edit(x => x.DragDistance = v), "Klik biasa yang bergeser sedikit tidak akan memicu Donut. Naikkan bila sering salah picu."), drag)));

        // 4. global shortcut
        into.Children.Add(Card("Pintasan keyboard global",
            Ui.Switch("Buka Donut dengan pintasan", "Pilih file di Explorer (atau Desktop), tekan pintasan: Donut muncul di kursor tanpa menyeret apa pun. Esc, klik di luar, atau pilih irisan untuk menutupnya.", s.GlobalShortcutEnabled, v => _m.Edit(x => x.GlobalShortcutEnabled = v)),
            Dim(ShortcutRow(s), s.GlobalShortcutEnabled)));

        // 5. turning the Donut
        var flip = new List<UIElement>
        {
            Ui.Text("Tombol untuk membalik sisi", 11.5).Pad(0, 0, 0, 6),
            Ui.Chips(new[] { FlipKey.Tab, FlipKey.Space, FlipKey.E, FlipKey.None }.Select(k => (k.Title(), k)), s.FlipKey, v => _m.Edit(x => x.FlipKey = v), 104),
        };
        if (s.FlipKey == FlipKey.None) flip.Add(Note("Tab tidak pernah ditangkap, jadi Alt+Tab tetap mengganti jendela. Balik sisi lewat scroll."));
        flip.Add(Ui.Switch("Scroll untuk membalik sisi", s.FlipKey == FlipKey.None ? "Terkunci menyala: tanpa tombol flip, scroll satu-satunya cara." : "Roda mouse atau touchpad.", s.WheelFlips(), v => _m.Edit(x => x.ScrollToFlipEnabled = v), enabled: s.FlipKey != FlipKey.None));
        flip.Add(Ui.Text("Sisi saat Donut pertama muncul", 11.5).Pad(0, 8, 0, 6));
        flip.Add(Ui.Chips(new[] { ("Sisi A", Side.A), ("Sisi B", Side.B) }, s.StartSide, v => _m.Edit(x => x.StartSide = v), 104));
        flip.Add(Note("Sisi A berisi aksi utama dan format yang sering dipakai; Sisi B berisi format lainnya."));
        into.Children.Add(Card("Membalik Sisi A ↔ B", flip.ToArray()));
    }

    /// <summary>A slider with its value beside the title. The value text follows the thumb; the setting is saved when the drag ends (a save rebuilds the page, which would drop the thumb mid-drag).</summary>
    FrameworkElement SliderRow(string title, string unit, int min, int max, int step, int value, Action<int> commit, string? hint = null)
    {
        var val = Ui.Text($"{value} {unit}", 12.5, Theme.Text, FontWeights.SemiBold);
        var slider = new Slider { Minimum = min, Maximum = max, SmallChange = step, LargeChange = step, TickFrequency = step, IsSnapToTickEnabled = true, Value = value, Foreground = Theme.Accent, Margin = new Thickness(0, 6, 0, 0) };
        System.Windows.Automation.AutomationProperties.SetName(slider, title);
        void Commit() { var v = (int)Math.Round(slider.Value); if (v != value) commit(v); }
        slider.ValueChanged += (_, _) => { val.Text = $"{(int)Math.Round(slider.Value)} {unit}"; if (!slider.IsMouseCaptureWithin) Commit(); };  // keyboard
        slider.AddHandler(Thumb.DragCompletedEvent, new DragCompletedEventHandler((_, _) => Commit()));
        slider.PreviewMouseLeftButtonUp += (_, _) => Dispatcher.BeginInvoke(System.Windows.Threading.DispatcherPriority.Input, Commit);  // a click on the track
        var head = new DockPanel(); head.Children.Add(val.Dock(Dock.Right)); head.Children.Add(Ui.Text(title, 12));
        var edge = new Grid(); edge.Children.Add(Ui.Text($"{min} {unit}", 10.5, Theme.Faint)); edge.Children.Add(Ui.Text($"{max} {unit}", 10.5, Theme.Faint).Align(HorizontalAlignment.Right));
        var col = Ui.Stack(head, slider, edge);
        if (hint is not null) col.Children.Add(Note(hint));
        col.Margin = new Thickness(0, 4, 0, 0);
        return col;
    }

    // ---- the shortcut recorder

    FrameworkElement ShortcutRow(AppSettings s)
    {
        var col = new StackPanel { Margin = new Thickness(0, 6, 0, 0) };
        var row = new DockPanel();
        var buttons = new StackPanel { Orientation = Orientation.Horizontal };
        buttons.Children.Add(Ui.Button(_recording ? "Batal" : "Rekam Ulang", () => { if (_recording) StopRecording(); else StartRecording(); }));
        buttons.Children.Add(Ui.Button("Bawaan", () => _m.Edit(x => x.GlobalShortcut = Shortcut.Default.ToString()), enabled: !_recording && s.GlobalShortcut != Shortcut.Default.ToString()));
        DockPanel.SetDock(buttons, Dock.Right); row.Children.Add(buttons);
        var caps = new StackPanel { Orientation = Orientation.Horizontal, VerticalAlignment = VerticalAlignment.Center };
        if (_recording) caps.Children.Add(Ui.Text("Tekan kombinasi tombol…  (Esc untuk batal)", 12.5, Theme.Accent, FontWeights.SemiBold));
        else
        {
            var parts = s.GlobalShortcut.Split('+');
            for (var i = 0; i < parts.Length; i++)
            {
                if (i > 0) caps.Children.Add(Ui.Text("+", 12, Theme.Faint).Pad(6, 0, 6, 0).Center());
                caps.Children.Add(new Border { Padding = new Thickness(11, 5, 11, 6), CornerRadius = new CornerRadius(7), Background = Theme.Card, BorderBrush = Theme.Line, BorderThickness = new Thickness(1, 1, 1, 2), Child = Ui.Text(parts[i], 12.5, Theme.Text, FontWeights.SemiBold) });
            }
        }
        row.Children.Add(caps);
        col.Children.Add(row);
        if (_recordHint is { } h) col.Children.Add(Note(h, Theme.Warn));
        if (_m.ShortcutNote is { } n) col.Children.Add(Note(n, Theme.Warn));
        return col;
    }

    string? _recordHint;

    void StartRecording()
    {
        _recording = true; _recordHint = null; _m.ShortcutRecording = true; _m.Refresh();  // the app lets go of the old combination so it can be pressed again
        Invalidate(CcPage.Shortcuts); ShowPage(CcPage.Shortcuts, false);
        Keyboard.Focus(this);
    }

    void StopRecording()
    {
        _recording = false; _m.ShortcutRecording = false; _m.Refresh();
        Invalidate(CcPage.Shortcuts); ShowPage(CcPage.Shortcuts, false);
    }

    void RecordKey(object sender, KeyEventArgs e)
    {
        if (!_recording) return;
        e.Handled = true;
        var key = e.Key switch { Key.System => e.SystemKey, Key.ImeProcessed => e.ImeProcessedKey, _ => e.Key };
        if (key is Key.LeftCtrl or Key.RightCtrl or Key.LeftAlt or Key.RightAlt or Key.LeftShift or Key.RightShift or Key.LWin or Key.RWin) return;  // wait for the real key
        if (key == Key.Escape) { StopRecording(); return; }
        var m = Keyboard.Modifiers; var mods = (m.HasFlag(ModifierKeys.Control) ? HeldKeys.Control : 0) | (m.HasFlag(ModifierKeys.Alt) ? HeldKeys.Alt : 0) | (m.HasFlag(ModifierKeys.Shift) ? HeldKeys.Shift : 0);
        if (Shortcut.From(mods, KeyInterop.VirtualKeyFromKey(key)) is not { } sc)
        {
            _recordHint = "Pakai Ctrl, Alt, atau Shift bersama huruf, angka, F1–F24, Spasi, atau tombol panah. Coba lagi.";
            Invalidate(CcPage.Shortcuts); ShowPage(CcPage.Shortcuts, false); return;
        }
        _recording = false; _recordHint = null; _m.ShortcutRecording = false;
        _m.Edit(x => x.GlobalShortcut = sc.ToString());  // saves, re-registers, redraws
    }
}
