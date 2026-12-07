#include "webox_js_runtime.h"

#include <bcrypt.h>
#include <flutter/standard_method_codec.h>
#include <shlwapi.h>
#include <winhttp.h>

#include <algorithm>
#include <atomic>
#include <chrono>
#include <cstdio>
#include <cstring>
#include <deque>
#include <functional>
#include <thread>
#include <variant>
#include <vector>

#pragma comment(lib, "bcrypt.lib")
#pragma comment(lib, "shlwapi.lib")
#pragma comment(lib, "winhttp.lib")

namespace {

// Minimal ChakraCore (chakra.dll) ABI definitions — ships in Windows 10/11 System32.
using JsRuntimeHandle = void*;
using JsContextRef = void*;
using JsValueRef = void*;
using JsPropertyIdRef = void*;

enum JsRuntimeAttributes : unsigned int {
  JsRuntimeAttributeNone = 0x00000000,
};

enum JsValueType : int {
  JsUndefined = 0,
  JsNull = 1,
  JsNumber = 2,
  JsString = 3,
  JsBoolean = 4,
  JsObject = 5,
  JsFunction = 6,
  JsError = 7,
  JsArray = 8,
};

using JsNativeFunction = JsValueRef(CALLBACK*)(
    JsValueRef callee,
    bool is_construct_call,
    JsValueRef* arguments,
    unsigned short argument_count,
    void* callback_state);

using FnJsCreateRuntime = unsigned int(WINAPI*)(JsRuntimeAttributes, void*, JsRuntimeHandle*);
using FnJsDisposeRuntime = unsigned int(WINAPI*)(JsRuntimeHandle);
using FnJsCreateContext = unsigned int(WINAPI*)(JsRuntimeHandle, JsContextRef*);
using FnJsSetCurrentContext = unsigned int(WINAPI*)(JsContextRef);
using FnJsGetCurrentContext = unsigned int(WINAPI*)(JsContextRef*);
using JsPromiseContinuationCallback = void(CALLBACK*)(JsValueRef, void*);
using FnJsSetPromiseContinuationCallback = unsigned int(WINAPI*)(JsPromiseContinuationCallback, void*);
using FnJsGetGlobalObject = unsigned int(WINAPI*)(JsValueRef*);
using FnJsGetPropertyIdFromName = unsigned int(WINAPI*)(const wchar_t*, JsPropertyIdRef*);
using FnJsGetProperty = unsigned int(WINAPI*)(JsValueRef, JsPropertyIdRef, JsValueRef*);
using FnJsSetProperty = unsigned int(WINAPI*)(JsValueRef, JsPropertyIdRef, JsValueRef, bool);
using FnJsGetOwnPropertyNames = unsigned int(WINAPI*)(JsValueRef, JsValueRef*);
using FnJsGetIndexedProperty = unsigned int(WINAPI*)(JsValueRef, JsValueRef, JsValueRef*);
using FnJsGetValueType = unsigned int(WINAPI*)(JsValueRef, JsValueType*);
using FnJsCreateFunction = unsigned int(WINAPI*)(JsNativeFunction, void*, JsValueRef*);
using FnJsPointerToString = unsigned int(WINAPI*)(const wchar_t*, size_t, JsValueRef*);
using FnJsStringToPointer = unsigned int(WINAPI*)(JsValueRef, const wchar_t**, size_t*);
using FnJsConvertValueToString = unsigned int(WINAPI*)(JsValueRef, JsValueRef*);
using FnJsNumberToInt = unsigned int(WINAPI*)(JsValueRef, int*);
using FnJsIntToNumber = unsigned int(WINAPI*)(int, JsValueRef*);
using FnJsBooleanToBool = unsigned int(WINAPI*)(JsValueRef, bool*);
using FnJsGetUndefinedValue = unsigned int(WINAPI*)(JsValueRef*);
using FnJsRunScript = unsigned int(WINAPI*)(const wchar_t*, uintptr_t, const wchar_t*, JsValueRef*);
using FnJsCallFunction = unsigned int(WINAPI*)(JsValueRef, JsValueRef*, unsigned short, JsValueRef*);
using FnJsGetAndClearException = unsigned int(WINAPI*)(JsValueRef*);
using FnJsAddRef = unsigned int(WINAPI*)(JsValueRef, unsigned int*);
using FnJsRelease = unsigned int(WINAPI*)(JsValueRef, unsigned int*);

struct ChakraApi {
  HMODULE module = nullptr;
  FnJsCreateRuntime create_runtime = nullptr;
  FnJsDisposeRuntime dispose_runtime = nullptr;
  FnJsCreateContext create_context = nullptr;
  FnJsSetCurrentContext set_current_context = nullptr;
  FnJsGetCurrentContext get_current_context = nullptr;
  FnJsSetPromiseContinuationCallback set_promise_continuation = nullptr;
  FnJsGetGlobalObject get_global = nullptr;
  FnJsGetPropertyIdFromName get_prop_id = nullptr;
  FnJsGetProperty get_prop = nullptr;
  FnJsSetProperty set_prop = nullptr;
  FnJsGetOwnPropertyNames get_own_prop_names = nullptr;
  FnJsGetIndexedProperty get_indexed_prop = nullptr;
  FnJsGetValueType get_type = nullptr;
  FnJsCreateFunction create_fn = nullptr;
  FnJsPointerToString ptr_to_str = nullptr;
  FnJsStringToPointer str_to_ptr = nullptr;
  FnJsConvertValueToString to_str = nullptr;
  FnJsNumberToInt num_to_int = nullptr;
  FnJsIntToNumber int_to_num = nullptr;
  FnJsBooleanToBool bool_to_bool = nullptr;
  FnJsGetUndefinedValue get_undef = nullptr;
  FnJsRunScript run_script = nullptr;
  FnJsCallFunction call_fn = nullptr;
  FnJsGetAndClearException get_exception = nullptr;
  FnJsAddRef add_ref = nullptr;
  FnJsRelease release = nullptr;

  bool Load() {
    if (module) return true;
    module = LoadLibraryW(L"chakra.dll");
    if (!module) return false;
#define LOAD_SYM(field, name)                                        \
  field = reinterpret_cast<decltype(field)>(GetProcAddress(module, name)); \
  if (!field) return false;
    LOAD_SYM(create_runtime, "JsCreateRuntime");
    LOAD_SYM(dispose_runtime, "JsDisposeRuntime");
    LOAD_SYM(create_context, "JsCreateContext");
    LOAD_SYM(set_current_context, "JsSetCurrentContext");
    LOAD_SYM(get_current_context, "JsGetCurrentContext");
    LOAD_SYM(set_promise_continuation, "JsSetPromiseContinuationCallback");
    LOAD_SYM(get_global, "JsGetGlobalObject");
    LOAD_SYM(get_prop_id, "JsGetPropertyIdFromName");
    LOAD_SYM(get_prop, "JsGetProperty");
    LOAD_SYM(set_prop, "JsSetProperty");
    LOAD_SYM(get_own_prop_names, "JsGetOwnPropertyNames");
    LOAD_SYM(get_indexed_prop, "JsGetIndexedProperty");
    LOAD_SYM(get_type, "JsGetValueType");
    LOAD_SYM(create_fn, "JsCreateFunction");
    LOAD_SYM(ptr_to_str, "JsPointerToString");
    LOAD_SYM(str_to_ptr, "JsStringToPointer");
    LOAD_SYM(to_str, "JsConvertValueToString");
    LOAD_SYM(num_to_int, "JsNumberToInt");
    LOAD_SYM(int_to_num, "JsIntToNumber");
    LOAD_SYM(bool_to_bool, "JsBooleanToBool");
    LOAD_SYM(get_undef, "JsGetUndefinedValue");
    LOAD_SYM(run_script, "JsRunScript");
    LOAD_SYM(call_fn, "JsCallFunction");
    LOAD_SYM(get_exception, "JsGetAndClearException");
    LOAD_SYM(add_ref, "JsAddRef");
    LOAD_SYM(release, "JsRelease");
#undef LOAD_SYM
    return true;
  }
};

std::wstring Utf8ToWide(const std::string& utf8) {
  if (utf8.empty()) return std::wstring();
  int len = MultiByteToWideChar(CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()), nullptr, 0);
  if (len <= 0) return std::wstring();
  std::wstring out(static_cast<size_t>(len), L'\0');
  MultiByteToWideChar(CP_UTF8, 0, utf8.data(), static_cast<int>(utf8.size()), out.data(), len);
  return out;
}

