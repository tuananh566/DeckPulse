using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.Json.Nodes;
using System.Text.RegularExpressions;
using DeckPulse.Companion.Models;
using Microsoft.Win32.SafeHandles;

namespace DeckPulse.Companion.Services;

public class GHelperBridgeService
{
    private static readonly string GHelperConfigPath = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),
        "GHelper",
        "config.json");

    private const uint BM_CLICK = 0x00F5;
    private const uint WM_COMMAND = 0x0111;
    private const uint WM_MOUSEMOVE = 0x0200;
    private const uint WM_LBUTTONDOWN = 0x0201;
    private const uint WM_LBUTTONUP = 0x0202;

    private const int GWL_EXSTYLE = -20;
    private const int WS_EX_LAYERED = 0x00080000;
    private const uint LWA_ALPHA = 0x02;
    private const int SW_HIDE = 0;
    private const int SW_SHOWNOACTIVATE = 4;

    private const uint GENERIC_READ = 0x80000000;
    private const uint GENERIC_WRITE = 0x40000000;
    private const uint FILE_SHARE_READ = 1;
    private const uint FILE_SHARE_WRITE = 2;
    private const uint OPEN_EXISTING = 3;
    private const uint ATKACPI_IOCTL = 0x0022240C;
    private const uint DEVS_METHOD = 0x53564544; // "DEVS"
    private const uint DEVICE_BATTERY_LIMIT = 0x00120057;
    private const uint DEVICE_PERFORMANCE_MODE = 0x00120075;

    private sealed class GHelperControls
    {
        public IntPtr MainWindow { get; set; }
        public IntPtr SilentButton { get; set; }
        public IntPtr BalancedButton { get; set; }
        public IntPtr TurboButton { get; set; }
        public IntPtr ModeLabel { get; set; }
        public IntPtr BatterySlider { get; set; }
        public IntPtr BatteryLimitLabel { get; set; }
    }

    public GHelperState GetState()
    {
        var procs = Process.GetProcessesByName("GHelper");
        var state = new GHelperState
        {
            Running = procs.Length > 0
        };

        // 1. Primary: Read live in-memory state directly from G-Helper's window labels
        var ctrls = FindGHelperControls(procs);
        if (ctrls != null)
        {
            if (ctrls.ModeLabel != IntPtr.Zero)
            {
                var modeText = GetControlText(ctrls.ModeLabel);
                var parsedMode = ParseModeFromLabel(modeText);
                if (!string.IsNullOrEmpty(parsedMode))
                    state.PerformanceMode = parsedMode;
            }

            if (ctrls.BatteryLimitLabel != IntPtr.Zero)
            {
                var batText = GetControlText(ctrls.BatteryLimitLabel);
                if (TryParseBatteryLimitFromLabel(batText, out int limit))
                    state.ChargeLimit = limit;
            }
        }

        // 2. Fallback to config.json if any field wasn't obtained from live window
        if (string.IsNullOrEmpty(state.PerformanceMode) || state.ChargeLimit == 0 || ctrls == null)
        {
            var node = ReadConfigShared();
            if (node != null)
            {
                try
                {
                    if ((ctrls == null || ctrls.ModeLabel == IntPtr.Zero) &&
                        node.TryGetPropertyValue("performance_mode", out var pmNode) && pmNode != null)
                    {
                        int mode = pmNode.GetValue<int>();
                        state.PerformanceMode = mode switch
                        {
                            0 => "Balanced",
                            1 => "Turbo",
                            2 => "Silent",
                            _ => node.TryGetPropertyValue($"mode_name_{mode}", out var nameNode) && nameNode != null
                                ? nameNode.GetValue<string>()
                                : $"Custom ({mode})"
                        };
                    }

                    if ((ctrls == null || ctrls.BatteryLimitLabel == IntPtr.Zero) &&
                        node.TryGetPropertyValue("charge_limit", out var clNode) && clNode != null)
                    {
                        state.ChargeLimit = clNode.GetValue<int>();
                    }
                }
                catch { }
            }
        }

        return state;
    }

    public bool ApplySettings(string? performanceMode, int? chargeLimit)
    {
        var procs = Process.GetProcessesByName("GHelper");
        var ctrls = FindGHelperControls(procs);
        bool applied = false;

        if (!string.IsNullOrWhiteSpace(performanceMode))
        {
            if (ctrls != null && SetPerformanceModeLive(ctrls, performanceMode))
            {
                applied = true;
            }
            else
            {
                int modeId = performanceMode.ToLowerInvariant() switch
                {
                    "balanced" => 0,
                    "turbo" => 1,
                    "silent" => 2,
                    _ => -1
                };
                if (modeId >= 0 && AsusAcpiSet(DEVICE_PERFORMANCE_MODE, (uint)modeId))
                    applied = true;
            }
        }

        if (chargeLimit.HasValue && chargeLimit.Value is >= 40 and <= 100)
        {
            if (ctrls != null && ctrls.BatterySlider != IntPtr.Zero)
            {
                if (SetBatteryLimitLive(ctrls, chargeLimit.Value))
                    applied = true;
            }
            else if (AsusAcpiSet(DEVICE_BATTERY_LIMIT, (uint)chargeLimit.Value))
            {
                applied = true;
            }
        }

        return applied;
    }

    public void FocusGHelperWindow()
    {
        var procs = Process.GetProcessesByName("GHelper");
        var ctrls = FindGHelperControls(procs);
        if (ctrls != null && ctrls.MainWindow != IntPtr.Zero)
        {
            ShowWindow(ctrls.MainWindow, 9);
            SetForegroundWindow(ctrls.MainWindow);
        }
    }

    private static bool SetPerformanceModeLive(GHelperControls ctrls, string targetMode)
    {
        IntPtr btn = targetMode.Trim().ToLowerInvariant() switch
        {
            "silent" => ctrls.SilentButton,
            "balanced" => ctrls.BalancedButton,
            "turbo" => ctrls.TurboButton,
            _ => IntPtr.Zero
        };

        if (btn == IntPtr.Zero)
            return false;

        // 1. Direct WinForms WM_COMMAND (BN_CLICKED = 0) works even while the window stays hidden
        IntPtr parent = GetParent(btn);
        if (parent != IntPtr.Zero)
        {
            int ctrlId = GetDlgCtrlID(btn);
            SendMessage(parent, WM_COMMAND, (IntPtr)(ctrlId & 0xFFFF), btn);
            Thread.Sleep(120);
            if (IsModeActive(ctrls, targetMode))
                return true;
        }

        // 2. Fallback: temporarily show at 0% opacity (invisible, no focus steal) so WinForms processes BM_CLICK
        RunWithInvisibleWindow(ctrls.MainWindow, () =>
        {
            SendMessage(btn, BM_CLICK, IntPtr.Zero, IntPtr.Zero);
            Thread.Sleep(120);
            if (IsModeActive(ctrls, targetMode))
                return;

            if (GetClientRect(btn, out var rect))
            {
                var center = MakeLParam(Math.Max(1, rect.Right / 2), Math.Max(1, rect.Bottom / 2));
                SendMessage(btn, WM_LBUTTONDOWN, (IntPtr)1, center);
                SendMessage(btn, WM_LBUTTONUP, IntPtr.Zero, center);
                Thread.Sleep(120);
            }
        });

        return true;
    }

    private static bool IsModeActive(GHelperControls ctrls, string targetMode)
    {
        if (ctrls.ModeLabel == IntPtr.Zero) return false;
        var cur = ParseModeFromLabel(GetControlText(ctrls.ModeLabel));
        return string.Equals(cur, targetMode.Trim(), StringComparison.OrdinalIgnoreCase);
    }

    private static bool SetBatteryLimitLive(GHelperControls ctrls, int target)
    {
        if (ctrls.BatterySlider == IntPtr.Zero || !GetClientRect(ctrls.BatterySlider, out var rect))
            return false;

        int width = Math.Max(10, rect.Right);
        int y = Math.Max(1, rect.Bottom / 2);

        RunWithInvisibleWindow(ctrls.MainWindow, () =>
        {
            int lo = 2;
            int hi = Math.Max(4, width - 2);
            int x = Math.Clamp((int)Math.Round((target - 40.0) / 60.0 * width), lo, hi);

            for (int attempt = 0; attempt < 8; attempt++)
            {
                var lparam = MakeLParam(x, y);
                SendMessage(ctrls.BatterySlider, WM_LBUTTONDOWN, (IntPtr)1, lparam);
                SendMessage(ctrls.BatterySlider, WM_MOUSEMOVE, (IntPtr)1, lparam);
                SendMessage(ctrls.BatterySlider, WM_LBUTTONUP, IntPtr.Zero, lparam);
                Thread.Sleep(45);

                if (ctrls.BatteryLimitLabel == IntPtr.Zero)
                    break;

                if (!TryParseBatteryLimitFromLabel(GetControlText(ctrls.BatteryLimitLabel), out int current))
                    break;

                if (current == target)
                    break;

                if (current < target)
                    lo = x + 1;
                else
                    hi = x - 1;

                if (lo > hi)
                    break;

                x = (lo + hi) / 2;
            }
        });

        return true;
    }

    private static void RunWithInvisibleWindow(IntPtr mainHwnd, Action action)
    {
        if (mainHwnd == IntPtr.Zero || IsWindowVisible(mainHwnd))
        {
            action();
            return;
        }

        int oldExStyle = GetWindowLong(mainHwnd, GWL_EXSTYLE);
        try
        {
            SetWindowLong(mainHwnd, GWL_EXSTYLE, oldExStyle | WS_EX_LAYERED);
            SetLayeredWindowAttributes(mainHwnd, 0, 0, LWA_ALPHA);
            ShowWindow(mainHwnd, SW_SHOWNOACTIVATE);
            Thread.Sleep(25);
            action();
        }
        finally
        {
            ShowWindow(mainHwnd, SW_HIDE);
            SetLayeredWindowAttributes(mainHwnd, 0, 255, LWA_ALPHA);
            SetWindowLong(mainHwnd, GWL_EXSTYLE, oldExStyle);
        }
    }

    private static GHelperControls? FindGHelperControls(Process[] procs)
    {
        if (procs.Length == 0) return null;

        var pids = procs.Select(p => (uint)p.Id).ToHashSet();
        IntPtr mainHwnd = IntPtr.Zero;

        EnumWindows((hWnd, _) =>
        {
            GetWindowThreadProcessId(hWnd, out uint pid);
            if (!pids.Contains(pid)) return true;

            var title = GetControlText(hWnd);
            if (title.StartsWith("G-Helper", StringComparison.OrdinalIgnoreCase))
            {
                mainHwnd = hWnd;
                return false;
            }
            return true;
        }, IntPtr.Zero);

        if (mainHwnd == IntPtr.Zero)
            return null;

        var ctrls = new GHelperControls { MainWindow = mainHwnd };

        EnumChildWindows(mainHwnd, (ch, _) =>
        {
            var cls = GetControlClassName(ch);
            var text = GetControlText(ch);

            if (cls.Contains("Button", StringComparison.OrdinalIgnoreCase))
            {
                if (text.Equals("Silent", StringComparison.OrdinalIgnoreCase))
                    ctrls.SilentButton = ch;
                else if (text.Equals("Balanced", StringComparison.OrdinalIgnoreCase))
                    ctrls.BalancedButton = ch;
                else if (text.Equals("Turbo", StringComparison.OrdinalIgnoreCase))
                    ctrls.TurboButton = ch;
            }
            else if (cls.Contains("Static", StringComparison.OrdinalIgnoreCase))
            {
                if (text.StartsWith("Mode:", StringComparison.OrdinalIgnoreCase))
                    ctrls.ModeLabel = ch;
                else if (text.StartsWith("Battery Charge Limit:", StringComparison.OrdinalIgnoreCase))
                    ctrls.BatteryLimitLabel = ch;
            }
            else if (text.Equals("sliderBattery", StringComparison.OrdinalIgnoreCase))
            {
                ctrls.BatterySlider = ch;
            }

            return true;
        }, IntPtr.Zero);

        return ctrls;
    }

    private static string ParseModeFromLabel(string label)
    {
        if (string.IsNullOrWhiteSpace(label)) return "";

        if (label.Contains("Silent", StringComparison.OrdinalIgnoreCase))
            return "Silent";
        if (label.Contains("Balanced", StringComparison.OrdinalIgnoreCase))
            return "Balanced";
        if (label.Contains("Turbo", StringComparison.OrdinalIgnoreCase))
            return "Turbo";

        int idx = label.IndexOf(':');
        return idx >= 0 && idx + 1 < label.Length ? label[(idx + 1)..].Trim() : label.Trim();
    }

    private static bool TryParseBatteryLimitFromLabel(string label, out int limit)
    {
        limit = 0;
        var m = Regex.Match(label, @"(\d+)\s*%");
        return m.Success && int.TryParse(m.Groups[1].Value, out limit);
    }

    private static string GetControlText(IntPtr hWnd)
    {
        var sb = new StringBuilder(256);
        _ = GetWindowText(hWnd, sb, sb.Capacity);
        return sb.ToString().Trim();
    }

    private static string GetControlClassName(IntPtr hWnd)
    {
        var sb = new StringBuilder(256);
        _ = GetClassName(hWnd, sb, sb.Capacity);
        return sb.ToString();
    }

    private static IntPtr MakeLParam(int low, int high) =>
        (IntPtr)((high << 16) | (low & 0xFFFF));

    private static JsonObject? ReadConfigShared()
    {
        if (!File.Exists(GHelperConfigPath))
            return null;

        try
        {
            using var fs = new FileStream(GHelperConfigPath, FileMode.Open, FileAccess.Read, FileShare.ReadWrite);
            using var sr = new StreamReader(fs, Encoding.UTF8);
            return JsonNode.Parse(sr.ReadToEnd())?.AsObject();
        }
        catch
        {
            return null;
        }
    }

    private static bool AsusAcpiSet(uint deviceId, uint value)
    {
        try
        {
            using SafeFileHandle handle = CreateFileW(
                @"\\.\ATKACPI",
                GENERIC_READ | GENERIC_WRITE,
                FILE_SHARE_READ | FILE_SHARE_WRITE,
                IntPtr.Zero,
                OPEN_EXISTING,
                0,
                IntPtr.Zero);

            if (handle.IsInvalid)
                return false;

            var input = new byte[16];
            BitConverter.GetBytes(DEVS_METHOD).CopyTo(input, 0);
            BitConverter.GetBytes(8).CopyTo(input, 4);
            BitConverter.GetBytes(deviceId).CopyTo(input, 8);
            BitConverter.GetBytes(value).CopyTo(input, 12);

            var output = new byte[16];
            return DeviceIoControl(handle, ATKACPI_IOCTL, input, input.Length, output, output.Length, out _, IntPtr.Zero);
        }
        catch
        {
            return false;
        }
    }

    private delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);

    [StructLayout(LayoutKind.Sequential)]
    private struct RECT
    {
        public int Left;
        public int Top;
        public int Right;
        public int Bottom;
    }

    [DllImport("user32.dll")]
    private static extern bool EnumWindows(EnumWindowsProc lpEnumFunc, IntPtr lParam);

    [DllImport("user32.dll")]
    private static extern bool EnumChildWindows(IntPtr hWndParent, EnumWindowsProc lpEnumFunc, IntPtr lParam);

    [DllImport("user32.dll")]
    private static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint lpdwProcessId);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern int GetWindowText(IntPtr hWnd, StringBuilder lpString, int nMaxCount);

    [DllImport("user32.dll", CharSet = CharSet.Unicode)]
    private static extern int GetClassName(IntPtr hWnd, StringBuilder lpClassName, int nMaxCount);

    [DllImport("user32.dll")]
    private static extern bool GetClientRect(IntPtr hWnd, out RECT lpRect);

    [DllImport("user32.dll")]
    private static extern bool PostMessage(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);

    [DllImport("user32.dll")]
    private static extern IntPtr SendMessage(IntPtr hWnd, uint Msg, IntPtr wParam, IntPtr lParam);

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern SafeFileHandle CreateFileW(
        string lpFileName,
        uint dwDesiredAccess,
        uint dwShareMode,
        IntPtr lpSecurityAttributes,
        uint dwCreationDisposition,
        uint dwFlagsAndAttributes,
        IntPtr hTemplateFile);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool DeviceIoControl(
        SafeFileHandle hDevice,
        uint dwIoControlCode,
        byte[] lpInBuffer,
        int nInBufferSize,
        byte[] lpOutBuffer,
        int nOutBufferSize,
        out int lpBytesReturned,
        IntPtr lpOverlapped);

    [DllImport("user32.dll")]
    private static extern bool SetForegroundWindow(IntPtr hWnd);

    [DllImport("user32.dll")]
    private static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);

    [DllImport("user32.dll")]
    private static extern bool IsWindowVisible(IntPtr hWnd);

    [DllImport("user32.dll")]
    private static extern IntPtr GetParent(IntPtr hWnd);

    [DllImport("user32.dll")]
    private static extern int GetDlgCtrlID(IntPtr hWnd);

    [DllImport("user32.dll", SetLastError = true)]
    private static extern int GetWindowLong(IntPtr hWnd, int nIndex);

    [DllImport("user32.dll", SetLastError = true)]
    private static extern int SetWindowLong(IntPtr hWnd, int nIndex, int dwNewLong);

    [DllImport("user32.dll", SetLastError = true)]
    private static extern bool SetLayeredWindowAttributes(IntPtr hwnd, uint crKey, byte bAlpha, uint dwFlags);
}
