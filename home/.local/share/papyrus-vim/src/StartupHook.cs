using Avalonia.Input;
using Avalonia.Interactivity;
using Papyrus.App.Shell;

// .NET calls this before Papyrus's own Main (DOTNET_STARTUP_HOOKS).
internal class StartupHook
{
    public static void Initialize()
    {
        // Programs that Papyrus starts must not inherit the hook.
        Environment.SetEnvironmentVariable("DOTNET_STARTUP_HOOKS", null);
        try { Attach(); }
        catch (Exception e) { Console.Error.WriteLine("papyrus-vim: not loaded: " + e.Message); }
    }

    private static void Attach()
    {
        InputElement.KeyDownEvent.AddClassHandler<MainWindow>((w, e) =>
        {
            if (e.Handled) return;
            try { PapyrusVim.Vim.For(w).KeyDown(e); }
            catch (Exception x) { Console.Error.WriteLine("papyrus-vim: " + x); }
        }, RoutingStrategies.Tunnel);
        InputElement.TextInputEvent.AddClassHandler<MainWindow>((w, e) =>
        {
            if (e.Handled) return;
            try { PapyrusVim.Vim.For(w).Text(e); }
            catch (Exception x) { Console.Error.WriteLine("papyrus-vim: " + x); }
        }, RoutingStrategies.Tunnel);
    }
}