std::string WideToUtf8(const std::wstring& wide) {
  if (wide.empty()) return std::string();
  int len = WideCharToMultiByte(CP_UTF8, 0, wide.data(), static_cast<int>(wide.size()), nullptr, 0, nullptr, nullptr);
  if (len <= 0) return std::string();
  std::string out(static_cast<size_t>(len), '\0');
  WideCharToMultiByte(CP_UTF8, 0, wide.data(), static_cast<int>(wide.size()), out.data(), len, nullptr, nullptr);
  return out;
}

std::string JsonEscape(const std::string& s) {
  std::string out = "\"";
  for (unsigned char c : s) {
    switch (c) {
      case '"': out += "\\\""; break;
      case '\\': out += "\\\\"; break;
      case '\b': out += "\\b"; break;
      case '\f': out += "\\f"; break;
      case '\n': out += "\\n"; break;
      case '\r': out += "\\r"; break;
      case '\t': out += "\\t"; break;
      default:
        if (c < 0x20) {
          static const char kHex[] = "0123456789abcdef";
          out += "\\u00";
          out.push_back(kHex[(c >> 4) & 0xF]);
          out.push_back(kHex[c & 0xF]);
        } else {
          out.push_back(static_cast<char>(c));
        }
        break;
    }
  }
  out.push_back('"');
  return out;
}

std::string EncodableToJson(const flutter::EncodableValue& val) {
  if (std::holds_alternative<std::monostate>(val)) return "null";
  if (const auto* b = std::get_if<bool>(&val)) return *b ? "true" : "false";
  if (const auto* i32 = std::get_if<int32_t>(&val)) return std::to_string(*i32);
  if (const auto* i64 = std::get_if<int64_t>(&val)) return std::to_string(*i64);
  if (const auto* d = std::get_if<double>(&val)) return std::to_string(*d);
  if (const auto* s = std::get_if<std::string>(&val)) return JsonEscape(*s);
  if (const auto* list = std::get_if<flutter::EncodableList>(&val)) {
    std::string out = "[";
    for (size_t i = 0; i < list->size(); i++) {
      if (i > 0) out.push_back(',');
      out += EncodableToJson((*list)[i]);
    }
    out.push_back(']');
    return out;
  }
  if (const auto* map = std::get_if<flutter::EncodableMap>(&val)) {
    std::string out = "{";
    bool first = true;
    for (const auto& kv : *map) {
      if (!first) out.push_back(',');
      first = false;
      const auto* k = std::get_if<std::string>(&kv.first);
      out += JsonEscape(k ? *k : "");
      out.push_back(':');
      out += EncodableToJson(kv.second);
    }
    out.push_back('}');
    return out;
  }
  return "null";
}

std::string ToLowerAscii(std::string s) {
  for (char& c : s) {
    if (c >= 'A' && c <= 'Z') c = static_cast<char>(c - 'A' + 'a');
  }
  return s;
}

std::string BytesToHex(const std::vector<uint8_t>& bytes) {
  static const char kHex[] = "0123456789abcdef";
  std::string out;
  out.reserve(bytes.size() * 2);
  for (uint8_t b : bytes) {
    out.push_back(kHex[(b >> 4) & 0xF]);
    out.push_back(kHex[b & 0xF]);
  }
  return out;
}

bool HexToBytes(const std::string& hex, std::vector<uint8_t>* out) {
  if (hex.size() % 2 != 0) return false;
  out->clear();
  out->reserve(hex.size() / 2);
  auto nibble = [](char c) -> int {
    if (c >= '0' && c <= '9') return c - '0';
    if (c >= 'a' && c <= 'f') return c - 'a' + 10;
    if (c >= 'A' && c <= 'F') return c - 'A' + 10;
    return -1;
  };
  for (size_t i = 0; i < hex.size(); i += 2) {
    int h = nibble(hex[i]);
    int l = nibble(hex[i + 1]);
    if (h < 0 || l < 0) return false;
    out->push_back(static_cast<uint8_t>((h << 4) | l));
  }
  return true;
}

std::string Base64Encode(const std::vector<uint8_t>& data) {
  static const char kTbl[] = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
  std::string out;
  out.reserve(((data.size() + 2) / 3) * 4);
  for (size_t i = 0; i < data.size(); i += 3) {
    uint32_t v = static_cast<uint32_t>(data[i]) << 16;
    if (i + 1 < data.size()) v |= static_cast<uint32_t>(data[i + 1]) << 8;
    if (i + 2 < data.size()) v |= static_cast<uint32_t>(data[i + 2]);
    out.push_back(kTbl[(v >> 18) & 0x3F]);
    out.push_back(kTbl[(v >> 12) & 0x3F]);
    out.push_back(i + 1 < data.size() ? kTbl[(v >> 6) & 0x3F] : '=');
    out.push_back(i + 2 < data.size() ? kTbl[v & 0x3F] : '=');
  }
  return out;
}

std::vector<uint8_t> Base64Decode(std::string input) {
  for (char& c : input) {
    if (c == '-') c = '+';
    else if (c == '_') c = '/';
  }
  std::vector<uint8_t> out;
  int val = 0;
  int valb = -8;
  for (unsigned char c : input) {
    if (c == '=') break;
    int d = -1;
    if (c >= 'A' && c <= 'Z') d = c - 'A';
    else if (c >= 'a' && c <= 'z') d = c - 'a' + 26;
    else if (c >= '0' && c <= '9') d = c - '0' + 52;
    else if (c == '+') d = 62;
    else if (c == '/') d = 63;
    if (d == -1) continue;
    val = (val << 6) + d;
    valb += 6;
    if (valb >= 0) {
      out.push_back(static_cast<uint8_t>((val >> valb) & 0xFF));
      valb -= 8;
    }
  }
  return out;
}

std::vector<uint8_t> DecodeInput(const std::string& raw, const std::string& enc) {
  std::string lower = ToLowerAscii(enc);
  if (lower == "hex") {
    std::vector<uint8_t> out;
    if (HexToBytes(raw, &out)) return out;
    return {};
  }
  if (lower == "base64") {
    return Base64Decode(raw);
  }
  return std::vector<uint8_t>(raw.begin(), raw.end());
}

std::string EncodeOutput(const std::vector<uint8_t>& bytes, const std::string& enc) {
  std::string lower = ToLowerAscii(enc);
  if (lower == "hex") return BytesToHex(bytes);
  if (lower == "base64") return Base64Encode(bytes);
  return std::string(bytes.begin(), bytes.end());
}

std::string ComputeHash(LPCWSTR alg_id, const std::vector<uint8_t>& data) {
  BCRYPT_ALG_HANDLE alg = nullptr;
  BCRYPT_HASH_HANDLE hash = nullptr;
  if (!BCRYPT_SUCCESS(BCryptOpenAlgorithmProvider(&alg, alg_id, nullptr, 0))) return "";
  DWORD hash_len = 0;
  DWORD cb = 0;
  BCryptGetProperty(alg, BCRYPT_HASH_LENGTH, reinterpret_cast<PUCHAR>(&hash_len), sizeof(hash_len), &cb, 0);
  std::vector<uint8_t> digest(hash_len);
  if (BCRYPT_SUCCESS(BCryptCreateHash(alg, &hash, nullptr, 0, nullptr, 0, 0))) {
    if (!data.empty()) {
      BCryptHashData(hash, const_cast<PUCHAR>(data.data()), static_cast<ULONG>(data.size()), 0);
    }
    BCryptFinishHash(hash, digest.data(), hash_len, 0);
    BCryptDestroyHash(hash);
  }
  BCryptCloseAlgorithmProvider(alg, 0);
  return BytesToHex(digest);
}

