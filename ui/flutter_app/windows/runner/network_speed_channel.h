#ifndef RUNNER_NETWORK_SPEED_CHANNEL_H_
#define RUNNER_NETWORK_SPEED_CHANNEL_H_

#include <flutter/binary_messenger.h>
#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>

#include <memory>

// Registers the `com.bovaplayer/network_speed` channel on the given Flutter
// engine messenger (main window or detached player sub-window). Returns the
// owning channel handle that must stay alive with the engine.
std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>>
CreateNetworkSpeedChannel(flutter::BinaryMessenger* messenger);

#endif  // RUNNER_NETWORK_SPEED_CHANNEL_H_
