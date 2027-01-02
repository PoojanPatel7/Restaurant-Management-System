#pragma once

// Minimal Win32 fallback for <atlstr.h> (CA2W / CW2A) used by
// flutter_secure_storage_windows when Visual Studio's optional C++ ATL
// component is not installed. Only added to include paths by CMake when the
// system <atlstr.h> header is unavailable.

#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>

#include <string>

class CA2W {
 public:
  explicit CA2W(LPCSTR psz, UINT code_page = CP_ACP) noexcept : m_psz(nullptr) {
    if (psz == nullptr) {
      return;
    }
    const int needed = MultiByteToWideChar(code_page, 0, psz, -1, nullptr, 0);
    if (needed <= 0) {
      buffer_.assign(1, L'\0');
    } else {
      buffer_.resize(static_cast<size_t>(needed));
      MultiByteToWideChar(code_page, 0, psz, -1, buffer_.data(), needed);
    }
    m_psz = buffer_.data();
  }

  CA2W(const CA2W&) = delete;
  CA2W& operator=(const CA2W&) = delete;

  operator LPWSTR() const noexcept { return m_psz; }

  LPWSTR m_psz;

 private:
  std::wstring buffer_;
};

class CW2A {
 public:
  explicit CW2A(LPCWSTR psz, UINT code_page = CP_ACP) noexcept
      : m_psz(nullptr) {
    if (psz == nullptr) {
      return;
    }
    const int needed = WideCharToMultiByte(
        code_page, 0, psz, -1, nullptr, 0, nullptr, nullptr);
    if (needed <= 0) {
      buffer_.assign(1, '\0');
    } else {
      buffer_.resize(static_cast<size_t>(needed));
      WideCharToMultiByte(
          code_page, 0, psz, -1, buffer_.data(), needed, nullptr, nullptr);
    }
    m_psz = buffer_.data();
  }

  CW2A(const CW2A&) = delete;
  CW2A& operator=(const CW2A&) = delete;

  operator LPSTR() const noexcept { return m_psz; }

  LPSTR m_psz;

 private:
  std::string buffer_;
};
