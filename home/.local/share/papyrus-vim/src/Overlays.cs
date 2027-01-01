using Avalonia;
using Avalonia.Controls;
using Avalonia.Controls.Templates;
using Avalonia.Input;
using Avalonia.Layout;
using Avalonia.Media;
using Papyrus.App;
using Papyrus.App.Viewer;

namespace PapyrusVim;

internal sealed record Entry(string Text, Action Go, string Side = "");

/// <summary>A list over the page that narrows while typing, or a single line to type in.</summary>
internal sealed class Picker
{
    private Border card;
    private Panel home;
    private DocumentView view;
    private TextBox box;
    private ListBox list;
    private List<Entry> entries;
    private Action<string> typed;

    public bool IsOpen => card != null;

    public void Show(Vim _, DocumentView over, string title, List<Entry> all, Action<string> typed = null, int at = -1)
    {
        Close();
        view = over;
        entries = all;
        this.typed = typed;
        home = (Panel)over.PageArea.Parent;
        box = new TextBox { PlaceholderText = title, Margin = new Thickness(0, 0, 0, all == null ? 0 : 8) };
        var column = new DockPanel();
        DockPanel.SetDock(box, Dock.Top);
        column.Children.Add(box);
        if (all != null)
        {
            list = new ListBox
            {
                ItemsSource = all,
                Background = Brushes.Transparent,
                ItemTemplate = new FuncDataTemplate<Entry>((e, _) => Row(e)),
            };
            list.Tapped += (_, _) => Choose();
            column.Children.Add(list);
            box.TextChanged += (_, _) => Filter();
        }
        card = new Border
        {
            Child = column,
            Padding = new Thickness(10),
            CornerRadius = new CornerRadius(10),
            BorderThickness = new Thickness(1),
            BorderBrush = Bridge.BrushOf("Line"),
            Background = Bridge.BrushOf("Bar"),
            BoxShadow = BoxShadows.Parse("0 8 28 0 #50000000"),
            Width = Math.Min(620, Math.Max(over.PageArea.Bounds.Width - 40, 200)),
            MaxHeight = Math.Max(over.PageArea.Bounds.Height - 80, 120),
            Margin = new Thickness(0, 30, 0, 0),
            HorizontalAlignment = HorizontalAlignment.Center,
            VerticalAlignment = VerticalAlignment.Top,
            ZIndex = 1000,
        };
        home.Children.Add(card);
        over.PageArea.GotFocus += OnPageFocus;
        if (list != null) Select(Math.Max(at, 0));
        // The key that opened this must not be typed into it.
        Avalonia.Threading.Dispatcher.UIThread.Post(() => box?.Focus(), Avalonia.Threading.DispatcherPriority.Input);
    }

    private static Control Row(Entry e)
    {
        var row = new DockPanel();
        if (e == null) return row;
        var side = new Avalonia.Controls.TextBlock { Text = e.Side, Opacity = 0.6, Margin = new Thickness(12, 0, 0, 0) };
        DockPanel.SetDock(side, Dock.Right);
        row.Children.Add(side);
        row.Children.Add(new Avalonia.Controls.TextBlock { Text = e.Text, TextTrimming = TextTrimming.CharacterEllipsis });
        return row;
    }

    private void OnPageFocus(object sender, FocusChangedEventArgs e) => Close();

    private void Filter()
    {
        string[] words = (box.Text ?? "").Split(' ', StringSplitOptions.RemoveEmptyEntries);
        list.ItemsSource = entries.Where(e => words.All(w => (e.Text + " " + e.Side).Contains(w, StringComparison.CurrentCultureIgnoreCase))).ToList();
        Select(0);
    }

    private void Select(int at)
    {
        if (list.ItemCount == 0) return;
        list.SelectedIndex = Math.Clamp(at, 0, list.ItemCount - 1);
        list.ScrollIntoView(list.SelectedIndex);
    }

