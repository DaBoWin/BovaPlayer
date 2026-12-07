#ifndef RUNNER_WEBOX_JS_RUNTIME_H_
#define RUNNER_WEBOX_JS_RUNTIME_H_

#include <flutter/method_channel.h>
#include <windows.h>

#include <cstdint>
#include <map>
#include <memory>
#include <mutex>
#include <string>

class WeBoxJsRuntime {
 public:
  static constexpr UINT kWmWeBoxHttpComplete = WM_APP + 0x421;
  static constexpr UINT kWmWeBoxTimeoutCheck = WM_APP + 0x422;
  static constexpr UINT kWmWeBoxPromiseTasks = WM_APP + 0x423;

  explicit WeBoxJsRuntime(HWND owner_hwnd);
  ~WeBoxJsRuntime();

  void HandleMethodCall(
      const flutter::MethodCall<flutter::EncodableValue>& call,
      std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result);

  bool HandleWindowMessage(UINT message, WPARAM wparam, LPARAM lparam);
  void Dispose();

 private:
  struct Impl;
  std::unique_ptr<Impl> impl_;
};

#endif  // RUNNER_WEBOX_JS_RUNTIME_H_
