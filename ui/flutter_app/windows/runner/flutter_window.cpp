#include "flutter_window.h"

#include <iostream>
#include <mutex>
#include <optional>
#include <vector>

#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <desktop_multi_window/desktop_multi_window_plugin.h>

#include "flutter/generated_plugin_registrant.h"
#include "network_speed_channel.h"

namespace {

std::mutex g_subwindow_channels_mutex;
std::vector<std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>>
    g_subwindow_channels;

}  // namespace

FlutterWindow::FlutterWindow(const flutter::DartProject& project)
    : project_(project) {}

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
  window_control_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(),
          "bovaplayer/window_control",
          &flutter::StandardMethodCodec::GetInstance());
  window_control_channel_->SetMethodCallHandler(
      [this](const auto& call, auto result) {
        if (call.method_name() == "reactivateFlutterView") {
          auto hwnd = GetHandle();
          auto child = flutter_controller_->view()->GetNativeWindow();
          std::cout << "[Runner] reactivateFlutterView hwnd=" << hwnd
                    << " child=" << child << std::endl;
          if (hwnd) {
            SetActiveWindow(hwnd);
            SetForegroundWindow(hwnd);
            BringWindowToTop(hwnd);
          }
          if (child) {
            SetFocus(child);
            SetActiveWindow(child);
          }
          result->Success();
          return;
        }
        result->NotImplemented();
      });
  webox_js_runtime_ = std::make_unique<WeBoxJsRuntime>(GetHandle());
  webox_js_channel_ =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          flutter_controller_->engine()->messenger(),
          "com.bovaplayer/webox_js",
          &flutter::StandardMethodCodec::GetInstance());
  webox_js_channel_->SetMethodCallHandler(
      [this](const auto& call, auto result) {
        if (webox_js_runtime_) {
          webox_js_runtime_->HandleMethodCall(call, std::move(result));
        } else {
          result->Error("DISPOSED", "WeBoxJsRuntime unavailable");
        }
      });
  network_speed_channel_ =
      CreateNetworkSpeedChannel(flutter_controller_->engine()->messenger());
  RegisterPlugins(flutter_controller_->engine());
  DesktopMultiWindowSetWindowCreatedCallback([](void *controller) {
    auto *flutter_view_controller =
        reinterpret_cast<flutter::FlutterViewController *>(controller);
    auto *registry = flutter_view_controller->engine();
    RegisterPlugins(registry);
    auto speed_channel = CreateNetworkSpeedChannel(registry->messenger());
    std::lock_guard<std::mutex> lock(g_subwindow_channels_mutex);
    g_subwindow_channels.push_back(std::move(speed_channel));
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
  if (network_speed_channel_) {
    network_speed_channel_.reset();
  }
  {
    std::lock_guard<std::mutex> lock(g_subwindow_channels_mutex);
    g_subwindow_channels.clear();
  }
  if (webox_js_channel_) {
    webox_js_channel_.reset();
  }
  if (webox_js_runtime_) {
    webox_js_runtime_->Dispose();
    webox_js_runtime_.reset();
  }
  if (window_control_channel_) {
    window_control_channel_.reset();
  }
  if (flutter_controller_) {
    flutter_controller_ = nullptr;
  }

  Win32Window::OnDestroy();
}

LRESULT
FlutterWindow::MessageHandler(HWND hwnd, UINT const message,
                              WPARAM const wparam,
                              LPARAM const lparam) noexcept {
  if (webox_js_runtime_ &&
      webox_js_runtime_->HandleWindowMessage(message, wparam, lparam)) {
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
