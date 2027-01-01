using Papyrus.App;
using Papyrus.App.Shell;
using Papyrus.App.Viewer;
using Papyrus.Core.Editing;
using Papyrus.Core.Text;

namespace PapyrusVim;

// The key table (sioyek's default keys) and what each command does.
internal sealed partial class Vim
{
    private readonly Stack<double> forward = new();
    private DocumentView forwardOf;

    private void AddCommands()
    {
        void On(string keys, string name, Action<int> run) => commands.Add(new Command(keys, name, run));

        On("j", "Move down", n => Page.Glide(0, 60 * Math.Max(n, 1)));
        On("k", "Move up", n => Page.Glide(0, -60 * Math.Max(n, 1)));
        On("g g", "Go to the beginning, or to page <number>", n => Jump(() => { if (n > 0) Page.GoToPage(n - 1); else Page.ScrollTo(Page.OffsetX, 0); }));
        On("<C-home>", "Go to the beginning", _ => Jump(() => Page.ScrollTo(Page.OffsetX, 0)));
        On("G", "Go to the end, or to page <number>", n => Jump(() => { if (n > 0) Page.GoToPage(n - 1); else Page.ScrollTo(Page.OffsetX, double.MaxValue); }));
        On("<C-pagedown>", "Next page", n => Page.GoToPage(Page.CurrentPage + Math.Max(n, 1)));
        On("<C-pageup>", "Previous page", n => Page.GoToPage(Page.CurrentPage - Math.Max(n, 1)));
        On("^", "Go to the left edge", _ => Page.ScrollTo(0, Page.OffsetY));
        On("$", "Go to the right edge", _ => Page.ScrollTo(double.MaxValue, Page.OffsetY));
        On("z z", "Go to the top of the page", _ => Page.GoToPage(Page.CurrentPage));
        On("g c", "Next chapter", n => Try(() => Chapter(Math.Max(n, 1))));
        On("g C", "Previous chapter", n => Try(() => Chapter(-Math.Max(n, 1))));
        On("t", "Table of contents", _ => Try(Contents));
        On("<backspace>", "Go back", _ => Back());
        On("<C-left>", "Go back", _ => Back());
        On("<S-backspace>", "Go forward", _ => Forward());
        On("<C-right>", "Go forward", _ => Forward());

        On("+", "Zoom in", _ => Page.ZoomIn());
        On("-", "Zoom out", _ => Page.ZoomOut());
        On("=", "Fit the width", _ => FitWidth());
        On("<f9>", "Fit the width", _ => FitWidth());
        On("<f10>", "Fit the width", _ => FitWidth());

        On("/", "Search", _ => { Remember(); findByVim = true; Later(() => { View?.OpenSearch(); findByVim = true; }); });
        On("n", "Next match", n => Match(Math.Max(n, 1)));
        On("N", "Previous match", n => Match(-Math.Max(n, 1)));

        On("o", "Open a file", _ => Later(window.ChooseFiles));
        On("O", "Open a recent file", _ => Recent());
        On("q", "Quit", _ => Later(window.Close));
        On(":", "All commands", _ => All());

        On("m", "Set mark <letter>", _ => Letter("m", SetMark));
        On("`", "Go to mark <letter>", _ => Letter("`", GoToMark));
        On("b", "Add a bookmark", _ => AddBookmark());
        On("d b", "Delete the nearest bookmark", _ => DeleteBookmark());
        On("g b", "Bookmarks of this file", _ => Bookmarks(everywhere: false));
        On("g B", "Bookmarks of all files", _ => Bookmarks(everywhere: true));

        On("h", "Highlight the selection in colour <letter>", _ => HighlightSelection());
        On("d h", "Delete the picked highlight", _ => DeleteHighlight());
        On("g h", "Highlights of this file", _ => Try(HighlightList));
        On("g n h", "Next highlight", n => Try(() => StepHighlight(Math.Max(n, 1))));
        On("g N h", "Previous highlight", n => Try(() => StepHighlight(-Math.Max(n, 1))));

        On("f", "Follow a link", _ => Try(FollowLink));
        On("v", "Select text with the keyboard", _ => Try(SelectWords));
        On("s", "Search the web for the selection (g Google, s Scholar)", _ => SearchWeb());
    }

    private void All()
    {
        var list = commands.Select(c => new Entry(c.Keys.Replace(" ", "").PadRight(14) + c.Name, () => c.Run(0))).ToList();
        picker.Show(this, View, "Commands", list);
    }

