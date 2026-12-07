#include "network_speed_channel.h"

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <winsock2.h>
#include <ws2tcpip.h>
#include <iphlpapi.h>
#include <windows.h>

#include <flutter/standard_method_codec.h>

#include <cstdint>
#include <memory>
#include <optional>

#ifdef _MSC_VER
#pragma comment(lib, "iphlpapi.lib")
#endif

#ifndef IF_TYPE_WWANPP
#define IF_TYPE_WWANPP 243
#endif
#ifndef IF_TYPE_WWANPP2
#define IF_TYPE_WWANPP2 244
#endif

namespace {

class WindowsNetworkSpeedSampler {
 public:
  WindowsNetworkSpeedSampler() {
    last_bytes_in_ = ReadTotalBytesIn();
    last_tick_ms_ = GetTickCount64();
  }

  // Machine-wide received bytes/sec across active Ethernet/Wi-Fi/WWAN
  // interfaces, matching the macOS `getifaddrs` network_speed channel contract.
  double SampleBytesPerSecond() {
    const ULONGLONG now_ms = GetTickCount64();
    const double elapsed_sec =
        static_cast<double>(now_ms - last_tick_ms_) / 1000.0;
    const auto total_bytes_in = ReadTotalBytesIn();
    if (elapsed_sec <= 0.05 || !total_bytes_in.has_value()) {
      return 0.0;
    }

    double speed = 0.0;
    if (last_bytes_in_.has_value() && *total_bytes_in >= *last_bytes_in_) {
      speed =
          static_cast<double>(*total_bytes_in - *last_bytes_in_) / elapsed_sec;
    }
    last_bytes_in_ = total_bytes_in;
    last_tick_ms_ = now_ms;
    return speed;
  }

 private:
  static std::optional<uint64_t> ReadTotalBytesIn() {
    PMIB_IF_TABLE2 table = nullptr;
    if (GetIfTable2(&table) != NO_ERROR || table == nullptr) {
      return std::nullopt;
    }

    uint64_t total_bytes_in = 0;
    for (ULONG i = 0; i < table->NumEntries; ++i) {
      const MIB_IF_ROW2& row = table->Table[i];
      if (row.OperStatus != IfOperStatusUp) continue;
      if (row.Type == IF_TYPE_SOFTWARE_LOOPBACK || row.Type == IF_TYPE_TUNNEL) {
        continue;
      }
      const bool is_network_nic =
          row.Type == IF_TYPE_ETHERNET_CSMACD ||
          row.Type == IF_TYPE_IEEE80211 ||
          row.Type == IF_TYPE_WWANPP ||
          row.Type == IF_TYPE_WWANPP2 ||
          row.InterfaceAndOperStatusFlags.HardwareInterface != 0;
      if (!is_network_nic) continue;
      total_bytes_in += static_cast<uint64_t>(row.InOctets);
    }

    FreeMibTable(table);
    return total_bytes_in;
  }

  std::optional<uint64_t> last_bytes_in_;
  ULONGLONG last_tick_ms_ = 0;
};

}  // namespace

std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
CreateNetworkSpeedChannel(flutter::BinaryMessenger* messenger) {
  auto channel =
      std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
          messenger,
          "com.bovaplayer/network_speed",
          &flutter::StandardMethodCodec::GetInstance());
  auto sampler = std::make_shared<WindowsNetworkSpeedSampler>();
  channel->SetMethodCallHandler(
      [sampler](
          const flutter::MethodCall<flutter::EncodableValue>& call,
          std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>
              result) {
        if (call.method_name() == "getNetworkSpeed") {
          result->Success(
              flutter::EncodableValue(sampler->SampleBytesPerSecond()));
          return;
        }
        result->NotImplemented();
      });
  return channel;
}
