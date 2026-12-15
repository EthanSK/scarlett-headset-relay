// The two exact headset connections share one explicit saved choice, never a fallback. — GPT-6.1 Sol
#pragma once
#include <string>
enum class RelayTarget { bluetooth,usb };
inline const char *targetKey(RelayTarget t){return t==RelayTarget::usb?"usb":"bluetooth";}
inline const char *targetName(RelayTarget t){return t==RelayTarget::usb?"EPOS BTD 900c":"EPOS IMPACT 500";}
// Builds bind to this Mac's outputs. Unit tests and discovery use synthetic endpoints.
#ifdef RELAY_LOCAL_DEVICES
#include "LocalDevices.hpp"
#else
inline constexpr char relayUSB[]="fixture-usb";
inline constexpr char relayBluetooth[]="02-00-00-00-00-AA:output";
#endif
inline constexpr const char *targetUID(RelayTarget t){return t==RelayTarget::usb?relayUSB:relayBluetooth;}
inline const char *targetTransport(RelayTarget t){return t==RelayTarget::usb?"USB":"Bluetooth";}
inline bool parseTarget(const std::string& value,RelayTarget& target){if(value=="usb")target=RelayTarget::usb;else if(value=="bluetooth")target=RelayTarget::bluetooth;else return false;return true;}
