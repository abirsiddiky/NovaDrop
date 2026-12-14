#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <shobjidl.h>
#include <windows.h>

#include <string>
#include <vector>

#include "flutter_window.h"
#include "utils.h"

namespace {

constexpr wchar_t kSingleInstanceMutexName[] =
    L"Local\\NovaDrop_UI_SingleInstance";
constexpr wchar_t kBringToFrontMessageName[] = L"NovaDrop_UI_BringToFront";

struct FindWindowPayload {
  HWND found = nullptr;
};

BOOL CALLBACK FindExistingNovaDropWindow(HWND hwnd, LPARAM lparam) {
  auto* payload = reinterpret_cast<FindWindowPayload*>(lparam);
  wchar_t class_name[128] = {0};
  if (::GetClassNameW(hwnd, class_name, 128) == 0) {
    return TRUE;
  }
  if (::wcscmp(class_name, L"FLUTTER_RUNNER_WIN32_WINDOW") != 0) {
    return TRUE;
  }
  wchar_t title[128] = {0};
  ::GetWindowTextW(hwnd, title, 128);
  if (::wcscmp(title, L"NovaDrop") == 0 ||
      ::wcscmp(title, L"novadrop_ui") == 0) {
    payload->found = hwnd;
    return FALSE;
  }
  return TRUE;
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Set explicit AppUserModelID before any window is created so taskbar
  // grouping, pinning, and shortcuts share NovaDrop's icon and identity.
  ::SetCurrentProcessExplicitAppUserModelID(L"NovaDrop.Desktop");

  std::vector<std::string> command_line_arguments = GetCommandLineArguments();
  bool start_minimized = false;
  bool is_progress_window = false;
  bool is_progress_standby = false;
  for (const auto& arg : command_line_arguments) {
    if (arg == "--minimized") {
      start_minimized = true;
    } else if (arg == "--progress-standby") {
      is_progress_window = true;
      is_progress_standby = true;
    } else if (arg == "--progress" ||
               arg.rfind("--progress=", 0) == 0) {
      is_progress_window = true;
    }
  }

  const UINT bring_to_front_msg =
      is_progress_window
          ? 0
          : ::RegisterWindowMessageW(kBringToFrontMessageName);

  // Enforce single UI instance for the main window ONLY.
  // Progress windows (--progress <id>) run as independent lightweight processes.
  HANDLE single_instance_mutex = nullptr;
  if (!is_progress_window) {
    single_instance_mutex =
        ::CreateMutexW(nullptr, TRUE, kSingleInstanceMutexName);
    if (single_instance_mutex != nullptr &&
        ::GetLastError() == ERROR_ALREADY_EXISTS) {
      FindWindowPayload payload;
      ::EnumWindows(FindExistingNovaDropWindow,
                    reinterpret_cast<LPARAM>(&payload));
      if (payload.found != nullptr) {
        DWORD target_pid = 0;
        ::GetWindowThreadProcessId(payload.found, &target_pid);
        if (target_pid != 0) {
          ::AllowSetForegroundWindow(target_pid);
        }
        ::PostMessageW(payload.found, bring_to_front_msg, 0, 0);
      }
      ::CloseHandle(single_instance_mutex);
      return EXIT_SUCCESS;
    }
  }

  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");
  project.set_dart_entrypoint_arguments(std::move(command_line_arguments));

  FlutterWindow window(
      project, bring_to_front_msg,
      (is_progress_window || is_progress_standby) ? true : start_minimized,
      is_progress_window);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size = is_progress_window
                               ? Win32Window::Size(584, 696)
                               : Win32Window::Size(1180, 720);
  if (!window.Create(L"NovaDrop", origin, size)) {
    if (single_instance_mutex != nullptr) {
      ::CloseHandle(single_instance_mutex);
    }
    ::CoUninitialize();
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  if (single_instance_mutex != nullptr) {
    ::ReleaseMutex(single_instance_mutex);
    ::CloseHandle(single_instance_mutex);
  }
  ::CoUninitialize();
  return EXIT_SUCCESS;
}
