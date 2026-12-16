// Windows-side timing check for an explicitly launched WSLg Puffin Bay QA walk.
// Count capture timestamps only. Never map, copy, encode or save the game's pixels.
// This is a standalone observer, never loaded by the player.
#include <windows.h>
#include <d3d11.h>
#include <windows.graphics.capture.interop.h>
#include <windows.graphics.directx.direct3d11.interop.h>
#include <winrt/Windows.Foundation.h>
#include <winrt/Windows.Graphics.Capture.h>
#include <winrt/Windows.Graphics.DirectX.Direct3D11.h>
#include <cstdio>
#include <vector>
#include <mutex>
#include <memory>
#include <algorithm>
#include <chrono>
#include <cwchar>
#include <cmath>
using namespace winrt;
using namespace winrt::Windows::Graphics::Capture;
using namespace winrt::Windows::Graphics::DirectX;
using namespace std::chrono_literals;

static HWND puffinWindow()
{
    HWND hwnd = FindWindowW(nullptr, L"GameOS   \x00b7   Puffin Bay (DEBUG) (PuffinBay)");
    wchar_t path[MAX_PATH]{};
    if (!hwnd || !IsWindowVisible(hwnd) || IsIconic(hwnd))
        return nullptr;
    DWORD pid = 0, len = MAX_PATH;
    GetWindowThreadProcessId(hwnd, &pid);
    HANDLE proc = OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid);
    if (!proc)
        return nullptr;
    bool ok = QueryFullProcessImageNameW(proc, 0, path, &len) && wcsrchr(path, L'\\') &&
              !_wcsicmp(wcsrchr(path, L'\\') + 1, L"msrdc.exe");
    CloseHandle(proc);
    return ok ? hwnd : nullptr;
}

struct Stats {
    std::mutex m;
    std::vector<int64_t> time;
    int errors = 0;
};

int main()
try {
    init_apartment(apartment_type::multi_threaded);
    HWND window = puffinWindow();
    if (!window) {
        puts("No visible Puffin Bay debug surface from WSLg");
        return 2;
    }
    com_ptr<ID3D11Device> device;
    check_hresult(D3D11CreateDevice(nullptr, D3D_DRIVER_TYPE_HARDWARE, nullptr,
                                    D3D11_CREATE_DEVICE_BGRA_SUPPORT, nullptr, 0, D3D11_SDK_VERSION,
                                    device.put(), nullptr, nullptr));
    Direct3D11::IDirect3DDevice dev{nullptr};
    check_hresult(CreateDirect3D11DeviceFromDXGIDevice(
        device.as<IDXGIDevice>().get(), reinterpret_cast<::IInspectable **>(put_abi(dev))));
    auto interop = get_activation_factory<GraphicsCaptureItem, IGraphicsCaptureItemInterop>();
    GraphicsCaptureItem item{nullptr};
    check_hresult(interop->CreateForWindow(window, guid_of<GraphicsCaptureItem>(), put_abi(item)));
    auto size = item.Size();
    auto pool = Direct3D11CaptureFramePool::CreateFreeThreaded(
        dev, DirectXPixelFormat::B8G8R8A8UIntNormalized, 4, size);
    auto session = pool.CreateCaptureSession(item);
    session.IsCursorCaptureEnabled(false);
    try {
        session.MinUpdateInterval(1ms);
        printf("minimum interval %.3f ms, ", session.MinUpdateInterval().count() / 10000.);
    } catch (...) {
        puts("using default minimum");
    }
    auto s = std::make_shared<Stats>();
    s->time.reserve(4000);
    auto token = pool.FrameArrived([s](const Direct3D11CaptureFramePool &sender, auto &&) {
        try {
            auto frame = sender.TryGetNextFrame();
            if (!frame)
                return;
            auto tick = frame.SystemRelativeTime().count();
            frame.Close();
            std::lock_guard lock(s->m);
            s->time.push_back(tick);
        } catch (...) {
            std::lock_guard lock(s->m);
            s->errors++;
        }
    });
    printf("%d x %d\n", size.Width, size.Height);
    fflush(stdout);
    if (puffinWindow() != window)
        return 4;
    session.StartCapture();
    Sleep(650);
    {
        std::lock_guard lock(s->m);
        s->time.clear();
    }
    Sleep(12000);
    pool.FrameArrived(token);
    session.Close();
    pool.Close();
    std::lock_guard lock(s->m);
    if (s->time.size() < 4)
        return 3;
    auto &t = s->time;
    std::sort(t.begin(), t.end());
    double span = (t.back() - t.front()) / 1e7;
    if (span <= 0)
        return 6;
    std::vector<double> intervals;
    for (size_t i = 1; i < t.size(); i++)
        intervals.push_back((t[i] - t[i - 1]) / 10000.);
    std::sort(intervals.begin(), intervals.end());
    printf("WGC count=%zu duration=%.4f fps=%.3f median_ms=%.3f p95_ms=%.3f max_ms=%.3f errors=%d\n",
           t.size(), span, intervals.size() / span, intervals[intervals.size() / 2],
           intervals[(size_t)std::ceil(intervals.size() * .95) - 1], intervals.back(), s->errors);
    return s->errors == 0 ? 0 : 7;
} catch (hresult_error const &e) {
    fwprintf(stderr, L"Failed 0x%08x %ls\n", int(e.code()), e.message().c_str());
    return 5;
}
