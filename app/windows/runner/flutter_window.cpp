#include "flutter_window.h"

#include <dwmapi.h>
#include <optional>

#include "flutter/generated_plugin_registrant.h"
#include <screen_retriever_windows/screen_retriever_windows_plugin_c_api.h>
#include <window_manager/window_manager_plugin.h>

FlutterWindow::FlutterWindow(const flutter::DartProject& project,
                             UINT bring_to_front_msg,
                             bool start_minimized,
                             bool transparent_frame)
    : project_(project),
      bring_to_front_msg_(bring_to_front_msg),
      start_minimized_(start_minimized),
      transparent_frame_(transparent_frame) {}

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
  if (transparent_frame_) {
    // Lean plugin registration for detached progress/standby windows: skip
    // tray, drag-and-drop OLE registration, and url_launcher.
    ScreenRetrieverWindowsPluginCApiRegisterWithRegistrar(
        flutter_controller_->engine()->GetRegistrarForPlugin(
            "ScreenRetrieverWindowsPluginCApi"));
    WindowManagerPluginRegisterWithRegistrar(
        flutter_controller_->engine()->GetRegistrarForPlugin(
            "WindowManagerPlugin"));
  } else {
    RegisterPlugins(flutter_controller_->engine());
  }
  SetChildContent(flutter_controller_->view()->GetNativeWindow());

  if (transparent_frame_) {
    MARGINS margins = {-1, -1, -1, -1};
    ::DwmExtendFrameIntoClientArea(GetHandle(), &margins);
  }

  if (!start_minimized_) {
    flutter_controller_->engine()->SetNextFrameCallback([&]() {
      this->Show();
    });
  }

  // Ensure a frame is scheduled so Dart finishes startup cleanly even when
  // launched minimized to the system tray.
  flutter_controller_->ForceRedraw();

  return true;
}

void FlutterWindow::OnDestroy() {
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  // Never block Windows shutdown/restart with a confirmation dialog or
  // prevent-close intercept.
  if (message == WM_QUERYENDSESSION) {
    return TRUE;
  }
  if (message == WM_ENDSESSION) {
    if (wparam) {
      ::ExitProcess(0);
    }
    return 0;
  }

  // Handle single-instance bring-to-front requests from a second launch.
  if (bring_to_front_msg_ != 0 && message == bring_to_front_msg_) {
    ::ShowWindow(hwnd, SW_SHOW);
    if (::IsIconic(hwnd)) {
      ::ShowWindow(hwnd, SW_RESTORE);
    }
    ::SetForegroundWindow(hwnd);
    ::BringWindowToTop(hwnd);
    return 0;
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
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
