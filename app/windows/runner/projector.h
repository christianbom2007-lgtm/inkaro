#ifndef RUNNER_PROJECTOR_H_
#define RUNNER_PROJECTOR_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <windows.h>

#include <cstdint>
#include <memory>
#include <vector>

// Shows pages on a second screen while the window of the app shows something
// else.
class Projector {
 public:
  Projector(flutter::BinaryMessenger* messenger, HWND app);
  ~Projector();

  Projector(const Projector&) = delete;
  Projector& operator=(const Projector&) = delete;

  void ScreensChanged();

 private:
  flutter::EncodableValue ScreenSize() const;
  // The first screen the window of the app does not lie on.
  HMONITOR Second() const;
  bool Show(const flutter::EncodableMap& arguments);
  void Point(double x, double y);
  void Hide();
  void Paint(HWND window) const;
  // Where the page lies in the window.
  RECT Place(HWND window) const;

  static LRESULT CALLBACK WindowProc(HWND window, UINT message, WPARAM wparam,
                                     LPARAM lparam) noexcept;

  HWND app_;
  HWND window_ = nullptr;
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> channel_;
  std::vector<uint8_t> pixels_;
  int width_ = 0;
  int height_ = 0;
  double x_ = -1;
  double y_ = -1;
};

#endif  // RUNNER_PROJECTOR_H_
