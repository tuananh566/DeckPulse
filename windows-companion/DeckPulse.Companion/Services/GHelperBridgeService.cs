using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using DeckPulse.Companion.Models;
using Microsoft.Win32.SafeHandles;

namespace DeckPulse.Companion.Services;

public class GHelperBridgeService
{
    private static readonly string GHelperConfigPath = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),
        "GHelper",
        "config.json");

    private const uint GENERIC_READ = 0x80000000;
    private const uint GENERIC_WRITE = 0x40000000;
    private const uint FILE_SHARE_READ = 1;
    private const uint FILE_SHARE_WRITE = 2;
    private const uint OPEN_EXISTING = 3;
    private const uint ATKACPI_IOCTL = 0x0022240C;
    private const uint DEVS_METHOD = 0x53564544; // "DEVS"
    private const uint DEVICE_BATTERY_LIMIT = 0x00120057;
    private const uint DEVICE_PERFORMANCE_MODE = 0x00120075;
    private const uint PROCESS_QUERY_LIMITED_INFORMATION = 0x1000;

    public GHelperState GetState()
    {
        var state = new GHelperState
        {
            Running = Process.GetProcessesByName("GHelper").Length > 0
        };

        var node = ReadConfigShared();
        if (node == null) return state;

        try
        {
            if (node.TryGetPropertyValue("performance_mode", out var pmNode) && pmNode != null)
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
        try
        {
            var node = ReadConfigShared() ?? new JsonObject();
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
                    AsusAcpiSet(DEVICE_PERFORMANCE_MODE, (uint)modeId);
                    node["performance_mode"] = modeId;
                    changed = true;
                }
            }

            if (chargeLimit.HasValue && chargeLimit.Value is >= 40 and <= 100)
            {
                AsusAcpiSet(DEVICE_BATTERY_LIMIT, (uint)chargeLimit.Value);
                node["charge_limit"] = chargeLimit.Value;
                changed = true;
            }

            if (!changed) return false;

            string? ghelperExePath = null;
            var procs = Process.GetProcessesByName("GHelper");
            foreach (var p in procs)
            {
                ghelperExePath ??= GetProcessExecutablePath(p);
                try { p.Kill(); p.WaitForExit(1500); } catch { }
            }

            Directory.CreateDirectory(Path.GetDirectoryName(GHelperConfigPath)!);
            File.WriteAllText(GHelperConfigPath, node.ToJsonString(new JsonSerializerOptions { WriteIndented = true }));

            if (!string.IsNullOrEmpty(ghelperExePath) && File.Exists(ghelperExePath))
            {
                Process.Start(new ProcessStartInfo(ghelperExePath) { UseShellExecute = true });
                Thread.Sleep(300);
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

    private static JsonObject? ReadConfigShared()
    {
        if (!File.Exists(GHelperConfigPath))
            return null;

        try
        {
            using var fs = new FileStream(GHelperConfigPath, FileMode.Open, FileAccess.Read, FileShare.ReadWrite);
            using var sr = new StreamReader(fs, Encoding.UTF8);
            var json = sr.ReadToEnd();
            return JsonNode.Parse(json)?.AsObject();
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

    private static string? GetProcessExecutablePath(Process proc)
    {
        try
        {
            var hProc = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, false, proc.Id);
            if (hProc != IntPtr.Zero)
            {
                try
                {
                    var sb = new StringBuilder(1024);
                    int size = sb.Capacity;
                    if (QueryFullProcessImageNameW(hProc, 0, sb, ref size))
                        return sb.ToString();
                }
                finally
                {
                    CloseHandle(hProc);
                }
            }
        }
        catch { }

        try { return proc.MainModule?.FileName; }
        catch { return null; }
    }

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

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern IntPtr OpenProcess(uint dwDesiredAccess, bool bInheritHandle, int dwProcessId);

    [DllImport("kernel32.dll", CharSet = CharSet.Unicode, SetLastError = true)]
    private static extern bool QueryFullProcessImageNameW(IntPtr hProcess, uint dwFlags, StringBuilder lpExeName, ref int lpdwSize);

    [DllImport("kernel32.dll", SetLastError = true)]
    private static extern bool CloseHandle(IntPtr hObject);

    [DllImport("user32.dll")]
    private static extern bool SetForegroundWindow(IntPtr hWnd);

    [DllImport("user32.dll")]
    private static extern bool ShowWindow(IntPtr hWnd, int nCmdShow);
}
