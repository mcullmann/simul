#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <windows.h>

#include <algorithm>

#include "flutter_window.h"
#include "utils.h"

int APIENTRY wWinMain(_In_ HINSTANCE instance, _In_opt_ HINSTANCE prev,
                      _In_ wchar_t *command_line, _In_ int show_command) {
  // Attach to console when present (e.g., 'flutter run') or create a
  // new console when running with a debugger.
  if (!::AttachConsole(ATTACH_PARENT_PROCESS) && ::IsDebuggerPresent()) {
    CreateAndAttachConsole();
  }

  const std::vector<std::string> arguments = GetCommandLineArguments();
  const bool hidden =
      std::find(arguments.begin(), arguments.end(), "--hidden") !=
      arguments.end();

#ifdef NDEBUG
  // Zwei Simul auf denselben Daten kämen sich in die Quere. Ein zweiter Start
  // holt das Fenster des ersten nach vorn, der mit dem Rechner nicht einmal
  // das. Der Name gilt je angemeldetem Benutzer.
  const HANDLE only = ::CreateMutexW(nullptr, FALSE, L"Local\\app.simul.client");
  if (only && ::GetLastError() == ERROR_ALREADY_EXISTS) {
    if (!hidden) {
      ::AllowSetForegroundWindow(ASFW_ANY);
      ::PostMessage(HWND_BROADCAST, FlutterWindow::ShowMessage(), 0, 0);
    }
    return EXIT_SUCCESS;
  }
#endif

  // Initialize COM, so that it is available for use in the library and/or
  // plugins.
  ::CoInitializeEx(nullptr, COINIT_APARTMENTTHREADED);

  flutter::DartProject project(L"data");

  project.set_dart_entrypoint_arguments(arguments);

  FlutterWindow window(project, hidden);
  Win32Window::Point origin(10, 10);
  Win32Window::Size size(1280, 720);
  if (!window.Create(L"Simul", origin, size)) {
    return EXIT_FAILURE;
  }
  window.SetQuitOnClose(true);

  ::MSG msg;
  while (::GetMessage(&msg, nullptr, 0, 0)) {
    ::TranslateMessage(&msg);
    ::DispatchMessage(&msg);
  }

  ::CoUninitialize();
  return EXIT_SUCCESS;
}
