# Live guide sample add-ons

The guide shows Harbor Notes, Harbor Colors, Harbor Paint, Neutral UI, Clearline, and Harbor Robot through the normal Install from ZIP and enable controls. These archives are fixed data fixtures for the disposable guide profile and explicitly selected native QA cases.

| Archive | Contents | SHA-256 |
| --- | --- | --- |
| `harbor-notes.zip` | Plugin manifest, sample readme and a painted letter buoy with a lantern and two handles | `1dc14962cd85dd4ca0906dbf051d1a4baf3a5ce782cda4b353dde3d682952c60` |
| `harbor-colors.zip` | Plugin manifest with light and dark Paint role overrides and a sample readme | `8650aa0ee07a337e6bc58dbdda403ebcfb200eed4965e573a26c22d208440f8e` |
| `harbor-paint.zip` | A data-only manifest with shared host colors and bounded Paint metrics | `61c48ff773521775dc0b9961212b4b97a70d598ad1ea18480704db5797a2a8dd` |
| `neutral-theme.zip` | shadcn Neutral interface recipe, Geist, and its OFL license | `68b18a57c64706f4557fba26ac9102156a14b3b1d2fc04f139d216e3690c9f2c` |
| `clearline.zip` | Clearline interface recipe with the bar HUD, Hanken Grotesk, and its OFL license | `19f46220a3aebf278b8a69d23ed98a32492d2961ac7738de8e5d627f8bd367a1` |
| `harbor-robot.zip` | A playable character manifest with rigid and skinned artwork and a complete set of animation clips | `d743c9283eeb4759319f6a091a598be71dadac7ec9fc698b1e46469ff4f32851` |

The [Harbor Notes Blender source and packer](../../../../../assets/harbor-notes/) reproduce the ZIP containing the marker. The sample viewer reads the game’s Letter from Pip starter asset through the host read service. Existing engine, font and game notices continue to apply to the guide.
