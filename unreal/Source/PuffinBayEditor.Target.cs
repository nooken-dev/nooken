using UnrealBuildTool;

public class PuffinBayEditorTarget : TargetRules
{
    public PuffinBayEditorTarget(TargetInfo Target) : base(Target)
    {
        Type = TargetType.Editor;
        DefaultBuildSettings = BuildSettingsVersion.V8;
        IncludeOrderVersion = EngineIncludeOrderVersion.Unreal5_9;
        ExtraModuleNames.Add("PuffinBay");
    }
}
