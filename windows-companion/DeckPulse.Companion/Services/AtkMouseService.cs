using System.IO;
using System.Text.Json.Nodes;
using DeckPulse.Companion.Models;
using HidSharp;

namespace DeckPulse.Companion.Services;

public class AtkMouseService
{
    // Common ATK / VGN / Compx / Nordic USB Vendor IDs used by ATK mice & dongles
    private static readonly int[] KnownVendorIds = { 0x373B, 0x3554, 0x3710, 0x1915 };

    private static readonly string[] AtkHubDataDirs =
    {
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "ATK HUB"),
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "ATK HUB"),
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "VGN HUB"),
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "atk-hub")
    };

    private MouseState _lastState = new();

    public MouseState GetState()
    {
        var state = new MouseState
        {
            DpiStages = _lastState.DpiStages,
            DpiStage = _lastState.DpiStage,
            Dpi = _lastState.Dpi,
            PollingRateHz = _lastState.PollingRateHz,
            BatteryPercent = _lastState.BatteryPercent,
            IsCharging = _lastState.IsCharging,
            ConnectionMode = _lastState.ConnectionMode,
            Name = _lastState.Name
        };

        // 1. Check HID presence in non-exclusive mode (never locks ATK Hub)
        try
        {
            var devices = DeviceList.Local.GetHidDevices()
                .Where(d => KnownVendorIds.Contains(d.VendorID))
                .ToList();

            if (devices.Count > 0)
            {
                state.Connected = true;
                var primary = devices.FirstOrDefault(d => !string.IsNullOrWhiteSpace(d.GetFriendlyName())) ?? devices[0];
                try
                {
                    var name = primary.GetProductName();
                    if (!string.IsNullOrWhiteSpace(name))
                        state.Name = name.Trim();
                }
                catch { }
                state.Source = "hid_detected";
            }
        }
        catch { }

        // 2. Enrich with ATK Hub local config/cache JSON files
        TryReadAtkHubFiles(state);

        _lastState = state;
        return state;
    }

    public bool SetDpiStage(int? dpiStage, int? dpiValue)
    {
        if (dpiStage.HasValue && dpiStage.Value >= 0 && dpiStage.Value < _lastState.DpiStages.Count)
        {
            _lastState.DpiStage = dpiStage.Value;
            _lastState.Dpi = _lastState.DpiStages[dpiStage.Value];
            return true;
        }
        if (dpiValue.HasValue && dpiValue.Value > 0)
        {
            _lastState.Dpi = dpiValue.Value;
            return true;
        }
        return false;
    }

    private static void TryReadAtkHubFiles(MouseState state)
    {
        foreach (var dir in AtkHubDataDirs)
        {
            if (!Directory.Exists(dir)) continue;

            try
            {
                var jsonFiles = Directory.EnumerateFiles(dir, "*.json", SearchOption.AllDirectories)
                    .OrderByDescending(File.GetLastWriteTimeUtc)
                    .Take(10);

                foreach (var file in jsonFiles)
                {
                    try
                    {
                        var text = File.ReadAllText(file);
                        var node = JsonNode.Parse(text);
                        if (node == null) continue;

                        if (ExtractMetricsFromNode(node, state))
                        {
                            state.Connected = true;
                            state.Source = "atk_hub_cache";
                            return;
                        }
                    }
                    catch { }
                }
            }
            catch { }
        }
    }

    private static bool ExtractMetricsFromNode(JsonNode node, MouseState state)
    {
        bool foundAny = false;

        if (node is JsonObject obj)
        {
            foreach (var kv in obj)
            {
                var key = kv.Key.ToLowerInvariant();
                if (kv.Value == null) continue;

                if (key is "battery" or "batterylevel" or "batterypercent" or "power" && kv.Value is JsonValue bv && bv.TryGetValue<int>(out var bat))
                {
                    state.BatteryPercent = Math.Clamp(bat, 0, 100);
                    foundAny = true;
                }
                else if (key is "ischarging" or "charging" && kv.Value is JsonValue cv && cv.TryGetValue<bool>(out var chg))
                {
                    state.IsCharging = chg;
                    foundAny = true;
                }
                else if (key is "dpi" or "currentdpi" && kv.Value is JsonValue dv && dv.TryGetValue<int>(out var dpi))
                {
                    state.Dpi = dpi;
                    foundAny = true;
                }
                else if (key is "pollingrate" or "reportrate" or "hz" && kv.Value is JsonValue pv && pv.TryGetValue<int>(out var hz))
                {
                    state.PollingRateHz = hz;
                    foundAny = true;
                }
                else if (key is "dpilist" or "dpistages" && kv.Value is JsonArray arr)
                {
                    var list = new List<int>();
                    foreach (var item in arr)
                    {
                        if (item is JsonValue iv && iv.TryGetValue<int>(out var val))
                            list.Add(val);
                    }
                    if (list.Count > 0)
                    {
                        state.DpiStages = list;
                        foundAny = true;
                    }
                }
                else if (kv.Value is JsonObject or JsonArray)
                {
                    if (ExtractMetricsFromNode(kv.Value, state))
                        foundAny = true;
                }
            }
        }
        else if (node is JsonArray arr)
        {
            foreach (var item in arr)
            {
                if (item != null && ExtractMetricsFromNode(item, state))
                    foundAny = true;
            }
        }

        return foundAny;
    }
}