std::vector<uint8_t> ComputeHmac(LPCWSTR alg_id, const std::vector<uint8_t>& msg, const std::vector<uint8_t>& key) {
  BCRYPT_ALG_HANDLE alg = nullptr;
  BCRYPT_HASH_HANDLE hash = nullptr;
  if (!BCRYPT_SUCCESS(BCryptOpenAlgorithmProvider(&alg, alg_id, nullptr, BCRYPT_ALG_HANDLE_HMAC_FLAG))) return {};
  DWORD hash_len = 0;
  DWORD cb = 0;
  BCryptGetProperty(alg, BCRYPT_HASH_LENGTH, reinterpret_cast<PUCHAR>(&hash_len), sizeof(hash_len), &cb, 0);
  std::vector<uint8_t> digest(hash_len);
  if (BCRYPT_SUCCESS(BCryptCreateHash(alg, &hash, nullptr, 0, const_cast<PUCHAR>(key.data()), static_cast<ULONG>(key.size()), 0))) {
    if (!msg.empty()) {
      BCryptHashData(hash, const_cast<PUCHAR>(msg.data()), static_cast<ULONG>(msg.size()), 0);
    }
    BCryptFinishHash(hash, digest.data(), hash_len, 0);
    BCryptDestroyHash(hash);
  }
  BCryptCloseAlgorithmProvider(alg, 0);
  return digest;
}

std::vector<uint8_t> RunAesBCrypt(
    bool encrypt,
    const std::string& mode,
    bool no_pad,
    const std::vector<uint8_t>& input,
    const std::vector<uint8_t>& key,
    const std::vector<uint8_t>& iv) {
  if (input.empty() || key.empty()) return {};

  // Manual AES-CTR via ECB keystream if CTR mode requested (BCrypt does not expose CTR directly).
  std::string upper_mode = mode;
  for (char& c : upper_mode) {
    if (c >= 'a' && c <= 'z') c = static_cast<char>(c - 'a' + 'A');
  }
  if (upper_mode == "CTR") {
    BCRYPT_ALG_HANDLE alg = nullptr;
    BCRYPT_KEY_HANDLE hkey = nullptr;
    if (!BCRYPT_SUCCESS(BCryptOpenAlgorithmProvider(&alg, BCRYPT_AES_ALGORITHM, nullptr, 0))) return {};
    BCryptSetProperty(alg, BCRYPT_CHAINING_MODE, reinterpret_cast<PUCHAR>(const_cast<wchar_t*>(BCRYPT_CHAIN_MODE_ECB)), sizeof(BCRYPT_CHAIN_MODE_ECB), 0);
    if (!BCRYPT_SUCCESS(BCryptGenerateSymmetricKey(alg, &hkey, nullptr, 0, const_cast<PUCHAR>(key.data()), static_cast<ULONG>(key.size()), 0))) {
      BCryptCloseAlgorithmProvider(alg, 0);
      return {};
    }
    std::vector<uint8_t> counter(16, 0);
    std::memcpy(counter.data(), iv.data(), std::min<size_t>(16, iv.size()));
    std::vector<uint8_t> out(input.size());
    std::vector<uint8_t> keystream(16);
    for (size_t off = 0; off < input.size(); off += 16) {
      ULONG out_len = 0;
      BCryptEncrypt(hkey, counter.data(), 16, nullptr, nullptr, 0, keystream.data(), 16, &out_len, 0);
      size_t block_len = std::min<size_t>(16, input.size() - off);
      for (size_t i = 0; i < block_len; i++) {
        out[off + i] = input[off + i] ^ keystream[i];
      }
      for (int c = 15; c >= 0; c--) {
        if (++counter[static_cast<size_t>(c)] != 0) break;
      }
    }
    BCryptDestroyKey(hkey);
    BCryptCloseAlgorithmProvider(alg, 0);
    return out;
  }

  BCRYPT_ALG_HANDLE alg = nullptr;
  BCRYPT_KEY_HANDLE hkey = nullptr;
  if (!BCRYPT_SUCCESS(BCryptOpenAlgorithmProvider(&alg, BCRYPT_AES_ALGORITHM, nullptr, 0))) return {};
  if (upper_mode == "ECB") {
    BCryptSetProperty(alg, BCRYPT_CHAINING_MODE, reinterpret_cast<PUCHAR>(const_cast<wchar_t*>(BCRYPT_CHAIN_MODE_ECB)), sizeof(BCRYPT_CHAIN_MODE_ECB), 0);
  } else {
    BCryptSetProperty(alg, BCRYPT_CHAINING_MODE, reinterpret_cast<PUCHAR>(const_cast<wchar_t*>(BCRYPT_CHAIN_MODE_CBC)), sizeof(BCRYPT_CHAIN_MODE_CBC), 0);
  }
  if (!BCRYPT_SUCCESS(BCryptGenerateSymmetricKey(alg, &hkey, nullptr, 0, const_cast<PUCHAR>(key.data()), static_cast<ULONG>(key.size()), 0))) {
    BCryptCloseAlgorithmProvider(alg, 0);
    return {};
  }

  std::vector<uint8_t> iv_copy = iv;
  PUCHAR iv_ptr = (upper_mode == "ECB" || iv_copy.empty()) ? nullptr : iv_copy.data();
  ULONG iv_len = iv_ptr ? static_cast<ULONG>(iv_copy.size()) : 0;
  ULONG flags = no_pad ? 0 : BCRYPT_BLOCK_PADDING;

  std::vector<uint8_t> out(input.size() + 32);
  ULONG out_len = 0;
  NTSTATUS st = encrypt
      ? BCryptEncrypt(hkey, const_cast<PUCHAR>(input.data()), static_cast<ULONG>(input.size()), nullptr, iv_ptr, iv_len, out.data(), static_cast<ULONG>(out.size()), &out_len, flags)
      : BCryptDecrypt(hkey, const_cast<PUCHAR>(input.data()), static_cast<ULONG>(input.size()), nullptr, iv_ptr, iv_len, out.data(), static_cast<ULONG>(out.size()), &out_len, flags);

  BCryptDestroyKey(hkey);
  BCryptCloseAlgorithmProvider(alg, 0);
  if (!BCRYPT_SUCCESS(st)) return {};
  out.resize(out_len);
  return out;
}

