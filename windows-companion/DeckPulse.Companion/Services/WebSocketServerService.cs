using System.Collections.Concurrent;
using System.IO;
using System.Net.WebSockets;
using System.Text;
using System.Text.Json;
using System.Text.Json.Nodes;
using DeckPulse.Companion.Models;
using Microsoft.AspNetCore.Builder;
using Microsoft.AspNetCore.Hosting;
using Microsoft.AspNetCore.Http;
using Microsoft.Extensions.Logging;

namespace DeckPulse.Companion.Services;

public sealed class WebSocketServerService : IAsyncDisposable
{
    private sealed class AuthenticatedClient
    {
        public Guid Id { get; init; }
        public WebSocket Socket { get; init; } = null!;
        public string DeviceName { get; set; } = "iPhone";
        public bool IsEcoMode { get; set; }
        public SemaphoreSlim SendLock { get; } = new(1, 1);
    }

    private readonly ConfigService _config;
    private readonly HardwareMonitorService _hardware;
    private readonly MediaAudioService _media;
    private readonly GHelperBridgeService _ghelper;
    private readonly AtkMouseService _mouse;
    private readonly ActionExecutorService _executor;

    private readonly ConcurrentDictionary<Guid, AuthenticatedClient> _clients = new();
    private WebApplication? _app;
    private CancellationTokenSource? _cts;
    private Task? _broadcastTask;

    private static readonly JsonSerializerOptions JsonOptions = new()
    {
        PropertyNamingPolicy = JsonNamingPolicy.CamelCase
    };

    public event Action<int>? ClientCountChanged;
    public int ConnectedClientCount => _clients.Count;

    public WebSocketServerService(
        ConfigService config,
        HardwareMonitorService hardware,
        MediaAudioService media,
        GHelperBridgeService ghelper,
        AtkMouseService mouse,
        ActionExecutorService executor)
    {
        _config = config;
        _hardware = hardware;
        _media = media;
        _ghelper = ghelper;
        _mouse = mouse;
        _executor = executor;
    }

    public async Task StartAsync()
    {
        _cts = new CancellationTokenSource();
        var port = _config.Settings.Port;

        var builder = WebApplication.CreateBuilder();
        builder.Logging.ClearProviders();
        builder.WebHost.UseKestrel(options =>
        {
            options.ListenAnyIP(port);
        });

        _app = builder.Build();
        _app.UseWebSockets(new WebSocketOptions
        {
            KeepAliveInterval = TimeSpan.FromSeconds(15)
        });

        _app.Map("/ws", HandleWebSocketAsync);
        _app.MapGet("/health", () => Results.Ok(new { status = "ok", pcName = Environment.MachineName }));
        _app.MapGet("/wallpaper/{slot}", HandleWallpaperDownload);

        await _app.StartAsync(_cts.Token);
        _broadcastTask = Task.Run(() => BroadcastLoopAsync(_cts.Token));
    }

    private async Task HandleWebSocketAsync(HttpContext context)
    {
        if (!context.WebSockets.IsWebSocketRequest)
        {
            context.Response.StatusCode = StatusCodes.Status400BadRequest;
            return;
        }

        using var ws = await context.WebSockets.AcceptWebSocketAsync();
        var clientId = Guid.NewGuid();
        AuthenticatedClient? client = null;

        try
        {
            // First message must be auth
            var authText = await ReceiveMessageTextAsync(ws, _cts?.Token ?? CancellationToken.None);
            if (authText == null)
            {
                await SafeCloseAsync(ws, WebSocketCloseStatus.PolicyViolation, "Auth timeout or closed");
                return;
            }

            var authNode = JsonNode.Parse(authText)?.AsObject();
            var type = authNode?["type"]?.GetValue<string>();
            var token = authNode?["token"]?.GetValue<string>();
            var deviceName = authNode?["deviceName"]?.GetValue<string>() ?? "iPhone";

            if (!string.Equals(type, "auth", StringComparison.OrdinalIgnoreCase) ||
                !string.Equals(token, _config.Settings.PairingToken, StringComparison.Ordinal))
            {
                await SendRawAsync(ws, JsonSerializer.Serialize(new
                {
                    type = "auth_result",
                    ok = false,
                    pcName = Environment.MachineName,
                    error = "Invalid pairing token"
                }), CancellationToken.None);
                await SafeCloseAsync(ws, WebSocketCloseStatus.PolicyViolation, "Unauthorized");
                return;
            }

            client = new AuthenticatedClient
            {
                Id = clientId,
                Socket = ws,
                DeviceName = deviceName
            };
            _clients[clientId] = client;
            ClientCountChanged?.Invoke(_clients.Count);

            await SendToClientAsync(client, JsonSerializer.Serialize(new
            {
                type = "auth_result",
                ok = true,
                pcName = Environment.MachineName,
                error = (string?)null
            }));

            // Push initial config + states right after authentication
            await SendToClientAsync(client, JsonSerializer.Serialize(_config.Settings.Deck, JsonOptions));
            await SendToClientAsync(client, JsonSerializer.Serialize(_config.BuildWallpaperConfigMessage(), JsonOptions));
            await SendToClientAsync(client, BuildTelemetryJson());
            await SendToClientAsync(client, await BuildMediaJsonAsync());

            // Command receive loop
            while (ws.State == WebSocketState.Open && !(_cts?.IsCancellationRequested ?? true))
            {
                var msgText = await ReceiveMessageTextAsync(ws, _cts!.Token);
                if (msgText == null) break;
                await HandleCommandAsync(client, msgText);
            }
        }
        catch
        {
            // Disconnect handled cleanly in finally
        }
        finally
        {
            if (client != null && _clients.TryRemove(clientId, out _))
            {
                client.SendLock.Dispose();
                ClientCountChanged?.Invoke(_clients.Count);
            }
        }
    }

