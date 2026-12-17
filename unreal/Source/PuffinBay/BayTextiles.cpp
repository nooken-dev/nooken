#include "Island.h"
#include "Engine/Texture2D.h"
#include "Misc/Crc.h"

namespace Bay
{
UTexture2D* FIsland::PatternTexture(const Obj& Design)
{
    const auto Threads = Str(Design, TEXT("palette"));
    const auto FabricPixels = Str(Design, TEXT("pixels"));
    if (Threads.Len() != 96 || FabricPixels.Len() != 576) return nullptr;
    const FString CacheKey = Threads + FabricPixels;
    if (auto* Saved = PatternImages.Find(CacheKey))
        if (Saved->IsValid()) return Saved->Get();
    FColor ThreadColors[16];
    for (int I = 0; I < 16; ++I)
        ThreadColors[I] = FColor::FromHex(Threads.Mid(I * 6, 6));
    TArray<FColor> Pixels;
    Pixels.Reserve(576);
    for (TCHAR Symbol : FabricPixels)
    {
        if (!FChar::IsHexDigit(Symbol)) return nullptr;
        Pixels.Add(ThreadColors[FParse::HexDigit(Symbol)]);
    }
    auto* Texture = UTexture2D::CreateTransient(
        24, 24, PF_B8G8R8A8, NAME_None,
        TConstArrayView64<uint8>(reinterpret_cast<const uint8*>(Pixels.GetData()), Pixels.Num() * 4));
    if (!Texture) return nullptr;
    Texture->AddressX = Texture->AddressY = TA_Clamp;
    Texture->Filter = TF_Nearest;
    Texture->SRGB = true;
    Texture->UpdateResource();
    // The material instance owns the live texture. An obsolete design can
    // be collected after its last prop and preview have been replaced.
    if (PatternImages.Num() >= 64)
        for (auto It = PatternImages.CreateIterator(); It; ++It)
            if (!It.Value().IsValid()) It.RemoveCurrent();
    PatternImages.Add(CacheKey, Texture);
    return Texture;
}

void FIsland::DyeOutfit()
{
    if (People.IsEmpty() || !Display) return;
    const auto Design = Child(Settings, TEXT("shirt_pattern"));
    if (!Design) return;
    UTexture2D* Swatch = PatternTexture(Design);
    if (!Swatch) return;
    for (auto& SectionPart : People[0].Parts)
    {
        if (!SectionPart.Node || SectionPart.Name != TEXT("Body")) continue;
        auto* Surface = SectionPart.Node->GetProcMeshSection(0);
        if (!Surface) return;
        FProcMeshSection Body = *Surface, Shirt;
        Body.ProcIndexBuffer.Reset();
        Shirt.SectionLocalBox = Surface->SectionLocalBox;
        Shirt.ProcVertexBuffer = Surface->ProcVertexBuffer;
        // The source character encodes the cloth colour slot in UV0.x.
        // Split the two jersey materials from skin, trim and accessories.
        for (int I = 0; I + 2 < Surface->ProcIndexBuffer.Num(); I += 3)
        {
            const auto& V = Surface->ProcVertexBuffer[Surface->ProcIndexBuffer[I]];
            const int Index = int(V.UV0.X * 64.);
            auto& Target = (Index == 1 || Index == 2) ? Shirt : Body;
            Target.ProcIndexBuffer.Append(Surface->ProcIndexBuffer.GetData() + I, 3);
        }
        if (Shirt.ProcIndexBuffer.IsEmpty()) return;
        for (auto& V : Shirt.ProcVertexBuffer)
            V.UV0 = Point(.5 + V.Position.Y / 46., (43. - V.Position.Z) / 45.);
        SectionPart.Node->SetProcMeshSection(0, Body);
        SectionPart.Node->SetProcMeshSection(1, Shirt);
        auto* Instance = UMaterialInstanceDynamic::Create(Display, SectionPart.Node);
        Instance->SetTextureParameterValue(TEXT("Picture"), Swatch);
        SectionPart.Node->SetMaterial(1, Instance);
        return;
    }
}
} // namespace Bay
