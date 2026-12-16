# DeckPulse

**DeckPulse** là hệ thống Stream Deck + Hardware & Peripheral Dashboard thời gian thực dành cho **iPhone 7 Plus (iOS 15.8.8, chế độ Landscape cố định)** kết nối với **Laptop Windows (ASUS / G-Helper / ATK Hub)**.

## Kiến trúc tổng thể

```
┌─────────────────────────────────────────┐       Wi-Fi LAN / USB Tethering        ┌──────────────────────────────────────────┐
│     iPhone 7 Plus (iOS 15.8.8)          │ ◄──────── WebSocket (JSON) ──────────► │   Windows PC Companion (C# .NET 7)       │
│     Native SwiftUI App (Landscape)      │       mDNS (_deckpulse._tcp)           │   System Tray + Visual Layout Editor     │
│                                         │       Pairing Token + QR Code          │                                          │
│  • Stream Deck Grid (Pages & Macros)    │                                        │  • LibreHardwareMonitor (CPU/GPU/RAM/Bat)│
│  • PC Status Bar (CPU/GPU/RAM/Disk/Bat) │                                        │  • WinRT SMTC (Now Playing + Album Art)  │
│  • Media Player + Per-App Volume Mixer  │                                        │  • CoreAudio (Master & Per-App Volume)   │
│  • G-Helper (Mode & Charge Limit)       │                                        │  • G-Helper Bridge (config + hotkeys/UI) │
│  • ATK Hub (Mouse Bat, DPI, Polling)    │                                        │  • ATK Mouse Bridge (HID + Hub config)   │
└─────────────────────────────────────────┘                                        └──────────────────────────────────────────┘
```

## Cấu trúc thư mục

- `windows-companion/`: Ứng dụng Windows System Tray (C# .NET 7 WPF + WinForms Tray + WebSocket Server).
- `ios-app/`: Ứng dụng Native iOS (SwiftUI, target iOS 15.0+, XcodeGen `project.yml`).
- `.github/workflows/build-ios.yml`: Workflow GitHub Actions tự động build file `DeckPulse.ipa` (unsigned) để cài qua Sideloadly / AltStore / TrollStore từ Windows.
- `shared/protocol.md`: Đặc tả giao thức WebSocket JSON giữa iPhone và PC.

## Hướng dẫn nhanh

### 1. Chạy PC Companion trên Windows
```powershell
cd windows-companion\DeckPulse.Companion
dotnet run
```
Hoặc build thành 1 file `.exe` duy nhất (đã gắn UAC manifest tự động yêu cầu quyền Administrator để đọc đầy đủ cảm biến nhiệt độ CPU/GPU và gửi phím tắt/Smart Focus tới ứng dụng quyền Admin):
```powershell
dotnet publish -c Release -r win-x64 --self-contained false -o ..\publish
```
File chạy nằm tại `windows-companion\publish\DeckPulse.Companion.exe`.

### 2. Build file `.ipa` cho iPhone 7 Plus từ Windows
1. Push repo này lên GitHub.
2. Vào tab **Actions** → chọn workflow **Build iOS IPA** → bấm **Run workflow** (hoặc tự động chạy khi push).
3. Tải artifact `DeckPulse-ipa` về máy Windows.
4. Dùng **Sideloadly**, **AltStore**, hoặc **TrollStore** để cài `DeckPulse.ipa` lên iPhone 7 Plus (iOS 15.8.8).

### 3. Kết nối iPhone với PC
1. Mở **DeckPulse** trên Windows (biểu tượng ở System Tray) → chọn **Hiển thị mã QR ghép nối**.
2. Nếu Windows Firewall hiện bảng hỏi quyền mạng, chọn **Allow** (Private & Public) cho cổng TCP `51820` để dùng được cả qua Wi-Fi LAN lẫn USB Hotspot.
3. Mở **DeckPulse** trên iPhone (đặt ngang) → bấm **Quét mã QR từ PC Companion** (hoặc chọn PC tự tìm thấy qua mDNS).
4. Từ các lần sau, iPhone sẽ tự động kết nối lại bằng token đã lưu.

### Lưu ý về G-Helper & ATK Hub
- **G-Helper**: Đọc trạng thái trực tiếp từ `%AppData%\GHelper\config.json`. Khi đổi Performance Mode (`Silent`/`Balanced`/`Turbo`) hoặc Charge Limit (`60%`/`80%`/`100%`) từ iPhone, DeckPulse cập nhật `config.json` và khởi động lại G-Helper để áp dụng thiết lập ACPI/WMI ngay lập tức.
- **ATK Hub**: Kết hợp phát hiện HID không độc chiếm (`HidSharp`) với đọc file cấu hình/cache tại `%AppData%\ATK HUB`, `%LocalAppData%\ATK HUB`, `%AppData%\VGN HUB` để hiển thị pin, DPI, Polling Rate mà không xung đột khóa thiết bị với phần mềm ATK Hub.

