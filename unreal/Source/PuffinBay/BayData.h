#pragma once
#include "CoreMinimal.h"
#include "Dom/JsonObject.h"
#include "Serialization/JsonSerializer.h"

namespace Bay
{
using Obj = TSharedPtr<FJsonObject>;
using Val = TSharedPtr<FJsonValue>;
using List = TArray<Val>;
using Point = FVector2D;

inline Obj Read(const FString& Text)
{
    Obj Result;
    FJsonSerializer::Deserialize(TJsonReaderFactory<>::Create(Text), Result);
    return Result;
}

inline FString Write(const Obj& Object)
{
    FString Result;
    auto Writer = TJsonWriterFactory<TCHAR, TCondensedJsonPrintPolicy<TCHAR>>::Create(&Result);
    FJsonSerializer::Serialize(Object.ToSharedRef(), Writer);
    return Result;
}

struct Field
{
    Val Value;
    Field(const TCHAR* X) : Field(FString(X)) {}
    Field(const FString& X) : Value(MakeShared<FJsonValueString>(X)) {}
    Field(const Obj& X) : Value(MakeShared<FJsonValueObject>(X)) {}
    Field(const List& X) : Value(MakeShared<FJsonValueArray>(X)) {}
    Field(const Val& X) : Value(X) {}
    Field(bool X) : Value(MakeShared<FJsonValueBoolean>(X)) {}
    Field(double X) : Value(MakeShared<FJsonValueNumber>(X)) {}
    Field(int32 X) : Field(double(X)) {}
    Field(Point X) : Field(List{Field(X.X).Value, Field(X.Y).Value}) {}
};
inline Obj Json(std::initializer_list<TPair<FString, Field>> Pairs = {})
{
    auto Result = MakeShared<FJsonObject>();
    for (const auto& P : Pairs)
        Result->SetField(P.Key, P.Value.Value);
    return Result;
}
inline List Rows(std::initializer_list<Field> Values)
{
    List Result;
    for (const auto& P : Values)
        Result.Add(P.Value);
    return Result;
}
inline FString Str(const Obj& O, const FString& Key, const FString& Fallback = {})
{
    FString S;
    return O && O->TryGetStringField(Key, S) ? S : Fallback;
}
inline double Num(const Obj& O, const FString& Key, double Fallback = 0.)
{
    double V;
    return O && O->TryGetNumberField(Key, V) ? V : Fallback;
}
inline bool Flag(const Obj& O, const FString& Key, bool Fallback = false)
{
    bool V;
    return O && O->TryGetBoolField(Key, V) ? V : Fallback;
}
inline Obj Child(const Obj& O, const FString& Key)
{
    const Obj* V;
    return O && O->TryGetObjectField(Key, V) ? *V : nullptr;
}
inline const List& Array(const Obj& O, const FString& Key)
{
    static const List Empty;
    const List* V;
    return O && O->TryGetArrayField(Key, V) ? *V : Empty;
}
inline double At(const List& Items, int Index)
{
    return Items.IsValidIndex(Index) ? Items[Index]->AsNumber() : 0.;
}
inline Point XY(const Obj& Item)
{
    return Point(Num(Item, TEXT("x")), Num(Item, TEXT("z")));
}
inline Point Rotate(Point P, double Angle)
{
    double S, C;
    FMath::SinCos(&S, &C, Angle);
    return {P.X * C - P.Y * S, P.Y * C + P.X * S};
}
inline FVector World(Point P, double Height = 0.)
{
    return FVector(-P.Y, P.X, Height) * 100.;
}
inline Point Flat(FVector V)
{
    return {V.Y * .01, -V.X * .01};
}
inline FTransform Pose(Point P, double Height, double Angle, double Scale = 1.)
{
    return FTransform(FQuat(FVector::UpVector, -Angle), World(P, Height), FVector(Scale));
}
inline FString Id()
{
    return FGuid::NewGuid().ToString(EGuidFormats::Digits).ToLower();
}
inline FString DataPath(const FString& File)
{
    return FPaths::ProjectContentDir() / TEXT("Bay") / File;
}
inline FLinearColor Dye(const FString& Code)
{
    return FLinearColor::FromSRGBColor(FColor::FromHex(Code));
}
inline Obj Copy(const Obj& Original)
{
    Obj Result = Json();
    if (Original)
        for (const auto& It : Original->Values)
            Result->SetField(It.Key, It.Value);
    return Result;
}
struct Pair
{
    float X, Y;
};
struct Pixels
{
    const uint8* Data;
    SIZE_T Bytes;
    int32 Width, Height;
    int32 X, Y, PatchWidth, PatchHeight;
};
struct Services
{
    void* Library = nullptr;
    int64 Window = 0;
    char* (*Send)(const char*, const char*, int64) = nullptr;
    void (*Free)(char*) = nullptr;
    Pair (*Sweep)(const char*, Pair, Pair, float) = nullptr;
    Pixels (*Frame)(int32) = nullptr;

    bool Bind();
    Obj Request(const FString& Op, const Obj& Body = nullptr) const;
    Point Move(const FString& Area, Point From, Point Delta, float Radius = .366f) const;
};
} // namespace Bay
