#include "Island.h"
#include "Components/AudioComponent.h"
#include "Interfaces/IAudioFormat.h"
#include "Decoders/VorbisAudioInfo.h"
#include "Kismet/GameplayStatics.h"
#include "Sound/SoundWaveProcedural.h"
#include "TimerManager.h"
#include "Engine/World.h"

namespace Bay
{
// Decode the original Vorbis recordings on demand. A long radio track never
// becomes a full song-sized PCM allocation on the game thread.
struct Voice
{
    TArray<uint8> Encoded, Block;
    FVorbisAudioInfo Decoder;
    bool Loop = false, End = false;
    void Fill(USoundWaveProcedural* Wave, int Needed)
    {
        if (End) return;
        const int Length = FMath::Max(8192, Needed * 2);
        Block.SetNumUninitialized(Length);
        End = Decoder.ReadCompressedData(Block.GetData(), Loop, Length) && !Loop;
        Wave->QueueAudio(Block.GetData(), Length);
    }
};

void FIsland::Audio(const FString& Name, double Volume, UAudioComponent** Loop)
{
    if (Loop && *Loop)
    {
        (*Loop)->Stop();
        (*Loop)->DestroyComponent();
        *Loop = nullptr;
    }
    if (Testing || Volume <= .0001 || Name.IsEmpty()) return;
    LoadVorbisLibraries();
    auto Stream = MakeShared<Voice, ESPMode::ThreadSafe>();
    const FString File = DataPath(TEXT("audio/") + Name + TEXT(".ogg"));
    if (!FFileHelper::LoadFileToArray(Stream->Encoded, *File)) return;
    FSoundQualityInfo Info;
    if (!Stream->Decoder.ReadCompressedInfo(Stream->Encoded.GetData(), Stream->Encoded.Num(), &Info)) return;
    auto* Sound = NewObject<USoundWaveProcedural>(Owner);
    Sound->NumChannels = Info.NumChannels;
    Sound->SetSampleRate(Info.SampleRate);
    Stream->Loop = Loop && Loop != &Music;
    Sound->Duration = Stream->Loop ? INDEFINITELY_LOOPING_DURATION : Info.Duration;
    Sound->OnSoundWaveProceduralUnderflow.BindLambda(
        [Stream](USoundWaveProcedural* Wave, int32 Needed) { Stream->Fill(Wave, Needed); });
    if (Loop == &Music)
    {
        SongLength = Info.Duration;
        SongTime = FMath::Clamp(RadioSeek, 0., SongLength);
        if (SongTime > 0.) Stream->Decoder.SeekToTime(float(SongTime));
        LastAudio = Elapsed;
    }
    Stream->Fill(Sound, 4096);
    auto* Component = UGameplayStatics::SpawnSound2D(Owner, Sound, Volume, 1.f, 0.f, nullptr, false, Loop == nullptr);
    if (Loop)
        *Loop = Component;
    else if (Component)
    {
        // Procedural streams otherwise keep requesting silence after EOF.
        FTimerHandle End;
        Owner->GetWorldTimerManager().SetTimer(End, Component, &UAudioComponent::Stop, Info.Duration + .05f, false);
    }
}

// Mix nearby audio at 10 Hz. The audio thread smooths changes between samples.
void FIsland::MixAmbience()
{
    NextMix = Elapsed + .1;
    const bool Playing =
        Flag(BrowserState, TEXT("audible")) || (!MovieId.IsEmpty() && !MoviePaused && !Flag(Movie, TEXT("ended")));
    const bool Working = !App.IsEmpty() || Focused >= 0;
    const double Gain = DesktopQuiet() ? 0.
                                       : Num(Settings, TEXT("ambience"), .57) * (Playing   ? .055
                                                                                 : Working ? .085
                                                                                           : 1.);
    const double Coast =
        Outside() ? FMath::Clamp(.12 * FMath::Max(FMath::Abs(Player.X) - 15., FMath::Abs(Player.Y) - 11.), 0., 1.) : 0.;
    double Water = 0., Motor = 0.;
    for (const auto& Pair : Props)
    {
        const auto& P = Pair.Value;
        const bool Pond = P.Kind == TEXT("pond") || P.Kind == TEXT("fountain");
        if (!Pond && !P.Rotor) continue;
        const double Near = 1. - FMath::SmoothStep(.8, 6., (Flat(P.Transform.GetLocation()) - Player).Size());
        if (Pond)
            Water = FMath::Max(Water, Near);
        else if (Flag(Item(P.Id), TEXT("lit")))
            Motor = FMath::Max(Motor, Near);
    }
    const double Targets[] = {(1. - .47 * Coast) * (1. - .57 * Night), FMath::Lerp(.045, 1., FMath::Pow(Coast, 1.3)),
                              Night * (1. - .39 * Coast), Water * .54, Motor * .61};
    const TCHAR* Clips[] = {TEXT("meadow"), TEXT("shore"), TEXT("night"), TEXT("foley/lap"), TEXT("foley/stepper")};
    for (int I = 0; I < UE_ARRAY_COUNT(Clips); ++I)
    {
        const double Target = Gain * Targets[I];
        if (FMath::Abs(Target - AmbientGains[I]) < .0005) continue;
        AmbientGains[I] = Target;
        if (!Ambience[I])
            Audio(Clips[I], Target, &Ambience[I]);
        else
            Ambience[I]->AdjustVolume(Playing ? .09f : .21f, float(Target));
    }
    if (Flag(Settings, TEXT("wildlife"), true) && Elapsed >= NextBird)
    {
        NextBird = Elapsed + Rng.FRandRange(9.1, 26.5);
        if (!Outside() || Playing || Working || Night >= .87 || Gain < .001) return;
        LastBird = (LastBird + Rng.RandRange(1, 3)) % 4;
        if (LastBird == 2 && Coast < .24) LastBird = 0;
        Audio(TEXT("fx/bird") + FString::FromInt(LastBird), Gain * (1. - Night));
    }
}

bool FIsland::VerifySound()
{
    LoadVorbisLibraries();
    for (FString Clip : {TEXT("songs/sprout"), TEXT("step/grass0"), TEXT("meadow"), TEXT("shore"), TEXT("night"),
                         TEXT("foley/lap"), TEXT("foley/stepper"), TEXT("fx/bird0"), TEXT("fx/build")})
    {
        Voice Sample;
        FSoundQualityInfo Info;
        if (!FFileHelper::LoadFileToArray(Sample.Encoded, *DataPath(TEXT("audio/") + Clip + TEXT(".ogg"))) ||
            !Sample.Decoder.ReadCompressedInfo(Sample.Encoded.GetData(), Sample.Encoded.Num(), &Info) ||
            !Info.NumChannels || Info.Duration <= 0)
            return false;
        uint8 Block[8192];
        Sample.Decoder.ReadCompressedData(Block, false, sizeof(Block));
    }
    return true;
}

void FIsland::Song(int Direction)
{
    const auto Lists = Child(Meta, TEXT("stations"));
    if (!Lists->HasField(Station)) Station = TEXT("island");
    const List& Tracks = Array(Lists, Station);
    if (Tracks.IsEmpty()) return;
    int Index = Tracks.IndexOfByPredicate([&](const Val& V) { return V->AsString() == TrackName; });
    Index = Index < 0 ? 0 : (Index + Direction + Tracks.Num()) % Tracks.Num();
    TrackName = Tracks[Index]->AsString();
    SongLength = 0.;
    SongTime = RadioSeek;
    Audio(TrackName == TEXT("tidepool") ? TrackName : TEXT("songs/") + TrackName, Num(Settings, TEXT("music"), .3),
          &Music);
    RadioSeek = 0.;
    if (Music) Music->SetPaused(Flag(Settings, TEXT("paused")) || RadioQuiet());
}
} // namespace Bay
