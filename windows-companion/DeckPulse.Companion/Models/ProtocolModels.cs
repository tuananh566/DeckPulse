using System.Text.Json.Serialization;

namespace DeckPulse.Companion.Models;

public class ProcessUsageItem
{
    [JsonPropertyName("name")] public string Name { get; set; } = "";
    [JsonPropertyName("cpuPercent")] public double CpuPercent { get; set; }
    [JsonPropertyName("ramMb")] public double RamMb { get; set; }
}

public class DiskDriveItem
{
    [JsonPropertyName("name")] public string Name { get; set; } = "";
    [JsonPropertyName("label")] public string Label { get; set; } = "";
    [JsonPropertyName("usedGb")] public double UsedGb { get; set; }
    [JsonPropertyName("freeGb")] public double FreeGb { get; set; }
    [JsonPropertyName("totalGb")] public double TotalGb { get; set; }
    [JsonPropertyName("tempC")] public double? TempC { get; set; }
}

public class SsdTempItem
{
    [JsonPropertyName("id")] public string Id { get; set; } = "";
    [JsonPropertyName("name")] public string Name { get; set; } = "";
    [JsonPropertyName("tempC")] public double TempC { get; set; }
}

public class GpuTelemetryItem
{
    [JsonPropertyName("id")] public string Id { get; set; } = "";
    [JsonPropertyName("name")] public string Name { get; set; } = "";
    [JsonPropertyName("shortName")] public string ShortName { get; set; } = "";
    [JsonPropertyName("isDiscrete")] public bool IsDiscrete { get; set; }
    [JsonPropertyName("load")] public double Load { get; set; }
    [JsonPropertyName("temp")] public double Temp { get; set; }
    [JsonPropertyName("hotSpotTemp")] public double? HotSpotTemp { get; set; }
    [JsonPropertyName("coreClockMhz")] public double CoreClockMhz { get; set; }
    [JsonPropertyName("memoryClockMhz")] public double MemoryClockMhz { get; set; }
    [JsonPropertyName("powerWatts")] public double PowerWatts { get; set; }
    [JsonPropertyName("vramUsedGb")] public double VramUsedGb { get; set; }
    [JsonPropertyName("vramTotalGb")] public double VramTotalGb { get; set; }
    [JsonPropertyName("fanRpm")] public int FanRpm { get; set; }
}

public class PcTelemetry
{
    [JsonPropertyName("cpuLoad")] public double CpuLoad { get; set; }
    [JsonPropertyName("cpuTemp")] public double CpuTemp { get; set; }
    [JsonPropertyName("cpuName")] public string CpuName { get; set; } = "";
    [JsonPropertyName("cpuClockGhz")] public double CpuClockGhz { get; set; }
    [JsonPropertyName("cpuPowerWatts")] public double CpuPowerWatts { get; set; }
    [JsonPropertyName("cpuCoreLoads")] public List<double> CpuCoreLoads { get; set; } = new();
    [JsonPropertyName("topCpuProcesses")] public List<ProcessUsageItem> TopCpuProcesses { get; set; } = new();

    [JsonPropertyName("gpuLoad")] public double GpuLoad { get; set; }
    [JsonPropertyName("gpuTemp")] public double GpuTemp { get; set; }
    [JsonPropertyName("gpuName")] public string GpuName { get; set; } = "";
    [JsonPropertyName("gpuCoreClockMhz")] public double GpuCoreClockMhz { get; set; }
    [JsonPropertyName("gpuMemoryClockMhz")] public double GpuMemoryClockMhz { get; set; }
    [JsonPropertyName("gpuPowerWatts")] public double GpuPowerWatts { get; set; }
    [JsonPropertyName("gpuVramUsedGb")] public double GpuVramUsedGb { get; set; }
    [JsonPropertyName("gpuVramTotalGb")] public double GpuVramTotalGb { get; set; }
    [JsonPropertyName("gpuFanRpm")] public int GpuFanRpm { get; set; }
    [JsonPropertyName("gpus")] public List<GpuTelemetryItem> Gpus { get; set; } = new();

    [JsonPropertyName("ramUsedGb")] public double RamUsedGb { get; set; }
    [JsonPropertyName("ramAvailableGb")] public double RamAvailableGb { get; set; }
    [JsonPropertyName("ramTotalGb")] public double RamTotalGb { get; set; }
    [JsonPropertyName("topRamProcesses")] public List<ProcessUsageItem> TopRamProcesses { get; set; } = new();