    private async Task HandleCommandAsync(AuthenticatedClient sender, string json)
    {
        try
        {
            var node = JsonNode.Parse(json)?.AsObject();
            var type = node?["type"]?.GetValue<string>();
            if (string.IsNullOrWhiteSpace(type)) return;

            switch (type)
            {
                case "deck_press":
                {
                    var pageId = node?["pageId"]?.GetValue<string>();
                    var buttonId = node?["buttonId"]?.GetValue<string>();
                    var page = _config.Settings.Deck.Pages.FirstOrDefault(p => p.Id == pageId);
                    var btn = page?.Buttons.FirstOrDefault(b => b.Id == buttonId);
                    if (btn != null)
                        _executor.Execute(btn);
                    break;
                }
                case "media_control":
                {
                    var cmd = node?["command"]?.GetValue<string>() ?? "";
                    double? val = node?["value"]?.GetValue<double?>();
                    await _media.ControlMediaAsync(cmd, val);
                    await BroadcastAsync(await BuildMediaJsonAsync());
                    break;
                }
                case "audio_set":
                {
                    var target = node?["target"]?.GetValue<string>() ?? "master";
                    float? vol = node?["volume"]?.GetValue<float?>();
                    bool? muted = node?["muted"]?.GetValue<bool?>();
                    _media.SetAudio(target, vol, muted);
                    await BroadcastAsync(await BuildMediaJsonAsync());
                    break;
                }
                case "ghelper_set":
                {
                    var mode = node?["performanceMode"]?.GetValue<string?>();
                    int? limit = node?["chargeLimit"]?.GetValue<int?>();
                    _ghelper.ApplySettings(mode, limit);
                    await BroadcastAsync(BuildTelemetryJson());
                    break;
                }
                case "mouse_set":
                {
                    int? stage = node?["dpiStage"]?.GetValue<int?>();
                    int? dpi = node?["dpi"]?.GetValue<int?>();
                    _mouse.SetDpiStage(stage, dpi);
                    await BroadcastAsync(BuildTelemetryJson());
                    break;
                }
                case "system_action":
                {
                    var cmd = node?["command"]?.GetValue<string>() ?? "";
                    if (!string.IsNullOrWhiteSpace(cmd))
                        _executor.ExecuteSystemCommand(cmd);
                    break;
                }
                case "power_mode":
                {
                    var mode = node?["mode"]?.GetValue<string>() ?? "normal";
                    bool eco = string.Equals(mode, "eco", StringComparison.OrdinalIgnoreCase);
                    bool wasEco = sender.IsEcoMode;
                    sender.IsEcoMode = eco;
                    if (wasEco && !eco)
                    {
                        await SendToClientAsync(sender, BuildTelemetryJson());
                        await SendToClientAsync(sender, await BuildMediaJsonAsync());
                    }
                    break;
                }
            }
        }
        catch { }
    }

    private async Task BroadcastLoopAsync(CancellationToken ct)
    {
        long tick = 0;
        string lastMediaHash = "";

        while (!ct.IsCancellationRequested)
        {
            try
            {
                await Task.Delay(1000, ct);
                tick++;

                var clients = _clients.Values.ToList();
                if (clients.Count == 0) continue;

                var normalClients = clients.Where(c => !c.IsEcoMode).ToList();
                var ecoClients = clients.Where(c => c.IsEcoMode).ToList();

                if (normalClients.Count > 0)
                {
                    var telemetryJson = BuildTelemetryJson();
                    await Task.WhenAll(normalClients.Select(c => SendToClientAsync(c, telemetryJson)));
                }

                var mediaState = await _media.GetStateAsync();
                string mediaHash = $"{mediaState.Title}|{mediaState.Artist}|{mediaState.IsPlaying}|{Math.Round(mediaState.MasterVolume, 2)}|{mediaState.MasterMuted}|{mediaState.Sessions.Count}";
                bool mediaChanged = !string.Equals(mediaHash, lastMediaHash, StringComparison.Ordinal);
                lastMediaHash = mediaHash;

                string? mediaJson = null;
                if (normalClients.Count > 0)
                {
                    mediaJson = JsonSerializer.Serialize(mediaState, JsonOptions);
                    await Task.WhenAll(normalClients.Select(c => SendToClientAsync(c, mediaJson)));
                }

                if (ecoClients.Count > 0)
                {
                    bool shouldSendEcoMedia = mediaChanged ||
                                              (mediaState.IsPlaying && tick % 4 == 0) ||
                                              (tick % 10 == 0);
                    if (shouldSendEcoMedia)
                    {
                        mediaJson ??= JsonSerializer.Serialize(mediaState, JsonOptions);
                        await Task.WhenAll(ecoClients.Select(c => SendToClientAsync(c, mediaJson)));
                    }
                }
            }
            catch (OperationCanceledException)
            {
                break;
            }
            catch { }
        }
    }

