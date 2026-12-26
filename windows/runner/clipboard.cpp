#include "clipboard.h"

#include <cwchar>

namespace {

// Ob in diesem Format die Zahl null liegt. Damit verbietet eine App den Verlauf
// oder den Abgleich zwischen Geräten.
bool Forbids(const wchar_t* format) {
  const HANDLE data = ::GetClipboardData(::RegisterClipboardFormatW(format));
  if (!data || ::GlobalSize(data) < sizeof(DWORD)) return false;
  const auto* value = static_cast<const DWORD*>(::GlobalLock(data));
  if (!value) return false;
  const bool forbids = *value == 0;
  ::GlobalUnlock(data);
  return forbids;
}

bool Present(const wchar_t* format) {
  return ::IsClipboardFormatAvailable(::RegisterClipboardFormatW(format)) != 0;
}

// Die ersten drei Namen stehen bei Microsoft unter „Clipboard Formats“, den
// vierten benutzen Passwort-Manager wie KeePass seit Langem.
bool Secret() {
  return Present(L"ExcludeClipboardContentFromMonitorProcessing") ||
         Forbids(L"CanIncludeInClipboardHistory") ||
         Forbids(L"CanUploadToCloudClipboard") ||
         Present(L"Clipboard Viewer Ignore");
}

std::optional<std::string> Text() {
  const HANDLE data = ::GetClipboardData(CF_UNICODETEXT);
  if (!data) return std::nullopt;
  const auto* wide = static_cast<const wchar_t*>(::GlobalLock(data));
  if (!wide) return std::nullopt;
  const int length = static_cast<int>(
      ::wcsnlen(wide, ::GlobalSize(data) / sizeof(wchar_t)));
  std::string text;
  if (length > 0) {
    const int size = ::WideCharToMultiByte(CP_UTF8, 0, wide, length, nullptr, 0,
                                           nullptr, nullptr);
    text.resize(size);
    ::WideCharToMultiByte(CP_UTF8, 0, wide, length, text.data(), size, nullptr,
                          nullptr);
  }
  ::GlobalUnlock(data);
  return text;
}

}  // namespace

int64_t ClipboardChange() {
  return ::GetClipboardSequenceNumber();
}

std::optional<ClipboardText> ReadClipboard(HWND window) {
  if (!::OpenClipboard(window)) return std::nullopt;
  ClipboardText found;
  found.secret = Secret();
  if (!found.secret) found.text = Text();
  ::CloseClipboard();
  return found;
}
