#include "BayPaintCommandlet.h"

#if WITH_EDITOR
#include "Materials/Material.h"
#include "Materials/MaterialExpressionConstant.h"
#include "Materials/MaterialExpressionCustom.h"
#include "Materials/MaterialExpressionMultiply.h"
#include "Materials/MaterialExpressionScalarParameter.h"
#include "Materials/MaterialExpressionTextureCoordinate.h"
#include "Materials/MaterialExpressionTextureSampleParameter2D.h"
#include "Materials/MaterialExpressionTime.h"
#include "Materials/MaterialExpressionVectorParameter.h"
#include "Materials/MaterialExpressionVertexColor.h"
#include "Materials/MaterialExpressionWorldPosition.h"
#include "Engine/Texture2D.h"
#include "Misc/FileHelper.h"
#include "Misc/PackageName.h"
#include "UObject/SavePackage.h"

namespace
{
template <class T> T* Node(UMaterial* Mat)
{
    T* N = NewObject<T>(Mat);
    Mat->GetExpressionCollection().AddExpression(N);
    return N;
}

void Pin(UMaterialExpressionCustom* Fn, FName Name, UMaterialExpression* Expr)
{
    FCustomInput& Slot = Fn->Inputs.AddDefaulted_GetRef();
    Slot.InputName = Name;
    Slot.Input.Connect(0, Expr);
}

bool MakePaint(const FString& Name)
{
    const FString Path = TEXT("/Game/Paint/") + Name;
    UPackage* Package = CreatePackage(*Path);
    // These packages are entirely generated here. An earlier .uasset on
    // disk must not cause SavePackage to reject a partially loaded asset.
    Package->MarkAsFullyLoaded();
    UMaterial* Mat = NewObject<UMaterial>(Package, *Name, RF_Public | RF_Standalone);
    Mat->TwoSided = true;
    const auto Connect = [Mat](EMaterialProperty Property, UMaterialExpression* Expr) {
        Mat->GetExpressionInputForProperty(Property)->Connect(0, Expr);
    };
    if (Name == TEXT("Screen"))
    {
        Mat->SetShadingModel(MSM_Unlit);
        auto* Image = Node<UMaterialExpressionTextureSampleParameter2D>(Mat);
        Image->ParameterName = TEXT("Picture");
        Image->Texture =
            LoadObject<UTexture2D>(nullptr, TEXT("/Engine/EngineResources/WhiteSquareTexture.WhiteSquareTexture"));
        if (!Image->Texture) return false;
        Connect(MP_EmissiveColor, Image);
    }
    else
    {
        auto* Color = Node<UMaterialExpressionVertexColor>(Mat);
        auto* Uv = Node<UMaterialExpressionTextureCoordinate>(Mat);
        auto* Data = Node<UMaterialExpressionTextureCoordinate>(Mat);
        Data->CoordinateIndex = 1;
        auto* T = Node<UMaterialExpressionTime>(Mat);
        auto* World = Node<UMaterialExpressionWorldPosition>(Mat);
        auto* Weather = Node<UMaterialExpressionVectorParameter>(Mat);
        Weather->ParameterName = TEXT("Weather");
        Weather->DefaultValue = FLinearColor::Black;
        for (bool Vertex : {false, true})
        {
            auto* Shader = Node<UMaterialExpressionCustom>(Mat);
            Shader->OutputType = CMOT_Float3;
            Shader->Inputs.Reset();
            Pin(Shader, TEXT("Ink"), Color);
            Pin(Shader, TEXT("UV"), Uv);
            Pin(Shader, TEXT("Tag"), Data);
            Pin(Shader, TEXT("Seconds"), T);
            Pin(Shader, TEXT("Pos"), World);
            Pin(Shader, TEXT("Climate"), Weather);
            const FString Source =
                FPaths::ProjectDir() / TEXT("Shaders") / (Vertex ? TEXT("Motion.ush") : TEXT("Pigment.ush"));
            if (!FFileHelper::LoadFileToString(Shader->Code, *Source)) return false;
            if (Vertex)
            {
                Connect(MP_WorldPositionOffset, Shader);
                continue;
            }
            Connect(MP_BaseColor, Shader);
            auto* Ambient = Node<UMaterialExpressionVectorParameter>(Mat);
            Ambient->ParameterName = TEXT("Ambient");
            Ambient->DefaultValue = FLinearColor(.42f, .49f, .57f);
            auto* Fill = Node<UMaterialExpressionMultiply>(Mat);
            Fill->A.Connect(0, Shader);
            Fill->B.Connect(0, Ambient);
            Connect(MP_EmissiveColor, Fill);
        }
        auto* Roughness = Node<UMaterialExpressionConstant>(Mat);
        Roughness->R = .79f;
        Connect(MP_Roughness, Roughness);
        auto* Spec = Node<UMaterialExpressionConstant>(Mat);
        Spec->R = .18f;
        Connect(MP_Specular, Spec);
    }
    Mat->PreEditChange(nullptr);
    Mat->PostEditChange();
    FSavePackageArgs Args;
    Args.TopLevelFlags = RF_Public | RF_Standalone;
    Args.SaveFlags = SAVE_None;
    const FString File = FPackageName::LongPackageNameToFilename(Path, FPackageName::GetAssetPackageExtension());
    return UPackage::SavePackage(Package, Mat, *File, Args);
}
} // namespace
#endif

int32 UBayPaintCommandlet::Main(const FString& Params)
{
#if WITH_EDITOR
    return MakePaint(TEXT("Island")) && MakePaint(TEXT("Screen")) ? 0 : 1;
#else
    return 1;
#endif
}
