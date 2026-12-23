#include "projector.h"

#include <flutter/standard_method_codec.h>

#include <algorithm>
#include <string>
#include <utility>
#include <variant>

namespace {

constexpr wchar_t kClassName[] = L"INKARO_BEAMER";

struct Search {
  HMONITOR own;
  HMONITOR found;
};

BOOL CALLBACK FindOther(HMONITOR monitor, HDC, LPRECT, LPARAM data) {
  auto* search = reinterpret_cast<Search*>(data);
  if (monitor == search->own) {
    return TRUE;
  }
  search->found = monitor;
  return FALSE;
}

const flutter::EncodableValue* Find(const flutter::EncodableMap& map,
                                    const char* name) {
  const auto found = map.find(flutter::EncodableValue(name));
  return found == map.end() ? nullptr : &found->second;
}

void Dot(HDC target, int x, int y, int radius, COLORREF color) {
  HBRUSH brush = CreateSolidBrush(color);
  HGDIOBJ old_brush = SelectObject(target, brush);
  HGDIOBJ old_pen = SelectObject(target, GetStockObject(NULL_PEN));
  Ellipse(target, x - radius, y - radius, x + radius, y + radius);
  SelectObject(target, old_pen);
  SelectObject(target, old_brush);
  DeleteObject(brush);
}

}  // namespace

Projector::Projector(flutter::BinaryMessenger* messenger, HWND app)
    : app_(app) {
  channel_ = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, "inkaro/beamer",
      &flutter::StandardMethodCodec::GetInstance());
  channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        const auto* arguments =
            std::get_if<flutter::EncodableMap>(call.arguments());
        if (call.method_name() == "screen") {
          result->Success(ScreenSize());
        } else if (call.method_name() == "show") {
          result->Success(
              flutter::EncodableValue(arguments && Show(*arguments)));
        } else if (call.method_name() == "point") {
          const auto* x =
              arguments ? Find(*arguments, "x") : nullptr;
          const auto* y =
              arguments ? Find(*arguments, "y") : nullptr;
          const auto* left = x ? std::get_if<double>(x) : nullptr;
          const auto* top = y ? std::get_if<double>(y) : nullptr;
          Point(left ? *left : -1, top ? *top : -1);
          result->Success();
        } else if (call.method_name() == "close") {
          Hide();
          result->Success();
        } else {
          result->NotImplemented();
        }
      });
}

Projector::~Projector() {
  channel_->SetMethodCallHandler(nullptr);
  Hide();
}

HMONITOR Projector::Second() const {
  Search search = {MonitorFromWindow(app_, MONITOR_DEFAULTTONEAREST), nullptr};
  EnumDisplayMonitors(nullptr, nullptr, FindOther,
                      reinterpret_cast<LPARAM>(&search));
  return search.found;
}

flutter::EncodableValue Projector::ScreenSize() const {
  MONITORINFO info = {sizeof(info)};
  HMONITOR monitor = Second();
  if (!monitor || !GetMonitorInfo(monitor, &info)) {
    return flutter::EncodableValue();
  }
  return flutter::EncodableValue(flutter::EncodableMap{
      {flutter::EncodableValue("width"),
       flutter::EncodableValue(
           static_cast<int32_t>(info.rcMonitor.right - info.rcMonitor.left))},
      {flutter::EncodableValue("height"),
       flutter::EncodableValue(
           static_cast<int32_t>(info.rcMonitor.bottom - info.rcMonitor.top))},
  });
}

void Projector::ScreensChanged() {
  if (window_ && !Second()) {
    Hide();
  }
  channel_->InvokeMethod(
      "changed", std::make_unique<flutter::EncodableValue>(ScreenSize()));
}

bool Projector::Show(const flutter::EncodableMap& arguments) {
  const auto* bytes_value = Find(arguments, "pixels");
  const auto* width_value = Find(arguments, "width");
  const auto* height_value = Find(arguments, "height");
  const auto* bytes =
      bytes_value ? std::get_if<std::vector<uint8_t>>(bytes_value) : nullptr;
  const auto* width = width_value ? std::get_if<int32_t>(width_value) : nullptr;
  const auto* height =
      height_value ? std::get_if<int32_t>(height_value) : nullptr;
  if (!bytes || !width || !height || *width <= 0 || *height <= 0 ||
      bytes->size() != static_cast<size_t>(*width) *
                           static_cast<size_t>(*height) * 4) {
    return false;
  }
  MONITORINFO info = {sizeof(info)};
  HMONITOR monitor = Second();
  if (!monitor || !GetMonitorInfo(monitor, &info)) {
    Hide();
    return false;
  }
  // Windows wants blue first.
  std::vector<uint8_t> pixels(*bytes);
  for (size_t i = 0; i < pixels.size(); i += 4) {
    std::swap(pixels[i], pixels[i + 2]);
  }
  pixels_ = std::move(pixels);
  width_ = *width;
  height_ = *height;

  if (!window_) {
    WNDCLASS window_class = {};
    window_class.lpfnWndProc = WindowProc;
    window_class.hInstance = GetModuleHandle(nullptr);
    window_class.lpszClassName = kClassName;
    window_class.hbrBackground =
        static_cast<HBRUSH>(GetStockObject(BLACK_BRUSH));
    // Registering it a second time fails, which does no harm.
    RegisterClass(&window_class);
    // Never takes the keyboard away from the app.
    window_ = CreateWindowEx(
        WS_EX_NOACTIVATE | WS_EX_TOOLWINDOW | WS_EX_TOPMOST, kClassName,
        L"Inkaro", WS_POPUP, 0, 0, 1, 1, nullptr, nullptr,
        window_class.hInstance, this);
    if (!window_) {
      return false;
    }
  }
  const RECT& area = info.rcMonitor;
  SetWindowPos(window_, HWND_TOPMOST, area.left, area.top,
               area.right - area.left, area.bottom - area.top,
               SWP_NOACTIVATE | SWP_SHOWWINDOW);
  InvalidateRect(window_, nullptr, FALSE);
  return true;
}

