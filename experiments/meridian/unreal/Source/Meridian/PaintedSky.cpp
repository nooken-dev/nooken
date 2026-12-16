#include "Meridian.h"

#include "Async/ParallelFor.h"
#include "Engine/Texture2D.h"
#include "ImageCore.h"
#include "ImageUtils.h"
#include "Materials/MaterialInstanceDynamic.h"
#include "ProceduralMeshComponent.h"

namespace
{
    constexpr float Lower = -0.13f;
    constexpr float Upper = 0.78f;
    constexpr float VerticalScale = 1.76f;
    constexpr float VerticalOrigin = 0.838f;
    constexpr double YawOrigin = 0.361;

    // Mirror the projection and linear-light haze in game/field/sky.gdshader.
    // Height interpolation and fog are calculated once when loading the PNG,
    // leaving one ordinary bilinear texture sample per sky pixel at runtime.
    UTexture2D* BakeSky(FImage& Source)
    {
        Source.ChangeFormat(ERawImageFormat::BGRA8, EGammaSpace::sRGB);
        const int32 Width = Source.SizeX;
        const int32 Height = FMath::CeilToInt((Upper - Lower) * VerticalScale * Source.SizeY);
        FImage Layer(Width, Height, ERawImageFormat::BGRA8, EGammaSpace::Linear);
        const auto Pixels = Source.AsBGRA8();
        auto Result = Layer.AsBGRA8();
        ParallelFor(Height, [&](int32 Y)
        {
            const float A = FMath::Lerp(Upper, Lower, (Y + 0.5f) / Height);
            const float Row = FMath::Clamp(VerticalOrigin - A * VerticalScale, 0.003f, 0.997f) * Source.SizeY - 0.5f;
            const int32 First = FMath::Clamp(FMath::FloorToInt(Row), 0, Source.SizeY - 1);
            const int32 Next = FMath::Min(First + 1, Source.SizeY - 1);
            const float Top = FMath::SmoothStep(0.37f, Upper, A);
            const float Horizon = FMath::SmoothStep(Lower, -0.03f, A);
            const float Haze = 0.18f * (1.f - FMath::SmoothStep(-0.04f, 0.25f, A));
            for (int32 X = 0; X < Width; ++X)
            {
                const FLinearColor P = FLinearColor::FromSRGBColor(Pixels[First * Width + X]);
                const FLinearColor Q = FLinearColor::FromSRGBColor(Pixels[Next * Width + X]);
                FLinearColor Brush = FMath::Lerp(P, Q, FMath::Max(0.f, Row - First));
                Brush = FMath::Lerp(Brush, FLinearColor(0.012f, 0.118f, 0.45f), Top);
                Brush = FMath::Lerp(FLinearColor(0.17f, 0.48f, 0.70f), Brush, Horizon);
                Result[Y * Width + X] = FMath::Lerp(Brush, FLinearColor(0.54f, 0.75f, 0.85f), Haze).ToFColorSRGB();
            }
        });

        UTexture2D* Texture = UTexture2D::CreateTransient(Width, Height, PF_B8G8R8A8, NAME_None, Layer.RawData);
        if (Texture)
        {
            // Stored RGB is already display-referred, as for the MRD vertex stream.
            Texture->SRGB = false;
            Texture->Filter = TF_Bilinear;
            Texture->AddressX = TA_Clamp;
            Texture->AddressY = TA_Clamp;
            Texture->UpdateResource();
        }
        return Texture;
    }

    FProcMeshSection CreateDome()
    {
        constexpr int32 HalfSegments = 128;
        constexpr int32 Rings = 48;
        constexpr int32 Columns = 2 * HalfSegments + 1;
        FProcMeshSection Section;
        for (int32 Row = -1; Row <= Rings + 1; ++Row)
        {
            const double V = FMath::Clamp(double(Row) / Rings, 0., 1.);
            const double Pitch = Row < 0 ? UE_HALF_PI : Row > Rings ? -UE_HALF_PI :
                FMath::Lerp(double(Upper), double(Lower), V);
            for (int32 Column = 0; Column < Columns; ++Column)
            {
                const double Span = double(Column) / HalfSegments;
                const double Yaw = UE_PI * (Span - YawOrigin);
                const double Horizontal = FMath::Cos(Pitch);
                FProcMeshVertex& Vertex = Section.ProcVertexBuffer.AddDefaulted_GetRef();
                Vertex.Position = 10000000. * FVector(FMath::Cos(Yaw) * Horizontal, FMath::Sin(Yaw) * Horizontal, FMath::Sin(Pitch));
                Vertex.UV0 = FVector2D(1. - FMath::Abs(Span - 1.), V);
                Section.SectionLocalBox += Vertex.Position;
                if (Row >= 0 && Column > 0)
                {
                    const uint32 I = Section.ProcVertexBuffer.Num() - 1;
                    const uint32 Face[] = {I, I - Columns, I - Columns - 1, I - 1, I, I - Columns - 1};
                    Section.ProcIndexBuffer.Append(Face, UE_ARRAY_COUNT(Face));
                }
            }
        }
        return Section;
    }
}

bool AMeridianSurveyor::LoadPaintedSky(const FString& Path)
{
    const double Start = FPlatformTime::Seconds();
    FImage Source;
    if (!FImageUtils::LoadImage(*Path, Source) || Source.SizeX < 8 || Source.SizeY < 8 ||
        Source.SizeX > 8192 || Source.SizeY > 4096 || Source.NumSlices != 1)
    {
        return false;
    }
    // Reuse UE's bundled two-sided, opaque, unlit texture material. No widget
    // or canvas is present in this scene.
    UMaterialInterface* Parent = LoadObject<UMaterialInterface>(nullptr,
        TEXT("/Engine/EngineMaterials/Widget3DPassThrough_Opaque.Widget3DPassThrough_Opaque"));
    UTexture2D* Painting = Parent ? BakeSky(Source) : nullptr;
    if (!Painting)
    {
        return false;
    }
    UProceduralMeshComponent* Dome = NewObject<UProceduralMeshComponent>(this);
    UMaterialInstanceDynamic* Sky = UMaterialInstanceDynamic::Create(Parent, Dome);
    Sky->SetTextureParameterValue(TEXT("SlateUI"), Painting);
    Sky->SetVectorParameterValue(TEXT("TintColorAndOpacity"), FLinearColor::White);
    Sky->SetVectorParameterValue(TEXT("BackColor"), FLinearColor::Transparent);
    Sky->SetScalarParameterValue(TEXT("OpacityFromTexture"), 1.f);
    Dome->SetupAttachment(GetRootComponent());
    Dome->SetAbsolute(false, true, true);
    Dome->SetCollisionEnabled(ECollisionEnabled::NoCollision);
    Dome->SetGenerateOverlapEvents(false);
    Dome->SetCanEverAffectNavigation(false);
    Dome->SetCastShadow(false);
    Dome->SetMaterial(0, Sky);
    Dome->SetProcMeshSection(0, CreateDome());
    Dome->RegisterComponent();
    UE_LOG(LogTemp, Display, TEXT("Meridian painted sky %dx%d loaded in %.1f ms."),
        Source.SizeX, Source.SizeY, (FPlatformTime::Seconds() - Start) * 1000.);
    return true;
}
