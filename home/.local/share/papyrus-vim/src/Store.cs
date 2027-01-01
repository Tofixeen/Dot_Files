using System.Globalization;
using Papyrus.Core.Text;
using Papyrus.Core.Editing;

namespace PapyrusVim;

internal sealed record Place(string Kind, string File, int Page, double Y, string Name);

/// <summary>Marks and bookmarks: one per line, fields separated by tabs.</summary>
internal static class Places
{
    private static readonly string Store = Path.Combine(
        Environment.GetEnvironmentVariable("PAPYRUS_VIM_STATE") is { Length: > 0 } s ? s
        : Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), ".local/state/papyrus-vim"), "places.tsv");

    public static List<Place> Read()
    {
        var all = new List<Place>();
        if (!File.Exists(Store)) return all;
        foreach (string line in File.ReadAllLines(Store))
        {
            string[] f = line.Split('\t');
            if (f.Length == 5 && int.TryParse(f[1], out int page)
                && double.TryParse(f[2], CultureInfo.InvariantCulture, out double y))
                all.Add(new Place(f[0], f[4], page, y, f[3]));
        }
        return all;
    }

    // Reads the file again first, because another Papyrus window may have written to it.
    public static void Change(Action<List<Place>> change)
    {
        List<Place> all = Read();
        change(all);
        Directory.CreateDirectory(Path.GetDirectoryName(Store));
        File.WriteAllLines(Store + ".new", all.Select(p => string.Join('\t', p.Kind, p.Page,
            p.Y.ToString("0.##", CultureInfo.InvariantCulture), p.Name.Replace('\t', ' '), p.File)));
        File.Move(Store + ".new", Store, overwrite: true);
    }
}

/// <summary>sioyek's highlight colours and search addresses, with the user's own from its config.</summary>
internal static class Sioyek
{
    private const string Defaults = """
        search_url_s https://scholar.google.com/scholar?q=
        search_url_g https://www.google.com/search?q=
        highlight_color_a 0.94 0.64 1.00
        highlight_color_b 0.00 0.46 0.86
        highlight_color_c 0.60 0.25 0.00
        highlight_color_d 0.30 0.00 0.36
        highlight_color_e 0.10 0.10 0.10
        highlight_color_f 0.00 0.36 0.19
        highlight_color_g 0.17 0.81 0.28
        highlight_color_h 1.00 0.80 0.60
        highlight_color_i 0.50 0.50 0.50
        highlight_color_j 0.58 1.00 0.71
        highlight_color_k 0.56 0.49 0.00
        highlight_color_l 0.62 0.80 0.00
        highlight_color_m 0.76 0.00 0.53
        highlight_color_n 0.00 0.20 0.50
        highlight_color_o 1.00 0.64 0.02
        highlight_color_p 1.00 0.66 0.73
        highlight_color_q 0.26 0.40 0.00
        highlight_color_r 1.00 0.00 0.06
        highlight_color_s 0.37 0.95 0.95
        highlight_color_t 0.00 0.60 0.56
        highlight_color_u 0.88 1.00 0.40
        highlight_color_v 0.45 0.04 1.00
        highlight_color_w 0.60 0.00 0.00
        highlight_color_x 1.00 1.00 0.50
        highlight_color_y 1.00 1.00 0.00
        highlight_color_z 1.00 0.31 0.02
        """;

    private static Dictionary<string, string[]> prefs;

    private static string[] Pref(string name)
    {
        if (prefs == null)
        {
            prefs = new();
            string own = Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.UserProfile), ".config/sioyek/prefs_user.config");
            foreach (string line in Defaults.Split('\n').Concat(File.Exists(own) ? File.ReadAllLines(own) : Array.Empty<string>()))
            {
                string[] f = line.Split((char[])null, StringSplitOptions.RemoveEmptyEntries);
                if (f.Length > 1 && !f[0].StartsWith('#')) prefs[f[0]] = f[1..];
            }
        }
        return prefs.GetValueOrDefault(name);
    }

    public static string SearchAddress(char c) => Pref("search_url_" + c)?[0];

    public static Rgb? Colour(char c)
    {
        string[] f = Pref("highlight_color_" + c);
        if (f == null || f.Length < 3) return null;
        var v = new byte[3];
        for (int i = 0; i < 3; i++)
        {
            if (!double.TryParse(f[i], CultureInfo.InvariantCulture, out double x)) return null;
            v[i] = (byte)Math.Round(Math.Clamp(x, 0, 1) * 255);
        }
        return new Rgb(v[0], v[1], v[2]);
    }
}
