using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using DeckPulse.Companion.Models;
using DeckPulse.Companion.Services;
using Microsoft.Win32;

namespace DeckPulse.Companion.UI;

public partial class LayoutEditorWindow : Window
{
    public static readonly DependencyProperty GridColumnsProperty =
        DependencyProperty.Register(nameof(GridColumns), typeof(int), typeof(LayoutEditorWindow), new PropertyMetadata(5));

    public int GridColumns
    {
        get => (int)GetValue(GridColumnsProperty);
        set => SetValue(GridColumnsProperty, value);
    }

    public sealed class ButtonSlotViewModel
    {
        public DeckButton Model { get; init; } = null!;
        public string Label => Model.Label;
        public string Icon => Model.Icon;
        public string ActionSummary => $"{Model.ActionType}: {Model.ActionPayload}";
        public Brush Brush { get; init; } = Brushes.SteelBlue;
        public Brush BorderBrush { get; init; } = Brushes.Transparent;
        public ImageSource? IconImage { get; init; }
        public Visibility ImageVisibility => IconImage != null ? Visibility.Visible : Visibility.Collapsed;
        public Visibility SymbolVisibility => IconImage == null ? Visibility.Visible : Visibility.Collapsed;
    }

    private readonly ConfigService _config;
    private readonly WebSocketServerService _server;
    private readonly ActionExecutorService _executor;

    private DeckPage? _selectedPage;
    private DeckButton? _selectedButton;
    private bool _suppressInspectorEvents;

    public LayoutEditorWindow(ConfigService config, WebSocketServerService server, ActionExecutorService executor)
    {
        InitializeComponent();
        _config = config;
        _server = server;
        _executor = executor;

        Loaded += (_, _) => LoadFromConfig();
    }

    private void LoadFromConfig()
    {
        _suppressInspectorEvents = true;
        GridColumns = Math.Max(_config.Settings.Deck.Columns, 3);
        ColumnsBox.Text = GridColumns.ToString();
        RowsBox.Text = _config.Settings.Deck.Rows.ToString();
        _suppressInspectorEvents = false;

        PagesList.ItemsSource = null;
        PagesList.ItemsSource = _config.Settings.Deck.Pages;
        if (_config.Settings.Deck.Pages.Count > 0)
            PagesList.SelectedIndex = 0;
    }

    private void OnGridDimensionChanged(object sender, SelectionChangedEventArgs e)
    {
        if (_suppressInspectorEvents) return;
        if (ColumnsBox.SelectedItem is ComboBoxItem cItem && int.TryParse(cItem.Content?.ToString(), out var cols))
        {
            _config.Settings.Deck.Columns = cols;
            GridColumns = cols;
        }
        if (RowsBox.SelectedItem is ComboBoxItem rItem && int.TryParse(rItem.Content?.ToString(), out var rows))
        {
            _config.Settings.Deck.Rows = rows;
        }
        UpdateSummaryText();
    }

    private void OnPageSelected(object sender, SelectionChangedEventArgs e)
    {
        _selectedPage = PagesList.SelectedItem as DeckPage;
        _selectedButton = null;
        PageNameInput.Text = _selectedPage?.Name ?? "";
        RefreshGrid();
        PopulateInspector();
    }

    private void RefreshGrid()
    {
        if (_selectedPage == null)
        {
            ButtonsGrid.ItemsSource = null;
            UpdateSummaryText();
            return;
        }

        var vms = _selectedPage.Buttons
            .OrderBy(b => b.Index)
            .Select(b => new ButtonSlotViewModel
            {
                Model = b,
                Brush = ParseBrush(b.ColorHex),
                BorderBrush = _selectedButton?.Id == b.Id ? Brushes.White : new SolidColorBrush(Color.FromArgb(60, 255, 255, 255)),
                IconImage = AppPickerWindow.DecodeBase64Image(b.IconImageBase64)
            })
            .ToList();

        ButtonsGrid.ItemsSource = vms;
        UpdateSummaryText();
    }

    private void UpdateSummaryText()
    {
        int count = _selectedPage?.Buttons.Count ?? 0;
        int cols = Math.Max(_config.Settings.Deck.Columns, 3);
        int rows = Math.Max(_config.Settings.Deck.Rows, 2);
        int perSlide = cols * rows;
        int slides = Math.Max(1, (int)Math.Ceiling(count / (double)perSlide));
        PageSummaryText.Text = $"{count} nút · {slides} trang vuốt ngang ({cols}×{rows})";
    }