    [JsonPropertyName("diskFreeGb")] public double DiskFreeGb { get; set; }
    [JsonPropertyName("diskTotalGb")] public double DiskTotalGb { get; set; }
    [JsonPropertyName("ssdMaxTempC")] public double? SsdMaxTempC { get; set; }
    [JsonPropertyName("drives")] public List<DiskDriveItem> Drives { get; set; } = new();
    [JsonPropertyName("ssds")] public List<SsdTempItem> Ssds { get; set; } = new();

    [JsonPropertyName("batteryPercent")] public int BatteryPercent { get; set; }
    [JsonPropertyName("isCharging")] public bool IsCharging { get; set; }
    [JsonPropertyName("isPluggedIn")] public bool IsPluggedIn { get; set; }
    [JsonPropertyName("batteryState")] public string BatteryState { get; set; } = "discharging";
    [JsonPropertyName("powerWatts")] public double PowerWatts { get; set; }
    [JsonPropertyName("batteryHealthPercent")] public int? BatteryHealthPercent { get; set; }
    [JsonPropertyName("batteryVoltageV")] public double? BatteryVoltageV { get; set; }
    [JsonPropertyName("batteryRemainingMinutes")] public int? BatteryRemainingMinutes { get; set; }
}

public class GHelperState
{
    [JsonPropertyName("running")] public bool Running { get; set; }
    [JsonPropertyName("performanceMode")] public string PerformanceMode { get; set; } = "Balanced";
    [JsonPropertyName("chargeLimit")] public int ChargeLimit { get; set; } = 80;
}

public class MouseState
{
    [JsonPropertyName("connected")] public bool Connected { get; set; }
    [JsonPropertyName("name")] public string Name { get; set; } = "ATK Mouse";
    [JsonPropertyName("batteryPercent")] public int BatteryPercent { get; set; }
    [JsonPropertyName("isCharging")] public bool IsCharging { get; set; }
    [JsonPropertyName("connectionMode")] public string ConnectionMode { get; set; } = "2.4GHz";
    [JsonPropertyName("isSleeping")] public bool IsSleeping { get; set; }
    [JsonPropertyName("dpi")] public int Dpi { get; set; } = 1600;
    [JsonPropertyName("dpiStage")] public int DpiStage { get; set; } = 2;
    [JsonPropertyName("dpiStages")] public List<int> DpiStages { get; set; } = new() { 800, 1600, 3200, 6400 };
    [JsonPropertyName("pollingRateHz")] public int PollingRateHz { get; set; } = 1000;
    [JsonPropertyName("source")] public string Source { get; set; } = "none";
}

public class TelemetryMessage
{
    [JsonPropertyName("type")] public string Type => "telemetry";
    [JsonPropertyName("pc")] public PcTelemetry Pc { get; set; } = new();
    [JsonPropertyName("ghelper")] public GHelperState GHelper { get; set; } = new();
    [JsonPropertyName("mouse")] public MouseState Mouse { get; set; } = new();
}

public class AudioSessionItem
{
    [JsonPropertyName("id")] public string Id { get; set; } = "";
    [JsonPropertyName("name")] public string Name { get; set; } = "";
    [JsonPropertyName("volume")] public float Volume { get; set; }
    [JsonPropertyName("muted")] public bool Muted { get; set; }
}

public class MediaStateMessage
{
    [JsonPropertyName("type")] public string Type => "media_state";
    [JsonPropertyName("title")] public string Title { get; set; } = "";
    [JsonPropertyName("artist")] public string Artist { get; set; } = "";
    [JsonPropertyName("appName")] public string AppName { get; set; } = "";
    [JsonPropertyName("isPlaying")] public bool IsPlaying { get; set; }
    [JsonPropertyName("positionSec")] public double PositionSec { get; set; }
    [JsonPropertyName("durationSec")] public double DurationSec { get; set; }
    [JsonPropertyName("albumArtBase64")] public string? AlbumArtBase64 { get; set; }
    [JsonPropertyName("masterVolume")] public float MasterVolume { get; set; }
    [JsonPropertyName("masterMuted")] public bool MasterMuted { get; set; }
    [JsonPropertyName("sessions")] public List<AudioSessionItem> Sessions { get; set; } = new();
}

public class DeckButton
{
    [JsonPropertyName("id")] public string Id { get; set; } = Guid.NewGuid().ToString("N")[..8];
    [JsonPropertyName("index")] public int Index { get; set; }
    [JsonPropertyName("label")] public string Label { get; set; } = "Button";
    [JsonPropertyName("icon")] public string Icon { get; set; } = "bolt.fill";
    [JsonPropertyName("iconImageBase64")] public string? IconImageBase64 { get; set; }
    [JsonPropertyName("colorHex")] public string ColorHex { get; set; } = "#2563EB";
    [JsonPropertyName("actionType")] public string ActionType { get; set; } = "hotkey"; // hotkey | launch | url | system | powershell
    [JsonPropertyName("actionPayload")] public string ActionPayload { get; set; } = "";
}

