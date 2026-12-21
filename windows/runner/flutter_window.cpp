#include "flutter_window.h"

#include <flutter/standard_method_codec.h>

#include <optional>
#include <string>
#include <vector>

#include "flutter/generated_plugin_registrant.h"

namespace {

std::string WideToUtf8(const wchar_t* wide) {
  if (!wide || wide[0] == L'\0') return "";
  int len = ::WideCharToMultiByte(CP_UTF8, 0, wide, -1, nullptr, 0, nullptr,
                                  nullptr);
  if (len <= 1) return "";
  std::string out(static_cast<size_t>(len - 1), '\0');
  ::WideCharToMultiByte(CP_UTF8, 0, wide, -1, out.data(), len, nullptr,
                        nullptr);
  return out;
}

std::string ReadWindowsUiFont() {
  NONCLIENTMETRICSW ncm{};
  ncm.cbSize = sizeof(ncm);
  if (::SystemParametersInfoW(SPI_GETNONCLIENTMETRICS, sizeof(ncm), &ncm, 0)) {
    std::string family = WideToUtf8(ncm.lfMessageFont.lfFaceName);
    if (!family.empty()) return family;
  }
  return "Segoe UI";
}

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project,
                             FlutterWindow* parent_window)
    : project_(project), parent_window_(parent_window) {}

FlutterWindow::~FlutterWindow() {}