void Projector::Point(double x, double y) {
  x_ = x;
  y_ = y;
  if (window_) {
    InvalidateRect(window_, nullptr, FALSE);
  }
}

void Projector::Hide() {
  if (window_) {
    HWND window = window_;
    window_ = nullptr;
    DestroyWindow(window);
  }
  pixels_.clear();
  pixels_.shrink_to_fit();
  x_ = y_ = -1;
}

RECT Projector::Place(HWND window) const {
  RECT client;
  GetClientRect(window, &client);
  const double scale =
      std::min(client.right / static_cast<double>(width_),
               client.bottom / static_cast<double>(height_));
  const int width = static_cast<int>(width_ * scale);
  const int height = static_cast<int>(height_ * scale);
  const int left = (client.right - width) / 2;
  const int top = (client.bottom - height) / 2;
  return {left, top, left + width, top + height};
}

void Projector::Paint(HWND window) const {
  PAINTSTRUCT paint;
  HDC screen = BeginPaint(window, &paint);
  RECT client;
  GetClientRect(window, &client);
  // Drawn aside first, or the dot would flicker.
  HDC target = CreateCompatibleDC(screen);
  HBITMAP bitmap =
      CreateCompatibleBitmap(screen, client.right, client.bottom);
  HGDIOBJ old = SelectObject(target, bitmap);
  FillRect(target, &client, static_cast<HBRUSH>(GetStockObject(BLACK_BRUSH)));
  if (width_ > 0 && !pixels_.empty()) {
    BITMAPINFO info = {};
    info.bmiHeader.biSize = sizeof(info.bmiHeader);
    info.bmiHeader.biWidth = width_;
    info.bmiHeader.biHeight = -height_;  // First row at the top.
    info.bmiHeader.biPlanes = 1;
    info.bmiHeader.biBitCount = 32;
    info.bmiHeader.biCompression = BI_RGB;
    const RECT place = Place(window);
    SetStretchBltMode(target, HALFTONE);
    SetBrushOrgEx(target, 0, 0, nullptr);
    StretchDIBits(target, place.left, place.top, place.right - place.left,
                  place.bottom - place.top, 0, 0, width_, height_,
                  pixels_.data(), &info, DIB_RGB_COLORS, SRCCOPY);
    if (x_ >= 0 && y_ >= 0) {
      const int radius = std::max<int>(4, client.bottom / 90);
      Dot(target, place.left + static_cast<int>(x_ * (place.right - place.left)),
          place.top + static_cast<int>(y_ * (place.bottom - place.top)), radius,
          RGB(255, 59, 48));
    }
  }
  BitBlt(screen, 0, 0, client.right, client.bottom, target, 0, 0, SRCCOPY);
  SelectObject(target, old);
  DeleteObject(bitmap);
  DeleteDC(target);
  EndPaint(window, &paint);
}

LRESULT CALLBACK Projector::WindowProc(HWND window, UINT message,
                                       WPARAM wparam,
                                       LPARAM lparam) noexcept {
  if (message == WM_NCCREATE) {
    const auto* create = reinterpret_cast<CREATESTRUCT*>(lparam);
    SetWindowLongPtr(window, GWLP_USERDATA,
                     reinterpret_cast<LONG_PTR>(create->lpCreateParams));
  }
  auto* projector = reinterpret_cast<Projector*>(
      GetWindowLongPtr(window, GWLP_USERDATA));
  switch (message) {
    case WM_PAINT:
      if (projector) {
        projector->Paint(window);
        return 0;
      }
      break;
    case WM_ERASEBKGND:
      return 1;
    case WM_CLOSE:
      // Only the app itself ends the talk.
      return 0;
  }
  return DefWindowProc(window, message, wparam, lparam);
}
