using System.Runtime.CompilerServices;
using Avalonia.Controls;
using Avalonia.Input;
using Avalonia.Threading;
using Avalonia.VisualTree;
using Papyrus.App;
using Papyrus.App.Shell;
using Papyrus.App.Viewer;
using Papyrus.Core.Editing;

namespace PapyrusVim;

/// <summary>Reads keys, and runs the command that a key sequence stands for.</summary>
internal sealed partial class Vim
{
    private static readonly ConditionalWeakTable<MainWindow, Vim> all = new();
    public static Vim For(MainWindow w) => all.GetValue(w, x => new Vim(x));

    private sealed record Command(string Keys, string Name, Action<int> Run);

    private readonly MainWindow window;
    private readonly List<Command> commands = new();
    private readonly Picker picker = new();
    private readonly Hints hints = new();

    private string pending = "";   // keys of an unfinished sequence, separated by spaces
    private int count;             // number typed before a command, 0 = none
    private (string Name, Action<char> Then)? letter;  // command waiting for one letter
    private bool findByVim;        // the search bar was opened with /

    private DocumentView View => window.Front;
    private PdfView Page => View?.PageArea;

    private Vim(MainWindow w)
    {
        window = w;
        AddCommands();
    }

    private void Say(string text) => window.ShowHint(text, forAWhile: text != null);

    private void Forget()
    {
        bool shown = pending != "" || count > 0 || letter != null;
        pending = "";
        count = 0;
        letter = null;
        if (shown) Say(null);
    }

    public void KeyDown(KeyEventArgs e)
    {
        // Some shifted Arabic letters have no Key, only a place on the keyboard.
        if (IsModifier(e.Key) || (e.Key == Key.None && e.PhysicalKey == PhysicalKey.None)) return;
        if (picker.IsOpen) { picker.KeyDown(e); return; }
        if (window.SheetOpen || View is not { IsReady: true } || !Page.Placed) { Forget(); return; }

        object focus = window.FocusManager?.GetFocusedElement();
        if (hints.IsOpen)
        {
            if (focus is not TextBox) { e.Handled = true; hints.KeyDown(e, Symbol(e)); return; }
            hints.Close();
        }
        if (focus is TextBox box)
        {
            // Enter after "/" goes back to the page, so that n and N step through the matches.
            if (findByVim && box == View.FindBox && e.Key == Key.Return && e.KeyModifiers == KeyModifiers.None)
            {
                e.Handled = true;
                findByVim = false;
                if (View.findDelay.IsEnabled) { View.findDelay.Stop(); View.StartSearch(); }
                Page.Focus();
            }
            Forget();
            return;
        }
        if (focus is MenuItem or ComboBox or ComboBoxItem or Slider || Page.IsWriting || Page.IsCropping
            || (focus as Avalonia.Visual)?.FindAncestorOfType<MenuBase>() != null) { Forget(); return; }
        findByVim = false;

        bool waiting = pending != "" || count > 0 || letter != null;
        if (e.Key == Key.Escape)
        {
            if (waiting) { Forget(); e.Handled = true; }
            return;
        }
        // Backspace deletes a picked object or belongs to a form field.
        if (e.Key == Key.Back && !waiting && (Page.Picked != null || Page.inHand.HasValue)) return;

        string token = Token(e);
        if (token == null) { Forget(); return; }

        if (letter is { } want)
        {
            e.Handled = true;
            Forget();
            if (token.Length == 1 && char.IsAsciiLetterOrDigit(token[0])) want.Then(token[0]);
            return;
        }
        if (pending == "" && token.Length == 1 && char.IsAsciiDigit(token[0]) && (count > 0 || token != "0"))
        {
            e.Handled = true;
            count = Math.Min(count * 10 + (token[0] - '0'), 999999);
            Say(count.ToString());
            return;
        }

        string keys = pending == "" ? token : pending + " " + token;
        Command hit = commands.Find(c => c.Keys == keys);
        if (hit != null)
        {
            e.Handled = true;
            int n = count;
            Forget();
            hit.Run(n);
        }
        else if (commands.Exists(c => c.Keys.StartsWith(keys + " ", StringComparison.Ordinal)))
        {
            e.Handled = true;
            pending = keys;
            Say((count > 0 ? count + " " : "") + keys.Replace(" ", ""));
        }
        else if (waiting)
        {
            e.Handled = true;
            Forget();
        }
    }

    /// <summary>On an Arabic layout four keys give lam-alef, which arrives as text and not as a key.</summary>
    public void Text(TextInputEventArgs e)
    {
        string key = e.Text switch
        {
            "\u0644\u0627" or "\uFEFB" => "b", "\u0644\u0622" or "\uFEF5" => "B",
            "\u0644\u0623" or "\uFEF7" => "G", "\u0644\u0625" or "\uFEF9" => "T",
            _ => null
        };
        if (key == null) return;
        var press = new KeyEventArgs
        {
            Key = Enum.Parse<Key>(key.ToUpperInvariant()), KeySymbol = key,
            KeyModifiers = char.IsUpper(key[0]) ? KeyModifiers.Shift : KeyModifiers.None,
        };
        KeyDown(press);
        e.Handled = press.Handled;
    }

    private static bool IsModifier(Key k) => k is Key.LeftShift or Key.RightShift or Key.LeftCtrl or Key.RightCtrl
        or Key.LeftAlt or Key.RightAlt or Key.LWin or Key.RWin or Key.CapsLock or Key.NumLock;

    /// <summary>The typed character. With an Arabic layout: what the same key gives on a US keyboard.</summary>
    private static string Symbol(KeyEventArgs e)
    {
        static bool Plain(string t) => t is { Length: 1 } && t[0] > ' ' && t[0] < 127;
        string typed = e.KeySymbol;
        string us = e.PhysicalKey.ToQwertyKeySymbol(e.KeyModifiers.HasFlag(KeyModifiers.Shift));
        // Arabic also puts brackets and the like on letter keys (Shift+C is a brace), hence the last test.
        if (Plain(typed) && !(Plain(us) && char.IsAsciiLetter(us[0]) && !char.IsAsciiLetter(typed[0]))) return typed;
        return Plain(us) ? us : null;
    }

    private static string Token(KeyEventArgs e)
    {
        KeyModifiers m = e.KeyModifiers;
        string name = e.Key switch
        {
            Key.Back => "backspace", Key.Left => "left", Key.Right => "right", Key.Home => "home", Key.End => "end",
            Key.PageUp => "pageup", Key.PageDown => "pagedown", Key.F9 => "f9", Key.F10 => "f10",
            _ => null
        };
        if (name != null)
            return "<" + (m.HasFlag(KeyModifiers.Control) ? "C-" : "") + (m.HasFlag(KeyModifiers.Alt) ? "A-" : "")
                + (m.HasFlag(KeyModifiers.Shift) ? "S-" : "") + name + ">";
        return (m & ~KeyModifiers.Shift) == 0 ? Symbol(e) : null;
    }

    private void Letter(string name, Action<char> then)
    {
        letter = (name, then);
        Say(name);
    }

    private static void Later(Action a) => Dispatcher.UIThread.Post(a, DispatcherPriority.Input);

    private async void Try(Func<Task> work)
    {
        try { await work(); }
        catch (Exception x) when (x is OperationCanceledException or ObjectDisposedException) { }
        catch (Exception x)
        {
            Console.Error.WriteLine("papyrus-vim: " + x);
            Say("papyrus-vim: " + x.Message);
        }
    }
}