std::string UrlEncodeComponent(const std::string& s) {
  static const char kHex[] = "0123456789ABCDEF";
  std::string out;
  for (unsigned char c : s) {
    if ((c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z') || (c >= '0' && c <= '9') || c == '-' || c == '_' || c == '.' || c == '~') {
      out.push_back(static_cast<char>(c));
    } else {
      out.push_back('%');
      out.push_back(kHex[(c >> 4) & 0xF]);
      out.push_back(kHex[c & 0xF]);
    }
  }
  return out;
}

struct HttpRequestJob {
  int req_id = 0;
  std::string source_id;
  std::string method;
  std::string url;
  std::vector<std::pair<std::string, std::string>> headers;
  std::string body;
  int timeout_ms = 15000;
};

struct HttpResponsePayload {
  int req_id = 0;
  std::string source_id;
  std::string result_json;
};

#ifndef WINHTTP_OPTION_DECOMPRESSION
#define WINHTTP_OPTION_DECOMPRESSION 118
#endif
#ifndef WINHTTP_DECOMPRESSION_FLAG_GZIP
#define WINHTTP_DECOMPRESSION_FLAG_GZIP 0x00000001
#endif
#ifndef WINHTTP_DECOMPRESSION_FLAG_DEFLATE
#define WINHTTP_DECOMPRESSION_FLAG_DEFLATE 0x00000002
#endif
#ifndef WINHTTP_DECOMPRESSION_FLAG_ALL
#define WINHTTP_DECOMPRESSION_FLAG_ALL (WINHTTP_DECOMPRESSION_FLAG_GZIP | WINHTTP_DECOMPRESSION_FLAG_DEFLATE)
#endif
#ifndef WINHTTP_OPTION_REDIRECT_POLICY
#define WINHTTP_OPTION_REDIRECT_POLICY 88
#endif
#ifndef WINHTTP_OPTION_REDIRECT_POLICY_ALWAYS
#define WINHTTP_OPTION_REDIRECT_POLICY_ALWAYS 2
#endif
#ifndef WINHTTP_OPTION_SECURE_PROTOCOLS
#define WINHTTP_OPTION_SECURE_PROTOCOLS 84
#endif
#ifndef WINHTTP_FLAG_SECURE_PROTOCOL_TLS1_2
#define WINHTTP_FLAG_SECURE_PROTOCOL_TLS1_2 0x00000800
#endif
#ifndef WINHTTP_FLAG_SECURE_PROTOCOL_TLS1_3
#define WINHTTP_FLAG_SECURE_PROTOCOL_TLS1_3 0x00002000
#endif

std::string ExecuteWinHttpOnce(const HttpRequestJob& job, bool force_close) {
  std::wstring wurl = Utf8ToWide(job.url);
  URL_COMPONENTS uc{};
  uc.dwStructSize = sizeof(uc);
  wchar_t host[256]{};
  wchar_t path[4096]{};
  uc.lpszHostName = host;
  uc.dwHostNameLength = _countof(host);
  uc.lpszUrlPath = path;
  uc.dwUrlPathLength = _countof(path);

  if (!WinHttpCrackUrl(wurl.c_str(), static_cast<DWORD>(wurl.size()), 0, &uc)) {
    return "{\"error\":\"Invalid URL\"}";
  }

  HINTERNET hSession = WinHttpOpen(L"BovaPlayer/1.0", WINHTTP_ACCESS_TYPE_AUTOMATIC_PROXY, WINHTTP_NO_PROXY_NAME, WINHTTP_NO_PROXY_BYPASS, 0);
  if (!hSession) return "{\"error\":\"WinHttpOpen failed\"}";

  int timeout = std::max(5000, std::min(35000, job.timeout_ms));
  WinHttpSetTimeouts(hSession, timeout, timeout, timeout, timeout);

  // 开启自动 gzip/deflate 解压、TLS 1.2/1.3 与跨协议重定向（与 macOS/Android 对齐）
  DWORD decompression = WINHTTP_DECOMPRESSION_FLAG_ALL;
  WinHttpSetOption(hSession, WINHTTP_OPTION_DECOMPRESSION, &decompression, sizeof(decompression));
  DWORD redirect_policy = WINHTTP_OPTION_REDIRECT_POLICY_ALWAYS;
  WinHttpSetOption(hSession, WINHTTP_OPTION_REDIRECT_POLICY, &redirect_policy, sizeof(redirect_policy));
  DWORD tls_12_13 = WINHTTP_FLAG_SECURE_PROTOCOL_TLS1_2 | WINHTTP_FLAG_SECURE_PROTOCOL_TLS1_3;
  if (!WinHttpSetOption(hSession, WINHTTP_OPTION_SECURE_PROTOCOLS, &tls_12_13, sizeof(tls_12_13))) {
    DWORD tls_12 = WINHTTP_FLAG_SECURE_PROTOCOL_TLS1_2;
    WinHttpSetOption(hSession, WINHTTP_OPTION_SECURE_PROTOCOLS, &tls_12, sizeof(tls_12));
  }

  HINTERNET hConnect = WinHttpConnect(hSession, host, uc.nPort, 0);
  if (!hConnect) {
    WinHttpCloseHandle(hSession);
    return "{\"error\":\"WinHttpConnect failed\"}";
  }

  std::wstring wmethod = Utf8ToWide(job.method);
  DWORD req_flags = (uc.nScheme == INTERNET_SCHEME_HTTPS) ? WINHTTP_FLAG_SECURE : 0;
  HINTERNET hRequest = WinHttpOpenRequest(hConnect, wmethod.c_str(), path, nullptr, WINHTTP_NO_REFERER, WINHTTP_DEFAULT_ACCEPT_TYPES, req_flags);
  if (!hRequest) {
    WinHttpCloseHandle(hConnect);
    WinHttpCloseHandle(hSession);
    return "{\"error\":\"WinHttpOpenRequest failed\"}";
  }

  bool has_cookie_header = false;
  std::wstring header_block;
  for (const auto& kv : job.headers) {
    std::string lower_key = ToLowerAscii(kv.first);
    if (lower_key == "cookie") has_cookie_header = true;
    if (force_close && lower_key == "connection") continue;
    header_block += Utf8ToWide(kv.first) + L": " + Utf8ToWide(kv.second) + L"\r\n";
  }
  if (force_close) {
    header_block += L"Connection: close\r\n";
  }
  if (has_cookie_header) {
    DWORD disable_cookies = WINHTTP_DISABLE_COOKIES;
    WinHttpSetOption(hRequest, WINHTTP_OPTION_DISABLE_FEATURE, &disable_cookies, sizeof(disable_cookies));
  }
  if (!header_block.empty()) {
    WinHttpAddRequestHeaders(hRequest, header_block.c_str(), static_cast<DWORD>(header_block.size()), WINHTTP_ADDREQ_FLAG_ADD | WINHTTP_ADDREQ_FLAG_REPLACE);
  }

  BOOL sent = WinHttpSendRequest(
      hRequest,
      WINHTTP_NO_ADDITIONAL_HEADERS,
      0,
      job.body.empty() ? WINHTTP_NO_REQUEST_DATA : const_cast<char*>(job.body.data()),
      static_cast<DWORD>(job.body.size()),
      static_cast<DWORD>(job.body.size()),
      0);

  if (!sent || !WinHttpReceiveResponse(hRequest, nullptr)) {
    DWORD err_code = GetLastError();
    WinHttpCloseHandle(hRequest);
    WinHttpCloseHandle(hConnect);
    WinHttpCloseHandle(hSession);
    return "{\"error\":\"HTTP request failed (WinHTTP " + std::to_string(err_code) + ")\"}";
  }

  DWORD status_code = 0;
  DWORD sz = sizeof(status_code);
  WinHttpQueryHeaders(hRequest, WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER, WINHTTP_HEADER_NAME_BY_INDEX, &status_code, &sz, WINHTTP_NO_HEADER_INDEX);

  // 解析完整响应头（包含 Set-Cookie、Location、Content-Type 等），与 macOS/Android 对齐
  std::map<std::string, std::string> resp_headers;
  DWORD raw_hdr_bytes = 0;
  WinHttpQueryHeaders(hRequest, WINHTTP_QUERY_RAW_HEADERS_CRLF, WINHTTP_HEADER_NAME_BY_INDEX, WINHTTP_NO_OUTPUT_BUFFER, &raw_hdr_bytes, WINHTTP_NO_HEADER_INDEX);
  if (GetLastError() == ERROR_INSUFFICIENT_BUFFER && raw_hdr_bytes > sizeof(wchar_t)) {
    std::wstring raw_hdrs(raw_hdr_bytes / sizeof(wchar_t), L'\0');
    if (WinHttpQueryHeaders(hRequest, WINHTTP_QUERY_RAW_HEADERS_CRLF, WINHTTP_HEADER_NAME_BY_INDEX, raw_hdrs.data(), &raw_hdr_bytes, WINHTTP_NO_HEADER_INDEX)) {
      std::string utf8_hdrs = WideToUtf8(raw_hdrs);
      size_t line_start = 0;
      bool first_status_line = true;
      while (line_start < utf8_hdrs.size()) {
        size_t line_end = utf8_hdrs.find("\r\n", line_start);
        if (line_end == std::string::npos) line_end = utf8_hdrs.size();
        std::string line = utf8_hdrs.substr(line_start, line_end - line_start);
        line_start = line_end + 2;
        if (first_status_line) {
          first_status_line = false;
          continue;
        }
        size_t colon = line.find(':');
        if (colon == std::string::npos || colon == 0) continue;
        std::string hkey = ToLowerAscii(line.substr(0, colon));
        std::string hval = line.substr(colon + 1);
        while (!hval.empty() && (hval.front() == ' ' || hval.front() == '\t')) hval.erase(hval.begin());
        while (!hval.empty() && (hval.back() == '\r' || hval.back() == '\n' || hval.back() == '\0')) hval.pop_back();
        auto existing = resp_headers.find(hkey);
        if (existing != resp_headers.end()) {
          existing->second += (hkey == "set-cookie" ? "\n" : ", ") + hval;
        } else {
          resp_headers[hkey] = hval;
        }
      }
    }
  }

  // 查询重定向后的最终有效 URL
  std::string final_url = job.url;
  DWORD final_url_bytes = 0;
  WinHttpQueryOption(hRequest, WINHTTP_OPTION_URL, nullptr, &final_url_bytes);
  if (GetLastError() == ERROR_INSUFFICIENT_BUFFER && final_url_bytes > sizeof(wchar_t)) {
    std::wstring wfinal(final_url_bytes / sizeof(wchar_t), L'\0');
    if (WinHttpQueryOption(hRequest, WINHTTP_OPTION_URL, wfinal.data(), &final_url_bytes)) {
      while (!wfinal.empty() && wfinal.back() == L'\0') wfinal.pop_back();
      if (!wfinal.empty()) final_url = WideToUtf8(wfinal);
    }
  }

  std::string body_data;
  DWORD avail = 0;
  DWORD read_err = ERROR_SUCCESS;
  while (true) {
    if (!WinHttpQueryDataAvailable(hRequest, &avail)) {
      read_err = GetLastError();
      break;
    }
    if (avail == 0) break;
    std::vector<char> buf(avail);
    DWORD read = 0;
    if (!WinHttpReadData(hRequest, buf.data(), avail, &read)) {
      read_err = GetLastError();
      break;
    }
    if (read == 0) break;
    body_data.append(buf.data(), read);
  }

  WinHttpCloseHandle(hRequest);
  WinHttpCloseHandle(hConnect);
  WinHttpCloseHandle(hSession);

  if (read_err != ERROR_SUCCESS) {
    return "{\"error\":\"HTTP read failed (WinHTTP " + std::to_string(read_err) + ")\"}";
  }

  std::string headers_json = "{";
  bool first_hdr = true;
  for (const auto& kv : resp_headers) {
    if (!first_hdr) headers_json.push_back(',');
    first_hdr = false;
    headers_json += JsonEscape(kv.first) + ":" + JsonEscape(kv.second);
  }
  headers_json.push_back('}');

  return "{\"status\":" + std::to_string(status_code) +
         ",\"headers\":" + headers_json +
         ",\"url\":" + JsonEscape(final_url) +
         ",\"data\":" + JsonEscape(body_data) + "}";
}

std::string ExecuteWinHttp(const HttpRequestJob& job) {
  std::string res = ExecuteWinHttpOnce(job, false);
  if (ToLowerAscii(job.method) == "get" && res.rfind("{\"error\":", 0) == 0) {
    // 针对 GET 瞬断/TLS 握手抖动自动关闭连接复用重试一次（与 macOS/Android 对齐）
    return ExecuteWinHttpOnce(job, true);
  }
  return res;
}

}  // namespace

