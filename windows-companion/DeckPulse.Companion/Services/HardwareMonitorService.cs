using System.IO;
using Forms = System.Windows.Forms;
using DeckPulse.Companion.Models;
using LibreHardwareMonitor.Hardware;

namespace DeckPulse.Companion.Services;

public sealed class HardwareMonitorService : IDisposable
{
    private readonly Computer _computer;
    private readonly object _lock = new();

    public HardwareMonitorService()
    {
        _computer = new Computer
        {
            IsCpuEnabled = true,
            IsGpuEnabled = true,
            IsMemoryEnabled = true,
            IsBatteryEnabled = true
        };
        try
        {
            _computer.Open();
        }
        catch
        {
            // Non-admin or restricted environments may limit some ring0 sensors;
            // we still gracefully fall back to OS metrics.
        }
    }

    public PcTelemetry Sample()
    {
        var result = new PcTelemetry();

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
                    }
                }
            }
            catch
            {
                // Ignore transient sensor read errors.
            }
        }

        // Fallback battery via Windows PowerStatus if LibreHardwareMonitor didn't report it
        if (result.BatteryPercent == 0)
        {
            var ps = Forms.SystemInformation.PowerStatus;
            if (ps.BatteryChargeStatus != Forms.BatteryChargeStatus.NoSystemBattery)
            {
                result.BatteryPercent = (int)Math.Round(ps.BatteryLifePercent * 100);
                result.IsCharging = ps.PowerLineStatus == Forms.PowerLineStatus.Online;
            }
        }

        // System Drive free/total
        try
        {
            var sysRoot = Path.GetPathRoot(Environment.SystemDirectory) ?? "C:\\";
            var drive = new DriveInfo(sysRoot);
            if (drive.IsReady)
            {
                result.DiskFreeGb = Math.Round(drive.AvailableFreeSpace / 1024d / 1024d / 1024d, 1);
                result.DiskTotalGb = Math.Round(drive.TotalSize / 1024d / 1024d / 1024d, 1);
            }
        }
        catch { }

        return result;
    }

    private static void ReadCpu(IHardware hw, PcTelemetry t)
    {
        foreach (var s in hw.Sensors)
        {
            if (s.SensorType == SensorType.Load && s.Name.Contains("Total", StringComparison.OrdinalIgnoreCase) && s.Value.HasValue)
                t.CpuLoad = Math.Round(s.Value.Value, 1);
            else if (s.SensorType == SensorType.Temperature && s.Value.HasValue)
            {
                if (s.Name.Contains("Package", StringComparison.OrdinalIgnoreCase) ||
                    s.Name.Contains("Tctl", StringComparison.OrdinalIgnoreCase) ||
                    t.CpuTemp == 0)
                {
                    t.CpuTemp = Math.Round(s.Value.Value, 1);
                }
            }
        }
    }

    private static void ReadGpu(IHardware hw, PcTelemetry t)
    {
        // Prefer discrete GPU over integrated if both exist
        double load = 0, temp = 0;
        foreach (var s in hw.Sensors)
        {
            if (s.SensorType == SensorType.Load && s.Name.Contains("Core", StringComparison.OrdinalIgnoreCase) && s.Value.HasValue)
                load = Math.Round(s.Value.Value, 1);
            else if (s.SensorType == SensorType.Temperature && s.Name.Contains("Core", StringComparison.OrdinalIgnoreCase) && s.Value.HasValue)
                temp = Math.Round(s.Value.Value, 1);
        }

        if (hw.HardwareType != HardwareType.GpuIntel || (t.GpuLoad == 0 && t.GpuTemp == 0))
        {
            if (load > 0 || t.GpuLoad == 0) t.GpuLoad = load;
            if (temp > 0 || t.GpuTemp == 0) t.GpuTemp = temp;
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
            t.RamTotalGb = Math.Round(used + avail, 1);
        }
    }

    private static void ReadBattery(IHardware hw, PcTelemetry t)
    {
        foreach (var s in hw.Sensors)
        {
            if (s.SensorType == SensorType.Level && s.Value.HasValue)
                t.BatteryPercent = (int)Math.Round(s.Value.Value);
            else if (s.SensorType == SensorType.Power && s.Value.HasValue)
            {
                if (s.Name.Contains("Charge", StringComparison.OrdinalIgnoreCase) && s.Value.Value > 0.1)
                {
                    t.IsCharging = true;
                    t.PowerWatts = Math.Round(s.Value.Value, 1);
                }
                else if (s.Name.Contains("Discharge", StringComparison.OrdinalIgnoreCase) && s.Value.Value > 0.1)
                {
                    t.IsCharging = false;
                    t.PowerWatts = Math.Round(s.Value.Value, 1);
                }
            }
        }
    }

    public void Dispose()
    {
        lock (_lock)
        {
            _computer.Close();
        }
    }
}
