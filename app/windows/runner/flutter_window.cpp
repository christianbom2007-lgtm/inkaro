#include "flutter_window.h"

#include <flutter/standard_method_codec.h>

#include <cmath>
#include <optional>
#include <variant>

#include "flutter/generated_plugin_registrant.h"

namespace {

// Where the window was when the app was closed the last time.
constexpr wchar_t kPlacementKey[] = L"Software\\Inkaro";
constexpr wchar_t kPlacementValue[] = L"Fenster";

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

FlutterWindow::~FlutterWindow() {
  // Clear the controller before its destruction can dispatch window messages.
  // Letting the member destructor do this leaves MessageHandler with a
  // controller whose native view is already being torn down.
  Destroy();
}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

  const bool maximize = RestorePlacement();
  RECT frame = GetClientArea();

  // The size here must match the window dimensions to avoid unnecessary surface
  // creation / destruction in the startup path.
  flutter_controller_ = std::make_unique<flutter::FlutterViewController>(
      frame.right - frame.left, frame.bottom - frame.top, project_);
  // Ensure that basic setup of the controller was successful.
  if (!flutter_controller_->engine() || !flutter_controller_->view()) {
    return false;
  }
  RegisterPlugins(flutter_controller_->engine());
  RegisterWindowChannel();
  projector_ = std::make_unique<Projector>(
      flutter_controller_->engine()->messenger(), GetHandle());
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([this, maximize]() {
    if (maximize && GetHandle()) {
      ShowWindow(GetHandle(), SW_MAXIMIZE);
    }
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

bool FlutterWindow::RestorePlacement() {
  WINDOWPLACEMENT placement = {};
  DWORD size = sizeof(placement);
  if (RegGetValue(HKEY_CURRENT_USER, kPlacementKey, kPlacementValue,
                  RRF_RT_REG_BINARY, nullptr, &placement,
                  &size) == ERROR_SUCCESS &&
      size == sizeof(placement) && placement.length == sizeof(placement)) {
    const bool maximize = placement.showCmd == SW_SHOWMAXIMIZED;
    placement.showCmd = SW_HIDE;
    placement.flags = 0;
    // Windows moves it back into view if that screen is not connected.
    SetWindowPlacement(GetHandle(), &placement);
    return maximize;
  }
  // The first start: the window has to fit on the screen.
  MONITORINFO monitor = {sizeof(monitor)};
  RECT window;
  if (!GetMonitorInfo(MonitorFromWindow(GetHandle(), MONITOR_DEFAULTTONEAREST),
                      &monitor) ||
      !GetWindowRect(GetHandle(), &window)) {
    return false;
  }
  const RECT& work = monitor.rcWork;
  const LONG width = window.right - window.left;
  const LONG height = window.bottom - window.top;
  if (width >= work.right - work.left || height >= work.bottom - work.top) {
    return true;
  }
  SetWindowPos(GetHandle(), nullptr,
               work.left + (work.right - work.left - width) / 2,
               work.top + (work.bottom - work.top - height) / 2, 0, 0,
               SWP_NOSIZE | SWP_NOZORDER | SWP_NOACTIVATE);
  return false;
}

void FlutterWindow::SavePlacement(HWND window) {
  WINDOWPLACEMENT placement = {sizeof(placement)};
  if (!GetWindowPlacement(window, &placement)) {
    return;
  }
  RECT now;
  MONITORINFO monitor = {sizeof(monitor)};
  if (placement.showCmd != SW_SHOWMAXIMIZED && GetWindowRect(window, &now) &&
      GetMonitorInfo(MonitorFromWindow(window, MONITOR_DEFAULTTONEAREST),
                     &monitor) &&
      EqualRect(&now, &monitor.rcMonitor)) {
    // Full screen is a state of its own, the size before that counts.
    return;
  }
  RegSetKeyValue(HKEY_CURRENT_USER, kPlacementKey, kPlacementValue, REG_BINARY,
                 &placement, sizeof(placement));
}

void FlutterWindow::OnDestroy() {
  window_channel_ = nullptr;
  projector_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();

  if (small_icon_) {
    DestroyIcon(small_icon_);
    small_icon_ = nullptr;
  }
  if (big_icon_) {
    DestroyIcon(big_icon_);
    big_icon_ = nullptr;
  }
}

void FlutterWindow::RegisterWindowChannel() {
  window_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(),
          "linwood.dev/butterfly/window",
          &flutter::StandardMethodCodec::GetInstance());
  window_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() != "setIcon") {
          result->NotImplemented();
          return;
        }
        const auto* arguments =
            std::get_if<flutter::EncodableMap>(call.arguments());
        const auto pixels =
            [arguments](const char* name) -> const std::vector<uint8_t>* {
          if (!arguments) {
            return nullptr;
          }
          const auto found = arguments->find(flutter::EncodableValue(name));
          return found == arguments->end()
                     ? nullptr
                     : std::get_if<std::vector<uint8_t>>(&found->second);
        };
        const auto* small_pixels = pixels("small");
        const auto* big_pixels = pixels("big");
        if (!small_pixels || !big_pixels ||
            !SetWindowIcon(*small_pixels, ICON_SMALL, &small_icon_) ||
            !SetWindowIcon(*big_pixels, ICON_BIG, &big_icon_)) {
          result->Error("icon", "The icon could not be created.");
          return;
        }
        result->Success();
      });
}