    // ---- moving about

    /// <summary>Notes this place for "go back". Papyrus keeps the same list for clicked links.</summary>
    private void Remember()
    {
        Page.visited.Push(Page.OffsetY);
        forward.Clear();
    }

    private void Jump(Action go) { Remember(); go(); }

    private void Back()
    {
        if (forwardOf != View) { forward.Clear(); forwardOf = View; }
        if (Page.visited.Count == 0) { Say("Nothing to go back to"); return; }
        forward.Push(Page.OffsetY);
        Page.GoBack();
    }

    private void Forward()
    {
        if (forwardOf != View || !forward.TryPop(out double y)) { Say("Nothing to go forward to"); return; }
        Page.visited.Push(Page.OffsetY);
        Page.ScrollTo(Page.OffsetX, y);
    }

    private void FitWidth()
    {
        Page.SetFit(Fit.Width);
        window.UpdateControls();
    }

    private void Match(int step)
    {
        if (View.SearchState.Total == 0 && !View.IsSearching) { Later(() => { View?.OpenSearch(); findByVim = true; }); return; }
        View.StepMatch(step);
    }

    /// <summary>Goes to a height on a page, given in points from its top.</summary>
    private void GoTo(int page, double y, double above = 7)
    {
        PdfView v = Page;
        page = Math.Clamp(page, 0, v.PageCount - 1);
        v.ScrollTo(v.OffsetX, v.tops[page] + y * v.PointScale - above);
    }

    private (int Page, double Y) Here()
    {
        PdfView v = Page;
        int p = v.PageAtHeight(v.OffsetY + 8);
        return (p, Math.Max((v.OffsetY + 7 - v.tops[p]) / v.PointScale, 0));
    }

    // ---- outline

    private async Task Contents()
    {
        DocumentView view = View;
        List<Chapter> all = await Outline.ReadAsync(view.Document);
        if (view != View) return;
        if (all.Count == 0) { Say("This file has no table of contents"); return; }
        var here = Here();
        int now = all.FindLastIndex(c => c.Page < here.Page || (c.Page == here.Page && c.Y <= here.Y + 2));
        picker.Show(this, view, "Contents", all.Select(c =>
            new Entry(new string(' ', c.Level * 4) + c.Title, () => Jump(() => GoTo(c.Page, c.Y)), $"{c.Page + 1}")).ToList(), at: now);
    }

    private async Task Chapter(int step)
    {
        DocumentView view = View;
        List<Chapter> all = await Outline.ReadAsync(view.Document);
        if (view != View) return;
        if (all.Count == 0) { Say("This file has no table of contents"); return; }
        // As in sioyek, only the top level counts as chapters. A single top entry is the title of the book.
        int level = all.Count(c => c.Level == 0) > 1 ? 0 : 1;
        var tops = all.Where(c => c.Level == level).OrderBy(c => c.Page).ThenBy(c => c.Y).ToList();
        var here = Here();
        bool Before(Chapter c, double slack) => c.Page < here.Page || (c.Page == here.Page && c.Y < here.Y + slack);
        var side = step > 0 ? tops.Where(c => !Before(c, 2)).ToList() : tops.Where(c => Before(c, -2)).Reverse().ToList();
        if (side.Count == 0) { Say(step > 0 ? "No next chapter" : "No previous chapter"); return; }
        Chapter to = side[Math.Min(Math.Abs(step), side.Count) - 1];
        Jump(() => GoTo(to.Page, to.Y));
    }

    // ---- files

    private void Recent()
    {
        var list = Settings.Current.Recent.Where(r => r.Path != View.Path && File.Exists(r.Path))
            .Select(r => new Entry(Path.GetFileName(r.Path), () => window.Open(r.Path))).ToList();
        if (list.Count == 0) { Say("No other recent files"); return; }
        picker.Show(this, View, "Recent files", list);
    }

    private void OpenAt(string path, int page, double y)
    {
        if (path == View?.Path) { Jump(() => GoTo(page, y)); return; }
        if (!File.Exists(path)) { Say("Not there any more: " + path); return; }
        DocumentView view = window.Open(path);
        Try(async () =>
        {
            for (int i = 0; i < 200 && !(view.IsReady && view.PageArea.Placed); i++) await Task.Delay(50);
            if (view == View && view.IsReady && view.PageArea.Placed) Jump(() => GoTo(page, y));
        });
    }