    private void PopulateInspector()
    {
        _suppressInspectorEvents = true;
        if (_selectedButton == null)
        {
            InspectorPanel.IsEnabled = false;
            BtnLabelInput.Text = "";
            BtnIconCombo.Text = "";
            BtnColorInput.Text = "";
            BtnPayloadInput.Text = "";
        }
        else
        {
            InspectorPanel.IsEnabled = true;
            BtnLabelInput.Text = _selectedButton.Label;
            BtnIconCombo.Text = _selectedButton.Icon;
            BtnColorInput.Text = _selectedButton.ColorHex;
            BtnActionTypeCombo.Text = _selectedButton.ActionType;
            BtnPayloadInput.Text = _selectedButton.ActionPayload;
        }
        _suppressInspectorEvents = false;
    }

    private void OnGridButtonClick(object sender, RoutedEventArgs e)
    {
        if (sender is Button btn && btn.Tag is ButtonSlotViewModel vm)
        {
            _selectedButton = vm.Model;
            RefreshGrid();
            PopulateInspector();
        }
    }

    private void OnInspectorChanged(object sender, EventArgs e)
    {
        if (_suppressInspectorEvents || _selectedButton == null) return;

        _selectedButton.Label = BtnLabelInput.Text;
        _selectedButton.Icon = BtnIconCombo.Text;
        _selectedButton.ColorHex = BtnColorInput.Text;
        if (BtnActionTypeCombo.SelectedItem is ComboBoxItem item)
            _selectedButton.ActionType = item.Content?.ToString() ?? "hotkey";
        _selectedButton.ActionPayload = BtnPayloadInput.Text;

        RefreshGrid();
    }

    private void OnColorPresetClick(object sender, RoutedEventArgs e)
    {
        if (sender is Button b && b.Tag is string hex && _selectedButton != null)
            BtnColorInput.Text = hex;
    }

    private void OnClearAppIconClick(object sender, RoutedEventArgs e)
    {
        if (_selectedButton == null) return;
        _selectedButton.IconImageBase64 = null;
        RefreshGrid();
    }

    private void OnBrowsePayloadExeClick(object sender, RoutedEventArgs e)
    {
        if (_selectedButton == null) return;

        var dlg = new OpenFileDialog
        {
            Title = "Chọn ứng dụng (.exe hoặc .lnk)",
            Filter = "Applications (*.exe;*.lnk)|*.exe;*.lnk|All files (*.*)|*.*"
        };
        if (dlg.ShowDialog(this) != true) return;

        var file = dlg.FileName;
        var resolved = InstalledAppScannerService.ResolveShortcutTarget(file);
        var iconSource = File.Exists(resolved) ? resolved : file;

        _selectedButton.ActionType = "launch";
        _selectedButton.ActionPayload = file;
        if (string.IsNullOrWhiteSpace(_selectedButton.Label) || _selectedButton.Label == "Nút mới")
            _selectedButton.Label = Path.GetFileNameWithoutExtension(file);
        _selectedButton.Icon = "app.fill";
        _selectedButton.IconImageBase64 = InstalledAppScannerService.ExtractIconBase64(iconSource);

        PopulateInspector();
        RefreshGrid();
    }

    private void OnPickAppsClick(object sender, RoutedEventArgs e)
    {
        if (_selectedPage == null) return;

        var picker = new AppPickerWindow { Owner = this };
        if (picker.ShowDialog() != true || picker.SelectedApps.Count == 0)
            return;

        int nextIdx = _selectedPage.Buttons.Count > 0 ? _selectedPage.Buttons.Max(b => b.Index) + 1 : 0;
        DeckButton? lastAdded = null;

        foreach (var app in picker.SelectedApps)
        {
            var btn = new DeckButton
            {
                Id = Guid.NewGuid().ToString("N")[..6],
                Index = nextIdx++,
                Label = app.Name,
                Icon = "app.fill",
                IconImageBase64 = app.IconImageBase64,
                ColorHex = "#1E293B",
                ActionType = "launch",
                ActionPayload = app.LaunchPath
            };
            _selectedPage.Buttons.Add(btn);
            lastAdded = btn;
        }

        if (lastAdded != null)
            _selectedButton = lastAdded;

        RefreshGrid();
        PopulateInspector();
    }