struct WeBoxJsRuntime::Impl {
  explicit Impl(HWND hwnd) : owner_hwnd(hwnd) {}

  HWND owner_hwnd = nullptr;
  ChakraApi chakra;
  JsRuntimeHandle runtime = nullptr;
  std::map<std::string, std::pair<size_t, JsContextRef>> contexts;
  std::map<int, std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>>> pending_calls;
  std::string active_source_id;
  int call_seq = 0;
  bool disposed = false;
  struct PromiseTask {
    JsContextRef context;
    JsValueRef function;
  };
  std::deque<PromiseTask> promise_tasks;
  bool promise_drain_posted = false;

  void ReleasePromiseTasks() {
    for (const auto& task : promise_tasks) {
      chakra.release(task.function, nullptr);
      chakra.release(task.context, nullptr);
    }
    promise_tasks.clear();
    promise_drain_posted = false;
  }

  void SchedulePromiseTasks() {
    if (disposed || promise_tasks.empty() || promise_drain_posted) return;
    promise_drain_posted = true;
    if (!PostMessageW(owner_hwnd, kWmWeBoxPromiseTasks, 0, 0)) {
      ReleasePromiseTasks();
    }
  }

  static void CALLBACK EnqueuePromiseTask(JsValueRef function, void* state) {
    auto* self = static_cast<Impl*>(state);
    if (self->disposed) return;
    JsContextRef context = nullptr;
    if (self->chakra.get_current_context(&context) != 0 || !context) return;
    if (self->chakra.add_ref(function, nullptr) != 0) return;
    if (self->chakra.add_ref(context, nullptr) != 0) {
      self->chakra.release(function, nullptr);
      return;
    }
    self->promise_tasks.push_back({context, function});
    self->SchedulePromiseTasks();
  }

  void DrainPromiseTasks() {
    JsContextRef previous_context = nullptr;
    chakra.get_current_context(&previous_context);
    size_t processed = 0;
    while (!disposed && !promise_tasks.empty() && processed++ < 256) {
      const auto task = promise_tasks.front();
      promise_tasks.pop_front();
      if (chakra.set_current_context(task.context) == 0) {
        JsValueRef receiver = nullptr;
        JsValueRef result = nullptr;
        if (chakra.get_undef(&receiver) == 0 &&
            chakra.call_fn(task.function, &receiver, 1, &result) != 0) {
          JsValueRef exception = nullptr;
          chakra.get_exception(&exception);
        }
      }
      chakra.release(task.function, nullptr);
      chakra.set_current_context(previous_context);
      chakra.release(task.context, nullptr);
    }
    promise_drain_posted = false;
    SchedulePromiseTasks();
  }

  std::string JsValueToUtf8(JsValueRef val) {
    if (!val) return "";
    JsValueRef str_val = nullptr;
    if (chakra.to_str(val, &str_val) != 0 || !str_val) return "";
    const wchar_t* ptr = nullptr;
    size_t len = 0;
    if (chakra.str_to_ptr(str_val, &ptr, &len) != 0 || !ptr) return "";
    return WideToUtf8(std::wstring(ptr, len));
  }

  JsValueRef Utf8ToJsString(const std::string& utf8) {
    std::wstring w = Utf8ToWide(utf8);
    JsValueRef val = nullptr;
    chakra.ptr_to_str(w.c_str(), w.size(), &val);
    return val;
  }

  JsValueRef GetProp(JsValueRef obj, const wchar_t* name) {
    JsPropertyIdRef id = nullptr;
    if (chakra.get_prop_id(name, &id) != 0 || !id) return nullptr;
    JsValueRef out = nullptr;
    if (chakra.get_prop(obj, id, &out) != 0) return nullptr;
    return out;
  }

  void SetGlobalFn(JsValueRef global, const wchar_t* name, JsNativeFunction fn) {
    JsPropertyIdRef id = nullptr;
    JsValueRef fn_val = nullptr;
    if (chakra.get_prop_id(name, &id) == 0 && chakra.create_fn(fn, this, &fn_val) == 0) {
      chakra.set_prop(global, id, fn_val, true);
    }
  }

  JsValueRef ParseJsonInJs(const std::string& json) {
    JsValueRef global = nullptr;
    chakra.get_global(&global);
    JsValueRef json_obj = GetProp(global, L"JSON");
    JsValueRef parse_fn = json_obj ? GetProp(json_obj, L"parse") : nullptr;
    if (!parse_fn) return nullptr;
    JsValueRef args[2] = {json_obj, Utf8ToJsString(json)};
    JsValueRef out = nullptr;
    if (chakra.call_fn(parse_fn, args, 2, &out) != 0) {
      JsValueRef exc = nullptr;
      chakra.get_exception(&exc);
      return nullptr;
    }
    return out;
  }

  std::string StringifyInJs(JsValueRef val) {
    JsValueRef global = nullptr;
    chakra.get_global(&global);
    JsValueRef json_obj = GetProp(global, L"JSON");
    JsValueRef str_fn = json_obj ? GetProp(json_obj, L"stringify") : nullptr;
    if (!str_fn) return "";
    JsValueRef args[2] = {json_obj, val};
    JsValueRef out = nullptr;
    if (chakra.call_fn(str_fn, args, 2, &out) != 0) {
      JsValueRef exc = nullptr;
      chakra.get_exception(&exc);
      return "";
    }
    return JsValueToUtf8(out);
  }