bool FlutterWindow::OnCreate() {
  if (!Win32Window::OnCreate()) {
    return false;
  }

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
  SetupWindowControlsChannel();
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  flutter_controller_->engine()->SetNextFrameCallback([&]() {
    this->Show();
  });

  // Flutter can complete the first frame before the "show window" callback is
  // registered. The following call ensures a frame is pending to ensure the
  // window is shown. It is a no-op if the first frame hasn't completed yet.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  settings_window_.reset();
  window_controls_channel_.reset();
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

void FlutterWindow::OnWindowStateChanged() {
  if (!window_controls_channel_) return;
  window_controls_channel_->InvokeMethod(
      "onWindowStateChanged",
      std::make_unique<flutter::EncodableValue>(BuildCapabilitiesMap()));
}

void FlutterWindow::NotifySettingsChanged() {
  if (!window_controls_channel_) return;
  window_controls_channel_->InvokeMethod("onSettingsChanged", nullptr);
}

void FlutterWindow::OpenOrFocusSettingsWindow() {
  if (settings_window_ && settings_window_->GetHandle() != nullptr) {
    HWND existing = settings_window_->GetHandle();
    if (::IsIconic(existing)) {
      ::ShowWindow(existing, SW_RESTORE);
    }
    ::SetForegroundWindow(existing);
    return;
  }

  flutter::DartProject settings_project(L"data");
  settings_project.set_dart_entrypoint_arguments(
      std::vector<std::string>{"--window=settings"});
  settings_window_ =
      std::make_unique<FlutterWindow>(settings_project, this);
  settings_window_->SetMinimumSize(760, 520);
  Win32Window::Point origin(60, 60);
  Win32Window::Size size(860, 620);
  if (!settings_window_->Create(L"Settings — Smart Git Client", origin, size)) {
    settings_window_.reset();
  }
}

flutter::EncodableMap FlutterWindow::BuildCapabilitiesMap() const {
  HWND hwnd = const_cast<FlutterWindow*>(this)->GetHandle();
  bool is_maximized = hwnd != nullptr && ::IsZoomed(hwnd) != FALSE;
  bool is_focused = hwnd != nullptr && ::GetForegroundWindow() == hwnd;

  flutter::EncodableMap map;
  map[flutter::EncodableValue("platform")] = flutter::EncodableValue("windows");
  map[flutter::EncodableValue("desktopEnvironment")] =
      flutter::EncodableValue("Win32");
  map[flutter::EncodableValue("decorationLayout")] =
      flutter::EncodableValue(":minimize,maximize,close");
  map[flutter::EncodableValue("isMaximized")] =
      flutter::EncodableValue(is_maximized);
  map[flutter::EncodableValue("isFullScreen")] = flutter::EncodableValue(false);
  map[flutter::EncodableValue("isFocused")] =
      flutter::EncodableValue(is_focused);
  map[flutter::EncodableValue("systemUiFont")] =
      flutter::EncodableValue(ReadWindowsUiFont());
  map[flutter::EncodableValue("systemMonospaceFont")] =
      flutter::EncodableValue("Consolas");
  return map;
}

void FlutterWindow::SetupWindowControlsChannel() {
  window_controls_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(),
          "smart_git_client/window_controls",
          &flutter::StandardMethodCodec::GetInstance());

  window_controls_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        HWND hwnd = GetHandle();
        const std::string& method = call.method_name();

        if (method == "getWindowCapabilities") {
          result->Success(flutter::EncodableValue(BuildCapabilitiesMap()));
        } else if (method == "startDrag") {
          if (hwnd != nullptr) {
            ::ReleaseCapture();
            ::SendMessage(hwnd, WM_NCLBUTTONDOWN, HTCAPTION, 0);
          }
          result->Success();
        } else if (method == "startResize") {
          if (hwnd != nullptr && call.arguments() != nullptr &&
              std::holds_alternative<flutter::EncodableMap>(
                  *call.arguments())) {
            const auto& args =
                std::get<flutter::EncodableMap>(*call.arguments());
            auto it = args.find(flutter::EncodableValue("edge"));
            if (it != args.end() &&
                std::holds_alternative<std::string>(it->second)) {
              const auto& edge = std::get<std::string>(it->second);
              WPARAM ht = 0;
              if (edge == "top") ht = HTTOP;
              else if (edge == "bottom") ht = HTBOTTOM;
              else if (edge == "left") ht = HTLEFT;
              else if (edge == "right") ht = HTRIGHT;
              else if (edge == "topLeft") ht = HTTOPLEFT;
              else if (edge == "topRight") ht = HTTOPRIGHT;
              else if (edge == "bottomLeft") ht = HTBOTTOMLEFT;
              else if (edge == "bottomRight") ht = HTBOTTOMRIGHT;
              if (ht != 0) {
                ::ReleaseCapture();
                ::SendMessage(hwnd, WM_NCLBUTTONDOWN, ht, 0);
              }
            }
          }
          result->Success();
        } else if (method == "minimize") {
          if (hwnd != nullptr) {
            ::ShowWindow(hwnd, SW_MINIMIZE);
          }
          result->Success();
        } else if (method == "toggleMaximize") {
          if (hwnd != nullptr) {
            ::ShowWindow(hwnd, ::IsZoomed(hwnd) ? SW_RESTORE : SW_MAXIMIZE);
          }
          result->Success();
        } else if (method == "close") {
          if (hwnd != nullptr) {
            ::PostMessage(hwnd, WM_CLOSE, 0, 0);
          }
          result->Success();
        } else if (method == "setWindowBrightness") {
          if (call.arguments() != nullptr &&
              std::holds_alternative<flutter::EncodableMap>(
                  *call.arguments())) {
            const auto& args =
                std::get<flutter::EncodableMap>(*call.arguments());
            auto it = args.find(flutter::EncodableValue("isDark"));
            if (it != args.end() && std::holds_alternative<bool>(it->second)) {
              SetDarkMode(std::get<bool>(it->second));
            }
          }
          result->Success();
        } else if (method == "setNativeTrafficLightsVisible") {
          result->Success();
        } else if (method == "openSettingsWindow") {
          OpenOrFocusSettingsWindow();
          result->Success(flutter::EncodableValue(true));
        } else if (method == "notifySettingsChanged") {
          if (parent_window_ != nullptr) {
            parent_window_->NotifySettingsChanged();
          } else {
            NotifySettingsChanged();
          }
          result->Success();
        } else {
          result->NotImplemented();
        }
      });
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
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
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
