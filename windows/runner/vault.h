#pragma once
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>
#include <wincred.h>
#pragma comment(lib, "Advapi32.lib")
#pragma comment(lib, "Winmm.lib")
#include <mmsystem.h>

inline void RegisterVault(flutter::BinaryMessenger* messenger) {
  using V = flutter::EncodableValue;
  flutter::MethodChannel<V> channel(messenger, "astra/os",
      &flutter::StandardMethodCodec::GetInstance());
  channel.SetMethodCallHandler([](const auto& call, auto result) {
    const auto& op = call.method_name();
    if (op == "ring") {
      PlaySoundW(L"SystemExclamation", nullptr, SND_ALIAS | SND_ASYNC);
      return result->Success();
    }
    wchar_t target[] = L"space.zybytes.astra/database-v1";
    if (op == "read") {
      PCREDENTIALW c = nullptr;
      if (!CredReadW(target, CRED_TYPE_GENERIC, 0, &c)) {
        if (GetLastError() == ERROR_NOT_FOUND) return result->Success();
        return result->Error("read", "Credential Manager");
      }
      std::string data(reinterpret_cast<char*>(c->CredentialBlob), c->CredentialBlobSize);
      SecureZeroMemory(c->CredentialBlob, c->CredentialBlobSize);
      CredFree(c);
      return result->Success(V(data));
    }
    if (op == "write") {
      const auto& s = std::get<std::string>(*call.arguments());
      CREDENTIALW c{};
      c.Type = CRED_TYPE_GENERIC;
      c.TargetName = target;
      c.Persist = CRED_PERSIST_LOCAL_MACHINE;
      c.CredentialBlobSize = static_cast<DWORD>(s.size());
      c.CredentialBlob = reinterpret_cast<LPBYTE>(const_cast<char*>(s.data()));
      if (!CredWriteW(&c, 0)) return result->Error("write","Credential Manager");
      return result->Success();
    }
    if (op == "clear") {
      if (!CredDeleteW(target,CRED_TYPE_GENERIC,0) && GetLastError()!=ERROR_NOT_FOUND)
        return result->Error("clear","Credential Manager");
      return result->Success();
    }
    result->NotImplemented();
  });
}
