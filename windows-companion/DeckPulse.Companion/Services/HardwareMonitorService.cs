using System.Diagnostics;
using System.IO;
using System.Text.RegularExpressions;
using DeckPulse.Companion.Models;
using LibreHardwareMonitor.Hardware;
using Forms = System.Windows.Forms;

namespace DeckPulse.Companion.Services;

public sealed class HardwareMonitorService : IDisposable
{
    private readonly Computer _computer;
    private readonly object _lock = new();

    private readonly Dictionary<int, (TimeSpan Cpu, DateTime Ts)> _prevProcTimes = new();
    private DateTime _lastProcessSampleUtc = DateTime.MinValue;
    private List<ProcessUsageItem> _cachedTopCpu = new();
    private List<ProcessUsageItem> _cachedTopRam = new();

    public HardwareMonitorService()
    {
        _computer = new Computer
        {
            IsCpuEnabled = true,
            IsGpuEnabled = true,
            IsMemoryEnabled = true,
            IsBatteryEnabled = true,
            IsStorageEnabled = true
        };
        try
        {
            _computer.Open();
        }
        catch
        {
            // Graceful fallback to OS metrics if sensor access is restricted.
        }
    }

    public PcTelemetry Sample()
    {
        var result = new PcTelemetry();
        double? ssdMaxTemp = null;

        lock (_lock)
        {
            try
            {
                foreach (var hardware in _computer.Hardware)
                {
                    hardware.Update();
                    foreach (var sub in hardware.SubHardware)
                        sub.Update();

                    switch (hardware.HardwareType)
                    {
                        case HardwareType.Cpu:
                            ReadCpu(hardware, result);
                            break;
                        case HardwareType.GpuNvidia:
                        case HardwareType.GpuAmd:
                        case HardwareType.GpuIntel:
                            ReadGpu(hardware, result);
                            break;
                        case HardwareType.Memory:
                            ReadMemory(hardware, result);
                            break;
                        case HardwareType.Battery:
                            ReadBattery(hardware, result);
                            break;
                        case HardwareType.Storage:
                            var t = ReadStorageTemp(hardware);
                            if (t.HasValue && (!ssdMaxTemp.HasValue || t.Value > ssdMaxTemp.Value))
                                ssdMaxTemp = t.Value;
                            break;
                    }
                }
            }
            catch
            {
                // Ignore transient sensor read errors.
            }
        }

        result.SsdMaxTempC = ssdMaxTemp;

        // Battery fallback & remaining time via Windows PowerStatus
        var ps = Forms.SystemInformation.PowerStatus;
        if (ps.BatteryChargeStatus != Forms.BatteryChargeStatus.NoSystemBattery)
        {
            if (result.BatteryPercent == 0)
            {
                result.BatteryPercent = (int)Math.Round(ps.BatteryLifePercent * 100);
                result.IsCharging = ps.PowerLineStatus == Forms.PowerLineStatus.Online;
            }
            if (!result.BatteryRemainingMinutes.HasValue && ps.BatteryLifeRemaining > 0)
            {
                result.BatteryRemainingMinutes = ps.BatteryLifeRemaining / 60;
            }
        }

        // Fixed drives enumeration
        try
        {
            var sysRoot = Path.GetPathRoot(Environment.SystemDirectory) ?? "C:\\";
            foreach (var drive in DriveInfo.GetDrives())
            {
                if (drive.DriveType != DriveType.Fixed || !drive.IsReady)
                    continue;

                double total = Math.Round(drive.TotalSize / 1024d / 1024d / 1024d, 1);
                double free = Math.Round(drive.AvailableFreeSpace / 1024d / 1024d / 1024d, 1);
                double used = Math.Round(Math.Max(0, total - free), 1);

                bool isSys = drive.Name.Equals(sysRoot, StringComparison.OrdinalIgnoreCase);
                if (isSys)
                {
                    result.DiskFreeGb = free;
                    result.DiskTotalGb = total;
                }

                result.Drives.Add(new DiskDriveItem
                {
                    Name = drive.Name.TrimEnd('\\'),
                    Label = string.IsNullOrWhiteSpace(drive.VolumeLabel) ? "Local Disk" : drive.VolumeLabel,
                    UsedGb = used,
                    FreeGb = free,
                    TotalGb = total,
                    TempC = isSys ? ssdMaxTemp : null
                });
            }
        }
        catch { }

        // Top 5 CPU & RAM Processes (throttled to every 2 seconds)
        SampleTopProcesses();
        result.TopCpuProcesses = _cachedTopCpu;
        result.TopRamProcesses = _cachedTopRam;

        return result;
    }

