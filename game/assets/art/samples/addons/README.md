# Live guide sample add-ons

The guide shows Harbor Notes, Harbor Colors, Harbor Paint, Neutral UI, and Harbor Robot through the normal Install from ZIP and enable controls. These archives are fixed data fixtures for the disposable guide profile and explicitly selected native QA cases.

| Archive | Contents | SHA-256 |
| --- | --- | --- |
| `harbor-notes.zip` | Plugin manifest, sample readme and a painted letter buoy with a lantern and two handles | `04eabd6fdffb2d1d6baf9a1dcb97c24381b5bf615cab15d781ca48eb199b7d8f` |
| `harbor-colors.zip` | Plugin manifest with light and dark Paint role overrides and a sample readme | `fca2dd266b79c10fff84b2681ede92bb90821bf97ec869ab991ab2ba29fc3d9c` |
| `harbor-paint.zip` | A data-only manifest with shared host colors and bounded Paint metrics | `8c8c5ef0f3feecf1f4083e17f0627a5bbf41fe2deeb18380d00ca9517ab3d972` |
| `neutral-theme.zip` | shadcn Neutral interface recipe, Geist, and its OFL license | `5ccc72e872669eb40ab11618a0a371d3bdf4206e6135ee0076279ca3fd1f5f43` |
| `harbor-robot.zip` | A playable character manifest with rigid and skinned artwork and a complete set of animation clips | `d52f42b87701861c1c4d53682a65f923e49b218487650492e8135cf6fa22f57b` |

The [Harbor Notes Blender source and packer](../../../../../assets/harbor-notes/) reproduce the ZIP containing the marker. The sample viewer reads the game’s Letter from Pip starter asset through the host read service. Existing engine, font and game notices continue to apply to the guide.