    private void OnAddPageClick(object sender, RoutedEventArgs e)
    {
        var page = new DeckPage
        {
            Id = Guid.NewGuid().ToString("N")[..6],
            Name = $"Trang {_config.Settings.Deck.Pages.Count + 1}"
        };
        _config.Settings.Deck.Pages.Add(page);
        PagesList.ItemsSource = null;
        PagesList.ItemsSource = _config.Settings.Deck.Pages;
        PagesList.SelectedItem = page;
    }

    private void OnRenamePageClick(object sender, RoutedEventArgs e)
    {
        if (_selectedPage == null || string.IsNullOrWhiteSpace(PageNameInput.Text)) return;
        _selectedPage.Name = PageNameInput.Text.Trim();
        var current = _selectedPage;
        PagesList.ItemsSource = null;
        PagesList.ItemsSource = _config.Settings.Deck.Pages;
        PagesList.SelectedItem = current;
    }

    private void OnDeletePageClick(object sender, RoutedEventArgs e)
    {
        if (_selectedPage == null || _config.Settings.Deck.Pages.Count <= 1) return;
        _config.Settings.Deck.Pages.Remove(_selectedPage);
        PagesList.ItemsSource = null;
        PagesList.ItemsSource = _config.Settings.Deck.Pages;
        PagesList.SelectedIndex = 0;
    }

    private void OnAddButtonClick(object sender, RoutedEventArgs e)
    {
        if (_selectedPage == null) return;
        var nextIdx = _selectedPage.Buttons.Count > 0 ? _selectedPage.Buttons.Max(b => b.Index) + 1 : 0;
        var btn = new DeckButton
        {
            Id = Guid.NewGuid().ToString("N")[..6],
            Index = nextIdx,
            Label = "Nút mới",
            Icon = "bolt.fill",
            ColorHex = "#2563EB",
            ActionType = "hotkey",
            ActionPayload = ""
        };
        _selectedPage.Buttons.Add(btn);
        _selectedButton = btn;
        RefreshGrid();
        PopulateInspector();
    }

    private void OnDeleteButtonClick(object sender, RoutedEventArgs e)
    {
        if (_selectedPage == null || _selectedButton == null) return;
        _selectedPage.Buttons.Remove(_selectedButton);
        ReindexButtons();
        _selectedButton = _selectedPage.Buttons.FirstOrDefault();
        RefreshGrid();
        PopulateInspector();
    }

    private void OnMoveUpClick(object sender, RoutedEventArgs e) => MoveSelected(-1);
    private void OnMoveDownClick(object sender, RoutedEventArgs e) => MoveSelected(1);

    private void MoveSelected(int delta)
    {
        if (_selectedPage == null || _selectedButton == null) return;
        var ordered = _selectedPage.Buttons.OrderBy(b => b.Index).ToList();
        var idx = ordered.IndexOf(_selectedButton);
        var targetIdx = idx + delta;
        if (idx < 0 || targetIdx < 0 || targetIdx >= ordered.Count) return;

        (ordered[idx], ordered[targetIdx]) = (ordered[targetIdx], ordered[idx]);
        _selectedPage.Buttons = ordered;
        ReindexButtons();
        RefreshGrid();
    }

    private void ReindexButtons()
    {
        if (_selectedPage == null) return;
        for (int i = 0; i < _selectedPage.Buttons.Count; i++)
            _selectedPage.Buttons[i].Index = i;
    }

    private void OnTestActionClick(object sender, RoutedEventArgs e)
    {
        if (_selectedButton != null)
            _executor.Execute(_selectedButton);
    }

    private async void OnSaveAndSyncClick(object sender, RoutedEventArgs e)
    {
        _config.Save();
        await _server.BroadcastDeckConfigAsync();
        SyncStatusText.Text = $"Đã lưu & đồng bộ lúc {DateTime.Now:HH:mm:ss}";
    }

    private void OnCloseClick(object sender, RoutedEventArgs e) => Close();

    private static Brush ParseBrush(string hex)
    {
        try
        {
            var color = (Color)ColorConverter.ConvertFromString(hex);
            return new SolidColorBrush(color);
        }
        catch
        {
            return new SolidColorBrush(Color.FromRgb(37, 99, 235));
        }
    }
}