    private IResult HandleWallpaperDownload(HttpContext context, string slot)
    {
        var token = context.Request.Query["token"].ToString();
        if (!string.Equals(token, _config.Settings.PairingToken, StringComparison.Ordinal))
            return Results.Unauthorized();

        var normalized = slot.Trim().ToLowerInvariant();
        if (normalized is not ("main" or "standby"))
            return Results.BadRequest();

        var filePath = _config.GetWallpaperFilePath(normalized);
        if (string.IsNullOrEmpty(filePath) || !File.Exists(filePath))
            return Results.NotFound();

        context.Response.Headers["Cache-Control"] = "no-store";
        return Results.File(filePath, ConfigService.GetMimeType(filePath));
    }

    public async Task BroadcastDeckConfigAsync()
    {
        if (_clients.IsEmpty) return;
        var json = JsonSerializer.Serialize(_config.Settings.Deck, JsonOptions);
        await BroadcastAsync(json);
    }

    public async Task BroadcastWallpaperConfigAsync()
    {
        if (_clients.IsEmpty) return;
        var json = JsonSerializer.Serialize(_config.BuildWallpaperConfigMessage(), JsonOptions);
        await BroadcastAsync(json);
    }

    public async Task DisconnectAllClientsAsync()
    {
        foreach (var kv in _clients)
        {
            try
            {
                await SafeCloseAsync(kv.Value.Socket, WebSocketCloseStatus.NormalClosure, "Token regenerated");
            }
            catch { }
        }
    }

    private string BuildTelemetryJson()
    {
        var msg = new TelemetryMessage
        {
            Pc = _hardware.Sample(),
            GHelper = _ghelper.GetState(),
            Mouse = _mouse.GetState()
        };
        return JsonSerializer.Serialize(msg, JsonOptions);
    }

    private async Task<string> BuildMediaJsonAsync()
    {
        var msg = await _media.GetStateAsync();
        return JsonSerializer.Serialize(msg, JsonOptions);
    }

    private async Task BroadcastAsync(string json)
    {
        var tasks = _clients.Values.Select(c => SendToClientAsync(c, json));
        await Task.WhenAll(tasks);
    }

    private static async Task SendToClientAsync(AuthenticatedClient client, string json)
    {
        if (client.Socket.State != WebSocketState.Open) return;

        await client.SendLock.WaitAsync();
        try
        {
            if (client.Socket.State == WebSocketState.Open)
                await SendRawAsync(client.Socket, json, CancellationToken.None);
        }
        catch { }
        finally
        {
            client.SendLock.Release();
        }
    }

    private static async Task SendRawAsync(WebSocket ws, string json, CancellationToken ct)
    {
        var bytes = Encoding.UTF8.GetBytes(json);
        await ws.SendAsync(new ArraySegment<byte>(bytes), WebSocketMessageType.Text, true, ct);
    }

    private static async Task<string?> ReceiveMessageTextAsync(WebSocket ws, CancellationToken ct)
    {
        var buffer = new byte[8192];
        using var ms = new MemoryStream();
        while (true)
        {
            var result = await ws.ReceiveAsync(new ArraySegment<byte>(buffer), ct);
            if (result.MessageType == WebSocketMessageType.Close)
                return null;

            ms.Write(buffer, 0, result.Count);
            if (result.EndOfMessage)
                return Encoding.UTF8.GetString(ms.ToArray());
        }
    }

    private static async Task SafeCloseAsync(WebSocket ws, WebSocketCloseStatus status, string desc)
    {
        if (ws.State is WebSocketState.Open or WebSocketState.CloseReceived)
            await ws.CloseAsync(status, desc, CancellationToken.None);
    }

    public async ValueTask DisposeAsync()
    {
        _cts?.Cancel();
        if (_broadcastTask != null)
        {
            try { await _broadcastTask; } catch { }
        }
        if (_app != null)
        {
            try { await _app.StopAsync(); } catch { }
            await _app.DisposeAsync();
        }
        _cts?.Dispose();
    }
}
