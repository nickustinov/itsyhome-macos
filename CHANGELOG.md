# Changelog

## 4.1.0

- Switch cameras with the left and right arrow keys. They follow the grid order and wrap around at either end. The window stays in place, even when pinned (#190, thanks @jeffscottmtl)
- Fix the camera panel taking over the Settings window when Settings → Cameras was open (#191, thanks @jeffscottmtl)
- Fix a slow Home Assistant camera connection replacing the camera you just opened

## 4.0.0

- Your Mac as a sensor (Pro) – share whether the microphone, the camera or the Mac itself is in use with Apple Home or Home Assistant, and let automations react: a red light outside your office while you're on a call. Each sensor is off until you turn it on. The microphone sensor needs macOS 14.2 (#55, thanks @slyglif)
- Home automations (Pro) – see, create, edit, duplicate and test what runs on your home hub in Settings → Automations: several triggers, conditions with "and" and "or", times, sun, people and devices, and turning things off again after up to a week. The list says which ones won't run and why. Automations from Apple Home and other apps are there too, and parts that Itsyhome can't show are kept
- Describe it (Pro) – type or say what you want, like "when the front door opens after sunset, turn on the hall light for 5 minutes", and Itsyhome fills in the automation for you to check. It asks when something isn't clear. Nothing you type or say leaves your Mac. Needs macOS 27 and Apple Intelligence, in every app language except Russian and Polish
- The automations that set a virtual sensor are now called sensor rules, and sit on the Sensors page. Yours stay as they were
- Fix talking through a camera – the other side couldn't hear you
- New settings window – it looks and works like System Settings: coloured icons in a grouped sidebar, the section's title and back/forward buttons in the toolbar, and the same cards, rows and pop-up buttons. In Settings → Home each section is one card, and the drag handle and "Add shortcut" show when you point at a row. Longer translations wrap instead of being cut off
- HomeKit or Home Assistant is now picked from pictures, as System Settings picks Light or Dark – in Settings → General and in the welcome window on first launch
- Settings regrouped – setup comes first, then what you see, then integrations. Advanced is now called Menu, since its options change what the menu shows. In Cameras, your cameras come right after the main switch, and closing the camera popup by itself is one choice, from never to 5 minutes. Clearing the sensor history asks first
- HomeKit bridge is now called Sensors – one switch shares everything, and pairing is a window with the QR code that closes by itself once Apple Home is paired. Your switch, pairing and virtual sensors stay as they were
- Find devices faster when creating or editing a group – search by name or room, or show only lights, switches, blinds and so on, or only what you've selected. The group's room is listed first, and a click anywhere on a row selects the device
- Fix Settings → Home taking seconds to open in larger homes – loading the list saved the order of scenes and groups even when nothing had changed, and every save rebuilt the whole menu. The order is now saved only when it changes, and several changes at once rebuild the menu once. Stars, eyes and pins respond faster too
- Fix the selected section being unreadable in the settings sidebar while another window was in front
- Fix "Get Pro" doing nothing when changing an icon, and "Upgrade" in the deeplinks message opening the wrong settings section

## 3.5.0

- Pin the cameras out of the menu bar – point at the camera panel and click the pin in its corner. It stays open above other windows, and you can drag it anywhere, a second screen included, and resize it. It opens there next time. Every camera keeps streaming, and a camera you click opens in the same place. A doorbell or motion leaves it as it is, since every camera is already on screen. Unpin to put it back under the menu bar icon
- Camera names – put them in any corner of the tile, or hide them, in Settings → Cameras. For cameras that draw their own timestamp where the name was. Home Assistant included
- App icon for dark mode – with the Mac's icon style set to Dark, the house sits on a dark background. The clear and tinted styles follow too

## 3.4.0

- Apple Home groups – groups made in the Home app now show in their room, with a switch and their devices inside, and follow every change made there. Rename them, add or remove devices, or delete them in Settings → Home, and create new ones with "Create in Apple Home" (home administrators only, changes apply for everyone in the home). Icon, order, pin, shortcut and the eye are Itsyhome's own. Webhooks and links find them with `group.`. A group with exactly the same devices as one of your Itsyhome groups is left out (#3, #15, thanks @robzr and @Slabonski)
- Rename devices and cameras – right-click one in Settings → Home or Settings → Cameras. Only Itsyhome shows the name: the Home app, Siri and Home Assistant keep theirs, and webhooks and links keep working. With HomeKit, names sync to your other Macs (#66, #186, thanks @poxin13 and @jacobrossi)
- Ask for an App Store rating – once the menu has been used on a few different days, and only when it closes after you changed something in it. At most once every 120 days
- Fix Itsyhome Pro sometimes switching off after launching at login – deeplinks, webhooks and the other Pro features stopped until Restore purchases. Pro was checked once at launch, and right after login the Mac's App Store purchase list can still be empty. Itsyhome now also looks up the Pro purchase on its own, and while it finds none it checks again after 10 seconds, a minute and five minutes, and on every unlock, wake or network return. Each check is written to the system log (#182, thanks @GeezusChrotch)
- Fix favourites snapping back when dragged to a new place in Settings – the drop was worked out on the favourites shown, but applied to the saved list, which also keeps favourites that no longer show (a deleted group, or an accessory or scene removed in the Home app). The move hit one of those instead. Favourites now land where they're dropped, and deleting a group removes its favourite (#183, thanks @dgreenberg19)
- Fix a light switching off when a colour drag ended outside the picker – the menu passed the release to the row under the cursor, which took it as a click. The colour wheel and colour temperature strip now follow the drag to the end and keep the release (#184, thanks @sekmo)
- Fix a row reacting when you pressed its switch, cover control or a colour button and slid off – the release reached the row, which took it as a click and toggled the accessory, locks and garage doors included. These controls now keep the release. Sliding off a switch or colour button cancels it, and the colour buttons act when you let go, like the switches
- Fix battery drain while the Mac sleeps – a sleeping Mac wakes briefly in the background, and each time HomeKit dropped some accessories and brought them back. Itsyhome re-read them every time, and the Mac could wake hundreds of times an hour. It now waits for a real wake before reading (#187, thanks @ryane)
- Fix a favourite turning into a different part of the same accessory after a relaunch – iCloud sync stores accessories by name, and when two services of one accessory share a name (a curtain and its motion sensor) the last one won. Sync now keeps the one saved on this Mac, and a new Mac picks the control over the sensor. The same goes for hidden accessories, groups, shortcuts, custom icons and camera overlays (#185, thanks @tetanus)
- Fix room names repeated in a pinned room's menu – "Office shades" in the Office room now shows as "shades", as in the main menu. Apostrophes no longer get in the way: "Jakes Office light" in Jake's Office shows as "light" (#186, thanks @jacobrossi)
- Camera snapshot interval – choose 5, 10, 30 or 60 seconds in Settings → Cameras for cameras that aren't live, Home Assistant included. It was always 30 (#135, thanks @scarlac)
- Fix favourites, hidden items, groups, shortcuts and icons lost after a rename in the Home app – iCloud sync goes by name, so at the next launch the old name in iCloud matched nothing and the item was dropped. Itsyhome now remembers earlier names
- Fix Home Assistant devices without a room – since 2026.9 a child device without its own area is in its parent's, and Itsyhome put its entities under Other
- Fix Home Assistant devices keeping their original name after you renamed them – the name you gave a device now wins
- Fix iCloud sync between Macs – room order never arrived, a list you emptied came back from the other Mac, and any change sent every list, so a Mac that was behind could undo a newer change. Pinned items and starred groups now sync too; the first time, each Mac keeps its own and gets the others'
- Fix a group's device order changing every time the group was edited
- Fix starred groups missing from Favourites in the menu, dropping out of the list with iCloud sync on, and ignoring a shortcut set on their Favourites row
- Open Home Assistant from the menu – a new item above Refresh opens your server in the browser (#79, thanks @whosFritz)

## 3.3.1

- Fix Itsyhome not starting on macOS Sonoma and Sequoia – 3.3.0 launched with no menu bar icon and no window. The menu bar plugin needs a Swift library that macOS 26 and later include but older systems don't, and the app didn't bundle it: the plugin was copied into Resources instead of PlugIns, the one place Xcode doesn't scan for the libraries a plugin needs. The plugin is now in PlugIns, the library ships with the app, and a failed plugin load is logged with the reason

## 3.3.0

- Fix HomeKit Secure Video cameras staying active after the camera panel closed – closing the panel from a camera's full view restarted the 30-second snapshot timer, so every camera kept capturing snapshots in the background (pulsing, "someone else is viewing" on iPhone) until the panel was next closed from the grid. The timer now only runs while the panel is visible. Deferred stream restarts (the sleepy-doorbell retry, restarts queued behind a stop) no longer cancel the post-close shutdown, a stream that finishes connecting after its camera was released is now stopped instead of left running, and a doorbell ring with the panel hidden no longer starts a stream the panel may never show (#177, thanks @martpolak)
- Fix controls greyed out after every unlock on Macs without a home hub – without an Apple TV or HomePod the Mac talks to its bridges directly, and HomeKit left those accessories unreachable after a lock until the menu's Refresh asked it to re-check. Itsyhome now refreshes HomeKit by itself a few seconds after the screen unlocks, the display or system wakes, or the network comes back, and accessories greyed out by a refresh are un-greyed as soon as they report a value again (#178, thanks @jaklan)
- Fix Home Assistant camera streams turning down all other audio on the Mac – WebRTC streams played through Apple's voice-processing audio unit, which ducks every other app's audio while it is open, even with the camera muted. Streams now use the AVAudioEngine-based audio device, which never enables voice processing for a receive-only stream, with a playback-only audio session that mixes with other apps (#138, thanks @cyb3rphantom)
- Fix webhook colour changes landing on the wrong colour on Philips Hue bulbs – `/color` wrote hue and saturation at the same time, the bug the menu colour picker fixed in 2.4.1. All colour changes (menu, groups, webhooks) now share one write order: saturation first, hue 150 ms later (#171, thanks @alxalxnet)
- Fix spurious "local network access" alerts after waking the Mac – macOS briefly misreports the permission as denied during sleep/wake, and the alert fired on the first report. It now only appears when the denial lasts more than five seconds, once per episode (#153, thanks @willsmi1256 and @mvanhorn)

## 3.2.0

- Fix the battery indicator overlapping the mode buttons on expanded climate rows – radiators and other battery-powered thermostats drew their battery badge on top of the Cool/Heat/Auto buttons when the row was on. The expanding rows (thermostat, AC, Home Assistant climate) repositioned every row-1 element except the badge; it now follows the device name (#163, thanks @norbertpotocki)
- Fix Home Assistant connections failing with "NSURLErrorDomain error 12" after long uptime – every connect and credential check created a URLSession that was never invalidated, so each one leaked its client and pooled connections until the process ran out of network flows and only a relaunch helped. Sessions are now created on connect and invalidated on disconnect, reconnects no longer strand old WebSocket tasks, and a pending reconnect is cancelled on disconnect (thanks @damonDevelops)
- Fix red colour scenes never detected as active across the hue seam – scene-active detection compared hue as a plain number, so a scene targeting hue 359° whose bulb reported 0° (both red) read 359° out of tolerance and showed as inactive. Hue is now compared by the shortest on-wheel distance, matching the circular averaging already used for group colour, so colour scenes near the 0°/360° boundary read as active (thanks @YuriNachos)
- Fix custom icons lost on cross-device sync when a room is named like a reserved prefix – a custom icon on an accessory in a room named "scene", "group" or "room" produced a service stable key that began with that prefix (e.g. "scene::Lamp::Light"), so on restore the icon was claimed by the scene/group/room namespace and silently dropped. Service stable names are now resolved before the prefix namespaces during cloud decode (thanks @YuriNachos)

## 3.1.0

- Half-degree thermostat setpoints – temperature setpoints now step and display in the increment the device actually advertises, typically 0.5 °C, instead of hardcoded whole degrees. A 21.5° setpoint set from Apple Home reads 21.5° rather than 22°, the ± steppers can reach it, and setpoint limits follow the device's advertised min/max. Metadata-driven per device: a 0.5° radiator (Eve Thermo and similar) steps by 0.5°, a whole-degree device is unchanged, and Fahrenheit keeps whole-degree stepping and display. Applies to thermostat targets, heater-cooler thresholds and Home Assistant climate targets (#60, #102, thanks @jeffscottmtl)
- Fix AC temperature skipping degrees in Fahrenheit – heater-cooler steppers moved the underlying Celsius value by 1° (= 1.8 °F), the same bug fixed for thermostats in 3.0.0, so one click jumped 72 to 74. All six AC steppers are now unit-aware and move the displayed degree by exactly one (thanks @jeffscottmtl and @YuriNachos)
- Fix colour-setting scenes never being detected as active – hue and saturation now use the same rounding tolerance as brightness/position, so a scene that set a colour is shown as active right after it fires instead of permanently "off" (#157, thanks @YuriNachos)
- Fix sensor history chart drawn vertically mirrored – the numeric sparkline line rendered upside down (a rising reading drew a falling line, contradicting the hover readout) because SparklineView used AppKit's default non-flipped coordinate system while the y math assumes a flipped view (y = 0 at the top). SparklineView now overrides `isFlipped` so the line follows the data; the binary on/off timeline uses a symmetric mid-Y and is unchanged (#150, thanks @YuriNachos)
- Fix the group colour swatch showing the wrong hue for lights clustered near red – the group's average hue was a plain arithmetic mean of degrees, so two lights at 350° and 10° (both near red) averaged to 180° (cyan). Hue is now averaged as an angle (mean of unit vectors, recovered with atan2), so colours blend correctly across the 0°/360° boundary while ordinary same-area clusters are unchanged (thanks @YuriNachos)
- Air quality sensors – HomeKit air quality services (SONOFF air quality monitors, Eve Room and similar) were silently dropped and never appeared in the menu; an accessory whose only sensor was air quality vanished entirely. They now show as sensor rows with the reported quality level (Excellent to Poor, localized) plus the CO2 ppm or VOC µg/m³ reading the service carries, and the temperature and humidity readings such devices embed in the air quality service are picked up too (#154, thanks @je-ru)
- CO2 and CO sensors show the measured concentration – rows used to show only the binary CO2/Clear word; the ppm level that HAP requires on every such sensor was never read. The row now reads e.g. "Clear · 563 ppm" and updates live (#155, thanks @je-ru)
- Pro badge on "Record sensor history" – the Advanced pane toggle was just greyed out for free users with no hint why; it now carries the same PRO badge as other Pro features until Pro is active (#149, thanks @bondskin)

## 3.0.0

- Respect the Home app's "show as" override – a switch or outlet reconfigured to display as a light or fan in Apple Home now shows up as that type everywhere in Itsyhome: menu row, icon, type grouping and auto groups (previously it always appeared as a switch)
- Auto groups – similar devices are folded into one-click groups ("All lights", "All switches", "All blinds", "All ACs", "All fans", "All locks"), both across the whole home at the menu's top level and inside each room. A group appears once 2+ matching devices exist, opens as a submenu with a master toggle plus its member devices, and works on HomeKit and Home Assistant. Each top-level group is draggable anywhere in Settings → Home like any other section, room groups reorder among the room's devices, every group can be hidden with the eye icon, and any auto group can be pinned to the menu bar with the pin icon – its dropdown carries the same master toggle and member rows. On by default; turn the whole feature off in Settings → Advanced
- Live multi-stream camera grid – every HomeKit camera in the panel streams live simultaneously (muted, marked with an orange dot) instead of showing 30-second snapshots. Streams are owned by a dedicated engine that survives panel open/close: closing the panel keeps sessions alive for a 10-second grace so reopening is instant, and rapid open/close no longer stacks draining camera sessions. Opening a camera claims its already-running stream – no renegotiation spinner – and going back returns it to the grid still live. Home Assistant tiles keep snapshots with tap-to-stream
- Camera grid layout – the panel supports 1, 2 or 3 columns (Settings → Cameras, default 2), and any camera can be marked as a full-width tile via the arrows button in the camera list, so important cameras span the whole row while the rest sit side by side. The panel is freely resizable by its corners: tiles scale to fill the dragged size, the chosen size is remembered across opens and relaunches, and changing the column count resets it to the default
- Live or snapshots – a "Live video in grid" toggle in Settings → Cameras switches the grid between live streams and the previous snapshot behaviour. Live tiles are HomeKit-only: in Home Assistant mode the grid keeps snapshot tiles with tap-to-stream (HA streams are negotiated per view over WebRTC/HLS and don't support an always-on grid), and the toggle is hidden
- Fix thermostat temperature skipping every other degree in Fahrenheit – the ± steppers moved the underlying Celsius value by 1° (= 1.8 °F), so 72 jumped to 70. Steps are now unit-aware: in Fahrenheit they move the displayed degree by exactly one. Applies to target temperature and both Auto-mode thresholds, on HomeKit and Home Assistant thermostats (#137, thanks @dsmecher and @LordZork)
- Fix Dock stuck hidden after quitting Itsyhome – Quit used to terminate the process synchronously from inside the status-bar menu's tracking session, leaving the system's menu-tracking state (and with it the Dock's auto-hide) wedged until restart or sleep. Quit now lets the menu close first and tears down the camera panel's window and event monitors before exiting (#141, thanks @LordZork)
- Fix iCloud sync never arriving on a second Mac – the only pull ran at startup before HomeKit had delivered any accessories, so it silently did nothing and was never retried; worse, the fresh Mac's empty lists could then upload and delete the first Mac's synced data before ever reading it. Sync now pulls once per home as soon as accessory data is ready and holds all uploads until that pull has happened, and the sync engine finally logs what it's doing (Console subsystem com.nickustinov.itsyhome, category CloudSync) (#111, thanks @tsmith8674 and @LordZork)
- Fix endless black spinner on sleepy battery doorbells (Aqara G4 and similar) – a stream start against a camera that is still waking can hang without HomeKit ever calling back. Stream negotiation now has a 10-second watchdog that tears the attempt down and retries once (the failed attempt is usually what woke the camera – the manual "close and reopen" that used to be the workaround), and if the retry also hangs the panel returns to the grid instead of spinning forever (#139, thanks @ray19826)
- Complete localization – all strings added since 2.6 (automations, HomeKit bridge, sensor states, sensor history, networks, webhooks, and the new camera grid settings) are now translated into all 11 languages, and the camera panel itself (Back/Close buttons, empty state) is localized for the first time
- Fix camera streams ducking system audio – opening an HLS or WebRTC camera stream no longer lowers the volume of music, podcasts or other playback; the stream players now use a non-ducking audio session that is activated and deactivated in balance with the stream lifecycle (#138, thanks @mvanhorn)
- Batteries submenu – every battery-powered device in one "Batteries" submenu, sorted by charge level with the lowest first so devices that need charging surface at the top. Each row shows the device icon, name and the same battery gauge + percentage as the inline badge (red when the device reports low battery), updating and re-sorting live while the menu is open. Devices are deduped per accessory and it works on both HomeKit and Home Assistant. On by default whenever battery devices exist; hide it with the eye icon in Settings → Home (#144)
- Fully reorderable menu – Settings → Home is now one list containing every top-level section of the menu: Favourites, Groups, Scenes, each room, Other and Batteries, each collapsible with a device count on its header. Drag any section anywhere; the menu follows exactly. Sections without content (no favourites yet, no global groups, no battery devices, ...) are skipped in both the list and the menu, and appear at their saved position once they have content. Existing room orders are preserved, and the webhook API and cloud sync keep seeing the same room ordering as before
- Top-level dividers – every separator in the menu (including the ones under Favourites and Groups that used to be fixed) is now a real, user-managed divider shown in Settings → Home, exactly like the ones inside rooms: drag them anywhere, right-click a section header to add a divider above it, right-click a divider to remove it
- Groups reorder anywhere in their room – a group row can be dragged among the room's accessories (previously groups were pinned to the top and a lone group couldn't be dragged at all), and every group and accessory row now shows a drag handle
- Expand groups in Settings → Home – groups have a chevron revealing their member devices, and dragging those reorders the group. The group's submenu in the menu and its pinned menu-bar dropdown now follow that order instead of regrouping by type, and pinned room dropdowns follow the room's custom order too
- Fix "Record sensor history" staying greyed out after buying Pro – the Advanced pane checked the Pro status only when it was first shown, so the toggle stayed disabled until the app was relaunched; it now unlocks the moment the purchase completes. The HomeKit bridge pane had the same stale gate (enable switch and upsell banner) and now rebuilds on Pro status changes like the other Pro panes

## 2.7.0

- Virtual HomeKit sensors with automations (Pro) – Itsyhome can now publish its own bridge to Apple Home over HAP, carrying read-only virtual sensors (contact, motion, occupancy, leak, smoke, CO, CO2). Manage them in Settings → HomeKit bridge: enable the bridge, pair it by scanning the QR code (or typing the setup code), add/edit/remove devices and flip their state to test. The sensors can be set by name through the existing webhook verbs, or by the new built-in automations in the same pane: "WHEN a HomeKit accessory holds a state FOR a duration THEN set a virtual sensor", with optional re-pulsing – so Apple Home can automate on conditions HomeKit can't compute itself, like "door open for 15 minutes". Pairings and the bridge identity persist across restarts, with the identity key stored in the Keychain (#129, thanks @mikeburgh)
- Sensor history (Pro, opt-in) – "Record sensor history" in Settings → Advanced keeps 30 days of readings per sensor, shown as a chart in each sensor's submenu: a line for temperature/humidity (thermostat and AC current temperature included), an on/off timeline for binary sensors, with hover readout and a 24h/7d/30d range toggle. Captured off the existing update path (no extra polling), stored locally per home, "Clear history" button included. Periods where nothing was recording (app closed, Mac asleep) show as gaps in the chart rather than a misleading flat line (#133, thanks @mikeburgh)
- Battery level via the webhook API – `/info/<room>/<device>` now includes `battery` (0–100) and `batteryLow` for battery-powered accessories, resolved the same way as the menu's battery badge on both HomeKit and Home Assistant (#132)
- Bind the webhook server to a specific local IP – Settings → Webhooks has a new "Bind" field that restricts the local web server to a single interface address (e.g. a Tailscale mesh IP) instead of listening on all interfaces, so the endpoint is reachable over a private network without router port-forwarding. Empty keeps the default (all interfaces); an invalid address is rejected and falls back to all interfaces so a typo can never brick the server (#126)
- Fix battery indicator not showing for Home Assistant devices – HA battery sensors are usually marked "diagnostic" and were hidden by the entity category filter before the badge could read them; battery sensors are now resolved from the full entity list so the badge appears regardless of the filter (#113-adjacent)
- Reduce idle battery/CPU usage – characteristic updates from chatty bridges no longer walk the (hidden) menu while the dropdown is closed; pinned menu-bar items and webhook clients still update live, and the menu refreshes its values when opened (#113)
- Fix colour changes on Govee/Matter lights being ignored – hue is now written after saturation so the hue value is the one that sticks on Matter bridges, while keeping the small delay that prevents wrong colours on Philips Hue (#127)
- Close the cameras dropdown with Esc – pressing Esc dismisses the camera panel like a regular menu; pinned camera windows keep normal key handling (#131)

## 2.6.0

- Sensors in the menu – contact, motion, occupancy, leak, smoke, carbon monoxide and carbon dioxide sensors now appear as read-only rows showing their state (Open/Closed, Motion/Clear, Leak/Dry, Smoke/Clear, ...) with state-aware icons (#32)
- Individual temperature and humidity sensors – new "Summarise temperature and humidity" toggle in Settings → Advanced (on by default). When off, each temperature and humidity sensor is shown as its own row in the menu and in Settings → Accessories instead of a single aggregated per-room range
- Pin sensors to the menu bar – pinning any sensor now shows its reading next to the icon (e.g. 21.5°, 45 %, Smoke, Motion) and updates live
- Read-only sensors over webhooks – the binary sensor family is exposed through the local web server: `/list` and `/status` include them, `/info` adds a `detected` bool (reported as unknown when unreadable, never a false "clear"), `/debug` lists their characteristics, and value changes publish over the SSE `/events` stream
- Home Assistant sensor support – every HA sensor now appears in the menu. Contact, motion, occupancy, leak (moisture), smoke and carbon monoxide binary sensors map to their dedicated rows; any other numeric sensor (CO2, power, pressure, illuminance, air quality, ...) shows its value and unit, and any other binary sensor shows On/Off, each with a device-class icon. Diagnostic sensors stay governed by the entity category filter
- Battery indicator – battery-powered accessories show a small battery icon and percentage next to their name in the menu (sensors, locks, doors, blinds, garage doors and thermostats). Works with both HomeKit (sibling battery service) and Home Assistant (the device's battery sensor)
- Add sensors to custom groups – sensors can now be added to user-created groups. In submenu groups they show as rows with their reading; the aggregate toggle of inline groups ignores read-only sensors

## 2.5.2

- Scene state + deactivate over webhooks. `/list/scenes` and `/info/scene/<name>` now include an optional `state: { on: Bool }` for HomeKit scenes that have a granular action list (omitted for HA snapshot scenes and other cases where the server can't introspect — clients should fall back to fire-only). The "active" computation matches what the menubar toggle uses: every action's target characteristic must match the device's current value within a per-characteristic tolerance (5 for position/brightness/speed, ~0 for booleans)
- New webhook endpoint `GET /off/scene/<name>` deactivates a scene with Apple Home semantics — turns off only what the scene turned on, never opens blinds or unlocks doors. Pair with the existing `GET /scene/<name>` (activate) to expose a full toggle UI on clients that previously only fired scenes
- `SceneStateHelper` extracted from `SceneMenuItem` so the menubar UI and the webhook layer share one source of truth for "is this scene active" and "deactivate this scene"

## 2.5.1

- Fix camera snapshots not auto-refreshing on subsequent panel opens – the snapshot and timestamp timers were torn down on close but only restarted via `viewDidAppear`, which doesn't fire on later opens; now restarted in `panelDidShow` so the timestamp ticks and snapshots refresh every 30s (#117)
- Fix camera panel dismissing when clicking inside the feed – the local click monitor compared window identity, so clicks landing on the panel's hosted/child windows were treated as outside; now uses screen-coordinate containment, matching the global monitor
- Expose `speedMin` / `speedMax` in `/info` JSON so webhook clients can render the correct fan speed scale and presets (HomeKit fans can override the 0–100 default — e.g. 0–6 on a 6-speed ceiling fan)
- Fix `/info` reporting stale `on` state for fans / AC / valves — prefer the `Active` characteristic over the `On` characteristic, matching what the menubar dropdown reads (`activeId ?? powerStateId`)
- Webhook list endpoints now respect the user's reordering from Settings → Accessories: `/list/rooms`, `/list/scenes`, `/list/groups`, `/list/groups/<room>`, `/list/devices`, and `/info/<room>` all emit items in the same order as the menubar dropdown. Hidden rooms, scenes, and services are also filtered out of `/list/*` responses (a specific `/info/<name>` lookup still works for hidden items)
- Webhook icon endpoint: `GET /icon/<phosphor-name>?fill=1&size=64` returns a PNG of the requested Phosphor icon rendered white on transparent. Lets clients render the same icons the menubar uses (including user-customised icons via `IconResolver`) without bundling the SVG set themselves
- `/list/rooms` now includes the Phosphor `icon` name for each room (paired with the new `/icon/<name>` endpoint), so clients can render the per-room icon the menubar already uses
- `/list/favourites` (alias: `/list/favorites`) returns the user's curated Favourites (services / device groups / scenes) with a `kind` discriminator and the same Phosphor icon names, so clients can render a unified "Favourites" affordance. Order matches the user's drag-ordered Favourites list in Settings
- Fix `/on` and `/off` returning "Action not supported" for thermostats and HA-bridged climate devices (e.g. Ecobee) – `executePowerState` only checked `powerStateId` / `activeId`, so devices that expose only `TargetHeatingCoolingState` fell through. Now mirrors the toggle path: on → auto (3), off → off (0); the Temperature submenu still lets the user pick heat/cool explicitly
- Auto-mode thermostat support (e.g. Ecobee in auto): `/info` ServiceState now emits `heatingThreshold` (lo) and `coolingThreshold` (hi) as separate fields when the service exposes them. The old fallback that synthesised a single `targetTemperature` from the cool threshold has been removed (it was masking the two-setpoint reality and the UI couldn't render auto-mode bands)
- New webhook endpoints for thermostats: `/mode/<off|heat|cool|auto>/<target>` changes the thermostat mode; `/heat/<temp>/<target>` and `/cool/<temp>/<target>` set the heating/cooling threshold independently for auto-mode devices
- Fix `/temp/<X>/<thermostat>` clobbering auto-mode bands – it used to write the same value to both heat and cool thresholds, so Ecobee silently rejected one side (it enforces a 1 °C minimum spread between lo and hi) and the UI looked unchanged while HA showed lo moved. `/temp` now writes only the cooling threshold (the "upper comfort bound") when no single targetTemperature characteristic exists; use the new `/heat` and `/cool` endpoints for explicit threshold control
- Fix Home Assistant light brightness off-by-one – `Int(b * 2.55)` and `Int(b / 2.55)` both truncated toward zero, so writing 50 % to HA stored 127/255 and read back as 49 %. Both conversions now round, so percentages round-trip exactly (or differ by at most 0 % across the boundary)
- Webhook `/mode/<m>/<target>` now respects the device's actual mode support and accepts HA-specific modes (`heat_cool`, `dry`, `fan_only`, …). `/info` ServiceState gains `availableModes` – a unified list of mode strings the device will accept (HA climate emits it directly; HK Thermostat / HeaterCooler get translated from their integer valid-state arrays plus the Active characteristic for "off"). The action engine validates writes against availability and returns failure instead of silently dropping unsupported modes. Power flow on HeaterCooler ACs flips Active alongside the mode write, mirroring the menubar's behaviour
- Fix `/info` reporting the wrong climate mode for HA-bridged devices using HA-specific modes. The bridge stores `heat_cool` as `3`, `dry` as `4`, `fan_only` as `5`, `auto` as `6` (extended beyond the HK 0-3 range), but the read-back used `TargetThermostatState` which only knows 0-3 with `3 = auto`. So `heat_cool` was reported as `auto`, and `dry` / `fan_only` / extended-`auto` all collapsed to `off` even though the device was actually running them. Read-back now uses the HA extended vocabulary when the service exposes `availableHVACModes`

## 2.5.0

- Fix RGB colour picker setting wrong colour on Hue lights
- Fix camera talk button not working (#114)
- Reduce idle battery usage from chatty HomeKit bridges (#113)
- Fix menu going blank after wake with SSID-based home switching (#112)
- Fix Home Assistant covers grouped in the wrong room when a single device spans multiple areas (#109)
- Return all matches from `/info/<room>/<device>` when multiple devices share the same name (#108)
- Reorder accessories inside rooms by drag in Settings → Accessories; right-click any accessory to add or remove dividers, or reset the room's order (#115)
- Add Home Assistant `input_boolean` support – treated like a switch with toggle on/off (#64)
- Add "Itsyhome for iOS" settings panel promoting the iPhone/iPad companion included with Pro

## 2.4.0

- **Open camera on motion (Pro)** – cameras with built-in motion sensors can now auto-open the camera stream when motion is detected; per-camera toggle in Settings → Cameras; works with both HomeKit and Home Assistant; includes 60-second cooldown to prevent repeated triggers (#34)
- **Separate auto-close settings card** – the auto-close camera popup settings are now in their own card, enabled whenever any auto-open trigger (doorbell or motion) is active
- **Fix group keyboard shortcut toggling lights individually** – using a keyboard shortcut to toggle a device group toggled each light's state independently (on→off, off→on) instead of treating the group as a whole; now matches menu behavior: if any device is on, all turn off; if all are off, all turn on (#101)
- **Fix camera motion auto-open bypassing preference check** – HomeKit motion events unconditionally triggered camera streaming even for cameras without motion-open enabled; now all motion events go through the macOS-side preference check before opening the panel or starting a stream (#34)
- **Fix Home Assistant entities ignoring per-entity area overrides** – entities assigned to a different area than their parent device were always grouped by the device's area; now entity-level area overrides take priority, matching Home Assistant's own behavior (#92)
- **Fix devices stuck grayed out** – HomeKit notification subscriptions are now throttled per-accessory to avoid overwhelming bridges (e.g. Hue); if a value update arrives for a device marked unreachable, it is automatically restored to reachable; already-subscribed characteristics are skipped on refresh

## 2.3.0

### Build 251
- **Suppress all runtime Home Assistant error popups** – HA connection and data errors are now logged silently instead of showing modal alerts; fixes disruptive popups on wake from sleep (#85)

### Build 249
- **Add double-click zoom for camera streams** – double-click on a camera stream to zoom in at 2× toward the click point, double-click again to zoom out; trackpad pinch-to-zoom also supported (1×–3×), pan while zoomed; overlays and controls stay fixed above the video; zoom resets when switching cameras or closing the stream (#76)

### Build 248
- **Add SSID-based auto-switching (Pro)** – automatically switch HomeKit home or Home Assistant server URL (with optional per-network access token) based on the current WiFi network; opt-in via Settings → Networks, requires Location Services permission for SSID reading

### Build 247
- **Fix thermostat not remembering last active mode** – devices like Tado Smart AC report `targetHeatingCoolingState: 0` when off, so after a menu rebuild the last active mode defaulted to Heat; now persists the last non-off mode to UserDefaults per device so the correct mode is restored on toggle

## 2.2.0
- **Fix Home Assistant entities grouped in wrong rooms** – room assignment for multi-entity devices (e.g. ESPSomfy RTS) was based on whichever entity happened to be iterated first from a dictionary, which changed randomly on each sync; now uses the device's own area directly, falling back to entity-level area only for standalone entities without a device
- **Fix invisible window interfering with tiling window managers** – the hidden 1×1 Catalyst window was ordered into the window list at launch, causing AeroSpace and similar tiling WMs to tile an invisible window; now blocked from ordering entirely and only briefly allowed when StoreKit needs a presentation context for purchases or restores
- **Add `/refresh` webhook endpoint** – triggers the same full data reload as the Refresh button in the menu bar; useful when webhook queries return stale HomeKit values for devices like Ecobee thermostats that don't always push characteristic updates reliably
- **Fix crash on wake from sleep in network monitor** – moved all mutable property access into the main queue dispatch to eliminate a data race between the `NWPathMonitor` callback and `handleSystemWake`
- **Suppress transient error alerts after wake from sleep** – timeout, connection, and disconnection errors during Home Assistant reconnection are no longer shown as alerts
- **Add security system state to webhook info endpoint** – the `/info/` webhook now returns `securityState` for security system devices
- **Fix "Message too long" error on large HA installations** – increased the WebSocket maximum message size from 1 MB to 16 MB

## 2.1.0
- **Security system arm/disarm via webhooks and URL schemes** – security systems can now be armed to a specific mode (stay, away, night) or disarmed through webhooks, URL schemes, and commands; previously only toggle was supported
- **Fix WebRTC streaming for Nest cameras** – the data channel label from `get_client_config` was looked up inside the `configuration` sub-object instead of at the top level; without the data channel the SDP offer lacked the required `m=application` line and Nest rejected it
- **Fix incorrect accessory name normalization** – room name stripping now requires a space after the room name, so "Garagenlicht" is no longer incorrectly shortened to "nlicht" in the "Garage" room
- **Fix lock groups not toggling** – added lock state reading on init and lock target writing on toggle, so lock groups now correctly lock/unlock all members
- **Snapshot polling fallback for cameras** – cameras that don't support WebRTC or HLS now fall back to polling `/api/camera_proxy` for JPEG snapshots at 1-second intervals
- **Simple light controls** – new toggle in Settings → Advanced to show only the on/off switch for lights
- **Advanced settings tab** – moved temperature units and simple light controls into a dedicated Advanced tab
- **Entity category filter setting** – new dropdown in Settings → Home Assistant to choose which entity categories to hide
- **Temperature unit setting** – new dropdown in General settings to override the system locale for temperature display
- **Auto-close doorbell camera popup** – new setting to automatically close the camera popup after a doorbell ring, with configurable delay
- **Fix HA connection stuck on "Connecting" forever** – `sendAndWait()` now has a 30-second timeout; `handleDisconnection()` now cancels all pending requests when the WebSocket drops
- **Detect local network permission denied** – shows a specific error directing the user to System Settings instead of silently failing
- **Auto-reconnect when network becomes available** – automatically reconnects to Home Assistant when the network path changes to satisfied
- **Fix http connections blocked on App Store builds** – replaced `NSAllowsLocalNetworking` with `NSAllowsArbitraryLoads` in ATS settings
- **Fix WebRTC streaming for Nest cameras** – the app now fetches `camera/webrtc/get_client_config` to detect cameras that need a data channel and reorders SDP m-lines
- **Fix cameras not showing without STREAM feature flag** – the filter now only excludes cameras with state "unavailable"
- **Camera debug endpoint** – new `/debug/cameras` webhook endpoint probes each camera's snapshot, HLS, and WebRTC support
- **Fix swing button shown on A/C units without "off" swing mode** – hidden for climate entities whose available swing modes don't include "off"
- **Localization** – translations for 12 languages
- **Fix crash on launch for some Home Assistant setups** – replaced duplicate-unsafe dictionary construction

## 2.0.0
- **Home Assistant support** – connect to a Home Assistant instance as an alternative to HomeKit, with support for climate, lights, fans, covers, locks, humidifiers, valves, garage doors, security systems, cameras (snapshots, WebRTC, and HLS streaming), and scenes
- **Dual RGB + color temperature support** – lights exposing both hue/saturation and color temperature (e.g. Govee Neon Rope 2 via Matter) now show both picker buttons and sliders instead of only one
- **Continuous color temperature slider** – the color temperature picker is now a horizontal warm-to-cool gradient bar instead of 5 discrete circle presets
- **Slider reflects light color** – the brightness slider tint updates to match the current RGB or color temperature of the light
- **Remember camera window position and size** – the camera panel remembers its position and size per camera, so reopening the same camera restores where you left it
- **SSE event stream** – new `/events` endpoint on the webhook server streams real-time device state changes via Server-Sent Events, usable with `curl -N`, browser `EventSource`, or any SSE client
- **Real-time accessory updates** – accessories now update instantly when toggled from the Home app or other controllers, instead of waiting for the menu to be opened; also re-reads characteristic values when a device becomes reachable again after being offline
- **Hide mode selector for single-mode climate devices** – heater-cooler and thermostat devices that only support one mode (e.g. heat-only radiators like Eve Thermo) no longer show the Cool/Heat/Auto mode selector; devices with two valid modes show only those two buttons
- **Fan speed control via webhooks and URL schemes** – fan rotation speed can now be set through webhooks (`/speed/50/Room/Fan`), URL schemes (`itsyhome://speed/50/Room/Fan`), and commands (`set speed 50 Room/Fan`), with automatic clamping to device min/max limits (contributed by [@loganprit](https://github.com/loganprit))
- **Group display options** – groups can now be shown as expandable submenus with individual device controls, not just a single toggle row; two new settings per group – "Group switch" and "Submenu" – control whether the toggle row and/or submenu are shown
- **Hide "Other" section** – the "Other" section (devices with no room) now has an eyeball toggle in Settings → Home to hide it from the menu, matching rooms and scenes
- **Default to https for remote HA URLs** – bare hostnames for remote services (Nabu Casa, DuckDNS, custom domains) now default to `https://` instead of `http://`, so the WebSocket connection uses `wss://` as required; local addresses (`.local`, private IPs, `localhost`) still default to `http://`
- **Add ATS local networking exception** – added `NSAllowsLocalNetworking` to App Transport Security so local `http://` and `ws://` connections aren't blocked by macOS
- **Fix crash when connecting to Nabu Casa cloud URLs** – the app no longer crashes when the Home Assistant server URL triggers an invalid WebSocket connection; URL scheme is now validated before connecting, and `wss://` URLs are accepted directly
- **Fix crash from concurrent state updates** – a data race in the entity state mapper that could cause crashes during rapid state changes is now fixed with proper thread synchronization
- **Fix crash when iCloud sync updates camera view** – iCloud sync notifications could arrive on a background thread, causing a crash when the camera collection view reloaded off the main queue; notifications are now dispatched to the main thread
- **Fix HA lock state always showing unlocked** – Home Assistant sends lock state as a string ("locked", "unlocked"), but the webhook server was converting it with `intValue()` which returned 0 for strings, causing all HA locks to appear unlocked
- **Fix HA climate toggle not working** – climate entities had `activeId` set which caused toggle to write to an unhandled "active" characteristic; removed `activeId` for climate so toggle correctly uses HVAC mode (off/auto)
- **Fix HA thermostat showing wrong temperature** – thermostats on Home Assistant instances configured for Fahrenheit showed doubled-converted values (e.g. 156° instead of 70°); the app now fetches the HA unit system at connect time and normalizes all temperatures to Celsius internally
- **Fix HA not reconnecting after Mac sleep** – the app now listens for system wake events and automatically reconnects to Home Assistant instead of staying stuck on "Loading Home Assistant..."
- **Fix roomless accessories not toggling via webhooks** – devices without a room (shown in "Other") could be read via `/info/` but not controlled via `/toggle/` because DeviceResolver had no bare device name resolution; added a new resolution step for unqualified device names
- **Fix CLI/webhook toggle failing until Refresh clicked** – after an HA reconnect, the action engine bridge reference is now updated immediately so CLI and webhook commands work without needing to click Refresh first
- **Fix pinned room not updating after hiding accessories** – toggling accessory visibility via the eye icon now immediately updates pinned room menus without needing to unpin and re-pin
- **Fix doorbell notifications ignoring disabled setting** – disabling "Show doorbell camera on ring" now correctly prevents both the camera stream and the doorbell sound from triggering
- **Fix camera snapshot timer draining battery** – the 30-second snapshot polling timer now stops when the camera panel is closed, preventing continuous wake-ups on battery-powered cameras
- **Fix group brightness turning on off lights** – dragging the brightness slider in a light group no longer turns on lights that were off
- **Fix group row disappearing on drag in settings** – dragging a group row in the Home settings tab when it was the only group in its section caused it to vanish; drag initiation is now blocked when there is only one group
- **Fix phantom window in Mission Control** – the app no longer appears as an empty window in Mission Control when "Group windows by application" is enabled

## 1.3.1

### Bug fixes
- **Fix camera-only rooms missing from settings** — rooms containing only cameras or unsupported sensors now appear in settings so they can be hidden

## 1.3.0

### New features
- **Doorbell notifications** — when a HomeKit doorbell rings, the camera panel automatically opens in the top-right corner with a live stream of the doorbell camera, pinned to the desktop
- **Doorbell sound** — plays a chime sound when a doorbell rings (configurable in Settings → Cameras)
- **Doorbell settings** — new toggles in Settings → Cameras to control automatic camera display and sound on doorbell rings

## 1.2.0

### New features
- **Per-camera aspect ratios** — cameras with non-16:9 native ratios (4:3, 1:1, vertical, etc.) are detected automatically and rendered without black bars in both grid and stream views
- **Pin camera to desktop** — pin button in stream mode keeps the camera window visible when clicking away, with floating window level and toggle support
- **Zoom stream button** — magnifying glass button in stream mode toggles between 1x and 2x window size
- **Strip room name from accessories in rooms** — accessories displayed in room submenus have the room name prefix removed (e.g. "Living Room AC" shows as "AC" in the Living Room submenu)

### Bug fixes
- **Fix pinned rooms ignoring hidden accessories** — accessories marked as hidden now stay hidden in pinned room menus, matching the main menu bar behaviour
- **Fix scene deactivation reversing all devices** — turning off a scene now only turns off devices the scene turned on, matching Apple Home behaviour; locks, garage doors, and already-off lights are no longer reversed
- **Fix pinned scenes not updating state** — pinned scenes now receive real-time characteristic updates, so activating one scene correctly deactivates others without needing to reopen the menu
- **Fix crash on launch with Home permission** — removed force-unwrapped UUID conversions in menu building that caused a crash when processing HomeKit data, preventing the menu bar icon from ever appearing
- **Fix sensor-only rooms missing from settings** — rooms containing only temperature/humidity sensors now appear in the settings room list so they can be hidden
- **Fix GitHub link in about section** — pointed to incorrect repository URL
- **Fix cameras not updating on home switch** — camera panel now reloads when switching between homes, stopping any active stream and showing the new home's cameras
- **Fix crash with duplicate room names** — homes with identically named rooms no longer crash on launch

## 1.1.0

Initial release.
