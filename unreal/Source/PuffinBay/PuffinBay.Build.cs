using UnrealBuildTool;

public class PuffinBay : ModuleRules
{
    public PuffinBay(ReadOnlyTargetRules Target) : base(Target)
    {
        PCHUsage = PCHUsageMode.UseExplicitOrSharedPCHs;
        bUseUnity = false;
        PrivateIncludePathModuleNames.Add("TargetPlatform");
        PublicDependencyModuleNames.AddRange(new[] {
            "Core", "CoreUObject", "Engine", "InputCore", "ProceduralMeshComponent", "Json"
        });
        PrivateDependencyModuleNames.AddRange(new[] {
            "RHI", "RenderCore", "ImageCore", "ImageWrapper", "Slate", "SlateCore", "ApplicationCore", "AudioMixer", "VorbisAudioDecoder"
        });
        if (Target.Platform == UnrealTargetPlatform.Win64)
        {
            RuntimeDependencies.Add("$(ProjectDir)/Binaries/Win64/BayServices.dll");
            RuntimeDependencies.Add("$(ProjectDir)/Binaries/Win64/puffin_desk.exe");
        }
        else if (Target.Platform == UnrealTargetPlatform.Linux)
        {
            RuntimeDependencies.Add("$(ProjectDir)/Binaries/Linux/libBayServices.so");
        }
    }
}
