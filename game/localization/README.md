# Game localization

Puffin Bay ships with English, Brazilian Portuguese, and Simplified Chinese. **Settings → System → Language** defaults to **Auto**. Auto uses the first supported language in the system’s preference list and falls back to English. Choosing a different language asks to save and reload the island. The choice is per save and travels with Settings backups.

The UTF-8 gettext catalogs in this directory cover Puffin Bay’s interface, including first-party add-ons, the builder catalog, and help from Stock settings.

Use English source messages with enough context to translate a whole sentence. Route them through `L10n.text` in GDScript before constructing the control or formatting its values.

```gdscript
U.txt(parent, L10n.text("Open %s") % filename)
U.txt(parent, L10n.plural("%d file", "%d files", count) % count)
```

Pass a stable context such as `&"weather"` to distinguish identical English messages with different meanings. Keep format arguments, named fields and BBCode tags intact. Prefer named fields with `.format()` when a translation may reorder the data.

For static data, keep IDs and raw information separate from displayed labels. Add visible fields to the data extraction table in `scripts/localization.py` and translate them where they render. Preserve intentional technical input examples with a `# l10n: verbatim` comment.

From the repository root, run the coverage check and its tests.

```sh
python3 -m scripts.localization
python3 -m unittest tests.localization.test_localization
```

Use `python3 -m scripts.localization --messages` to find message references. Product names, key chords, and terms with the same spelling in multiple languages are listed in [the shared-term fixture](../../tests/localization/identical.json). Run `node tests/run-windows.mjs localization plugins` after the Windows development setup, or the matching scripts from the prepared Linux QA project. The localization suite compares rendered English controls with Portuguese and Chinese controls on Settings routes, including buttons, input placeholders, option labels, tooltips, and accessible names. Add new routes that build their labels from data to `VIEWS` in the suite. The plugin suite exercises translated labels and live HUD messages from an installed ZIP. The localization suite’s `--record` option pauses on the controls during a rendered run.

The bundled variable Noto Sans SC font uses regular weight for Chinese body text, medium for controls, and semibold for headings. It is distributed under the SIL Open Font License. [Font license](../assets/art/fonts/NotoSansSC-OFL.txt)