  bool EnsureContext(const std::string& source_id, const std::string& bootstrap, const std::string& script, JsContextRef* out_ctx, std::string* out_err) {
    if (!chakra.Load()) {
      *out_err = "系统未找到 chakra.dll，无法启动 Windows JS 运行时";
      return false;
    }
    if (!runtime) {
      if (chakra.create_runtime(JsRuntimeAttributeNone, nullptr, &runtime) != 0 || !runtime) {
        *out_err = "创建 Chakra JS 运行时失败";
        return false;
      }
    }

    size_t h = std::hash<std::string>{}(bootstrap + "\n" + script);
    auto it = contexts.find(source_id);
    if (it != contexts.end() && it->second.first == h) {
      *out_ctx = it->second.second;
      chakra.set_current_context(*out_ctx);
      return true;
    }

    JsContextRef ctx = nullptr;
    if (chakra.create_context(runtime, &ctx) != 0 || !ctx) {
      *out_err = "创建 JS 上下文失败";
      return false;
    }
    chakra.add_ref(ctx, nullptr);
    chakra.set_current_context(ctx);
    if (chakra.set_promise_continuation(&Impl::EnqueuePromiseTask, this) != 0) {
      *out_err = "注册 Promise 任务队列失败";
      chakra.set_current_context(nullptr);
      chakra.release(ctx, nullptr);
      return false;
    }

    JsValueRef global = nullptr;
    chakra.get_global(&global);
    JsPropertyIdRef src_id_prop = nullptr;
    if (chakra.get_prop_id(L"__wbx_source_id", &src_id_prop) == 0 && src_id_prop) {
      chakra.set_prop(global, src_id_prop, Utf8ToJsString(source_id), true);
    }
    SetGlobalFn(global, L"__wbx_md5", &Impl::JsMd5);
    SetGlobalFn(global, L"__wbx_sha256", &Impl::JsSha256);
    SetGlobalFn(global, L"__wbx_b64_encode", &Impl::JsB64Encode);
    SetGlobalFn(global, L"__wbx_b64_decode", &Impl::JsB64Decode);
    SetGlobalFn(global, L"__wbx_random_hex", &Impl::JsRandomHex);
    SetGlobalFn(global, L"__wbx_hmac", &Impl::JsHmac);
    SetGlobalFn(global, L"__wbx_aes", &Impl::JsAes);
    SetGlobalFn(global, L"__wbx_url_resolve", &Impl::JsUrlResolve);
    SetGlobalFn(global, L"__wbx_url_origin", &Impl::JsUrlOrigin);
    SetGlobalFn(global, L"__wbx_http_async", &Impl::JsHttpAsync);
    SetGlobalFn(global, L"__wbx_finish_call", &Impl::JsFinishCall);

    std::wstring wboot = Utf8ToWide(bootstrap);
    JsValueRef res = nullptr;
    if (chakra.run_script(wboot.c_str(), 1, L"webox_bootstrap.js", &res) != 0) {
      JsValueRef exc = nullptr;
      chakra.get_exception(&exc);
      *out_err = "Bootstrap JS error: " + JsValueToUtf8(exc);
      chakra.release(ctx, nullptr);
      return false;
    }

    std::wstring wscript = Utf8ToWide(script);
    if (chakra.run_script(wscript.c_str(), 2, L"plugin.webox.js", &res) != 0) {
      JsValueRef exc = nullptr;
      chakra.get_exception(&exc);
      *out_err = "Script load error: " + JsValueToUtf8(exc);
      chakra.release(ctx, nullptr);
      return false;
    }

    if (it != contexts.end()) {
      chakra.release(it->second.second, nullptr);
    }
    contexts[source_id] = {h, ctx};
    *out_ctx = ctx;
    return true;
  }

  static JsValueRef CALLBACK JsMd5(JsValueRef, bool, JsValueRef* args, unsigned short argc, void* state) {
    auto* self = static_cast<Impl*>(state);
    std::string in = argc > 1 ? self->JsValueToUtf8(args[1]) : "";
    return self->Utf8ToJsString(ComputeHash(BCRYPT_MD5_ALGORITHM, std::vector<uint8_t>(in.begin(), in.end())));
  }

  static JsValueRef CALLBACK JsSha256(JsValueRef, bool, JsValueRef* args, unsigned short argc, void* state) {
    auto* self = static_cast<Impl*>(state);
    std::string in = argc > 1 ? self->JsValueToUtf8(args[1]) : "";
    return self->Utf8ToJsString(ComputeHash(BCRYPT_SHA256_ALGORITHM, std::vector<uint8_t>(in.begin(), in.end())));
  }

  static JsValueRef CALLBACK JsB64Encode(JsValueRef, bool, JsValueRef* args, unsigned short argc, void* state) {
    auto* self = static_cast<Impl*>(state);
    std::string in = argc > 1 ? self->JsValueToUtf8(args[1]) : "";
    return self->Utf8ToJsString(Base64Encode(std::vector<uint8_t>(in.begin(), in.end())));
  }

  static JsValueRef CALLBACK JsB64Decode(JsValueRef, bool, JsValueRef* args, unsigned short argc, void* state) {
    auto* self = static_cast<Impl*>(state);
    std::string in = argc > 1 ? self->JsValueToUtf8(args[1]) : "";
    auto bytes = Base64Decode(in);
    return self->Utf8ToJsString(std::string(bytes.begin(), bytes.end()));
  }

  static JsValueRef CALLBACK JsRandomHex(JsValueRef, bool, JsValueRef* args, unsigned short argc, void* state) {
    auto* self = static_cast<Impl*>(state);
    int n = 0;
    if (argc > 1) self->chakra.num_to_int(args[1], &n);
    n = std::max(0, std::min(4096, n));
    std::vector<uint8_t> bytes(static_cast<size_t>(n), 0);
    if (n > 0) BCryptGenRandom(nullptr, bytes.data(), static_cast<ULONG>(n), BCRYPT_USE_SYSTEM_PREFERRED_RNG);
    return self->Utf8ToJsString(BytesToHex(bytes));
  }

  static JsValueRef CALLBACK JsHmac(JsValueRef, bool, JsValueRef* args, unsigned short argc, void* state) {
    auto* self = static_cast<Impl*>(state);
    std::string algo = argc > 1 ? self->JsValueToUtf8(args[1]) : "SHA256";
    std::string data_str = argc > 2 ? self->JsValueToUtf8(args[2]) : "";
    std::string key_str = argc > 3 ? self->JsValueToUtf8(args[3]) : "";
    std::string opts_json = argc > 4 ? self->JsValueToUtf8(args[4]) : "{}";
    JsValueRef opts = self->ParseJsonInJs(opts_json);
    std::string in_enc = "utf8", key_enc = "utf8", out_enc = "hex";
    if (opts) {
      if (JsValueRef v = self->GetProp(opts, L"inputEncoding")) {
        JsValueType t = JsUndefined;
        self->chakra.get_type(v, &t);
        if (t == JsString) in_enc = self->JsValueToUtf8(v);
      }
      if (JsValueRef v = self->GetProp(opts, L"keyEncoding")) {
        JsValueType t = JsUndefined;
        self->chakra.get_type(v, &t);
        if (t == JsString) key_enc = self->JsValueToUtf8(v);
      }
      if (JsValueRef v = self->GetProp(opts, L"outputEncoding")) {
        JsValueType t = JsUndefined;
        self->chakra.get_type(v, &t);
        if (t == JsString) out_enc = self->JsValueToUtf8(v);
      }
    }
    auto msg = DecodeInput(data_str, in_enc);
    auto key = DecodeInput(key_str, key_enc);
    LPCWSTR alg_id = (ToLowerAscii(algo) == "sha512") ? BCRYPT_SHA512_ALGORITHM : BCRYPT_SHA256_ALGORITHM;
    return self->Utf8ToJsString(EncodeOutput(ComputeHmac(alg_id, msg, key), out_enc));
  }

