#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>

#include <cstdint>
#include <memory>
#include <vector>

#include "projector.h"
#include "win32_window.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project);
  virtual ~FlutterWindow();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  // The project to run.
  flutter::DartProject project_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // Receives the symbol of the window in the colour the person chose.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      window_channel_;
  std::unique_ptr<Projector> projector_;
  HICON small_icon_ = nullptr;
  HICON big_icon_ = nullptr;

  // Puts the window where it was the last time. Returns whether it should fill
  // the screen once there is something to show.
  bool RestorePlacement();
  static void SavePlacement(HWND window);

  void RegisterWindowChannel();
  bool SetWindowIcon(const std::vector<uint8_t>& rgba, WPARAM kind,
                     HICON* current);
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
