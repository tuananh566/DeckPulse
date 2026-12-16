using System.IO;
using System.Windows;
using System.Windows.Media.Imaging;
using DeckPulse.Companion.Services;
using QRCoder;

namespace DeckPulse.Companion.UI;

public partial class PairingWindow : Window
{
    private readonly ConfigService _config;
    private readonly WebSocketServerService _server;
    private string _currentUri = "";

    public PairingWindow(ConfigService config, WebSocketServerService server)
    {
        InitializeComponent();
        _config = config;
        _server = server;

        _server.ClientCountChanged += OnClientCountChanged;
        Loaded += (_, _) => RefreshDisplay();
        Closed += (_, _) => _server.ClientCountChanged -= OnClientCountChanged;
    }

    public void RefreshDisplay()
    {
        var port = _config.Settings.Port;
        var token = _config.Settings.PairingToken;
        var ips = NetworkHelper.GetLocalIPv4Addresses();

        _currentUri = NetworkHelper.BuildPairingUri(port, token);

        IpText.Text = ips.Count > 0 ? string.Join(", ", ips) : "Không tìm thấy IP LAN";
        PortText.Text = port.ToString();
        TokenText.Text = token;
        UpdateClientCount(_server.ConnectedClientCount);

        RenderQrCode(_currentUri);
    }

    private void RenderQrCode(string payload)
    {
        using var generator = new QRCodeGenerator();
        using var data = generator.CreateQrCode(payload, QRCodeGenerator.ECCLevel.M);
        using var qrCode = new PngByteQRCode(data);
        var pngBytes = qrCode.GetGraphic(10);

        using var ms = new MemoryStream(pngBytes);
        var bmp = new BitmapImage();
        bmp.BeginInit();
        bmp.CacheOption = BitmapCacheOption.OnLoad;
        bmp.StreamSource = ms;
        bmp.EndInit();
        bmp.Freeze();

        QrImage.Source = bmp;
    }

    private void OnClientCountChanged(int count)
    {
        Dispatcher.Invoke(() => UpdateClientCount(count));
    }

    private void UpdateClientCount(int count)
    {
        StatusText.Text = count > 0
            ? $"{count} iPhone đang kết nối"
            : "Chưa có iPhone kết nối";
        StatusText.Foreground = count > 0
            ? System.Windows.Media.Brushes.LightGreen
            : System.Windows.Media.Brushes.Orange;
    }

    private void OnRefreshClick(object sender, RoutedEventArgs e)
    {
        RefreshDisplay();
    }

    private async void OnRegenerateTokenClick(object sender, RoutedEventArgs e)
    {
        _config.RegenerateToken();
        await _server.DisconnectAllClientsAsync();
        RefreshDisplay();
    }

    private void OnCopyUriClick(object sender, RoutedEventArgs e)
    {
        if (!string.IsNullOrEmpty(_currentUri))
        {
            Clipboard.SetText(_currentUri);
            MessageBox.Show(this, "Đã copy URI ghép nối vào Clipboard.", "DeckPulse", MessageBoxButton.OK, MessageBoxImage.Information);
        }
    }
}
