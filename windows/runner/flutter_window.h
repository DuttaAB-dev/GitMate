#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/encodable_value.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>

#include <memory>

#include "win32_window.h"

// A window that does nothing but host a Flutter view.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project,
                         FlutterWindow* parent_window = nullptr);
  virtual ~FlutterWindow();

  void NotifySettingsChanged();

 protected:
  // Win32Window:
  bool OnCreate() override;
  void OnDestroy() override;
  void OnWindowStateChanged() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam,
                         LPARAM const lparam) noexcept override;

 private:
  void SetupWindowControlsChannel();
  void OpenOrFocusSettingsWindow();
  flutter::EncodableMap BuildCapabilitiesMap() const;

  // The project to run.
  flutter::DartProject project_;

  // Optional parent window when acting as a secondary settings window.
  FlutterWindow* parent_window_ = nullptr;

  // Optional child settings window.
  std::unique_ptr<FlutterWindow> settings_window_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  // Method channel for CSD window controls.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      window_controls_channel_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
