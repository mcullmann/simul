#include "clipboard.h"

#include <cstring>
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

// Übergibt eine Kopie der Daten an die geöffnete Zwischenablage.
bool Put(UINT format, const void* data, size_t size) {
  const HGLOBAL memory = ::GlobalAlloc(GMEM_MOVEABLE, size);
  if (!memory) return false;
  void* target = ::GlobalLock(memory);
  if (!target) {
    ::GlobalFree(memory);
    return false;
  }
  ::memcpy(target, data, size);
  ::GlobalUnlock(memory);
  // Nach Erfolg gehört der Speicher dem System.
  if (::SetClipboardData(format, memory)) return true;
  ::GlobalFree(memory);
  return false;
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

bool WriteSecretClipboard(HWND window, const std::string& text) {
  const int size = ::MultiByteToWideChar(
      CP_UTF8, 0, text.data(), static_cast<int>(text.size()), nullptr, 0);
  std::wstring wide(size, L'\0');
  ::MultiByteToWideChar(CP_UTF8, 0, text.data(), static_cast<int>(text.size()),
                        wide.data(), size);
  if (!::OpenClipboard(window)) return false;
  const DWORD no = 0;
  // Erst die Kennzeichnung, dann der Text: Ohne sie kommt er nicht hinein.
  const bool done =
      ::EmptyClipboard() &&
      Put(::RegisterClipboardFormatW(
              L"ExcludeClipboardContentFromMonitorProcessing"),
          &no, sizeof(no)) &&
      Put(::RegisterClipboardFormatW(L"CanIncludeInClipboardHistory"), &no,
          sizeof(no)) &&
      Put(::RegisterClipboardFormatW(L"CanUploadToCloudClipboard"), &no,
          sizeof(no)) &&
      Put(CF_UNICODETEXT, wide.c_str(), (wide.size() + 1) * sizeof(wchar_t));
  ::CloseClipboard();
  return done;
}
