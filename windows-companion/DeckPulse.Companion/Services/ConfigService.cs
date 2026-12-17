using System.IO;
using System.Security.Cryptography;
using System.Text.Json;
using DeckPulse.Companion.Models;

namespace DeckPulse.Companion.Services;

public class ConfigService
{
    private static readonly string ConfigDir = Path.Combine(
        Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),
        "DeckPulse");

    private static readonly string ConfigPath = Path.Combine(ConfigDir, "settings.json");
    private static readonly string WallpapersDir = Path.Combine(ConfigDir, "wallpapers");

    private static readonly JsonSerializerOptions JsonOptions = new()
    {
        WriteIndented = true,
        PropertyNameCaseInsensitive = true
    };

    public CompanionSettings Settings { get; private set; } = new();

    public void Load()
    {
        Directory.CreateDirectory(ConfigDir);
        if (File.Exists(ConfigPath))
        {
            try
            {
                var json = File.ReadAllText(ConfigPath);
                var loaded = JsonSerializer.Deserialize<CompanionSettings>(json, JsonOptions);
                if (loaded != null)
                {
                    Settings = loaded;
                    if (string.IsNullOrWhiteSpace(Settings.PairingToken))
                        Settings.PairingToken = Guid.NewGuid().ToString("N");
                    if (Settings.Deck.Pages.Count == 0)
                        Settings.Deck = CreateDefaultDeck();
                    Settings.Wallpaper ??= new WallpaperSettings();
                    return;
                }
            }
            catch
            {
                // Fallback to default settings if file is corrupted.
            }
        }

        Settings = new CompanionSettings
        {
            Port = 51820,
            PairingToken = Guid.NewGuid().ToString("N"),
            Deck = CreateDefaultDeck()
        };
        Save();
    }

    public void Save()
    {
        Directory.CreateDirectory(ConfigDir);
        var json = JsonSerializer.Serialize(Settings, JsonOptions);
        File.WriteAllText(ConfigPath, json);
    }

    public string RegenerateToken()
    {
        Settings.PairingToken = Guid.NewGuid().ToString("N");
        Save();
        return Settings.PairingToken;
    }

    public string? GetWallpaperFilePath(string slot)
    {
        var normalized = slot.Trim().ToLowerInvariant();
        if (normalized is not ("main" or "standby"))
            return null;

        var wp = Settings.Wallpaper;
        string? fileName = (normalized == "standby" && wp.UseSameForStandBy) || normalized == "main"
            ? wp.MainFileName
            : wp.StandbyFileName;

        if (string.IsNullOrWhiteSpace(fileName))
            return null;

        var path = Path.Combine(WallpapersDir, fileName);
        return File.Exists(path) ? path : null;
    }

    public string SetWallpaperFromFile(string slot, string sourcePath)
    {
        var normalized = slot.Trim().ToLowerInvariant();
        if (normalized is not ("main" or "standby"))
            throw new ArgumentException("Invalid wallpaper slot", nameof(slot));

        Directory.CreateDirectory(WallpapersDir);
        var ext = Path.GetExtension(sourcePath);
        if (string.IsNullOrWhiteSpace(ext))
            ext = ".img";

        var destFileName = $"{normalized}_{Guid.NewGuid().ToString("N")[..8]}{ext.ToLowerInvariant()}";
        var destPath = Path.Combine(WallpapersDir, destFileName);
        File.Copy(sourcePath, destPath, overwrite: true);

        byte[] hashBytes;
        using (var fs = File.OpenRead(destPath))
        {
            hashBytes = SHA256.HashData(fs);
        }
        var hash = Convert.ToHexString(hashBytes).ToLowerInvariant();

        var wp = Settings.Wallpaper;
        string? previousFile = normalized == "main" ? wp.MainFileName : wp.StandbyFileName;
        var palette = WallpaperPaletteExtractor.ExtractFromFile(destPath);

        if (normalized == "main")
        {
            wp.MainFileName = destFileName;
            wp.MainHash = hash;
            wp.AutoMainSurfaceHex = palette?.SurfaceHex;
            wp.AutoMainTileHex = palette?.TileHex;
            wp.AutoMainAccentHex = palette?.AccentHex;
        }
        else
        {
            wp.StandbyFileName = destFileName;
            wp.StandbyHash = hash;
            wp.AutoStandbySurfaceHex = palette?.SurfaceHex;
            wp.AutoStandbyTileHex = palette?.TileHex;
            wp.AutoStandbyAccentHex = palette?.AccentHex;
        }

        DeleteWallpaperFileBestEffort(previousFile);
        return hash;
    }

    public void ClearWallpaper(string slot)
    {
        var normalized = slot.Trim().ToLowerInvariant();
        var wp = Settings.Wallpaper;
        if (normalized == "main")
        {
            DeleteWallpaperFileBestEffort(wp.MainFileName);
            wp.MainFileName = null;
            wp.MainHash = null;
            wp.AutoMainSurfaceHex = null;
            wp.AutoMainTileHex = null;
            wp.AutoMainAccentHex = null;
        }
        else if (normalized == "standby")
        {
            DeleteWallpaperFileBestEffort(wp.StandbyFileName);
            wp.StandbyFileName = null;
            wp.StandbyHash = null;
            wp.AutoStandbySurfaceHex = null;
            wp.AutoStandbyTileHex = null;
            wp.AutoStandbyAccentHex = null;
        }
    }

    public WallpaperConfigMessage BuildWallpaperConfigMessage()
    {
        var wp = Settings.Wallpaper;
        var mainPath = !string.IsNullOrWhiteSpace(wp.MainFileName)
            ? Path.Combine(WallpapersDir, wp.MainFileName)
            : null;
        string? mainHash = (mainPath != null && File.Exists(mainPath)) ? wp.MainHash : null;

        var standbyPath = !string.IsNullOrWhiteSpace(wp.StandbyFileName)
            ? Path.Combine(WallpapersDir, wp.StandbyFileName)
            : null;
        string? standbyHash = (standbyPath != null && File.Exists(standbyPath)) ? wp.StandbyHash : null;

        var mode = (wp.ThemeMode ?? "auto").Trim().ToLowerInvariant();
        bool adaptiveEnabled = mode != "off";

        string? mainSurf = null, mainTile = null, mainAccent = null;
        string? standbySurf = null, standbyTile = null, standbyAccent = null;

        if (mode == "custom")
        {
            mainSurf = wp.CustomSurfaceHex;
            mainTile = wp.CustomTileHex;
            mainAccent = wp.CustomAccentHex;
            standbySurf = wp.CustomSurfaceHex;
            standbyTile = wp.CustomTileHex;
            standbyAccent = wp.CustomAccentHex;
        }
        else if (mode == "auto")
        {
            if (mainHash != null)
            {
                if (string.IsNullOrWhiteSpace(wp.AutoMainSurfaceHex) ||
                    string.IsNullOrWhiteSpace(wp.AutoMainTileHex) ||
                    string.IsNullOrWhiteSpace(wp.AutoMainAccentHex))
                {
                    var p = WallpaperPaletteExtractor.ExtractFromFile(mainPath);
                    if (p != null)
                    {
                        wp.AutoMainSurfaceHex = p.Value.SurfaceHex;
                        wp.AutoMainTileHex = p.Value.TileHex;
                        wp.AutoMainAccentHex = p.Value.AccentHex;
                    }
                }
                mainSurf = wp.AutoMainSurfaceHex;
                mainTile = wp.AutoMainTileHex;
                mainAccent = wp.AutoMainAccentHex;
            }

            if (wp.UseSameForStandBy)
            {
                standbySurf = mainSurf;
                standbyTile = mainTile;
                standbyAccent = mainAccent;
            }
            else if (standbyHash != null)
            {
                if (string.IsNullOrWhiteSpace(wp.AutoStandbySurfaceHex) ||
                    string.IsNullOrWhiteSpace(wp.AutoStandbyTileHex) ||
                    string.IsNullOrWhiteSpace(wp.AutoStandbyAccentHex))
                {
                    var p = WallpaperPaletteExtractor.ExtractFromFile(standbyPath);
                    if (p != null)
                    {
                        wp.AutoStandbySurfaceHex = p.Value.SurfaceHex;
                        wp.AutoStandbyTileHex = p.Value.TileHex;
                        wp.AutoStandbyAccentHex = p.Value.AccentHex;
                    }
                }
                standbySurf = wp.AutoStandbySurfaceHex;
                standbyTile = wp.AutoStandbyTileHex;
                standbyAccent = wp.AutoStandbyAccentHex;
            }
        }

        return new WallpaperConfigMessage
        {
            MainHash = mainHash,
            StandbyHash = wp.UseSameForStandBy ? mainHash : standbyHash,
            UseSameForStandBy = wp.UseSameForStandBy,
            MainScaleMode = wp.MainScaleMode,
            StandbyScaleMode = wp.UseSameForStandBy ? wp.MainScaleMode : wp.StandbyScaleMode,
            DimOpacity = Math.Clamp(wp.DimOpacity, 0.0, 0.85),
            CardOpacity = Math.Clamp(wp.CardOpacity, 0.10, 0.95),
            BlurRadius = Math.Clamp(wp.BlurRadius, 0.0, 20.0),
            AdaptiveThemeEnabled = adaptiveEnabled,
            MainSurfaceHex = mainSurf,
            MainTileHex = mainTile,
            MainAccentHex = mainAccent,
            StandbySurfaceHex = standbySurf,
            StandbyTileHex = standbyTile,
            StandbyAccentHex = standbyAccent,
            AutoStandByEnabled = wp.AutoStandByEnabled,
            AutoStandBySeconds = Math.Clamp(wp.AutoStandBySeconds, 15, 3600),
            AutoDimEnabled = wp.AutoDimEnabled,
            AutoDimMinutes = Math.Clamp(wp.AutoDimMinutes, 1, 60)
        };
    }

    public static string GetMimeType(string filePath)
    {
        return Path.GetExtension(filePath).ToLowerInvariant() switch
        {
            ".png" => "image/png",
            ".jpg" or ".jpeg" => "image/jpeg",
            ".webp" => "image/webp",
            ".heic" or ".heif" => "image/heic",
            ".bmp" => "image/bmp",
            _ => "application/octet-stream"
        };
    }

    private static void DeleteWallpaperFileBestEffort(string? fileName)
    {
        if (string.IsNullOrWhiteSpace(fileName)) return;
        try
        {
            var path = Path.Combine(WallpapersDir, fileName);
            if (File.Exists(path))
                File.Delete(path);
        }
        catch { }
    }

    private static DeckConfigMessage CreateDefaultDeck() => new()
    {
        Columns = 5,
        Rows = 3,
        Pages = new List<DeckPage>
        {
            new()
            {
                Id = "main",
                Name = "Chính",
                Buttons = new List<DeckButton>
                {
                    new() { Id = "b1", Index = 0, Label = "Screenshot", Icon = "camera.viewfinder", ColorHex = "#2563EB", ActionType = "hotkey", ActionPayload = "Win+Shift+S" },
                    new() { Id = "b2", Index = 1, Label = "Mute Mic", Icon = "mic.slash.fill", ColorHex = "#DC2626", ActionType = "system", ActionPayload = "mute_mic" },
                    new() { Id = "b3", Index = 2, Label = "Discord Mute", Icon = "headphones", ColorHex = "#5865F2", ActionType = "hotkey", ActionPayload = "Ctrl+Shift+M" },
                    new() { Id = "b4", Index = 3, Label = "Task Mgr", Icon = "cpu", ColorHex = "#0D9488", ActionType = "hotkey", ActionPayload = "Ctrl+Shift+Esc" },
                    new() { Id = "b5", Index = 4, Label = "Explorer", Icon = "folder.fill", ColorHex = "#D97706", ActionType = "hotkey", ActionPayload = "Win+E" },
                    new() { Id = "b6", Index = 5, Label = "Browser", Icon = "safari.fill", ColorHex = "#0284C7", ActionType = "url", ActionPayload = "https://www.google.com" },
                    new() { Id = "b7", Index = 6, Label = "Terminal", Icon = "terminal.fill", ColorHex = "#334155", ActionType = "launch", ActionPayload = "wt.exe" },
                    new() { Id = "b8", Index = 7, Label = "Copy", Icon = "doc.on.doc", ColorHex = "#4F46E5", ActionType = "hotkey", ActionPayload = "Ctrl+C" },
                    new() { Id = "b9", Index = 8, Label = "Paste", Icon = "doc.on.clipboard", ColorHex = "#7C3AED", ActionType = "hotkey", ActionPayload = "Ctrl+V" },
                    new() { Id = "b10", Index = 9, Label = "Lock PC", Icon = "lock.fill", ColorHex = "#B91C1C", ActionType = "system", ActionPayload = "lock" }
                }
            },
            new()
            {
                Id = "media",
                Name = "Media & App",
                Buttons = new List<DeckButton>
                {
                    new() { Id = "m1", Index = 0, Label = "Spotify", Icon = "music.note", ColorHex = "#16A34A", ActionType = "launch", ActionPayload = "spotify:" },
                    new() { Id = "m2", Index = 1, Label = "YouTube", Icon = "play.rectangle.fill", ColorHex = "#DC2626", ActionType = "url", ActionPayload = "https://www.youtube.com" },
                    new() { Id = "m3", Index = 2, Label = "Vol -10%", Icon = "speaker.wave.1.fill", ColorHex = "#475569", ActionType = "system", ActionPayload = "vol_down" },
                    new() { Id = "m4", Index = 3, Label = "Vol +10%", Icon = "speaker.wave.3.fill", ColorHex = "#475569", ActionType = "system", ActionPayload = "vol_up" },
                    new() { Id = "m5", Index = 4, Label = "G-Helper", Icon = "gauge.with.dots.needle.67percent", ColorHex = "#0891B2", ActionType = "system", ActionPayload = "focus_ghelper" }
                }
            }
        }
    };
}