bool FlutterWindow::SetWindowIcon(const std::vector<uint8_t>& rgba,
                                  WPARAM kind, HICON* current) {
  const int size =
      static_cast<int>(std::lround(std::sqrt(rgba.size() / 4.0)));
  if (size <= 0 || rgba.size() != static_cast<size_t>(size) * size * 4) {
    return false;
  }
  BITMAPV5HEADER header = {};
  header.bV5Size = sizeof(header);
  header.bV5Width = size;
  header.bV5Height = -size;  // First row at the top.
  header.bV5Planes = 1;
  header.bV5BitCount = 32;
  header.bV5Compression = BI_BITFIELDS;
  header.bV5RedMask = 0x00FF0000;
  header.bV5GreenMask = 0x0000FF00;
  header.bV5BlueMask = 0x000000FF;
  header.bV5AlphaMask = 0xFF000000;
  void* bits = nullptr;
  HDC screen = GetDC(nullptr);
  HBITMAP color =
      CreateDIBSection(screen, reinterpret_cast<BITMAPINFO*>(&header),
                       DIB_RGB_COLORS, &bits, nullptr, 0);
  ReleaseDC(nullptr, screen);
  if (!color || !bits) {
    return false;
  }
  auto* target = static_cast<uint8_t*>(bits);
  for (size_t i = 0; i < rgba.size(); i += 4) {
    target[i] = rgba[i + 2];
    target[i + 1] = rgba[i + 1];
    target[i + 2] = rgba[i];
    target[i + 3] = rgba[i + 3];
  }
  HBITMAP mask = CreateBitmap(size, size, 1, 1, nullptr);
  ICONINFO info = {};
  info.fIcon = TRUE;
  info.hbmColor = color;
  info.hbmMask = mask;
  HICON icon = CreateIconIndirect(&info);
  DeleteObject(color);
  DeleteObject(mask);
  if (!icon) {
    return false;
  }
  SendMessage(GetHandle(), WM_SETICON, kind, reinterpret_cast<LPARAM>(icon));
  if (*current) {
    DestroyIcon(*current);
  }
  *current = icon;
  return true;
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (message == WM_DESTROY) {
    SavePlacement(hwnd);
  }

  // Give Flutter, including plugins, an opportunity to handle window messages.
  if (flutter_controller_) {
    std::optional<LRESULT> result =
        flutter_controller_->HandleTopLevelWindowProc(hwnd, message, wparam,
                                                      lparam);
    if (result) {
      return *result;
    }
  }

  switch (message) {
    case WM_DISPLAYCHANGE:
      if (projector_) {
        projector_->ScreensChanged();
      }
      break;
    case WM_FONTCHANGE:
      if (flutter_controller_) {
        flutter_controller_->engine()->ReloadSystemFonts();
      }
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
