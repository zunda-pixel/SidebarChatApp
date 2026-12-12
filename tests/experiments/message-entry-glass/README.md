# Messages input material reference

This standalone simulator app calls ChatKit's `CKGlassConfiguration.entryViewStatic`
on a fixed backdrop. It checks the class and selectors before calling them, then
compares the resulting effect with public regular glass with `isInteractive = true`.
On Duo 3 / iOS 27.3, both the runtime checks and effect equality returned YES.
The experiment is not linked into SidebarChatApp. The app uses the public effect
and UIKitCorePrivate's existing `_setGlassEffect:` wrapper; no new private API or
package version is needed.

```sh
python3 tests/experiments/message-entry-glass/build.py
xcrun simctl install "$SIM_USE_DEVICE" /tmp/SidebarGlassLab.app
xcrun simctl launch --terminate-running-process "$SIM_USE_DEVICE" com.example.SidebarGlassLab
sim-use ios rotate portrait --device "$SIM_USE_DEVICE"
sim-use screenshot --device "$SIM_USE_DEVICE" --output /tmp/native-input-portrait-light.png
python3 tests/experiments/message-entry-glass/capture.py --device "$SIM_USE_DEVICE" --output /tmp/native-input-reference
```

Read `Documents/inspection.txt` in the experiment's data container. Do not use a
capture unless both checks say YES. Repeat in landscape-left and light/dark
appearance. `Documents/geometry.json` records the native field's frame and scale
after layout. For the material reference, crop 96 × 44 pt starting 2 pt after the first solid blue pixel in a
row 10 pt above the field, at field.minY − 1.5 pt. Round the vertical origin down
to physical pixels. This shared marker sits outside the glass, so material changes
cannot affect alignment. The crop includes both rims, without text.
Keep these native reference crops in ComposerMaterialUITests' snapshot folder.

The reference is captured from ChatKit, never from the candidate composer.
`ComposerMaterialUITests` compares the production input with it at 0.99 pixel /
0.98 perceptual precision, then checks draft entry and sending in the normal app.
Different blur strengths fail even when their neutral background colors agree.

Initial native captures and equality evidence: `/tmp/sidebar-native-material-reference`
and `/tmp/sidebar-glass-config-inspection.txt`. Standard Messages' actual scrolling
conversation captures are `/tmp/sidebar-native-messages-{light,dark}-overlap.png`.
Terminate only the experiment app after capture and restore appearance/orientation.
