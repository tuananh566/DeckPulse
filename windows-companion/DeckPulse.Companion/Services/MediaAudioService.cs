using System.Diagnostics;
using System.IO;
using System.Runtime.InteropServices.WindowsRuntime;
using DeckPulse.Companion.Models;
using NAudio.CoreAudioApi;
using Windows.Media.Control;

namespace DeckPulse.Companion.Services;

public sealed class MediaAudioService : IDisposable
{
    private GlobalSystemMediaTransportControlsSessionManager? _smtcManager;
    private readonly MMDeviceEnumerator _deviceEnumerator = new();
    private string? _lastTrackKey;
    private string? _cachedAlbumArtBase64;

    public async Task InitializeAsync()
    {
        try
        {
            _smtcManager = await GlobalSystemMediaTransportControlsSessionManager.RequestAsync();
        }
        catch
        {
            // SMTC unavailable on older/headless systems.
        }
    }

    public async Task<MediaStateMessage> GetStateAsync()
    {
        var msg = new MediaStateMessage();

        // 1. SMTC Now Playing
        try
        {
            var session = _smtcManager?.GetCurrentSession();
            if (session != null)
            {
                var info = await session.TryGetMediaPropertiesAsync();
                var playback = session.GetPlaybackInfo();
                var timeline = session.GetTimelineProperties();

                msg.Title = info?.Title ?? "";
                msg.Artist = info?.Artist ?? "";
                msg.AppName = session.SourceAppUserModelId ?? "";
                msg.IsPlaying = playback?.PlaybackStatus == GlobalSystemMediaTransportControlsSessionPlaybackStatus.Playing;

                double duration = timeline?.EndTime.TotalSeconds ?? 0;
                double pos = timeline?.Position.TotalSeconds ?? 0;
                if (msg.IsPlaying && timeline != null && timeline.LastUpdatedTime > DateTimeOffset.MinValue)
                {
                    double elapsed = (DateTimeOffset.UtcNow - timeline.LastUpdatedTime).TotalSeconds;
                    if (elapsed > 0)
                        pos += elapsed;
                }
                if (duration > 0)
                    pos = Math.Clamp(pos, 0, duration);

                msg.PositionSec = Math.Round(pos, 1);
                msg.DurationSec = Math.Round(duration, 1);

                var trackKey = $"{msg.Title}|{msg.Artist}|{msg.AppName}";
                if (trackKey != _lastTrackKey)
                {
                    _lastTrackKey = trackKey;
                    _cachedAlbumArtBase64 = await ReadThumbnailAsync(info);
                }
                msg.AlbumArtBase64 = _cachedAlbumArtBase64;
            }
        }
        catch { }

        // 2. CoreAudio Master & Per-App Sessions
        try
        {
            using var device = _deviceEnumerator.GetDefaultAudioEndpoint(DataFlow.Render, Role.Multimedia);
            msg.MasterVolume = device.AudioEndpointVolume.MasterVolumeLevelScalar;
            msg.MasterMuted = device.AudioEndpointVolume.Mute;

            var sessionMgr = device.AudioSessionManager;
            var sessions = sessionMgr.Sessions;
            var seen = new Dictionary<string, AudioSessionItem>(StringComparer.OrdinalIgnoreCase);

            for (int i = 0; i < sessions.Count; i++)
            {
                var s = sessions[i];
                var pid = (int)s.GetProcessID;
                if (pid <= 0) continue;

                string name = s.DisplayName;
                if (string.IsNullOrWhiteSpace(name))
                {
                    try { name = Process.GetProcessById(pid).ProcessName; }
                    catch { name = $"App {pid}"; }
                }

                var id = $"{name.ToLowerInvariant()}";
                if (!seen.ContainsKey(id))
                {
                    seen[id] = new AudioSessionItem
                    {
                        Id = id,
                        Name = name,
                        Volume = s.SimpleAudioVolume.Volume,
                        Muted = s.SimpleAudioVolume.Mute
                    };
                }
            }
            msg.Sessions = seen.Values.OrderBy(x => x.Name).ToList();
        }
        catch { }

        return msg;
    }

    public async Task ControlMediaAsync(string command, double? value)
    {
        var session = _smtcManager?.GetCurrentSession();
        if (session == null) return;

        try
        {
            switch (command)
            {
                case "play_pause":
                    await session.TryTogglePlayPauseAsync();
                    break;
                case "next":
                    await session.TrySkipNextAsync();
                    break;
                case "prev":
                    await session.TrySkipPreviousAsync();
                    break;
                case "seek":
                    if (value.HasValue)
                        await session.TryChangePlaybackPositionAsync((long)(value.Value * TimeSpan.TicksPerSecond));
                    break;
            }
        }
        catch { }
    }

    public void SetAudio(string target, float? volume, bool? muted)
    {
        try
        {
            using var device = _deviceEnumerator.GetDefaultAudioEndpoint(DataFlow.Render, Role.Multimedia);
            if (target.Equals("master", StringComparison.OrdinalIgnoreCase))
            {
                if (volume.HasValue)
                    device.AudioEndpointVolume.MasterVolumeLevelScalar = Math.Clamp(volume.Value, 0f, 1f);
                if (muted.HasValue)
                    device.AudioEndpointVolume.Mute = muted.Value;
                return;
            }

            var sessions = device.AudioSessionManager.Sessions;
            for (int i = 0; i < sessions.Count; i++)
            {
                var s = sessions[i];
                var pid = (int)s.GetProcessID;
                if (pid <= 0) continue;
                string name = s.DisplayName;
                if (string.IsNullOrWhiteSpace(name))
                {
                    try { name = Process.GetProcessById(pid).ProcessName; }
                    catch { continue; }
                }

                if (name.Equals(target, StringComparison.OrdinalIgnoreCase))
                {
                    if (volume.HasValue)
                        s.SimpleAudioVolume.Volume = Math.Clamp(volume.Value, 0f, 1f);
                    if (muted.HasValue)
                        s.SimpleAudioVolume.Mute = muted.Value;
                }
            }
        }
        catch { }
    }

    private static async Task<string?> ReadThumbnailAsync(GlobalSystemMediaTransportControlsSessionMediaProperties? info)
    {
        if (info?.Thumbnail == null) return null;
        try
        {
            using var stream = await info.Thumbnail.OpenReadAsync();
            using var ms = new MemoryStream();
            await stream.AsStreamForRead().CopyToAsync(ms);
            return Convert.ToBase64String(ms.ToArray());
        }
        catch
        {
            return null;
        }
    }

    public void Dispose()
    {
        _deviceEnumerator.Dispose();
    }
}