    private static void ReadCpu(IHardware hw, PcTelemetry t)
    {
        t.CpuName = hw.Name?.Trim() ?? "";
        var coreLoads = new List<(int CoreIdx, double Load)>();
        var clocksMhz = new List<double>();

        foreach (var s in hw.Sensors)
        {
            if (!s.Value.HasValue) continue;
            float val = s.Value.Value;

            if (s.SensorType == SensorType.Load)
            {
                if (s.Name.Contains("Total", StringComparison.OrdinalIgnoreCase))
                {
                    t.CpuLoad = Math.Round(val, 1);
                }
                else if (s.Name.Contains("Core #", StringComparison.OrdinalIgnoreCase))
                {
                    int idx = ExtractTrailingNumber(s.Name);
                    if (idx >= 0)
                        coreLoads.Add((idx, Math.Round(val, 0)));
                }
            }
            else if (s.SensorType == SensorType.Temperature)
            {
                if (s.Name.Contains("Package", StringComparison.OrdinalIgnoreCase) ||
                    s.Name.Contains("Tctl", StringComparison.OrdinalIgnoreCase) ||
                    t.CpuTemp == 0)
                {
                    t.CpuTemp = Math.Round(val, 1);
                }
            }
            else if (s.SensorType == SensorType.Power)
            {
                if (s.Name.Contains("Package", StringComparison.OrdinalIgnoreCase) || t.CpuPowerWatts == 0)
                    t.CpuPowerWatts = Math.Round(val, 1);
            }
            else if (s.SensorType == SensorType.Clock && s.Name.Contains("Core", StringComparison.OrdinalIgnoreCase))
            {
                if (val > 100)
                    clocksMhz.Add(val);
            }
        }

        if (coreLoads.Count > 0)
        {
            t.CpuCoreLoads = coreLoads
                .OrderBy(c => c.CoreIdx)
                .Select(c => c.Load)
                .Take(24)
                .ToList();
        }

        if (clocksMhz.Count > 0)
            t.CpuClockGhz = Math.Round(clocksMhz.Average() / 1000d, 2);
    }

    private static void ReadGpu(IHardware hw, PcTelemetry t)
    {
        double load = 0, temp = 0, power = 0, coreClk = 0, memClk = 0, vramUsed = 0, vramTotal = 0;
        int fanRpm = 0;

        foreach (var s in hw.Sensors)
        {
            if (!s.Value.HasValue) continue;
            float val = s.Value.Value;

            if (s.SensorType == SensorType.Load && s.Name.Contains("Core", StringComparison.OrdinalIgnoreCase))
                load = Math.Round(val, 1);
            else if (s.SensorType == SensorType.Temperature && s.Name.Contains("Core", StringComparison.OrdinalIgnoreCase))
                temp = Math.Round(val, 1);
            else if (s.SensorType == SensorType.Power)
                power = Math.Round(val, 1);
            else if (s.SensorType == SensorType.Clock)
            {
                if (s.Name.Contains("Core", StringComparison.OrdinalIgnoreCase))
                    coreClk = Math.Round(val, 0);
                else if (s.Name.Contains("Memory", StringComparison.OrdinalIgnoreCase))
                    memClk = Math.Round(val, 0);
            }
            else if (s.SensorType == SensorType.Fan && val > fanRpm)
                fanRpm = (int)Math.Round(val);
            else if (s.SensorType == SensorType.SmallData)
            {
                if (s.Name.Contains("Memory Used", StringComparison.OrdinalIgnoreCase))
                    vramUsed = Math.Round(val / 1024d, 2);
                else if (s.Name.Contains("Memory Total", StringComparison.OrdinalIgnoreCase))
                    vramTotal = Math.Round(val / 1024d, 2);
            }
        }

        // Prefer discrete GPU over integrated Intel when present
        bool isDiscrete = hw.HardwareType != HardwareType.GpuIntel;
        if (isDiscrete || string.IsNullOrEmpty(t.GpuName))
        {
            t.GpuName = hw.Name?.Trim() ?? "";
            t.GpuLoad = load;
            t.GpuTemp = temp;
            t.GpuPowerWatts = power;
            t.GpuCoreClockMhz = coreClk;
            t.GpuMemoryClockMhz = memClk;
            t.GpuVramUsedGb = vramUsed;
            t.GpuVramTotalGb = vramTotal;
            t.GpuFanRpm = fanRpm;
        }
    }

    private static void ReadMemory(IHardware hw, PcTelemetry t)
    {
        double used = 0, avail = 0;
        foreach (var s in hw.Sensors)
        {
            if (s.SensorType == SensorType.Data && s.Value.HasValue)
            {
                if (s.Name.Equals("Memory Used", StringComparison.OrdinalIgnoreCase))
                    used = s.Value.Value;
                else if (s.Name.Equals("Memory Available", StringComparison.OrdinalIgnoreCase))
                    avail = s.Value.Value;
            }
        }
        if (used + avail > 0)
        {
            t.RamUsedGb = Math.Round(used, 1);
            t.RamAvailableGb = Math.Round(avail, 1);
            t.RamTotalGb = Math.Round(used + avail, 1);
        }
    }

