using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using DeckPulse.Companion.Models;
using NAudio.CoreAudioApi;

namespace DeckPulse.Companion.Services;

public class ActionExecutorService
{
    private readonly GHelperBridgeService _ghelper;

    public ActionExecutorService(GHelperBridgeService ghelper)
    {
        _ghelper = ghelper;
    }

    public void Execute(DeckButton button)
    {
        var type = button.ActionType.ToLowerInvariant();
        var payload = button.ActionPayload ?? "";

        try
        {
            switch (type)
            {
                case "hotkey":
                    SendHotkey(payload);
                    break;
                case "launch":
                    LaunchOrFocusApp(payload);
                    break;
                case "url":
                    if (!string.IsNullOrWhiteSpace(payload))
                        Process.Start(new ProcessStartInfo(payload) { UseShellExecute = true });
                    break;
                case "powershell":
                    if (!string.IsNullOrWhiteSpace(payload))
                        Process.Start(new ProcessStartInfo("powershell.exe", $"-NoProfile -ExecutionPolicy Bypass -Command \"{payload}\"")
                        {
                            CreateNoWindow = true,
                            UseShellExecute = false
                        });
                    break;
                case "system":
                    ExecuteSystemCommand(payload);
                    break;
            }
        }
        catch { }
    }

    private static void LaunchOrFocusApp(string payload)
    {
        if (string.IsNullOrWhiteSpace(payload)) return;

        var trimmed = payload.Trim().Trim('"');
        var processName = ResolveProcessName(trimmed);

        if (!string.IsNullOrWhiteSpace(processName) && TryFocusRunningProcess(processName))
            return;

        Process.Start(new ProcessStartInfo(trimmed) { UseShellExecute = true });
    }

    private static string? ResolveProcessName(string payload)
    {
        // URI schemes like "spotify:" or "discord:"
        if (payload.EndsWith(":", StringComparison.Ordinal) && !Path.IsPathRooted(payload))
        {
            return payload.TrimEnd(':');
        }

        var resolved = InstalledAppScannerService.ResolveShortcutTarget(payload);
        var fileName = Path.GetFileNameWithoutExtension(resolved);
        return string.IsNullOrWhiteSpace(fileName) ? null : fileName;
    }

    private static bool TryFocusRunningProcess(string processName)
    {
        try
        {
            var procs = Process.GetProcessesByName(processName);
            if (procs.Length == 0) return false;

            IntPtr targetHwnd = IntPtr.Zero;
            foreach (var p in procs)
            {
                if (p.MainWindowHandle != IntPtr.Zero && IsWindowVisible(p.MainWindowHandle))
                {
                    targetHwnd = p.MainWindowHandle;
                    break;
                }
            }

            // Fallback: find any visible top-level window owned by one of those PIDs (multi-process apps)
            if (targetHwnd == IntPtr.Zero)
            {
                var pids = procs.Select(p => (uint)p.Id).ToHashSet();
                EnumWindows((hWnd, _) =>
                {
                    if (!IsWindowVisible(hWnd)) return true;
                    GetWindowThreadProcessId(hWnd, out var pid);
                    if (pids.Contains(pid))
                    {
                        targetHwnd = hWnd;
                        return false;
                    }
                    return true;
                }, IntPtr.Zero);
            }

            if (targetHwnd == IntPtr.Zero) return false;

            if (IsIconic(targetHwnd))
                ShowWindow(targetHwnd, 9 /* SW_RESTORE */);

            ForceForegroundWindow(targetHwnd);
            return true;
        }
        catch
        {
            return false;
        }
    }

    private static void ForceForegroundWindow(IntPtr hWnd)
    {
        var fg = GetForegroundWindow();
        uint currentThread = GetCurrentThreadId();
        uint fgThread = fg != IntPtr.Zero ? GetWindowThreadProcessId(fg, out _) : 0;

        bool attached = false;
        if (fgThread != 0 && fgThread != currentThread)
            attached = AttachThreadInput(currentThread, fgThread, true);

        try
        {
            BringWindowToTop(hWnd);
            SetForegroundWindow(hWnd);
        }
        finally
        {
            if (attached)
                AttachThreadInput(currentThread, fgThread, false);
        }
    }

