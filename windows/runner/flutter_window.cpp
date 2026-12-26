#include "flutter_window.h"

#include <shobjidl.h>

#include <optional>
#include <string>

#include "flutter/generated_plugin_registrant.h"

namespace {

std::wstring Utf8ToWide(const std::string& input) {
  if (input.empty()) {
    return std::wstring();
  }
  const int length =
      ::MultiByteToWideChar(CP_UTF8, 0, input.c_str(), -1, nullptr, 0);
  if (length <= 1) {
    return std::wstring();
  }
  std::wstring output(static_cast<size_t>(length - 1), L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, input.c_str(), -1, output.data(), length);
  return output;
}

std::string WideToUtf8(const wchar_t* input) {
  if (input == nullptr || *input == L'\0') {
    return std::string();
  }
  const int length =
      ::WideCharToMultiByte(CP_UTF8, 0, input, -1, nullptr, 0, nullptr, nullptr);
  if (length <= 1) {
    return std::string();
  }
  std::string output(static_cast<size_t>(length - 1), '\0');
  ::WideCharToMultiByte(CP_UTF8, 0, input, -1, output.data(), length, nullptr,
                        nullptr);
  return output;
}

void HandlePickDirectory(
    HWND owner, const flutter::EncodableValue* arguments,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  IFileOpenDialog* dialog = nullptr;
  HRESULT hr = ::CoCreateInstance(CLSID_FileOpenDialog, nullptr,
                                  CLSCTX_INPROC_SERVER, IID_PPV_ARGS(&dialog));
  if (FAILED(hr) || dialog == nullptr) {
    result->Error("dialog_unavailable", "Failed to create folder picker dialog.");
    return;
  }

  DWORD options = 0;
  if (SUCCEEDED(dialog->GetOptions(&options))) {
    dialog->SetOptions(options | FOS_PICKFOLDERS | FOS_FORCEFILESYSTEM |
                       FOS_PATHMUSTEXIST);
  }
  dialog->SetTitle(L"选择媒体库根目录");

  if (const auto* map = std::get_if<flutter::EncodableMap>(arguments)) {
    const auto it = map->find(flutter::EncodableValue("initialDirectory"));
    if (it != map->end()) {
      if (const auto* initial_dir = std::get_if<std::string>(&it->second)) {
        const std::wstring wide_dir = Utf8ToWide(*initial_dir);
        if (!wide_dir.empty()) {
          IShellItem* initial_item = nullptr;
          if (SUCCEEDED(::SHCreateItemFromParsingName(
                  wide_dir.c_str(), nullptr, IID_PPV_ARGS(&initial_item))) &&
              initial_item != nullptr) {
            dialog->SetFolder(initial_item);
            initial_item->Release();
          }
        }
      }
    }
  }

  hr = dialog->Show(owner);
  if (SUCCEEDED(hr)) {
    IShellItem* item = nullptr;
    if (SUCCEEDED(dialog->GetResult(&item)) && item != nullptr) {
      PWSTR wide_path = nullptr;
      if (SUCCEEDED(item->GetDisplayName(SIGDN_FILESYSPATH, &wide_path)) &&
          wide_path != nullptr) {
        std::string utf8_path = WideToUtf8(wide_path);
        ::CoTaskMemFree(wide_path);
        item->Release();
        dialog->Release();
        result->Success(flutter::EncodableValue(std::move(utf8_path)));
        return;
      }
      item->Release();
    }
    dialog->Release();
    result->Error("dialog_failed", "Failed to read selected folder path.");
    return;
  }

  dialog->Release();
  if (hr == HRESULT_FROM_WIN32(ERROR_CANCELLED)) {
    result->Success(flutter::EncodableValue());
    return;
  }
  result->Error("dialog_failed", "Failed to show folder picker dialog.");
}

}  // namespace

UINT RegisterShowExistingWindowMessage() {
  return ::RegisterWindowMessageW(kShowExistingWindowMessageName);
}

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project),
      show_window_message_(RegisterShowExistingWindowMessage()) {}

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
  dialog_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(),
          "asmr_sync/native_dialog",
          &flutter::StandardMethodCodec::GetInstance());
  dialog_channel_->SetMethodCallHandler(
      [this](const flutter::MethodCall<flutter::EncodableValue>& call,
             std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
                 result) {
        if (call.method_name() == "pickDirectory") {
          HandlePickDirectory(GetHandle(), call.arguments(), std::move(result));
        } else if (call.method_name() == "setWindowTheme") {
          bool dark_mode = false;
          if (const auto* map =
                  std::get_if<flutter::EncodableMap>(call.arguments())) {
            const auto it = map->find(flutter::EncodableValue("darkMode"));
            if (it != map->end()) {
              if (const auto* value = std::get_if<bool>(&it->second)) {
                dark_mode = *value;
              }
            }
          }
          SetTheme(dark_mode);
          result->Success();
        } else {
          result->NotImplemented();
        }
      });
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
  dialog_channel_ = nullptr;
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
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

  if (show_window_message_ != 0 && message == show_window_message_) {
    if (!::IsWindowVisible(hwnd)) {
      ::ShowWindow(hwnd, SW_SHOW);
    }
    if (::IsIconic(hwnd)) {
      ::ShowWindow(hwnd, SW_RESTORE);
    }
    ::SetWindowPos(hwnd, HWND_TOPMOST, 0, 0, 0, 0,
                   SWP_NOMOVE | SWP_NOSIZE | SWP_SHOWWINDOW);
    ::SetWindowPos(hwnd, HWND_NOTOPMOST, 0, 0, 0, 0,
                   SWP_NOMOVE | SWP_NOSIZE | SWP_SHOWWINDOW);
    ::SetForegroundWindow(hwnd);
    return 0;
  }

  switch (message) {
    case WM_FONTCHANGE:
      flutter_controller_->engine()->ReloadSystemFonts();
      break;
  }

  return Win32Window::MessageHandler(hwnd, message, wparam, lparam);
}