    private static void ReadBattery(IHardware hw, PcTelemetry t)
    {
        double designedCap = 0;
        double fullChargedCap = 0;

        foreach (var s in hw.Sensors)
        {
            if (!s.Value.HasValue) continue;
            float val = s.Value.Value;

            if (s.SensorType == SensorType.Level && s.Name.Contains("Charge", StringComparison.OrdinalIgnoreCase))
            {
                t.BatteryPercent = (int)Math.Round(val);
            }
            else if (s.SensorType == SensorType.Power)
            {
                if (s.Name.Contains("Charge", StringComparison.OrdinalIgnoreCase) && val > 0.1)
                {
                    t.IsCharging = true;
                    t.PowerWatts = Math.Round(val, 1);
                }
                else if (s.Name.Contains("Discharge", StringComparison.OrdinalIgnoreCase) && val > 0.1)
                {
                    t.IsCharging = false;
                    t.PowerWatts = Math.Round(val, 1);
                }
            }
            else if (s.SensorType == SensorType.Voltage && val > 0.1)
            {
                t.BatteryVoltageV = Math.Round(val, 2);
            }
            else if (s.SensorType == SensorType.Energy)
            {
                if (s.Name.Contains("Designed", StringComparison.OrdinalIgnoreCase))
                    designedCap = val;
                else if (s.Name.Contains("Full", StringComparison.OrdinalIgnoreCase))
                    fullChargedCap = val;
            }
            else if (s.SensorType == SensorType.TimeSpan && val > 0)
            {
                t.BatteryRemainingMinutes = (int)Math.Round(val / 60d);
            }
        }

        if (designedCap > 0 && fullChargedCap > 0)
        {
            t.BatteryHealthPercent = Math.Clamp((int)Math.Round(fullChargedCap / designedCap * 100d), 1, 100);
        }
    }

    private static double? ReadStorageTemp(IHardware hw)
    {
        double? maxTemp = null;
        foreach (var s in hw.Sensors)
        {
            if (s.SensorType == SensorType.Temperature && s.Value.HasValue && s.Value.Value > 0 && s.Value.Value < 120)
            {
                var rounded = Math.Round(s.Value.Value, 1);
                if (!maxTemp.HasValue || rounded > maxTemp.Value)
                    maxTemp = rounded;
            }
        }
        return maxTemp;
    }

    private void SampleTopProcesses()
    {
        var now = DateTime.UtcNow;
        if ((now - _lastProcessSampleUtc).TotalSeconds < 2.0)
            return;
        _lastProcessSampleUtc = now;

        int cpuCount = Math.Max(1, Environment.ProcessorCount);
        var aggregated = new Dictionary<string, (double Cpu, double RamMb)>(StringComparer.OrdinalIgnoreCase);
        var seenPids = new HashSet<int>();

        try
        {
            foreach (var p in Process.GetProcesses())
            {
                try
                {
                    if (p.Id <= 4) continue;
                    seenPids.Add(p.Id);

                    double cpuPct = 0;
                    var totalCpu = p.TotalProcessorTime;
                    if (_prevProcTimes.TryGetValue(p.Id, out var prev))
                    {
                        var elapsedMs = (now - prev.Ts).TotalMilliseconds;
                        if (elapsedMs > 100)
                        {
                            var cpuMs = (totalCpu - prev.Cpu).TotalMilliseconds;
                            cpuPct = Math.Clamp(cpuMs / (elapsedMs * cpuCount) * 100d, 0, 100);
                        }
                    }
                    _prevProcTimes[p.Id] = (totalCpu, now);

                    double ramMb = p.WorkingSet64 / 1024d / 1024d;
                    string name = p.ProcessName;

                    if (aggregated.TryGetValue(name, out var existing))
                        aggregated[name] = (existing.Cpu + cpuPct, existing.RamMb + ramMb);
                    else
                        aggregated[name] = (cpuPct, ramMb);
                }
                catch { }
                finally
                {
                    p.Dispose();
                }
            }

            // Cleanup exited PIDs
            foreach (var pid in _prevProcTimes.Keys.Where(k => !seenPids.Contains(k)).ToList())
                _prevProcTimes.Remove(pid);

            _cachedTopCpu = aggregated
                .Select(kv => new ProcessUsageItem
                {
                    Name = kv.Key,
                    CpuPercent = Math.Round(kv.Value.Cpu, 1),
                    RamMb = Math.Round(kv.Value.RamMb, 0)
                })
                .OrderByDescending(x => x.CpuPercent)
                .Take(5)
                .ToList();

            _cachedTopRam = aggregated
                .Select(kv => new ProcessUsageItem
                {
                    Name = kv.Key,
                    CpuPercent = Math.Round(kv.Value.Cpu, 1),
                    RamMb = Math.Round(kv.Value.RamMb, 0)
                })
                .OrderByDescending(x => x.RamMb)
                .Take(5)
                .ToList();
        }
        catch { }
    }

    private static int ExtractTrailingNumber(string text)
    {
        var m = Regex.Match(text, @"#(\d+)");
        return m.Success && int.TryParse(m.Groups[1].Value, out var n) ? n : -1;
    }

    public void Dispose()
    {
        lock (_lock)
        {
            _computer.Close();
        }
    }
}