  static JsValueRef CALLBACK JsAes(JsValueRef, bool, JsValueRef* args, unsigned short argc, void* state) {
    auto* self = static_cast<Impl*>(state);
    bool encrypt = false;
    if (argc > 1) self->chakra.bool_to_bool(args[1], &encrypt);
    std::string val_str = argc > 2 ? self->JsValueToUtf8(args[2]) : "";
    std::string key_str = argc > 3 ? self->JsValueToUtf8(args[3]) : "";
    std::string iv_str = argc > 4 ? self->JsValueToUtf8(args[4]) : "";
    std::string opts_json = argc > 5 ? self->JsValueToUtf8(args[5]) : "{}";

    std::string mode = "CBC", padding = "Pkcs7", in_enc = "utf8", key_enc = "utf8";
    std::string out_enc = encrypt ? "hex" : "utf8";
    std::string iv_enc;
    JsValueRef opts = self->ParseJsonInJs(opts_json);
    if (opts) {
      auto read_str = [&](const wchar_t* prop, std::string* dst) {
        if (JsValueRef v = self->GetProp(opts, prop)) {
          JsValueType t = JsUndefined;
          self->chakra.get_type(v, &t);
          if (t == JsString) *dst = self->JsValueToUtf8(v);
        }
      };
      read_str(L"mode", &mode);
      read_str(L"padding", &padding);
      read_str(L"inputEncoding", &in_enc);
      read_str(L"keyEncoding", &key_enc);
      read_str(L"ivEncoding", &iv_enc);
      read_str(L"outputEncoding", &out_enc);
    }
    if (iv_enc.empty()) iv_enc = key_enc;

    auto input = DecodeInput(val_str, in_enc);
    auto key = DecodeInput(key_str, key_enc);
    auto iv = iv_str.empty() ? std::vector<uint8_t>() : DecodeInput(iv_str, iv_enc);
    std::string lower_pad = ToLowerAscii(padding);
    bool no_pad = (lower_pad == "nopadding" || lower_pad == "none");
    auto out = RunAesBCrypt(encrypt, mode, no_pad, input, key, iv);
    return self->Utf8ToJsString(EncodeOutput(out, out_enc));
  }

  static JsValueRef CALLBACK JsUrlResolve(JsValueRef, bool, JsValueRef* args, unsigned short argc, void* state) {
    auto* self = static_cast<Impl*>(state);
    std::string path = argc > 1 ? self->JsValueToUtf8(args[1]) : "";
    std::string base = argc > 2 ? self->JsValueToUtf8(args[2]) : "";
    if (path.rfind("http://", 0) == 0 || path.rfind("https://", 0) == 0) {
      return self->Utf8ToJsString(path);
    }
    std::wstring wp = Utf8ToWide(path);
    std::wstring wb = Utf8ToWide(base);
    wchar_t out[4096]{};
    DWORD len = _countof(out);
    if (SUCCEEDED(UrlCombineW(wb.c_str(), wp.c_str(), out, &len, URL_DONT_SIMPLIFY))) {
      return self->Utf8ToJsString(WideToUtf8(std::wstring(out)));
    }
    return self->Utf8ToJsString(path);
  }

  static JsValueRef CALLBACK JsUrlOrigin(JsValueRef, bool, JsValueRef* args, unsigned short argc, void* state) {
    auto* self = static_cast<Impl*>(state);
    std::string url = argc > 1 ? self->JsValueToUtf8(args[1]) : "";
    std::wstring wurl = Utf8ToWide(url);
    URL_COMPONENTS uc{};
    uc.dwStructSize = sizeof(uc);
    wchar_t host[256]{};
    uc.lpszHostName = host;
    uc.dwHostNameLength = _countof(host);
    if (!WinHttpCrackUrl(wurl.c_str(), static_cast<DWORD>(wurl.size()), 0, &uc)) {
      return self->Utf8ToJsString("");
    }
    std::string scheme = (uc.nScheme == INTERNET_SCHEME_HTTPS) ? "https" : "http";
    std::string out = scheme + "://" + WideToUtf8(std::wstring(host));
    if ((uc.nScheme == INTERNET_SCHEME_HTTPS && uc.nPort != 443) ||
        (uc.nScheme == INTERNET_SCHEME_HTTP && uc.nPort != 80)) {
      out += ":" + std::to_string(uc.nPort);
    }
    return self->Utf8ToJsString(out);
  }

  static JsValueRef CALLBACK JsHttpAsync(JsValueRef, bool, JsValueRef* args, unsigned short argc, void* state) {
    auto* self = static_cast<Impl*>(state);
    HttpRequestJob job;
    if (argc > 1) self->chakra.num_to_int(args[1], &job.req_id);
    job.method = argc > 2 ? self->JsValueToUtf8(args[2]) : "GET";
    job.url = argc > 3 ? self->JsValueToUtf8(args[3]) : "";
    std::string opts_json = argc > 4 ? self->JsValueToUtf8(args[4]) : "{}";

    if (JsValueRef opts = self->ParseJsonInJs(opts_json)) {
      if (JsValueRef tval = self->GetProp(opts, L"timeoutMs")) {
        JsValueType tt = JsUndefined;
        self->chakra.get_type(tval, &tt);
        if (tt == JsNumber) self->chakra.num_to_int(tval, &job.timeout_ms);
      }
      if (JsValueRef qval = self->GetProp(opts, L"query")) {
        JsValueType qt = JsUndefined;
        self->chakra.get_type(qval, &qt);
        if (qt == JsObject) {
          JsValueRef keys = nullptr;
          if (self->chakra.get_own_prop_names(qval, &keys) == 0 && keys) {
            JsValueRef len_val = self->GetProp(keys, L"length");
            int len = 0;
            if (len_val) self->chakra.num_to_int(len_val, &len);
            char sep = (job.url.find('?') == std::string::npos) ? '?' : '&';
            for (int i = 0; i < len; i++) {
              JsValueRef idx = nullptr, kref = nullptr;
              self->chakra.int_to_num(i, &idx);
              if (self->chakra.get_indexed_prop(keys, idx, &kref) == 0 && kref) {
                std::string k = self->JsValueToUtf8(kref);
                std::wstring wk = Utf8ToWide(k);
                JsValueRef vref = self->GetProp(qval, wk.c_str());
                std::string v = vref ? self->JsValueToUtf8(vref) : "";
                job.url.push_back(sep);
                job.url += UrlEncodeComponent(k) + "=" + UrlEncodeComponent(v);
                sep = '&';
              }
            }
          }
        }
      }
      bool has_ct = false;
      if (JsValueRef hval = self->GetProp(opts, L"headers")) {
        JsValueType ht = JsUndefined;
        self->chakra.get_type(hval, &ht);
        if (ht == JsObject) {
          JsValueRef keys = nullptr;
          if (self->chakra.get_own_prop_names(hval, &keys) == 0 && keys) {
            JsValueRef len_val = self->GetProp(keys, L"length");
            int len = 0;
            if (len_val) self->chakra.num_to_int(len_val, &len);
            for (int i = 0; i < len; i++) {
              JsValueRef idx = nullptr, kref = nullptr;
              self->chakra.int_to_num(i, &idx);
              if (self->chakra.get_indexed_prop(keys, idx, &kref) == 0 && kref) {
                std::string k = self->JsValueToUtf8(kref);
                if (ToLowerAscii(k) == "content-type") has_ct = true;
                std::wstring wk = Utf8ToWide(k);
                JsValueRef vref = self->GetProp(hval, wk.c_str());
                job.headers.emplace_back(k, vref ? self->JsValueToUtf8(vref) : "");
              }
            }
          }
        }
      }
      if (JsValueRef jval = self->GetProp(opts, L"json")) {
        JsValueType jt = JsUndefined;
        self->chakra.get_type(jval, &jt);
        if (jt != JsUndefined && jt != JsNull) {
          job.body = (jt == JsString) ? self->JsValueToUtf8(jval) : self->StringifyInJs(jval);
          if (!has_ct) job.headers.emplace_back("Content-Type", "application/json");
        }
      } else if (JsValueRef dval = self->GetProp(opts, L"data")) {
        JsValueType dt = JsUndefined;
        self->chakra.get_type(dval, &dt);
        if (dt == JsString) job.body = self->JsValueToUtf8(dval);
      }
    }

    JsValueRef cur_global = nullptr;
    self->chakra.get_global(&cur_global);
    JsValueRef ctx_src_id = cur_global ? self->GetProp(cur_global, L"__wbx_source_id") : nullptr;
    job.source_id = ctx_src_id ? self->JsValueToUtf8(ctx_src_id) : self->active_source_id;
    HWND target_hwnd = self->owner_hwnd;
    std::thread([job, target_hwnd]() {
      auto* payload = new HttpResponsePayload{job.req_id, job.source_id, ExecuteWinHttp(job)};
      if (!PostMessageW(target_hwnd, kWmWeBoxHttpComplete, 0, reinterpret_cast<LPARAM>(payload))) {
        delete payload;
      }
    }).detach();

    JsValueRef undef = nullptr;
    self->chakra.get_undef(&undef);
    return undef;
  }

