#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <memory>

#include "win32_window.h"

inline constexpr wchar_t kSingleInstanceMutexName[] =
    L"Local\\ASMRSync_SingleInstance_Mutex_v1";
inline constexpr wchar_t kShowExistingWindowMessageName[] =
    L"ASMRSync_ShowExistingWindow_v1";

UINT RegisterShowExistingWindowMessage();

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

  // Channel for native Windows dialogs such as folder selection.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
      dialog_channel_;

  UINT show_window_message_ = 0;
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
