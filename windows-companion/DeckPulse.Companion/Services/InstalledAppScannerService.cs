using System.IO;
using System.Reflection;
using System.Runtime.InteropServices;
using Drawing = System.Drawing;
using Drawing2D = System.Drawing.Drawing2D;
using Imaging = System.Drawing.Imaging;

namespace DeckPulse.Companion.Services;

public sealed class InstalledAppItem
{
    public string Name { get; set; } = "";
    public string LaunchPath { get; set; } = "";
    public string TargetExePath { get; set; } = "";
    public string? IconImageBase64 { get; set; }
}

public static class InstalledAppScannerService
{
    private static readonly string[] ExcludedKeywords =
    {
        "uninstall", "gỡ cài đặt", "readme", "help", "website",
        "documentation", "manual", "license", "changelog", "release notes"
    };

    public static List<InstalledAppItem> ScanInstalledApps()
    {
        var folders = new[]
        {
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.CommonStartMenu), "Programs"),
            Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.StartMenu), "Programs"),
            Environment.GetFolderPath(Environment.SpecialFolder.DesktopDirectory)
        };

        var results = new Dictionary<string, InstalledAppItem>(StringComparer.OrdinalIgnoreCase);

        foreach (var root in folders)
        {
            if (string.IsNullOrWhiteSpace(root) || !Directory.Exists(root))
                continue;

            IEnumerable<string> files;
            try
            {
                files = Directory.EnumerateFiles(root, "*.lnk", SearchOption.AllDirectories);
            }
            catch
            {
                continue;
            }

            foreach (var lnk in files)
            {
                try
                {
                    var name = Path.GetFileNameWithoutExtension(lnk).Trim();
                    if (string.IsNullOrWhiteSpace(name))
                        continue;

                    if (ExcludedKeywords.Any(k => name.Contains(k, StringComparison.OrdinalIgnoreCase)))
                        continue;

                    if (results.ContainsKey(name))
                        continue;

                    var target = ResolveShortcutTarget(lnk);
                    var effectiveTarget = !string.IsNullOrWhiteSpace(target) && File.Exists(target) ? target : lnk;

                    // Skip pure internet/document shortcuts unless they resolve to an executable
                    var ext = Path.GetExtension(effectiveTarget).ToLowerInvariant();
                    if (ext != ".exe" && ext != ".lnk" && ext != ".appref-ms")
                        continue;

                    var iconBase64 = ExtractIconBase64(effectiveTarget) ?? ExtractIconBase64(lnk);

                    results[name] = new InstalledAppItem
                    {
                        Name = name,
                        LaunchPath = lnk,
                        TargetExePath = effectiveTarget,
                        IconImageBase64 = iconBase64
                    };
                }
                catch { }
            }
        }

        return results.Values
            .OrderBy(a => a.Name, StringComparer.OrdinalIgnoreCase)
            .ToList();
    }

    public static string ResolveShortcutTarget(string path)
    {
        if (string.IsNullOrWhiteSpace(path) || !path.EndsWith(".lnk", StringComparison.OrdinalIgnoreCase))
            return path;

        object? shell = null;
        object? shortcut = null;
        try
        {
            var shellType = Type.GetTypeFromProgID("WScript.Shell");
            if (shellType == null) return path;

            shell = Activator.CreateInstance(shellType);
            if (shell == null) return path;

            shortcut = shellType.InvokeMember(
                "CreateShortcut",
                BindingFlags.InvokeMethod,
                null,
                shell,
                new object[] { path });

            if (shortcut == null) return path;

            var target = shortcut.GetType().InvokeMember(
                "TargetPath",
                BindingFlags.GetProperty,
                null,
                shortcut,
                null) as string;

            return string.IsNullOrWhiteSpace(target) ? path : target;
        }
        catch
        {
            return path;
        }
        finally
        {
            if (shortcut != null && Marshal.IsComObject(shortcut))
                Marshal.ReleaseComObject(shortcut);
            if (shell != null && Marshal.IsComObject(shell))
                Marshal.ReleaseComObject(shell);
        }
    }

    public static string? ExtractIconBase64(string filePath)
    {
        if (string.IsNullOrWhiteSpace(filePath) || !File.Exists(filePath))
            return null;

        try
        {
            using var icon = Drawing.Icon.ExtractAssociatedIcon(filePath);
            if (icon == null) return null;

            using var srcBmp = icon.ToBitmap();
            using var resized = new Drawing.Bitmap(64, 64);
            using (var g = Drawing.Graphics.FromImage(resized))
            {
                g.InterpolationMode = Drawing2D.InterpolationMode.HighQualityBicubic;
                g.SmoothingMode = Drawing2D.SmoothingMode.HighQuality;
                g.PixelOffsetMode = Drawing2D.PixelOffsetMode.HighQuality;
                g.Clear(Drawing.Color.Transparent);
                g.DrawImage(srcBmp, 0, 0, 64, 64);
            }

            using var ms = new MemoryStream();
            resized.Save(ms, Imaging.ImageFormat.Png);
            return Convert.ToBase64String(ms.ToArray());
        }
        catch
        {
            return null;
        }
    }
}
