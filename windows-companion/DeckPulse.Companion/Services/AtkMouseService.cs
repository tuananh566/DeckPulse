using System.IO;
using System.Text.Json.Nodes;
using DeckPulse.Companion.Models;
using HidSharp;

namespace DeckPulse.Companion.Services;

public class AtkMouseService
{
    // Common ATK / VGN / Compx Vendor IDs used by ATK mice & dongles
    private static readonly int[] KnownVendorIds = { 0x373B, 0x3554, 0x3710 };

    private static readonly string[] AtkHubDataDirs =
    {
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "ATK-HUB"),
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "ATK-V-HUB"),
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "ATK HUB"),
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "ATK HUB"),
        Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData), "VGN HUB")
    };

    private readonly object _hidLock = new();
    private DateTime _lastHidSampleUtc = DateTime.MinValue;
    private MouseState _lastState = new();
    private int _hardwareStageCount = 1;
    private int _currentStageIndex = 0;

    public MouseState GetState()
    {
        lock (_hidLock)
        {
            if ((DateTime.UtcNow - _lastHidSampleUtc).TotalSeconds < 2.0 && _lastState.Connected)
                return _lastState;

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

            bool hidSucceeded = TryReadViaCompxHid(state);
            if (!hidSucceeded)
            {
                TryDetectHidPresenceOnly(state);
                TryReadAtkHubFiles(state);
            }

            _lastState = state;
            _lastHidSampleUtc = DateTime.UtcNow;
            return state;
        }
    }

    public bool SetDpiStage(int? dpiStage, int? dpiValue)
    {
        lock (_hidLock)
        {
            bool writtenToHardware = false;
            var dev = FindCompxVendorDevice();

            if (dev != null && dev.TryOpen(out var stream))
            {
                using (stream)
                {
                    stream.ReadTimeout = 600;
                    stream.WriteTimeout = 600;

                    try
                    {
                        if (_hardwareStageCount >= 2 &&
                            dpiStage.HasValue &&
                            dpiStage.Value >= 0 &&
                            dpiStage.Value < _hardwareStageCount)
                        {
                            byte idx = (byte)dpiStage.Value;
                            var req = BuildPacket(0x08, 0x07, 0x00, 0x00, 0x04, 0x02, idx, (byte)((0x55 - idx) & 0xFF));
                            stream.Write(req);
                            var ack = new byte[17];
                            try { stream.Read(ack, 0, 17); } catch { }
                            _currentStageIndex = idx;
                            writtenToHardware = true;
                        }
                        else if (dpiValue.HasValue && dpiValue.Value >= 50)
                        {
                            int raw = Math.Clamp((dpiValue.Value / 50) - 1, 0, 599);
                            byte xLo = (byte)(raw & 0xFF);
                            byte hiNibble = (byte)((raw >> 8) & 0x03);
                            byte hiBits = (byte)((hiNibble << 2) | (hiNibble << 6));
                            byte valCsum = (byte)((0x55 - (xLo + xLo + hiBits)) & 0xFF);
                            byte addr = (byte)(0x0C + Math.Clamp(_currentStageIndex, 0, 7) * 4);

                            var req = BuildPacket(0x08, 0x07, 0x00, 0x00, addr, 0x04, xLo, xLo, hiBits, valCsum);
                            stream.Write(req);
                            var ack = new byte[17];
                            try { stream.Read(ack, 0, 17); } catch { }
                            writtenToHardware = true;
                        }
                    }
                    catch { }
                }
            }

            if (dpiStage.HasValue && dpiStage.Value >= 0 && dpiStage.Value < _lastState.DpiStages.Count)
            {
                _lastState.DpiStage = dpiStage.Value;
                _lastState.Dpi = dpiValue ?? _lastState.DpiStages[dpiStage.Value];
            }
            else if (dpiValue.HasValue && dpiValue.Value > 0)
            {
                _lastState.Dpi = dpiValue.Value;
            }

            _lastHidSampleUtc = DateTime.MinValue;
            return writtenToHardware;
        }
    }

    private bool TryReadViaCompxHid(MouseState state)
    {
        var dev = FindCompxVendorDevice();
        if (dev == null) return false;

        try
        {
            var prodName = dev.GetProductName()?.Trim();
            if (!string.IsNullOrWhiteSpace(prodName))
            {
                state.Name = prodName;
                bool isWireless = prodName.Contains("dongle", StringComparison.OrdinalIgnoreCase) ||
                                  prodName.Contains("receiver", StringComparison.OrdinalIgnoreCase) ||
                                  prodName.Contains("2.4", StringComparison.OrdinalIgnoreCase);
                state.ConnectionMode = isWireless ? "2.4GHz" : "Wired";
            }
        }
        catch { }

        if (!dev.TryOpen(out var stream))
            return false;

        using (stream)
        {
            stream.ReadTimeout = 500;
            stream.WriteTimeout = 500;

            try
            {
                // 1. Query Battery & Charging (0x08 0x04 ... 0x49)
                var batRsp = Query17(stream, BuildPacket(0x08, 0x04));
                if (batRsp == null || batRsp[0] != 0x08 || batRsp[1] != 0x04)
                    return false;

                state.Connected = true;
                state.Source = "atk_hid";

                int bat = batRsp[6];
                bool charging = batRsp[7] != 0;
                int mv = (batRsp[8] << 8) | batRsp[9];

                if (bat == 0 && mv == 0)
                {
                    state.IsSleeping = true;
                }
                else
                {
                    state.IsSleeping = false;
                    state.BatteryPercent = Math.Clamp(bat, 0, 100);
                    state.IsCharging = charging;
                }

                // 2. Query EEPROM header 0x00..0x09 (polling rate, stage count, current stage)
                var cfgRsp = Query17(stream, BuildPacket(0x08, 0x08, 0x00, 0x00, 0x00, 0x0A));
                if (cfgRsp != null && cfgRsp[0] == 0x08 && cfgRsp[1] == 0x08)
                {
                    state.PollingRateHz = DecodePollingRate(cfgRsp[6]);
                    int stageCount = Math.Clamp((int)cfgRsp[8], 1, 8);
                    int curStage = Math.Clamp((int)cfgRsp[10], 0, stageCount - 1);
                    _hardwareStageCount = stageCount;
                    _currentStageIndex = curStage;

                    // 3. Read DPI stage slots starting at 0x0C (4 bytes per stage)
                    var dpiStages = new List<int>();
                    var dpiBlock1 = Query17(stream, BuildPacket(0x08, 0x08, 0x00, 0x00, 0x0C, 0x08));
                    if (dpiBlock1 != null && dpiBlock1[0] == 0x08 && dpiBlock1[1] == 0x08)
                    {
                        dpiStages.Add(DecodeDpi(dpiBlock1[6], dpiBlock1[8]));
                        dpiStages.Add(DecodeDpi(dpiBlock1[10], dpiBlock1[12]));
                    }
                    var dpiBlock2 = Query17(stream, BuildPacket(0x08, 0x08, 0x00, 0x00, 0x14, 0x08));
                    if (dpiBlock2 != null && dpiBlock2[0] == 0x08 && dpiBlock2[1] == 0x08)
                    {
                        dpiStages.Add(DecodeDpi(dpiBlock2[6], dpiBlock2[8]));
                        dpiStages.Add(DecodeDpi(dpiBlock2[10], dpiBlock2[12]));
                    }
                    if (stageCount > 4)
                    {
                        var dpiBlock3 = Query17(stream, BuildPacket(0x08, 0x08, 0x00, 0x00, 0x1C, 0x08));
                        if (dpiBlock3 != null && dpiBlock3[0] == 0x08 && dpiBlock3[1] == 0x08)
                        {
                            dpiStages.Add(DecodeDpi(dpiBlock3[6], dpiBlock3[8]));
                            dpiStages.Add(DecodeDpi(dpiBlock3[10], dpiBlock3[12]));
                        }
                    }

                    if (curStage < dpiStages.Count && dpiStages[curStage] > 0)
                        state.Dpi = dpiStages[curStage];

                    if (stageCount >= 2 && dpiStages.Count >= stageCount)
                    {
                        state.DpiStages = dpiStages.Take(stageCount).ToList();
                        state.DpiStage = curStage;
                    }
                    else
                    {
                        // Mouse configured with 1 active stage: offer quick presets while keeping current DPI selectable
                        var presets = new List<int> { 800, 1600, 3200, 6400 };
                        if (state.Dpi > 0 && !presets.Contains(state.Dpi))
                        {
                            presets.Add(state.Dpi);
                            presets.Sort();
                        }
                        state.DpiStages = presets;
                        state.DpiStage = Math.Max(0, presets.IndexOf(state.Dpi));
                    }
                }

                return true;
            }
            catch
            {
                return false;
            }
        }
    }

    private static HidDevice? FindCompxVendorDevice()
    {
        try
        {
            return DeviceList.Local.GetHidDevices()
                .FirstOrDefault(d =>
                    KnownVendorIds.Contains(d.VendorID) &&
                    d.GetMaxInputReportLength() == 17 &&
                    d.GetMaxOutputReportLength() == 17);
        }
        catch
        {
            return null;
        }
    }

    private static void TryDetectHidPresenceOnly(MouseState state)
    {
        try
        {
            var devices = DeviceList.Local.GetHidDevices()
                .Where(d => KnownVendorIds.Contains(d.VendorID))
                .ToList();

            if (devices.Count > 0)
            {
                state.Connected = true;
                try
                {
                    var name = devices[0].GetProductName();
                    if (!string.IsNullOrWhiteSpace(name))
                        state.Name = name.Trim();
                }
                catch { }
                state.Source = "hid_detected";
            }
        }
        catch { }
    }

    private static byte[] BuildPacket(params byte[] prefix)
    {
        var pkt = new byte[17];
        Array.Copy(prefix, pkt, Math.Min(prefix.Length, 16));
        int sum = 0;
        for (int i = 0; i < 16; i++)
            sum += pkt[i];
        pkt[16] = (byte)((0x55 - (sum & 0xFF)) & 0xFF);
        return pkt;
    }

    private static byte[]? Query17(HidStream stream, byte[] request)
    {
        stream.Write(request, 0, 17);
        var buf = new byte[17];
        int read = stream.Read(buf, 0, 17);
        return read == 17 ? buf : null;
    }

    private static int DecodePollingRate(byte code) => code switch
    {
        0x01 => 1000,
        0x02 => 500,
        0x04 => 250,
        0x08 => 125,
        0x10 => 2000,
        0x20 => 4000,
        0x40 => 8000,
        _ => 1000
    };

    private static int DecodeDpi(byte xLo, byte hiBits)
    {
        int raw = xLo | ((hiBits & 0x0C) << 6);
        return (raw + 1) * 50;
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
