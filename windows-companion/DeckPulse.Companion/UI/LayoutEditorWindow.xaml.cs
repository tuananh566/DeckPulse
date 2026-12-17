using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Media;
using System.Windows.Media.Effects;
using System.Windows.Media.Imaging;
using DeckPulse.Companion.Models;
using DeckPulse.Companion.Services;
using Microsoft.Win32;
using Drawing = System.Drawing;
using Forms = System.Windows.Forms;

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
    private bool _suppressWallpaperEvents;
    private string? _pendingMainSourcePath;
    private bool _pendingMainCleared;
    private string? _pendingStandbySourcePath;
    private bool _pendingStandbyCleared;
    private readonly Dictionary<string, WallpaperPalette> _previewPaletteCache = new(StringComparer.OrdinalIgnoreCase);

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

        LoadWallpaperTabFromConfig();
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
        try
        {
            if (_pendingMainCleared)
                _config.ClearWallpaper("main");
            else if (!string.IsNullOrWhiteSpace(_pendingMainSourcePath) && File.Exists(_pendingMainSourcePath))
                _config.SetWallpaperFromFile("main", _pendingMainSourcePath);

            if (_pendingStandbyCleared)
                _config.ClearWallpaper("standby");
            else if (!string.IsNullOrWhiteSpace(_pendingStandbySourcePath) && File.Exists(_pendingStandbySourcePath))
                _config.SetWallpaperFromFile("standby", _pendingStandbySourcePath);

            var wp = _config.Settings.Wallpaper;
            wp.UseSameForStandBy = UseSameWallpaperCheck.IsChecked == true;
            wp.MainScaleMode = GetSelectedTag(MainScaleModeBox, "fill");
            wp.StandbyScaleMode = GetSelectedTag(StandbyScaleModeBox, "fill");
            wp.DimOpacity = Math.Round(DimOpacitySlider.Value / 100.0, 2);
            wp.CardOpacity = Math.Round(CardOpacitySlider.Value / 100.0, 2);
            wp.BlurRadius = Math.Round(BlurRadiusSlider.Value, 1);

            wp.ThemeMode = GetSelectedTag(ThemeModeBox, "auto");
            wp.CustomSurfaceHex = NormalizeHex(CustomSurfaceHexInput.Text, "#141B2D");
            wp.CustomTileHex = NormalizeHex(CustomTileHexInput.Text, "#1E293B");
            wp.CustomAccentHex = NormalizeHex(CustomAccentHexInput.Text, "#38BDF8");

            wp.AutoStandByEnabled = AutoStandByCheck.IsChecked == true;
            if (int.TryParse(GetSelectedTag(AutoStandBySecBox, "60"), out var standBySec))
                wp.AutoStandBySeconds = Math.Clamp(standBySec, 15, 3600);
            wp.AutoDimEnabled = AutoDimCheck.IsChecked == true;
            if (int.TryParse(GetSelectedTag(AutoDimMinBox, "5"), out var dimMin))
                wp.AutoDimMinutes = Math.Clamp(dimMin, 1, 60);

            _pendingMainSourcePath = null;
            _pendingMainCleared = false;
            _pendingStandbySourcePath = null;
            _pendingStandbyCleared = false;

            _config.Save();
            await _server.BroadcastDeckConfigAsync();
            await _server.BroadcastWallpaperConfigAsync();
            RefreshWallpaperPreviews();
            SyncStatusText.Text = $"Đã lưu & đồng bộ lúc {DateTime.Now:HH:mm:ss}";
        }
        catch (Exception ex)
        {
            MessageBox.Show($"Lỗi khi lưu hình nền:\n{ex.Message}", "DeckPulse Companion", MessageBoxButton.OK, MessageBoxImage.Error);
        }
    }

    private void OnCloseClick(object sender, RoutedEventArgs e) => Close();

    // MARK: - Wallpaper Tab

    private void LoadWallpaperTabFromConfig()
    {
        var wp = _config.Settings.Wallpaper;
        _suppressWallpaperEvents = true;

        UseSameWallpaperCheck.IsChecked = wp.UseSameForStandBy;
        SelectComboByTag(MainScaleModeBox, wp.MainScaleMode);
        SelectComboByTag(StandbyScaleModeBox, wp.StandbyScaleMode);

        DimOpacitySlider.Value = Math.Clamp(Math.Round(wp.DimOpacity * 100.0), 0, 85);
        CardOpacitySlider.Value = Math.Clamp(Math.Round(wp.CardOpacity * 100.0), 10, 95);
        BlurRadiusSlider.Value = Math.Clamp(Math.Round(wp.BlurRadius), 0, 20);

        SelectComboByTag(ThemeModeBox, wp.ThemeMode);
        CustomSurfaceHexInput.Text = NormalizeHex(wp.CustomSurfaceHex, "#141B2D");
        CustomTileHexInput.Text = NormalizeHex(wp.CustomTileHex, "#1E293B");
        CustomAccentHexInput.Text = NormalizeHex(wp.CustomAccentHex, "#38BDF8");

        AutoStandByCheck.IsChecked = wp.AutoStandByEnabled;
        SelectComboByTag(AutoStandBySecBox, wp.AutoStandBySeconds.ToString());
        AutoDimCheck.IsChecked = wp.AutoDimEnabled;
        SelectComboByTag(AutoDimMinBox, wp.AutoDimMinutes.ToString());

        _pendingMainSourcePath = null;
        _pendingMainCleared = false;
        _pendingStandbySourcePath = null;
        _pendingStandbyCleared = false;

        _suppressWallpaperEvents = false;
        RefreshWallpaperPreviews();
    }

    private void OnChooseMainWallpaperClick(object sender, RoutedEventArgs e)
    {
        var path = PickWallpaperFile();
        if (path == null) return;
        _pendingMainSourcePath = path;
        _pendingMainCleared = false;
        RefreshWallpaperPreviews();
    }

    private void OnClearMainWallpaperClick(object sender, RoutedEventArgs e)
    {
        _pendingMainSourcePath = null;
        _pendingMainCleared = true;
        RefreshWallpaperPreviews();
    }

    private void OnChooseStandbyWallpaperClick(object sender, RoutedEventArgs e)
    {
        var path = PickWallpaperFile();
        if (path == null) return;
        _pendingStandbySourcePath = path;
        _pendingStandbyCleared = false;
        RefreshWallpaperPreviews();
    }

    private void OnClearStandbyWallpaperClick(object sender, RoutedEventArgs e)
    {
        _pendingStandbySourcePath = null;
        _pendingStandbyCleared = true;
        RefreshWallpaperPreviews();
    }

    private void OnWallpaperStyleChanged(object sender, EventArgs e)
    {
        if (!IsLoaded || _suppressWallpaperEvents) return;
        RefreshWallpaperPreviews();
    }

    private void OnWallpaperSliderChanged(object sender, RoutedPropertyChangedEventArgs<double> e)
    {
        if (!IsLoaded || _suppressWallpaperEvents) return;
        RefreshWallpaperPreviews();
    }

    private void OnCustomColorTextChanged(object sender, TextChangedEventArgs e)
    {
        if (!IsLoaded || _suppressWallpaperEvents) return;
        RefreshWallpaperPreviews();
    }

    private void OnCopyAutoToCustomClick(object sender, RoutedEventArgs e)
    {
        string? mainPath = _pendingMainCleared
            ? null
            : (!string.IsNullOrWhiteSpace(_pendingMainSourcePath)
                ? _pendingMainSourcePath
                : _config.GetWallpaperFilePath("main"));

        var auto = GetOrExtractPreviewPalette(mainPath) ?? new WallpaperPalette("#141B2D", "#1E293B", "#38BDF8");
        _suppressWallpaperEvents = true;
        CustomSurfaceHexInput.Text = auto.SurfaceHex;
        CustomTileHexInput.Text = auto.TileHex;
        CustomAccentHexInput.Text = auto.AccentHex;
        SelectComboByTag(ThemeModeBox, "custom");
        _suppressWallpaperEvents = false;
        RefreshWallpaperPreviews();
    }

    private void OnPickCustomColorClick(object sender, RoutedEventArgs e)
    {
        if (sender is not Button btn || btn.Tag is not string slot) return;
        TextBox targetBox = slot switch
        {
            "surface" => CustomSurfaceHexInput,
            "tile" => CustomTileHexInput,
            _ => CustomAccentHexInput
        };

        var current = ParseColor(NormalizeHex(targetBox.Text, "#38BDF8"), Color.FromRgb(56, 189, 248));
        using var dialog = new Forms.ColorDialog
        {
            FullOpen = true,
            Color = Drawing.Color.FromArgb(current.R, current.G, current.B)
        };
        if (dialog.ShowDialog() == Forms.DialogResult.OK)
        {
            targetBox.Text = $"#{dialog.Color.R:X2}{dialog.Color.G:X2}{dialog.Color.B:X2}";
        }
    }

    private void OnResetWallpaperStyleClick(object sender, RoutedEventArgs e)
    {
        _suppressWallpaperEvents = true;
        DimOpacitySlider.Value = 25;
        CardOpacitySlider.Value = 55;
        BlurRadiusSlider.Value = 0;
        _suppressWallpaperEvents = false;
        RefreshWallpaperPreviews();
    }

    private void RefreshWallpaperPreviews()
    {
        bool useSame = UseSameWallpaperCheck.IsChecked == true;
        double dimOpacity = Math.Clamp(DimOpacitySlider.Value / 100.0, 0.0, 0.85);
        double cardOpacity = Math.Clamp(CardOpacitySlider.Value / 100.0, 0.10, 0.95);
        double blurRadius = Math.Clamp(BlurRadiusSlider.Value, 0.0, 20.0);

        DimOpacityValueText.Text = $"{(int)Math.Round(DimOpacitySlider.Value)}%";
        CardOpacityValueText.Text = $"{(int)Math.Round(CardOpacitySlider.Value)}%";
        BlurRadiusValueText.Text = $"{(int)Math.Round(BlurRadiusSlider.Value)} px";

        AutoStandBySecBox.IsEnabled = AutoStandByCheck.IsChecked == true;
        AutoDimMinBox.IsEnabled = AutoDimCheck.IsChecked == true;

        // Resolve Main file path
        string? mainPath = _pendingMainCleared
            ? null
            : (!string.IsNullOrWhiteSpace(_pendingMainSourcePath)
                ? _pendingMainSourcePath
                : _config.GetWallpaperFilePath("main"));

        string? customStandbyPath = _pendingStandbyCleared
            ? null
            : (!string.IsNullOrWhiteSpace(_pendingStandbySourcePath)
                ? _pendingStandbySourcePath
                : GetSavedCustomStandbyPath());

        string? effectiveStandbyPath = useSame ? mainPath : customStandbyPath;

        string themeMode = GetSelectedTag(ThemeModeBox, "auto");
        AutoPalettePanel.Visibility = themeMode == "auto" ? Visibility.Visible : Visibility.Collapsed;
        CustomPalettePanel.Visibility = themeMode == "custom" ? Visibility.Visible : Visibility.Collapsed;

        string customSurfHex = NormalizeHex(CustomSurfaceHexInput.Text, "#141B2D");
        string customTileHex = NormalizeHex(CustomTileHexInput.Text, "#1E293B");
        string customAccentHex = NormalizeHex(CustomAccentHexInput.Text, "#38BDF8");
        CustomSurfaceSwatch.Background = new SolidColorBrush(ParseColor(customSurfHex, Color.FromRgb(20, 27, 45)));
        CustomTileSwatch.Background = new SolidColorBrush(ParseColor(customTileHex, Color.FromRgb(30, 41, 59)));
        CustomAccentSwatch.Background = new SolidColorBrush(ParseColor(customAccentHex, Color.FromRgb(56, 189, 248)));

        WallpaperPalette? mainAuto = GetOrExtractPreviewPalette(mainPath);
        WallpaperPalette autoDisplay = mainAuto ?? new WallpaperPalette("#141B2D", "#1E293B", "#38BDF8");
        AutoSurfaceSwatch.Background = new SolidColorBrush(ParseColor(autoDisplay.SurfaceHex, Color.FromRgb(20, 27, 45)));
        AutoSurfaceHexText.Text = $"Khung: {autoDisplay.SurfaceHex}";
        AutoTileSwatch.Background = new SolidColorBrush(ParseColor(autoDisplay.TileHex, Color.FromRgb(30, 41, 59)));
        AutoTileHexText.Text = $"Ô nút: {autoDisplay.TileHex}";
        AutoAccentSwatch.Background = new SolidColorBrush(ParseColor(autoDisplay.AccentHex, Color.FromRgb(56, 189, 248)));
        AutoAccentHexText.Text = $"Nhấn: {autoDisplay.AccentHex}";

        WallpaperPalette mainResolved = ResolvePreviewPalette(themeMode, mainPath != null, mainAuto, customSurfHex, customTileHex, customAccentHex);
        WallpaperPalette standbyResolved = ResolvePreviewPalette(themeMode, effectiveStandbyPath != null, GetOrExtractPreviewPalette(effectiveStandbyPath), customSurfHex, customTileHex, customAccentHex);

        // Apply Main preview
        string mainScale = GetSelectedTag(MainScaleModeBox, "fill");
        MainWallpaperPreviewImage.Source = LoadPreviewBitmap(mainPath);
        MainWallpaperPreviewImage.Stretch = mainScale == "fit" ? Stretch.Uniform : Stretch.UniformToFill;
        MainWallpaperBlurEffect.Radius = blurRadius;
        MainWallpaperDimOverlay.Opacity = dimOpacity;

        Color mainSurfColor = ParseColor(mainResolved.SurfaceHex, Color.FromRgb(20, 27, 45));
        Color mainTileColor = ParseColor(mainResolved.TileHex, Color.FromRgb(30, 41, 59));
        Color mainAccentColor = ParseColor(mainResolved.AccentHex, Color.FromRgb(56, 189, 248));
        Color mainAccentFg = GetContrastingForeground(mainAccentColor);

        UpdatePreviewCardOpacity(MainWallpaperCardPreview, mainSurfColor, mainPath != null ? cardOpacity : 0.96);
        UpdatePreviewCardOpacity(MainWallpaperDeckPreview, mainSurfColor, mainPath != null ? cardOpacity : 0.96);
        MainPreviewAccentPill.Background = new SolidColorBrush(mainAccentColor);
        MainPreviewAccentText.Foreground = new SolidColorBrush(mainAccentFg);

        bool mainUniformTile = mainPath != null && themeMode != "off";
        double tileOp = mainUniformTile ? Math.Min(0.92, Math.Max(0.45, cardOpacity + 0.22)) : 0.95;
        Brush tileBorder = mainUniformTile
            ? new SolidColorBrush(Color.FromArgb(80, mainAccentColor.R, mainAccentColor.G, mainAccentColor.B))
            : new SolidColorBrush(Color.FromArgb(68, 255, 255, 255));
        MainPreviewTile1.Background = new SolidColorBrush(mainUniformTile ? mainTileColor : Color.FromRgb(37, 99, 235)) { Opacity = tileOp };
        MainPreviewTile2.Background = new SolidColorBrush(mainUniformTile ? mainTileColor : Color.FromRgb(220, 38, 38)) { Opacity = tileOp };
        MainPreviewTile3.Background = new SolidColorBrush(mainUniformTile ? mainTileColor : Color.FromRgb(185, 28, 28)) { Opacity = tileOp };
        MainPreviewTile1.BorderBrush = tileBorder;
        MainPreviewTile2.BorderBrush = tileBorder;
        MainPreviewTile3.BorderBrush = tileBorder;
        MainPreviewTile2Icon.Foreground = new SolidColorBrush(mainUniformTile ? mainAccentColor : Colors.White);
        MainPreviewTile3Icon.Foreground = new SolidColorBrush(mainUniformTile ? mainAccentColor : Colors.White);

        MainWallpaperInfoText.Text = FormatWallpaperInfo(mainPath, _pendingMainSourcePath != null || _pendingMainCleared);

        // Apply StandBy preview (including when sharing Main image)
        StandbyCustomPanel.Visibility = useSame ? Visibility.Collapsed : Visibility.Visible;
        if (useSame)
        {
            StandbyWallpaperInfoText.Text = mainPath != null
                ? "Đang dùng chung ảnh với màn hình chính"
                : "Đang dùng chung với màn hình chính (nền tối mặc định)";
        }
        else
        {
            StandbyWallpaperInfoText.Text = FormatWallpaperInfo(customStandbyPath, _pendingStandbySourcePath != null || _pendingStandbyCleared);
        }

        string standbyScale = useSame ? mainScale : GetSelectedTag(StandbyScaleModeBox, "fill");
        StandbyWallpaperPreviewImage.Source = LoadPreviewBitmap(effectiveStandbyPath);
        StandbyWallpaperPreviewImage.Stretch = standbyScale == "fit" ? Stretch.Uniform : Stretch.UniformToFill;
        StandbyWallpaperBlurEffect.Radius = blurRadius;
        StandbyWallpaperDimOverlay.Opacity = dimOpacity;

        Color standbySurfColor = ParseColor(standbyResolved.SurfaceHex, Color.FromRgb(13, 19, 34));
        Color standbyAccentColor = ParseColor(standbyResolved.AccentHex, Color.FromRgb(56, 189, 248));
        double standbyOpacity = effectiveStandbyPath != null ? cardOpacity : 0.96;

        UpdatePreviewCardOpacity(StandbyWallpaperMediaPreview, standbySurfColor, standbyOpacity);
        UpdatePreviewCardOpacity(StandbyPreviewStreamDeckBtn, standbySurfColor, standbyOpacity);
        StandbyPreviewStreamDeckBtn.BorderBrush = new SolidColorBrush(standbyAccentColor);
        StandbyPreviewStreamDeckIcon.Foreground = new SolidColorBrush(standbyAccentColor);
    }

    private WallpaperPalette? GetOrExtractPreviewPalette(string? path)
    {
        if (string.IsNullOrWhiteSpace(path) || !File.Exists(path))
            return null;
        if (_previewPaletteCache.TryGetValue(path, out var cached))
            return cached;
        var extracted = WallpaperPaletteExtractor.ExtractFromFile(path);
        if (extracted != null)
            _previewPaletteCache[path] = extracted.Value;
        return extracted;
    }

    private static WallpaperPalette ResolvePreviewPalette(
        string mode,
        bool hasImage,
        WallpaperPalette? autoPalette,
        string customSurfHex,
        string customTileHex,
        string customAccentHex)
    {
        if (!hasImage || mode == "off")
            return new WallpaperPalette("#141B2D", "#1E293B", "#38BDF8");
        if (mode == "custom")
            return new WallpaperPalette(customSurfHex, customTileHex, customAccentHex);
        return autoPalette ?? new WallpaperPalette("#141B2D", "#1E293B", "#38BDF8");
    }

    private static string NormalizeHex(string? raw, string fallback)
    {
        if (string.IsNullOrWhiteSpace(raw)) return fallback;
        var cleaned = raw.Trim().TrimStart('#');
        if (cleaned.Length == 6 && cleaned.All(Uri.IsHexDigit))
            return "#" + cleaned.ToUpperInvariant();
        return fallback;
    }

    private static Color ParseColor(string hex, Color fallback)
    {
        try
        {
            return (Color)ColorConverter.ConvertFromString(hex);
        }
        catch
        {
            return fallback;
        }
    }

    private static Color GetContrastingForeground(Color bg)
    {
        double luminance = (0.299 * bg.R + 0.587 * bg.G + 0.114 * bg.B) / 255.0;
        return luminance > 0.58 ? Colors.Black : Colors.White;
    }

    private string? GetSavedCustomStandbyPath()
    {
        var fileName = _config.Settings.Wallpaper.StandbyFileName;
        if (string.IsNullOrWhiteSpace(fileName)) return null;
        var dir = Path.Combine(
            Environment.GetFolderPath(Environment.SpecialFolder.ApplicationData),
            "DeckPulse",
            "wallpapers");
        var path = Path.Combine(dir, fileName);
        return File.Exists(path) ? path : null;
    }

    private static string? PickWallpaperFile()
    {
        var dlg = new OpenFileDialog
        {
            Title = "Chọn ảnh nền gốc (PNG, JPG, WebP, HEIC...)",
            Filter = "Image files (*.png;*.jpg;*.jpeg;*.webp;*.heic;*.bmp)|*.png;*.jpg;*.jpeg;*.webp;*.heic;*.bmp|All files (*.*)|*.*"
        };
        return dlg.ShowDialog() == true ? dlg.FileName : null;
    }

    private static BitmapImage? LoadPreviewBitmap(string? path)
    {
        if (string.IsNullOrWhiteSpace(path) || !File.Exists(path))
            return null;

        try
        {
            var bmp = new BitmapImage();
            bmp.BeginInit();
            bmp.CacheOption = BitmapCacheOption.OnLoad;
            bmp.CreateOptions = BitmapCreateOptions.IgnoreImageCache;
            bmp.DecodePixelWidth = 960;
            bmp.UriSource = new Uri(path);
            bmp.EndInit();
            bmp.Freeze();
            return bmp;
        }
        catch
        {
            return null;
        }
    }

    private static string FormatWallpaperInfo(string? path, bool isPending)
    {
        if (string.IsNullOrWhiteSpace(path) || !File.Exists(path))
            return isPending ? "Sẽ xóa ảnh nền (chờ bấm Lưu & Đồng bộ)" : "Chưa đặt ảnh nền (dùng nền tối mặc định)";

        try
        {
            var fi = new FileInfo(path);
            double mb = fi.Length / (1024.0 * 1024.0);
            string sizeStr = mb >= 1.0 ? $"{mb:F2} MB" : $"{Math.Max(1, fi.Length / 1024)} KB";
            string dims = "";
            try
            {
                using var fs = File.OpenRead(path);
                var decoder = BitmapDecoder.Create(fs, BitmapCreateOptions.DelayCreation, BitmapCacheOption.None);
                if (decoder.Frames.Count > 0)
                {
                    var frame = decoder.Frames[0];
                    dims = $"{frame.PixelWidth}×{frame.PixelHeight} · ";
                }
            }
            catch { }

            var pendingNote = isPending ? " (chờ Lưu & Đồng bộ)" : "";
            return $"{Path.GetFileName(path)} · {dims}{sizeStr}{pendingNote}";
        }
        catch
        {
            return Path.GetFileName(path);
        }
    }

    private static void UpdatePreviewCardOpacity(Border border, Color baseColor, double opacity)
    {
        border.Background = new SolidColorBrush(baseColor) { Opacity = opacity };
    }

    private static string GetSelectedTag(ComboBox box, string fallback)
    {
        if (box.SelectedItem is ComboBoxItem item && item.Tag is string tag)
            return tag;
        return fallback;
    }

    private static void SelectComboByTag(ComboBox box, string? tag)
    {
        foreach (var obj in box.Items)
        {
            if (obj is ComboBoxItem item && string.Equals(item.Tag?.ToString(), tag, StringComparison.OrdinalIgnoreCase))
            {
                box.SelectedItem = item;
                return;
            }
        }
        if (box.Items.Count > 0)
            box.SelectedIndex = 0;
    }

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