    // ---- marks and bookmarks

    private bool HasFile()
    {
        if (!View.IsNew) return true;
        Say("Save this file first");
        return false;
    }

    private void SetMark(char c)
    {
        if (!HasFile()) return;
        var (page, y) = Here();
        // As in vim and sioyek: a capital letter is one mark for all files.
        Places.Change(all =>
        {
            all.RemoveAll(p => p.Kind == "mark" && p.Name == c.ToString() && (char.IsUpper(c) || p.File == View.Path));
            all.Add(new Place("mark", View.Path, page, y, c.ToString()));
        });
        Say($"Mark {c} set");
    }

    private void GoToMark(char c)
    {
        Place m = Places.Read().Find(p => p.Kind == "mark" && p.Name == c.ToString() && (char.IsUpper(c) || p.File == View.Path));
        if (m == null) Say($"No mark {c}");
        else OpenAt(m.File, m.Page, m.Y);
    }

    private void AddBookmark()
    {
        if (!HasFile()) return;
        var (page, y) = Here();
        string file = View.Path;
        picker.Show(this, View, "New bookmark: type a name", null, name =>
        {
            if (name.Trim().Length == 0) return;
            Places.Change(all => all.Add(new Place("bookmark", file, page, y, name.Trim())));
            Say("Bookmark added");
        });
    }

    private void DeleteBookmark()
    {
        var (page, y) = Here();
        Place near = Places.Read().Where(p => p.Kind == "bookmark" && p.File == View.Path)
            .OrderBy(p => Math.Abs((p.Page - page) * 1000.0 + p.Y - y)).FirstOrDefault();
        if (near == null) { Say("No bookmarks in this file"); return; }
        Places.Change(all => all.Remove(near));
        Say("Bookmark deleted: " + near.Name);
    }

    private void Bookmarks(bool everywhere)
    {
        var list = Places.Read().Where(p => p.Kind == "bookmark" && (everywhere || p.File == View.Path))
            .OrderBy(p => p.File).ThenBy(p => p.Page).ThenBy(p => p.Y)
            .Select(p => new Entry(p.Name, () => OpenAt(p.File, p.Page, p.Y),
                (everywhere ? Path.GetFileNameWithoutExtension(p.File) + "  " : "") + (p.Page + 1))).ToList();
        if (list.Count == 0) { Say("No bookmarks. b adds one"); return; }
        picker.Show(this, View, "Bookmarks", list);
    }

    // ---- highlights (real highlights in the PDF, saved with Ctrl+S)

    private void HighlightSelection()
    {
        if (!Page.HasSelection) { Say("Select text first, with the mouse or with v"); return; }
        if (Page.box != null) { Say("A box selection cannot be highlighted"); return; }
        Letter("h", c => Try(async () =>
        {
            PdfView v = Page;
            Rgb before = v.HighlightColor;
            if (Sioyek.Colour(char.ToLowerInvariant(c)) is { } colour) v.HighlightColor = colour;
            try { await v.MarkSelectionAsync(ItemKind.Highlight); }
            finally { v.HighlightColor = before; }
        }));
    }

    private void DeleteHighlight()
    {
        if (Page.Picked is { Kind: ItemKind.Highlight }) Try(Page.DeletePickedAsync);
        else Say("Click a highlight first, then dh");
    }

    private sealed record Marked(int Page, double Y, string Text);

    private async Task<List<Marked>> HighlightsOf(LiveDocument d, bool words)
    {
        var pages = d.Pages.ToList();
        var found = await Task.Run(() => pages.SelectMany((p, i) => PageItems.OnTop(p.State)
            .Where(x => x.Kind == ItemKind.Highlight).Select(x => (Page: i, Item: x))).ToList());
        var list = new List<Marked>();
        foreach (var (page, item) in found)
        {
            IReadOnlyList<Quad> quads = item.Marks.Count > 0 ? item.Marks : new[] { item.Corners };
            string text = "";
            if (words)
            {
                PageText t = await d.PageAsync(page);
                text = string.Join(" ", t.Paragraphs(t.Under(quads)).Select(p => p.Text)).ReplaceLineEndings(" ").Trim();
            }
            list.Add(new Marked(page, quads.Min(q => Math.Min(q.Y0, q.Y2)), text));
        }
        return list.OrderBy(m => m.Page).ThenBy(m => m.Y).ToList();
    }