    public void ExecuteSystemCommand(string command)
    {
        switch (command.ToLowerInvariant())
        {
            case "lock":
                LockWorkStation();
                break;
            case "mute_mic":
                ToggleDefaultMicMute();
                break;
            case "vol_up":
                AdjustMasterVolume(0.10f);
                break;
            case "vol_down":
                AdjustMasterVolume(-0.10f);
                break;
            case "focus_ghelper":
                _ghelper.FocusGHelperWindow();
                break;
            case "open_taskmgr":
                LaunchOrFocusApp("taskmgr.exe");
                break;
        }
    }

    private static void ToggleDefaultMicMute()
    {
        try
        {
            using var enumerator = new MMDeviceEnumerator();
            using var mic = enumerator.GetDefaultAudioEndpoint(DataFlow.Capture, Role.Communications);
            mic.AudioEndpointVolume.Mute = !mic.AudioEndpointVolume.Mute;
        }
        catch { }
    }

    private static void AdjustMasterVolume(float delta)
    {
        try
        {
            using var enumerator = new MMDeviceEnumerator();
            using var spk = enumerator.GetDefaultAudioEndpoint(DataFlow.Render, Role.Multimedia);
            var cur = spk.AudioEndpointVolume.MasterVolumeLevelScalar;
            spk.AudioEndpointVolume.MasterVolumeLevelScalar = Math.Clamp(cur + delta, 0f, 1f);
        }
        catch { }
    }

    private static void SendHotkey(string combo)
    {
        if (string.IsNullOrWhiteSpace(combo)) return;
        var parts = combo.Split('+', StringSplitOptions.RemoveEmptyEntries | StringSplitOptions.TrimEntries);
        var vks = new List<ushort>();

        foreach (var part in parts)
        {
            ushort vk = part.ToUpperInvariant() switch
            {
                "CTRL" or "CONTROL" => 0x11,
                "SHIFT" => 0x10,
                "ALT" => 0x12,
                "WIN" or "LWIN" => 0x5B,
                "ESC" or "ESCAPE" => 0x1B,
                "ENTER" or "RETURN" => 0x0D,
                "SPACE" => 0x20,
                "TAB" => 0x09,
                "BACKSPACE" => 0x08,
                "F1" => 0x70,
                "F2" => 0x71,
                "F3" => 0x72,
                "F4" => 0x73,
                "F5" => 0x74,
                "F6" => 0x75,
                "F7" => 0x76,
                "F8" => 0x77,
                "F9" => 0x78,
                "F10" => 0x79,
                "F11" => 0x7A,
                "F12" => 0x7B,
                _ when part.Length == 1 && char.IsLetterOrDigit(part[0]) => (ushort)char.ToUpperInvariant(part[0]),
                _ => 0
            };
            if (vk != 0) vks.Add(vk);
        }

        if (vks.Count == 0) return;

        foreach (var vk in vks)
            keybd_event((byte)vk, 0, 0, UIntPtr.Zero);

        for (int i = vks.Count - 1; i >= 0; i--)
            keybd_event((byte)vks[i], 0, 2 /* KEYEVENTF_KEYUP */, UIntPtr.Zero);
    }

    private delegate bool EnumWindowsProc(IntPtr hWnd, IntPtr lParam);

    [DllImport("user32.dll")]
    private static extern void keybd_event(byte bVk, byte bScan, uint dwFlags, UIntPtr dwExtraInfo);

    [DllImport("user32.dll")]
    private static extern bool LockWorkStation();

    [DllImport("user32.dll")]
    private static extern bool EnumWindows(EnumWindowsProc lpEnumFunc, IntPtr lParam);

    [DllImport("user32.dll")]
    private static extern uint GetWindowThreadProcessId(IntPtr hWnd, out uint lpdwProcessId);

    [DllImport("user32.dll")]
    private static extern bool IsWindowVisible(IntPtr hWnd);

    [DllImport("user32.dll")]
    private static extern bool IsIconic(IntPtr hWnd);

    [DllImport("user32.dll")]
    private static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);

    [DllImport("user32.dll")]
    private static extern bool BringWindowToTop(IntPtr hWnd);

    [DllImport("user32.dll")]
    private static extern bool SetForegroundWindow(IntPtr hWnd);

    [DllImport("user32.dll")]
    private static extern IntPtr GetForegroundWindow();

    [DllImport("kernel32.dll")]
    private static extern uint GetCurrentThreadId();

    [DllImport("user32.dll")]
    private static extern bool AttachThreadInput(uint idAttach, uint idAttachTo, bool fAttach);
}
