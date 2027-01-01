using System.Reflection;
using System.Runtime.InteropServices;
using System.Text;
using Papyrus.Core.Editing;
using Papyrus.Core.Pages;

namespace PapyrusVim;

internal sealed record Chapter(int Level, string Title, int Page, double Y);

/// <summary>Reads a PDF's table of contents, which Papyrus itself does not show.</summary>
internal static class Outline
{
    private static nint library;

    static Outline() => NativeLibrary.SetDllImportResolver(typeof(Outline).Assembly, (name, _, _) => name != "pdfium" ? 0
        : library != 0 ? library : library = NativeLibrary.Load(Path.Combine(Papyrus.App.Settings.Home, "libpdfium.so")));

    [DllImport("pdfium")] private static extern nint FPDFBookmark_GetFirstChild(nint document, nint bookmark);
    [DllImport("pdfium")] private static extern nint FPDFBookmark_GetNextSibling(nint document, nint bookmark);
    [DllImport("pdfium")] private static extern unsafe uint FPDFBookmark_GetTitle(nint bookmark, byte* buffer, uint length);
    [DllImport("pdfium")] private static extern nint FPDFBookmark_GetDest(nint document, nint bookmark);
    [DllImport("pdfium")] private static extern nint FPDFBookmark_GetAction(nint bookmark);
    [DllImport("pdfium")] private static extern nint FPDFAction_GetDest(nint document, nint action);
    [DllImport("pdfium")] private static extern int FPDFDest_GetDestPageIndex(nint document, nint dest);
    [DllImport("pdfium")] private static extern unsafe int FPDFDest_GetLocationInPage(nint dest, int* hasX, int* hasY, int* hasZoom, float* x, float* y, float* zoom);

    public static async Task<List<Chapter>> ReadAsync(LiveDocument d)
    {
        PdfFile file = d.Main.File;
        // pdfium allows one caller at a time, so this waits its turn in Papyrus's own queue.
        List<Chapter> all = await PdfWorker.Shared.Run(Urgency.Text, () => Read(file));
        // Pages may have been moved or deleted since the file was opened.
        return all.Select(c => c with { Page = d.Position(d.Main, c.Page) }).Where(c => c.Page >= 0).ToList();
    }

    private static unsafe List<Chapter> Read(PdfFile file)
    {
        var all = new List<Chapter>();
        var seen = new HashSet<nint>();
        nint doc = file.document;
        if (file.closed || doc == 0) return all;
        void Level(nint parent, int level)
        {
            for (nint b = FPDFBookmark_GetFirstChild(doc, parent); b != 0 && seen.Add(b); b = FPDFBookmark_GetNextSibling(doc, b))
            {
                nint dest = FPDFBookmark_GetDest(doc, b);
                if (dest == 0 && FPDFBookmark_GetAction(b) is var action && action != 0) dest = FPDFAction_GetDest(doc, action);
                int page = dest == 0 ? -1 : FPDFDest_GetDestPageIndex(doc, dest);
                if (page >= 0 && page < file.Sizes.Length)
                {
                    int hasX = 0, hasY = 0, hasZoom = 0;
                    float x = 0, y = 0, zoom = 0, high = file.Sizes[page].Height;
                    double top = FPDFDest_GetLocationInPage(dest, &hasX, &hasY, &hasZoom, &x, &y, &zoom) != 0 && hasY != 0
                        ? Math.Clamp(high - y, 0, high) : 0;
                    all.Add(new Chapter(level, Title(b), page, top));
                }
                if (level < 16) Level(b, level + 1);
            }
        }
        Level(0, 0);
        return all;
    }

    private static unsafe string Title(nint b)
    {
        uint n = FPDFBookmark_GetTitle(b, null, 0);
        if (n < 2 || n > 65536) return "";
        byte[] bytes = new byte[n];
        fixed (byte* p = bytes) FPDFBookmark_GetTitle(b, p, n);
        return Encoding.Unicode.GetString(bytes, 0, (int)n - 2).Trim();
    }
}
