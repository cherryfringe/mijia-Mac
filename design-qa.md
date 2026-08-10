# Design QA

Date: 2026-08-11

## Visual sources

- Approved air-conditioner layout: `/Users/macbook/.codex/generated_images/019fe518-2d30-7c72-baf3-ba5b9edbb63b/exec-bfa71cec-cd95-47de-b447-600ae5cd1a74.png`
- Approved desk-lamp and sensor layouts: `/Users/macbook/.codex/generated_images/019fe518-2d30-7c72-baf3-ba5b9edbb63b/exec-50236ab3-bf9e-4698-88cb-c82900813ff8.png`
- User-reported slider and page-fill issues: `/var/folders/my/r9vsmdg50m348q_0v_kwbkjm0000gn/T/TemporaryItems/NSIRD_screencaptureui_y4boh3/截屏2026-08-11 00.12.10.png` and `/Users/macbook/Desktop/截屏2026-08-11 00.13.12.png`
- Combined comparison reviewed during implementation: `/tmp/mijia-design-comparison.png`

## Rendered implementation evidence

- Air conditioner at 1360 × 900: `/tmp/mijia-ui-air-final2.png`
- Bulb page at 1360 × 900: `/tmp/mijia-ui-light-final.png`
- Desk lamp at 1360 × 900: `/tmp/mijia-ui-lamp-cssqa2.png`
- Sensor at 1360 × 900: `/tmp/mijia-ui-sensor-current.png`
- Speaker at 1360 × 900: `/tmp/mijia-ui-speaker-final.png`
- Isolated bulb-on WKWebView render: `/tmp/mijia-bulb-on-render.png`

## Comparison result

- Layout and spacing: detail cards now accept the center column's full available height. Air-conditioner, lamp, sensor, speaker, generic, loading, and error states no longer remain pinned to the top of a mostly empty page.
- Responsiveness: the air-conditioner dial and option grid were reduced and constrained to two columns. At 1360 × 900, no mode, fan, swing, title, or power control overlaps the inspector.
- Controls: light sliders no longer pass `step` to the native macOS Slider, removing the dotted and solid tick rows. Values remain quantized before preview and commit.
- Interaction state: slider draft and pending values remain local until command completion, avoiding the old snap-back during drag. Unsupported light controls are not rendered, and controls without returned state are disabled.
- Product imagery: bulb and desk-lamp previews use bundled product images. A dedicated filament mask drives the bulb's luminous core; the desk-lamp beam is anchored to the photographed lamp head and fades without a hard polygon edge.
- Device switching: the preview WebView is keyed by light form, so switching between a bulb and a desk lamp reloads the correct asset instead of reusing the previous device's page.
- Sensor hierarchy: temperature and humidity use separate semantic tints, large centered gauges, a comfort summary, and a compact status strip.
- Inspector: real-time power appears only when the device returns a finite power value; other devices show connection, route, type, model, and recognized-control information instead.
- Accessibility and system behavior: system colors continue to drive light/dark appearance, primary controls retain native focus behavior, and existing power-toggle accessibility labels remain intact.

## Verification boundary

- Visual verification used live cloud status and sidebar selection only. No device-control command was sent for QA.
- The bulb-on effect was rendered locally with the exact bundled WKWebView resource and a simulated visual state; it was not verified by switching the user's physical bulb on.
- Build succeeded, package signing validation succeeded, and 25 non-Keychain tests passed. Keychain interaction tests were intentionally excluded from the automated run because they can request interactive macOS authorization.

No actionable P0, P1, or P2 visual finding remains in the reviewed 1360 × 900 desktop state.

final result: passed