public class DeckPage
{
    [JsonPropertyName("id")] public string Id { get; set; } = Guid.NewGuid().ToString("N")[..8];
    [JsonPropertyName("name")] public string Name { get; set; } = "Main";
    [JsonPropertyName("buttons")] public List<DeckButton> Buttons { get; set; } = new();
}

public class DeckConfigMessage
{
    [JsonPropertyName("type")] public string Type => "deck_config";
    [JsonPropertyName("columns")] public int Columns { get; set; } = 5;
    [JsonPropertyName("rows")] public int Rows { get; set; } = 3;
    [JsonPropertyName("pages")] public List<DeckPage> Pages { get; set; } = new();
}

public class WallpaperConfigMessage
{
    [JsonPropertyName("type")] public string Type => "wallpaper_config";
    [JsonPropertyName("mainHash")] public string? MainHash { get; set; }
    [JsonPropertyName("standbyHash")] public string? StandbyHash { get; set; }
    [JsonPropertyName("useSameForStandBy")] public bool UseSameForStandBy { get; set; } = true;
    [JsonPropertyName("mainScaleMode")] public string MainScaleMode { get; set; } = "fill";
    [JsonPropertyName("standbyScaleMode")] public string StandbyScaleMode { get; set; } = "fill";
    [JsonPropertyName("dimOpacity")] public double DimOpacity { get; set; } = 0.25;
    [JsonPropertyName("cardOpacity")] public double CardOpacity { get; set; } = 0.55;
    [JsonPropertyName("blurRadius")] public double BlurRadius { get; set; } = 0.0;
    [JsonPropertyName("adaptiveThemeEnabled")] public bool AdaptiveThemeEnabled { get; set; } = true;
    [JsonPropertyName("mainSurfaceHex")] public string? MainSurfaceHex { get; set; }
    [JsonPropertyName("mainTileHex")] public string? MainTileHex { get; set; }
    [JsonPropertyName("mainAccentHex")] public string? MainAccentHex { get; set; }
    [JsonPropertyName("standbySurfaceHex")] public string? StandbySurfaceHex { get; set; }
    [JsonPropertyName("standbyTileHex")] public string? StandbyTileHex { get; set; }
    [JsonPropertyName("standbyAccentHex")] public string? StandbyAccentHex { get; set; }
    [JsonPropertyName("autoStandByEnabled")] public bool AutoStandByEnabled { get; set; } = true;
    [JsonPropertyName("autoStandBySeconds")] public int AutoStandBySeconds { get; set; } = 60;
    [JsonPropertyName("autoDimEnabled")] public bool AutoDimEnabled { get; set; } = true;
    [JsonPropertyName("autoDimMinutes")] public int AutoDimMinutes { get; set; } = 5;
}

public class WallpaperSettings
{
    public string? MainFileName { get; set; }
    public string? MainHash { get; set; }
    public string? StandbyFileName { get; set; }
    public string? StandbyHash { get; set; }
    public bool UseSameForStandBy { get; set; } = true;
    public string MainScaleMode { get; set; } = "fill";
    public string StandbyScaleMode { get; set; } = "fill";
    public double DimOpacity { get; set; } = 0.25;
    public double CardOpacity { get; set; } = 0.55;
    public double BlurRadius { get; set; } = 0.0;
    public string ThemeMode { get; set; } = "auto";
    public string CustomSurfaceHex { get; set; } = "#141B2D";
    public string CustomTileHex { get; set; } = "#1E293B";
    public string CustomAccentHex { get; set; } = "#38BDF8";
    public string? AutoMainSurfaceHex { get; set; }
    public string? AutoMainTileHex { get; set; }
    public string? AutoMainAccentHex { get; set; }
    public string? AutoStandbySurfaceHex { get; set; }
    public string? AutoStandbyTileHex { get; set; }
    public string? AutoStandbyAccentHex { get; set; }
    public bool AutoStandByEnabled { get; set; } = true;
    public int AutoStandBySeconds { get; set; } = 60;
    public bool AutoDimEnabled { get; set; } = true;
    public int AutoDimMinutes { get; set; } = 5;
}

public class CompanionSettings
{
    public int Port { get; set; } = 51820;
    public string PairingToken { get; set; } = Guid.NewGuid().ToString("N");
    public DeckConfigMessage Deck { get; set; } = new();
    public WallpaperSettings Wallpaper { get; set; } = new();
}
