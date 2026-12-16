using System.Windows;
using DeckPulse.Companion.Services;
using DeckPulse.Companion.UI;
using Drawing = System.Drawing;
using Forms = System.Windows.Forms;

namespace DeckPulse.Companion;

public partial class App : Application
{
    private ConfigService _config = null!;
    private HardwareMonitorService _hardware = null!;
    private MediaAudioService _media = null!;
    private GHelperBridgeService _ghelper = null!;
    private AtkMouseService _mouse = null!;
    private ActionExecutorService _executor = null!;
    private MdnsAdvertiserService _mdns = null!;
    private WebSocketServerService _server = null!;

    private Forms.NotifyIcon? _trayIcon;
    private Forms.ToolStripMenuItem? _statusMenuItem;
    private PairingWindow? _pairingWindow;
    private LayoutEditorWindow? _editorWindow;

    protected override async void OnStartup(StartupEventArgs e)
    {
        base.OnStartup(e);

        _config = new ConfigService();
        _config.Load();

        _hardware = new HardwareMonitorService();
        _media = new MediaAudioService();
        await _media.InitializeAsync();

        _ghelper = new GHelperBridgeService();
        _mouse = new AtkMouseService();
        _executor = new ActionExecutorService(_ghelper);

        _server = new WebSocketServerService(_config, _hardware, _media, _ghelper, _mouse, _executor);
        _server.ClientCountChanged += OnClientCountChanged;

        _mdns = new MdnsAdvertiserService();
        _mdns.Start(_config.Settings.Port);

        SetupTrayIcon();

        try
        {
            await _server.StartAsync();
        }
        catch (Exception ex)
        {
            MessageBox.Show(
                $"Không thể khởi động WebSocket server trên cổng {_config.Settings.Port}:\n{ex.Message}",
                "DeckPulse Companion",
                MessageBoxButton.OK,
                MessageBoxImage.Error);
            Shutdown();
            return;
        }

        bool isAutostart = e.Args.Any(a => a.Equals("--autostart", StringComparison.OrdinalIgnoreCase));
        if (!isAutostart)
        {
            ShowPairingWindow();
        }
    }

    private void SetupTrayIcon()
    {
        var menu = new Forms.ContextMenuStrip();
        _statusMenuItem = new Forms.ToolStripMenuItem("Trạng thái: 0 iPhone đang kết nối") { Enabled = false };
        var pairItem = new Forms.ToolStripMenuItem("Hiển thị mã QR ghép nối", null, (_, _) => Dispatcher.Invoke(ShowPairingWindow));
        var editItem = new Forms.ToolStripMenuItem("Chỉnh sửa bố cục Stream Deck", null, (_, _) => Dispatcher.Invoke(ShowLayoutEditor));
        var autostartItem = new Forms.ToolStripMenuItem("Khởi động cùng Windows")
        {
            Checked = StartupTaskService.IsEnabled()
        };
        autostartItem.Click += (_, _) => Dispatcher.Invoke(() =>
        {
            bool next = !autostartItem.Checked;
            if (StartupTaskService.SetEnabled(next, out var err))
            {
                autostartItem.Checked = next;
            }
            else
            {
                MessageBox.Show(
                    $"Không thể cập nhật tác vụ khởi động cùng Windows:\n{err}",
                    "DeckPulse Companion",
                    MessageBoxButton.OK,
                    MessageBoxImage.Warning);
            }
        });
        var exitItem = new Forms.ToolStripMenuItem("Thoát DeckPulse", null, (_, _) => Dispatcher.Invoke(ExitApp));

        menu.Items.Add(_statusMenuItem);
        menu.Items.Add(new Forms.ToolStripSeparator());
        menu.Items.Add(pairItem);
        menu.Items.Add(editItem);
        menu.Items.Add(autostartItem);
        menu.Items.Add(new Forms.ToolStripSeparator());
        menu.Items.Add(exitItem);

        _trayIcon = new Forms.NotifyIcon
        {
            Icon = CreateTrayIcon(),
            Text = "DeckPulse Companion (0 iPhones)",
            Visible = true,
            ContextMenuStrip = menu
        };
        _trayIcon.DoubleClick += (_, _) => Dispatcher.Invoke(ShowPairingWindow);
    }

    private static Drawing.Icon CreateTrayIcon()
    {
        try
        {
            using var stream = System.Reflection.Assembly
                .GetExecutingAssembly()
                .GetManifestResourceStream("DeckPulse.Companion.Assets.app.ico");
            if (stream != null)
                return new Drawing.Icon(stream, 32, 32);
        }
        catch { }

        try
        {
            using var bmp = new Drawing.Bitmap(32, 32);
            using var g = Drawing.Graphics.FromImage(bmp);
            g.Clear(Drawing.Color.FromArgb(15, 23, 42));
            using var brush = new Drawing.SolidBrush(Drawing.Color.FromArgb(56, 189, 248));
            g.FillRectangle(brush, 4, 4, 10, 10);
            g.FillRectangle(brush, 18, 4, 10, 10);
            g.FillRectangle(brush, 4, 18, 10, 10);
            using var accent = new Drawing.SolidBrush(Drawing.Color.FromArgb(34, 197, 94));
            g.FillRectangle(accent, 18, 18, 10, 10);
            return Drawing.Icon.FromHandle(bmp.GetHicon());
        }
        catch
        {
            return Drawing.SystemIcons.Application;
        }
    }

    private void OnClientCountChanged(int count)
    {
        Dispatcher.Invoke(() =>
        {
            if (_statusMenuItem != null)
                _statusMenuItem.Text = $"Trạng thái: {count} iPhone đang kết nối";
            if (_trayIcon != null)
                _trayIcon.Text = $"DeckPulse Companion ({count} iPhones)";
        });
    }

    private void ShowPairingWindow()
    {
        if (_pairingWindow == null || !_pairingWindow.IsLoaded)
        {
            _pairingWindow = new PairingWindow(_config, _server);
            _pairingWindow.Closed += (_, _) => _pairingWindow = null;
            _pairingWindow.Show();
        }
        else
        {
            _pairingWindow.RefreshDisplay();
            _pairingWindow.Activate();
        }
    }

    private void ShowLayoutEditor()
    {
        if (_editorWindow == null || !_editorWindow.IsLoaded)
        {
            _editorWindow = new LayoutEditorWindow(_config, _server, _executor);
            _editorWindow.Closed += (_, _) => _editorWindow = null;
            _editorWindow.Show();
        }
        else
        {
            _editorWindow.Activate();
        }
    }

    private async void ExitApp()
    {
        if (_trayIcon != null)
        {
            _trayIcon.Visible = false;
            _trayIcon.Dispose();
            _trayIcon = null;
        }

        _mdns.Dispose();
        await _server.DisposeAsync();
        _media.Dispose();
        _hardware.Dispose();
        Shutdown();
    }
}
