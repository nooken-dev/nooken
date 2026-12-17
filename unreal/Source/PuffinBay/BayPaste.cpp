#include "Island.h"
#include "Engine/Texture2D.h"
#include "GameFramework/PlayerController.h"
#include "HAL/FileManager.h"
#include "ImageUtils.h"
#include "Misc/FileHelper.h"
#if PLATFORM_WINDOWS
#include "Windows/WindowsHWrapper.h"
#endif

namespace Bay
{
#if PLATFORM_WINDOWS
// Read the DIB only while Windows owns the buffer. Rows are padded to a
// DWORD boundary, and a positive DIB height means bottom-to-top rows.
static bool ReadBitmap(const uint8* Source, SIZE_T Length, TArray<FColor>& Pixels, FIntPoint& Dimensions)
{
    if (!Source || Length < sizeof(BITMAPINFOHEADER)) return false;
    BITMAPINFOHEADER Header;
    FMemory::Memcpy(&Header, Source, sizeof(Header));
    if (Header.biSize < sizeof(Header) || Header.biSize > Length || Header.biPlanes != 1 || Header.biWidth < 1 ||
        Header.biWidth > 16384 || Header.biHeight == 0 || Header.biHeight < -16384 || Header.biHeight > 16384 ||
        (Header.biBitCount != 24 && Header.biBitCount != 32) ||
        (Header.biCompression != BI_RGB && Header.biCompression != BI_BITFIELDS))
        return false;
    const int Width = Header.biWidth, HeightPx = FMath::Abs(int(Header.biHeight));
    const int BytesPerPixel = Header.biBitCount / 8;
    const int Stride = (Width * BytesPerPixel + 3) & ~3;
    if (int64(Width) * HeightPx > 32000000) return false;
    SIZE_T Offset = SIZE_T(Header.biSize) + SIZE_T(Header.biClrUsed) * 4;
    if (Header.biCompression == BI_BITFIELDS)
    {
        if (Header.biSize == sizeof(Header)) Offset += 12;
        if (Length < sizeof(Header) + 12 || Offset < sizeof(Header) + 12) return false;
        uint32 Masks[3];
        FMemory::Memcpy(Masks, Source + sizeof(Header), sizeof(Masks));
        if (Masks[0] != 0xff0000 || Masks[1] != 0xff00 || Masks[2] != 0xff) return false;
    }
    if (Offset > Length || SIZE_T(Stride) * HeightPx > Length - Offset) return false;
    const bool Alpha =
        Header.biSize >= sizeof(BITMAPV5HEADER) && BytesPerPixel == 4 && Header.biCompression == BI_BITFIELDS;
    Pixels.SetNumUninitialized(Width * HeightPx);
    Dimensions = FIntPoint(Width, HeightPx);
    for (int Y = 0; Y < HeightPx; ++Y)
    {
        const auto* Line = Source + Offset + (Header.biHeight > 0 ? HeightPx - 1 - Y : Y) * Stride;
        for (int X = 0; X < Width; ++X)
        {
            const auto* Pixel = Line + X * BytesPerPixel;
            const int A = Alpha ? Pixel[3] : 255;
            auto White = [A](int Channel) { return uint8(255 - ((255 - Channel) * A + 127) / 255); };
            Pixels[Y * Width + X] = FColor(White(Pixel[2]), White(Pixel[1]), White(Pixel[0]), 255);
        }
    }
    return true;
}
#endif

bool FIsland::ReadClipboardImage()
{
#if PLATFORM_WINDOWS
    if (Testing || !::OpenClipboard(nullptr)) return false;
    FIntPoint Size = FIntPoint::ZeroValue;
    bool Decoded = false;
    for (UINT Format : {UINT(CF_DIBV5), UINT(CF_DIB)})
    {
        HANDLE Data = ::GetClipboardData(Format);
        if (!Data) continue;
        const SIZE_T Bytes = ::GlobalSize(Data);
        const auto* Start = static_cast<const uint8*>(::GlobalLock(Data));
        if (!Start) continue;
        Decoded = ReadBitmap(Start, Bytes, PastePixels, Size);
        ::GlobalUnlock(Data);
        if (Decoded) break;
    }
    ::CloseClipboard();
    if (!Decoded) return false;
    PastePreview = UTexture2D::CreateTransient(
        Size.X, Size.Y, PF_B8G8R8A8, NAME_None,
        TConstArrayView64<uint8>(reinterpret_cast<const uint8*>(PastePixels.GetData()), PastePixels.Num() * 4));
    if (!PastePreview)
    {
        PastePixels.Empty();
        return false;
    }
    Owner->Resources.Add(PastePreview);
    PastePreview->UpdateResource();
    PasteRect = FIntRect(FIntPoint::ZeroValue, Size);
    Open(TEXT("Paste"));
    return true;
#else
    return false;
#endif
}

void FIsland::ClearClipboardImage()
{
    if (PastePreview) Owner->Resources.Remove(PastePreview);
    PastePreview = nullptr;
    PastePixels.Empty();
    Cropping = false;
}

void FIsland::CropImage()
{
    if (!PastePreview || !PasteBounds.bIsValid) return;
    const int Width = PastePreview->GetSizeX(), HeightPx = PastePreview->GetSizeY();
    const Point Local = (Mouse - PasteBounds.Min) / PasteBounds.GetSize();
    const FIntPoint Pixel(FMath::Clamp(FMath::FloorToInt32(Local.X * Width), 0, Width - 1),
                          FMath::Clamp(FMath::FloorToInt32(Local.Y * HeightPx), 0, HeightPx - 1));
    if (PasteBounds.IsInside(Mouse) && PC->WasInputKeyJustPressed(EKeys::LeftMouseButton))
    {
        PasteStart = Pixel;
        Cropping = true;
    }
    if (!Cropping) return;
    if (Pixel != PasteStart)
        PasteRect = FIntRect(FMath::Min(Pixel.X, PasteStart.X), FMath::Min(Pixel.Y, PasteStart.Y),
                             FMath::Max(Pixel.X, PasteStart.X) + 1, FMath::Max(Pixel.Y, PasteStart.Y) + 1);
    if (!PC->IsInputKeyDown(EKeys::LeftMouseButton)) Cropping = false;
}

void FIsland::SaveClipboardImage()
{
    if (!PastePreview || PasteRect.Width() <= 0 || PasteRect.Height() <= 0) return;
    const int Width = PastePreview->GetSizeX();
    TArray<FColor> Cropped;
    Cropped.Reserve(PasteRect.Width() * PasteRect.Height());
    for (int Y = PasteRect.Min.Y; Y < PasteRect.Max.Y; ++Y)
        Cropped.Append(PastePixels.GetData() + Y * Width + PasteRect.Min.X, PasteRect.Width());
    TArray64<uint8> Encoded;
    FImageUtils::PNGCompressImageArray(PasteRect.Width(), PasteRect.Height(), Cropped, Encoded);
    const FString Directory = Profile / TEXT("Snapshots");
    const FString Path = Directory / (TEXT("Clipboard ") + Id() + TEXT(".png"));
    if (Encoded.IsEmpty() || !IFileManager::Get().MakeDirectory(*Directory, true) ||
        !FFileHelper::SaveArrayToFile(Encoded, *Path))
    {
        Toast(TEXT("Could not save the clipboard image"));
        return;
    }
    Task(TEXT("import"), Json({{TEXT("path"), Path}, {TEXT("holder"), TEXT("bag")}}));
    Back();
}
} // namespace Bay
