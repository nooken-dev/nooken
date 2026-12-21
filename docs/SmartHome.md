# Lights and fans in Puffin Bay

Home Assistant is a bundled Puffin Bay plugin for Windows and Linux, including WSL. It starts enabled and waits for you to pair a server. To try the integration, first add a light or fan to your own Home Assistant instance.

## Connect a home

1. Open **Settings → Integrations → Plugins → Home Assistant → Open Home Assistant**. You can also open it from **Phone → Island → Devices** while the plugin is enabled.
2. Enter the server's base address, for example `https://home.example.org`. Leave out dashboard paths, `/api`, query strings and credentials. Use the final server address because the client rejects redirects.
3. In your Home Assistant profile, open **Security → Long-lived access tokens** and create a token for Puffin Bay. Prefer a dedicated account with only the permissions you need. Treat the [token](https://contributors.home-assistant.io/core/internals/auth-api/) like a password. Paste it into the game's masked token field.
4. Check the server address and choose **Connect**. The game verifies the connection before saving it. You can pair one server per island.

**Prefer HTTPS.** Certificates must pass system verification. An HTTP connection sends the token and device information without encryption. Use it only on a private network you trust, after confirming the warning. HTTP accepts private IPv4 addresses, IPv6 unique-local addresses, loopback and private `.local` names such as `http://homeassistant.local:8123`. The client also checks resolved addresses before connecting over HTTP.

## Use a device

Find your device by name or Home Assistant entity ID. Check the ID if several devices share a name. **Turn on** and **Turn off** operate the real device. An adjustable device also shows a slider while it is on. Choose a brightness or speed, then press **Apply**. The game uses the [light](https://www.home-assistant.io/integrations/light/) and [fan](https://www.home-assistant.io/integrations/fan/) services and respects reported fan speed increments. Existing groups and automations in your own Home Assistant installation can respond to those services.

Choose **Link a prop** to connect a placed island desk lamp, street lamp or fan. Each prop can follow one matching device and each device can have one prop. Select the linked object in the world to open its controls. Linking, selecting, moving, unlinking or disconnecting a prop leaves the physical device alone. **Unlink** restores the prop's usual island behavior.

The open panel normally checks for changes every 25 seconds. Outside the panel, the game checks visible linked props one at a time when background device polling is enabled. On connection failure, the panel shows the last check and disables real controls. Restore connectivity and press **Refresh**. A deleted or renamed entity can still be unlinked. If a change has no immediate confirmation, the game does one follow-up read. It does not retry the command.

## Privacy and removal

The game contacts the address you enter directly. There is no network scan. Listing devices reads the authenticated [Home Assistant REST API](https://contributors.home-assistant.io/core/internals/rest-api/) state list. The native bridge passes only supported light and fan fields to the game. It sends a single entity ID per operation. It offers no general service, script or automation runner.

Windows stores the token and server address together in [Credential Manager](https://learn.microsoft.com/en-us/windows/win32/api/wincred/ns-wincred-credentialw) under `PuffinBay.HomeAssistant/`. Existing pairings carry over to the plugin. Linux and WSL store them in a file readable and writable only by your user under `~/.config/puffin-bay-home-assistant/`, using `$XDG_CONFIG_HOME` if set. Each credential depends on the island directory. The island's device preferences store a server fingerprint and links between prop IDs and entity IDs. Live readings never enter your island's object history.

Turn off **Enable plugin** in Home Assistant settings to pause polling and hide its controls. Linked props return to local behavior until you enable the plugin again. Your token and links stay saved. For profiles without a saved choice, set `home_assistant_enabled = false` under `[plugins]` to start with the plugin disabled.

Use **Update token** to replace a token for the same server. An unsuccessful replacement keeps the current credential. **Disconnect** removes the local credential and all its prop links, even when the server is offline. Disconnect before moving an island directory or changing servers. To revoke a token at the source, remove it from your Home Assistant profile as well.

## Verification for developers

Run `cargo test --manifest-path platform/bridge/Cargo.toml --lib home_assistant::` for the native adapter on Windows. On Linux use `platform/linux/bridge/Cargo.toml`. With the extension built and assets imported, run Godot with `--headless --audio-driver Dummy --path game --script res://qa/smarthome_test.gd` to exercise pairing, prop behavior, controls, refresh, token rotation and cleanup.

The fixtures create a fresh local HTTP server on a random loopback port and generate test tokens. They store credentials beside the test profile on Linux or in a `PuffinBay.Test.HomeAssistant/` session entry on Windows, then verify their removal.
