using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Text.Json;
using System.Text.Json.Nodes;
using DeckPulse.Companion.Models;

namespace DeckPulse.Companion.Services;

public class GHelperBridgeService
{
    private static readonly string GHelperConfigPath = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),
        "GHelper",
        "config.json");

    public GHelperState GetState()
    {
        var state = new GHelperState
        {
            Running = Process.GetProcessesByName("GHelper").Length > 0
        };

        if (!File.Exists(GHelperConfigPath))
            return state;

        try
        {
            var json = File.ReadAllText(GHelperConfigPath);
            var node = JsonNode.Parse(json)?.AsObject();
            if (node == null) return state;

            if (node.TryGetPropertyValue("performance_mode", out var pmNode) && pmNode != null)
            {
                int mode = pmNode.GetValue<int>();
                state.PerformanceMode = mode switch
                {
                    0 => "Balanced",
                    1 => "Turbo",
                    2 => "Silent",
                    _ => $"Custom ({mode})"
                };
            }

            if (node.TryGetPropertyValue("charge_limit", out var clNode) && clNode != null)
            {
                state.ChargeLimit = clNode.GetValue<int>();
            }
        }
        catch { }

        return state;
    }

    public bool ApplySettings(string? performanceMode, int? chargeLimit)
    {
        if (!File.Exists(GHelperConfigPath))
            return false;

        try
        {
            var json = File.ReadAllText(GHelperConfigPath);
            var node = JsonNode.Parse(json)?.AsObject();
            if (node == null) return false;

            string? ghelperExePath = null;
            var procs = Process.GetProcessesByName("GHelper");
            if (procs.Length > 0)
            {
                try { ghelperExePath = procs[0].MainModule?.FileName; } catch { }
            }

            bool changed = false;

            if (!string.IsNullOrWhiteSpace(performanceMode))
            {
                int modeId = performanceMode.ToLowerInvariant() switch
                {
                    "balanced" => 0,
                    "turbo" => 1,
                    "silent" => 2,
                    _ => -1
                };
                if (modeId >= 0)
                {
                    node["performance_mode"] = modeId;
                    changed = true;
                }
            }

            if (chargeLimit.HasValue && chargeLimit.Value is >= 40 and <= 100)
            {
                node["charge_limit"] = chargeLimit.Value;
                changed = true;
            }

            if (!changed) return false;

            // G-Helper reads config.json on startup and applies ACPI/WMI settings immediately.
            // Restarting G-Helper cleanly applies the updated config.json without needing custom forks.
            if (!string.IsNullOrEmpty(ghelperExePath))
            {
                foreach (var p in procs)
                {
                    try { p.Kill(); p.WaitForExit(1500); } catch { }
                }
            }

            File.WriteAllText(GHelperConfigPath, node.ToJsonString(new JsonSerializerOptions { WriteIndented = true }));

            if (!string.IsNullOrEmpty(ghelperExePath) && File.Exists(ghelperExePath))
            {
                Process.Start(new ProcessStartInfo(ghelperExePath) { UseShellExecute = true });
            }

            return true;
        }
        catch
        {
            return false;
        }
    }

    public void FocusGHelperWindow()
    {
        var procs = Process.GetProcessesByName("GHelper");
        if (procs.Length > 0 && procs[0].MainWindowHandle != IntPtr.Zero)
        {
            ShowWindow(procs[0].MainWindowHandle, 9);
            SetForegroundWindow(procs[0].MainWindowHandle);
        }
    }

    [DllImport("user32.dll")]
    private static extern bool SetForegroundWindow(IntPtr hWnd);

    [DllImport("user32.dll")]
    private static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
}
