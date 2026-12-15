$ErrorActionPreference='Stop'
$folder = 'island/art/samples'
New-Item -ItemType Directory -Path $folder -Force | Out-Null
Copy-Item -LiteralPath target/godot/film/0045.jpg -Destination "$folder/Spring.bin" -Force
Copy-Item -LiteralPath target/godot/film/0163.jpg -Destination "$folder/Pier.bin" -Force
Copy-Item -LiteralPath island/audio/tidepool.ogg -Destination "$folder/Tidepool.bin" -Force
& ffmpeg -y -loglevel error -framerate 30 -i 'target/godot/film/%04d.jpg' -i island/audio/tidepool.ogg -i island/audio/shore.ogg -t 16 -filter_complex '[1:a]volume=0.72[a1];[2:a]volume=0.45[a2];[a1][a2]amix=inputs=2:normalize=0,afade=t=in:st=0:d=0.45,afade=t=out:st=14:d=1.8[sound]' -map 0:v -map '[sound]' -pix_fmt yuv420p -c:v libx264 -preset fast -g 45 -crf 19 -vf 'fade=t=in:st=0:d=0.42,fade=t=out:st=15:d=1' -c:a aac -b:a 192k -movflags +faststart -f mp4 "$folder/Tour.bin"
if ($LASTEXITCODE -ne 0){throw 'Film conversion failed'}
Get-ChildItem $folder -File|Select-Object Name,Length
