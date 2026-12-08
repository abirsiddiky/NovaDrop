#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>

#include <memory>

#include "win32_window.h"

// A window that hosts the NovaDrop Flutter view and handles single-instance
// bring-to-front messages.
class FlutterWindow : public Win32Window {
 public:
  // Creates a new FlutterWindow hosting a Flutter view running |project|.
  explicit FlutterWindow(const flutter::DartProject& project,
                         UINT bring_to_front_msg = 0,
                         bool start_minimized = false,
                         bool transparent_frame = false);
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

  // Registered Win32 message used by a second launch to restore this window.
  UINT bring_to_front_msg_;

  // When true (e.g. --minimized at Windows startup), defer showing the window.
  bool start_minimized_;

  // When true (e.g. --progress), enable DWM per-pixel alpha for rounded corners.
  bool transparent_frame_;

  // The Flutter instance hosted by this window.
  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
