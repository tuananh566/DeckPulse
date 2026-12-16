using System.IO;
using System.Windows;
using System.Windows.Controls;
using System.Windows.Input;
using System.Windows.Media;
using System.Windows.Media.Imaging;
using DeckPulse.Companion.Services;
using Microsoft.Win32;

namespace DeckPulse.Companion.UI;

public partial class AppPickerWindow : Window
{
    public sealed class AppListItemViewModel
    {
        public InstalledAppItem Model { get; init; } = null!;
        public string Name => Model.Name;
        public string TargetExePath => Model.TargetExePath;
        public ImageSource? IconImage { get; init; }
    }

    private List<AppListItemViewModel> _allItems = new();
    public List<InstalledAppItem> SelectedApps { get; } = new();

    public AppPickerWindow()
    {
        InitializeComponent();
        Loaded += OnLoaded;
    }

    private async void OnLoaded(object sender, RoutedEventArgs e)
    {
        var scanned = await Task.Run(InstalledAppScannerService.ScanInstalledApps);
        _allItems = scanned
            .Select(a => new AppListItemViewModel
            {
                Model = a,
                IconImage = DecodeBase64Image(a.IconImageBase64)
            })
            .ToList();

        LoadingText.Visibility = Visibility.Collapsed;
        ApplyFilter();
    }

    private void OnSearchChanged(object sender, TextChangedEventArgs e) => ApplyFilter();

    private void ApplyFilter()
    {
        var query = SearchBox.Text.Trim();
        if (string.IsNullOrEmpty(query))
        {
            AppsList.ItemsSource = _allItems;
            return;
        }

        AppsList.ItemsSource = _allItems
            .Where(x => x.Name.Contains(query, StringComparison.OrdinalIgnoreCase))
            .ToList();
    }

    private void OnListDoubleClick(object sender, MouseButtonEventArgs e)
    {
        ConfirmSelection();
    }

    private void OnAddSelectedClick(object sender, RoutedEventArgs e)
    {
        ConfirmSelection();
    }

    private void ConfirmSelection()
    {
        SelectedApps.Clear();
        foreach (var item in AppsList.SelectedItems.OfType<AppListItemViewModel>())
            SelectedApps.Add(item.Model);

        if (SelectedApps.Count == 0)
        {
            MessageBox.Show(this, "Hãy chọn ít nhất 1 ứng dụng trong danh sách.", "DeckPulse", MessageBoxButton.OK, MessageBoxImage.Information);
            return;
        }

        DialogResult = true;
        Close();
    }

    private void OnBrowseFileClick(object sender, RoutedEventArgs e)
    {
        var dlg = new OpenFileDialog
        {
            Title = "Chọn file ứng dụng (.exe hoặc .lnk)",
            Filter = "Applications (*.exe;*.lnk)|*.exe;*.lnk|All files (*.*)|*.*",
            Multiselect = true
        };

        if (dlg.ShowDialog(this) != true) return;

        SelectedApps.Clear();
        foreach (var file in dlg.FileNames)
        {
            var resolved = InstalledAppScannerService.ResolveShortcutTarget(file);
            var iconSource = File.Exists(resolved) ? resolved : file;
            SelectedApps.Add(new InstalledAppItem
            {
                Name = Path.GetFileNameWithoutExtension(file),
                LaunchPath = file,
                TargetExePath = resolved,
                IconImageBase64 = InstalledAppScannerService.ExtractIconBase64(iconSource)
            });
        }

        if (SelectedApps.Count > 0)
        {
            DialogResult = true;
            Close();
        }
    }

    private void OnCancelClick(object sender, RoutedEventArgs e)
    {
        DialogResult = false;
        Close();
    }

    public static ImageSource? DecodeBase64Image(string? base64)
    {
        if (string.IsNullOrWhiteSpace(base64)) return null;
        try
        {
            var bytes = Convert.FromBase64String(base64);
            using var ms = new MemoryStream(bytes);
            var bmp = new BitmapImage();
            bmp.BeginInit();
            bmp.CacheOption = BitmapCacheOption.OnLoad;
            bmp.StreamSource = ms;
            bmp.EndInit();
            bmp.Freeze();
            return bmp;
        }
        catch
        {
            return null;
        }
    }
}