  static JsValueRef CALLBACK JsFinishCall(JsValueRef, bool, JsValueRef* args, unsigned short argc, void* state) {
    auto* self = static_cast<Impl*>(state);
    int call_id = 0;
    if (argc > 1) self->chakra.num_to_int(args[1], &call_id);
    std::string payload = argc > 2 ? self->JsValueToUtf8(args[2]) : "{}";
    auto it = self->pending_calls.find(call_id);
    if (it != self->pending_calls.end()) {
      auto res = std::move(it->second);
      self->pending_calls.erase(it);
      res->Success(flutter::EncodableValue(payload));
    }
    JsValueRef undef = nullptr;
    self->chakra.get_undef(&undef);
    return undef;
  }
};

WeBoxJsRuntime::WeBoxJsRuntime(HWND owner_hwnd)
    : impl_(std::make_unique<Impl>(owner_hwnd)) {}

WeBoxJsRuntime::~WeBoxJsRuntime() {
  Dispose();
}

void WeBoxJsRuntime::Dispose() {
  if (!impl_ || impl_->disposed) return;
  impl_->disposed = true;
  for (auto& kv : impl_->pending_calls) {
    kv.second->Success(flutter::EncodableValue("{\"ok\":false,\"code\":\"DISPOSED\",\"message\":\"Runtime disposed\"}"));
  }
  impl_->pending_calls.clear();
  impl_->ReleasePromiseTasks();
  for (auto& kv : impl_->contexts) {
    impl_->chakra.release(kv.second.second, nullptr);
  }
  impl_->contexts.clear();
  if (impl_->runtime) {
    impl_->chakra.set_current_context(nullptr);
    impl_->chakra.dispose_runtime(impl_->runtime);
    impl_->runtime = nullptr;
  }
}

void WeBoxJsRuntime::HandleMethodCall(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  if (call.method_name() != "invokeWeBox") {
    result->NotImplemented();
    return;
  }
  const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
  if (!args) {
    result->Error("INVALID_ARGS", "Missing WeBox JS arguments");
    return;
  }

  auto get_str = [&](const char* key) -> std::string {
    auto it = args->find(flutter::EncodableValue(key));
    if (it == args->end()) return "";
    const auto* s = std::get_if<std::string>(&it->second);
    return s ? *s : "";
  };

  std::string source_id = get_str("sourceId");
  std::string script = get_str("script");
  std::string action = get_str("action");
  std::string bootstrap = get_str("bootstrap");
  if (source_id.empty() || script.empty() || action.empty() || bootstrap.empty()) {
    result->Error("INVALID_ARGS", "Missing required WeBox JS parameters");
    return;
  }

  std::string params_json = "{}";
  if (auto it = args->find(flutter::EncodableValue("params")); it != args->end()) {
    params_json = EncodableToJson(it->second);
  }
  std::string settings_json = "{}";
  if (auto it = args->find(flutter::EncodableValue("settings")); it != args->end()) {
    settings_json = EncodableToJson(it->second);
  }

  JsContextRef ctx = nullptr;
  std::string err;
  if (!impl_->EnsureContext(source_id, bootstrap, script, &ctx, &err)) {
    result->Success(flutter::EncodableValue("{\"ok\":false,\"code\":\"JS_INIT_ERROR\",\"message\":" + JsonEscape(err) + "}"));
    return;
  }

  impl_->active_source_id = source_id;
  int call_id = ++impl_->call_seq;
  impl_->pending_calls[call_id] = std::move(result);

  // 35 秒执行超时保护（与 macOS/Android 对齐），防止插件死锁或挂起 Promise
  HWND target_hwnd = impl_->owner_hwnd;
  std::thread([call_id, target_hwnd]() {
    std::this_thread::sleep_for(std::chrono::seconds(35));
    PostMessageW(target_hwnd, kWmWeBoxTimeoutCheck, static_cast<WPARAM>(call_id), 0);
  }).detach();

  JsValueRef global = nullptr;
  impl_->chakra.get_global(&global);
  JsValueRef runner = impl_->GetProp(global, L"__wbx_run_action");
  if (!runner) {
    auto it = impl_->pending_calls.find(call_id);
    if (it != impl_->pending_calls.end()) {
      auto res = std::move(it->second);
      impl_->pending_calls.erase(it);
      res->Success(flutter::EncodableValue("{\"ok\":false,\"code\":\"RUNTIME_ERROR\",\"message\":\"__wbx_run_action missing\"}"));
    }
    return;
  }

  JsValueRef call_id_val = nullptr;
  impl_->chakra.int_to_num(call_id, &call_id_val);
  JsValueRef call_args[5] = {
      global,
      call_id_val,
      impl_->Utf8ToJsString(action),
      impl_->Utf8ToJsString(params_json),
      impl_->Utf8ToJsString(settings_json),
  };
  JsValueRef out = nullptr;
  if (impl_->chakra.call_fn(runner, call_args, 5, &out) != 0) {
    JsValueRef exc = nullptr;
    impl_->chakra.get_exception(&exc);
    auto it = impl_->pending_calls.find(call_id);
    if (it != impl_->pending_calls.end()) {
      auto res = std::move(it->second);
      impl_->pending_calls.erase(it);
      res->Success(flutter::EncodableValue("{\"ok\":false,\"code\":\"RUNTIME_ERROR\",\"message\":" + JsonEscape(impl_->JsValueToUtf8(exc)) + "}"));
    }
  }
}

bool WeBoxJsRuntime::HandleWindowMessage(UINT message, WPARAM wparam, LPARAM lparam) {
  if (message == kWmWeBoxPromiseTasks) {
    if (impl_ && !impl_->disposed) impl_->DrainPromiseTasks();
    return true;
  }
  if (message == kWmWeBoxTimeoutCheck) {
    if (!impl_ || impl_->disposed) return true;
    int call_id = static_cast<int>(wparam);
    auto it = impl_->pending_calls.find(call_id);
    if (it != impl_->pending_calls.end()) {
      auto res = std::move(it->second);
      impl_->pending_calls.erase(it);
      res->Success(flutter::EncodableValue(
          "{\"ok\":false,\"code\":\"TIMEOUT\",\"message\":\"WeBox JS 执行超过 35 秒超时\"}"));
    }
    return true;
  }
  if (message != kWmWeBoxHttpComplete) return false;
  auto* payload = reinterpret_cast<HttpResponsePayload*>(lparam);
  if (!payload) return true;
  if (!impl_ || impl_->disposed || impl_->contexts.empty()) {
    delete payload;
    return true;
  }

  auto ctx_it = impl_->contexts.find(payload->source_id);
  if (ctx_it == impl_->contexts.end()) {
    delete payload;
    return true;
  }
  impl_->chakra.set_current_context(ctx_it->second.second);
  JsValueRef global = nullptr;
  impl_->chakra.get_global(&global);
  JsValueRef resolver = impl_->GetProp(global, L"__wbx_http_resolve");
  if (resolver) {
    JsValueRef req_id_val = nullptr;
    JsValueRef null_val = nullptr;
    impl_->chakra.int_to_num(payload->req_id, &req_id_val);
    impl_->chakra.get_undef(&null_val);
    JsValueRef args[4] = {
        global,
        req_id_val,
        null_val,
        impl_->Utf8ToJsString(payload->result_json),
    };
    JsValueRef out = nullptr;
    if (impl_->chakra.call_fn(resolver, args, 4, &out) != 0) {
      JsValueRef exc = nullptr;
      impl_->chakra.get_exception(&exc);
    }
  }
  delete payload;
  return true;
}