    private async Task HighlightList()
    {
        DocumentView view = View;
        var all = await HighlightsOf(view.Document, words: true);
        if (view != View) return;
        if (all.Count == 0) { Say("No highlights in this file"); return; }
        picker.Show(this, view, "Highlights", all.Select(m =>
            new Entry(m.Text.Length > 0 ? m.Text : "(no text)", () => Jump(() => GoTo(m.Page, m.Y, Above)), $"{m.Page + 1}")).ToList());
    }

    private const double Above = 120;  // pixels kept free above a highlight that is jumped to

    private async Task StepHighlight(int step)
    {
        DocumentView view = View;
        var all = await HighlightsOf(view.Document, words: false);
        if (view != View) return;
        PdfView v = Page;
        double Top(Marked m) => v.tops[m.Page] + m.Y * v.PointScale - Above;
        double most = Math.Max(v.ContentHeight - v.Bounds.Height, 0);
        double At(Marked m) => Math.Clamp(Top(m), 0, most);
        var side = step > 0 ? all.Where(m => At(m) > v.OffsetY + 2).ToList() : all.Where(m => At(m) < v.OffsetY - 2).Reverse().ToList();
        if (side.Count == 0) { Say(all.Count == 0 ? "No highlights in this file" : step > 0 ? "No next highlight" : "No previous highlight"); return; }
        Marked to = side[Math.Min(Math.Abs(step), side.Count) - 1];
        Jump(() => GoTo(to.Page, to.Y, Above));
    }

    // ---- hints

    private async Task FollowLink()
    {
        DocumentView view = View;
        PdfView v = Page;
        LiveDocument d = view.Document;
        var (first, last) = v.InView;
        var list = new List<Hint>();
        for (int p = first; p <= last; p++)
            foreach (var link in await d.LinksAsync(p))
                list.Add(new Hint(v.ToView(p, link.Left, link.Top), () => v.Follow(link)));
        if (view != View) return;
        if (!hints.Show(v, list)) Say("No links on the screen");
    }

    private async Task SelectWords()
    {
        DocumentView view = View;
        PdfView v = Page;
        LiveDocument d = view.Document;
        var (first, last) = v.InView;
        var words = new List<(int Page, int Start, int End, Avalonia.Point At)>();
        for (int p = first; p <= last; p++)
        {
            PageText t = await d.PageAsync(p);
            foreach (TextLine line in t.Lines)
                for (int i = 0; i < line.Clusters.Length; i++)
                {
                    if (string.IsNullOrWhiteSpace(line.Clusters[i].Text)) continue;
                    int start = i;
                    while (i < line.Clusters.Length && !string.IsNullOrWhiteSpace(line.Clusters[i].Text)) i++;
                    var boxes = t.Boxes(line.Start + start, line.Start + i);
                    if (boxes.Count == 0) continue;
                    Quad q = boxes[0];
                    words.Add((p, line.Start + start, line.Start + i,
                        v.ToView(p, Math.Min(q.X0, q.X2), Math.Min(q.Y0, q.Y2))));
                }
        }
        if (view != View) return;
        void Ask(string say, Action<(int Page, int Start, int End, Avalonia.Point At)> then)
        {
            if (hints.Show(v, words.Select(w => new Hint(w.At, () => then(w))).ToList())) Say(say);
            else Say("No text on the screen");
        }
        Ask("First word", a => Ask("Last word", b =>
        {
            if ((b.Page, b.Start).CompareTo((a.Page, a.Start)) < 0) (a, b) = (b, a);
            v.box = null;
            v.sweep = null;
            v.early = null;
            v.from = new PdfView.Place(a.Page, a.Start);
            v.to = new PdfView.Place(b.Page, b.End);
            v.selecting = true;   // Release() ends a selection and shows its bar
            v.Release();
            Say("Selected: h highlight, s web, Ctrl+C copy");
        }));
    }

    private void SearchWeb()
    {
        if (!Page.HasSelection) { Say("Select text first, with the mouse or with v"); return; }
        Letter("s", c => Try(async () =>
        {
            string start = Sioyek.SearchAddress(c);
            if (start == null) { Say($"No search address for {c}"); return; }
            var (parts, _) = await Page.SelectedTextAsync();
            string text = string.Join(" ", parts.Select(p => p.Text)).ReplaceLineEndings(" ").Trim();
            if (text.Length > 0) await window.OpenAddress(start + Uri.EscapeDataString(text.Length > 300 ? text[..300] : text));
        }));
    }
}
