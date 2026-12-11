# Intel macOS Render Scale Design

## Intent

Keep the measured `0.75×` render-scale improvement as a product feature for Intel macOS. The game
renders at 75% of the window's backing pixels, while the window and Metal drawable stay at native
Retina size, preserving UI layout and reducing GPU cost.

## Decisions

- Intel macOS (`x86_64`) defaults to `0.75`.
- Other platforms keep the current `1.0` default.
- `--render-scale 0.25..1.0` overrides the default for a run.
- `--render-scale 1.0` restores native rendering.
- `0.5×` remains available for performance testing but is not the default.
- The window drawable stays native; only `Screen.width/height` and the game's render targets shrink.
- Input mapping continues to use the existing window-to-rendering conversion.
- Moono Tweaks and the Moono launcher expose the same value as a Graphics row with 100%, 75% and
  50% choices.
- `settings.json` stores the choice as `"renderScale"`; the command line remains the highest
  priority.

## Non-goals

- No automatic quality selection from GPU model.
- No change to Apple Silicon defaults.
- No change to the sandbox's remote presentation path.

## Tests

- Render-size rounding and minimum pixel size.
- Valid and invalid option values.
- Settings-file parsing, command-line priority and saving the Moono Tweaks row.
- Intel macOS default selection is covered by the settings propagation code and real-run logs.
- Real-machine A/B: 1.0, 0.75 and 0.5 at `3584×2122`.