    public void KeyDown(KeyEventArgs e)
    {
        bool ctrl = e.KeyModifiers == KeyModifiers.Control;
        int move = e.Key switch
        {
            Key.Down => 1, Key.Up => -1, Key.PageDown => 10, Key.PageUp => -10,
            Key.J or Key.N when ctrl => 1, Key.K or Key.P when ctrl => -1,
            Key.Tab => e.KeyModifiers == KeyModifiers.Shift ? -1 : 1,
            _ => 0
        };
        if (e.Key == Key.Escape) Leave();
        else if (e.Key == Key.Return) Choose();
        else if (move != 0) { if (list != null) Select(list.SelectedIndex + move); }
        else return;
        e.Handled = true;
    }

    private void Choose()
    {
        Entry e = list?.SelectedItem as Entry;
        string text = box.Text ?? "";
        Action<string> say = typed;
        if (list != null && e == null) return;
        Leave();
        // After the focus is back on the page.
        Avalonia.Threading.Dispatcher.UIThread.Post(() => { if (e != null) e.Go(); else say?.Invoke(text); }, Avalonia.Threading.DispatcherPriority.Input);
    }

    private void Leave()
    {
        DocumentView v = view;
        Close();
        v.PageArea.Focus();
    }

    public void Close()
    {
        if (card == null) return;
        view.PageArea.GotFocus -= OnPageFocus;
        home.Children.Remove(card);
        card = null;
        list = null;
        box = null;
    }
}

internal sealed record Hint(Point At, Action Go);

/// <summary>Letters over links or words; typing the letters picks one.</summary>
internal sealed class Hints
{
    private const string Letters = "asdfghjklqwertyuiopzxcvbnm";

    private Canvas canvas;
    private Panel home;
    private PdfView page;
    private double x, y;
    private string typed;
    private List<(string Label, Hint Hint, Border Tag)> all;

    public bool IsOpen => canvas != null;

    public bool Show(PdfView over, List<Hint> hints)
    {
        Close();
        Size size = over.Bounds.Size;
        hints = hints.Where(h => h.At.X > -4 && h.At.Y > -4 && h.At.X < size.Width && h.At.Y < size.Height).ToList();
        if (hints.Count == 0) return false;
        int length = 1;
        for (int room = Letters.Length; room < hints.Count; room *= Letters.Length) length++;
        page = over;
        home = (Panel)over.Parent;
        (x, y) = (over.OffsetX, over.OffsetY);
        typed = "";
        canvas = new Canvas { IsHitTestVisible = false, ClipToBounds = true, ZIndex = 999, FlowDirection = FlowDirection.LeftToRight };
        all = hints.Select((h, i) =>
        {
            string label = "";
            for (int k = 0, n = i; k < length; k++, n /= Letters.Length) label = Letters[n % Letters.Length] + label;
            var tag = new Border
            {
                Background = new SolidColorBrush(Color.FromRgb(255, 221, 87)),
                CornerRadius = new CornerRadius(3),
                Padding = new Thickness(3, 0, 3, 1),
                Child = new Avalonia.Controls.TextBlock { Text = label, FontSize = 11, FontWeight = FontWeight.Bold, Foreground = Brushes.Black },
            };
            Canvas.SetLeft(tag, Math.Max(h.At.X - 2, 0));
            Canvas.SetTop(tag, Math.Max(h.At.Y - 6, 0));
            canvas.Children.Add(tag);
            return (label, h, tag);
        }).ToList();
        home.Children.Add(canvas);
        over.ViewChanged += OnView;
        return true;
    }

    private void OnView()
    {
        if (page != null && (page.OffsetX != x || page.OffsetY != y)) Close();
    }

    public void KeyDown(KeyEventArgs e, string symbol)
    {
        if (e.Key == Key.Back) typed = typed.Length > 0 ? typed[..^1] : typed;
        else if (symbol == null || !Letters.Contains(char.ToLowerInvariant(symbol[0]))) { Close(); return; }
        else typed += char.ToLowerInvariant(symbol[0]);
        var left = all.Where(h => h.Label.StartsWith(typed, StringComparison.Ordinal)).ToList();
        if (left.Count == 0) { Close(); return; }
        if (left[0].Label == typed) { Action go = left[0].Hint.Go; Close(); go(); return; }
        foreach (var h in all) h.Tag.IsVisible = h.Label.StartsWith(typed, StringComparison.Ordinal);
    }

    public void Close()
    {
        if (canvas == null) return;
        page.ViewChanged -= OnView;
        home.Children.Remove(canvas);
        canvas = null;
        page = null;
    }
}
