# Live guide sample add-ons

The guide shows Harbor Notes, Harbor Colors, Harbor Paint, Neutral UI, and Harbor Robot through the normal Install from ZIP and enable controls. The official downloads are published from [Nooken Plugins](https://github.com/nooken-dev/nooken-plugins/releases). These local archives are fixed data fixtures for the disposable guide profile and explicitly selected native QA cases.

| Archive | Contents | SHA-256 |
| --- | --- | --- |
| `harbor-notes.zip` | Plugin manifest, sample readme and a painted letter buoy with a lantern and two handles | `04eabd6fdffb2d1d6baf9a1dcb97c24381b5bf615cab15d781ca48eb199b7d8f` |
| `harbor-colors.zip` | Plugin manifest with light and dark Paint role overrides and a sample readme | `5c3ff11ade734649b21a775a4d8398013d7bdedad5f125b7cc48db964a8dd536` |
| `harbor-paint.zip` | A data-only manifest with shared host colors and bounded Paint metrics | `991ae168ff4b4699c6dd0dbda3e50d6be754fccfbefe7e07f43d19de9a400aa3` |
| `neutral-theme.zip` | shadcn Neutral interface recipe, Geist, and its OFL license | `2941220a0dba42f3639e4affe6df6ec9339056a729b278943f055f55d6acbb67` |
| `harbor-robot.zip` | A playable character manifest with rigid and skinned artwork and a complete set of animation clips | `146a5e61fc3c2b72dddc4926343ef0cd5a50905f3e1ec6ef6bc21f4ec4529d90` |

The [Harbor Notes Blender source and packer](https://github.com/nooken-dev/nooken-plugins/tree/main/harbor-notes/) reproduce the ZIP containing the marker. The sample viewer reads the game’s Letter from Pip starter asset through the host read service. Existing engine, font and game notices continue to apply to the guide.
