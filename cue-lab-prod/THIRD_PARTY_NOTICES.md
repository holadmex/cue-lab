# Third-party notices — Cue Lab

Everything shipped inside the app (code, graphics, ball and table art, avatars, sounds, logo) is original to Cue Lab. Ball, cushion, cue, pocket, clock and turn sounds are synthesised in `dist/sound.mjs`; avatars are drawn in `dist/avatars.mjs`; table and balls are rendered in code.

| Asset | Where | Licence |
|---|---|---|
| Menu background, Cue Shop player cards and app icon (`infra/art-src/`, built into `dist/art/`, `dist/logo.png` and the app icon) | Generated with ChatGPT image generation for the app's author | Owned by the app's author under OpenAI's terms (outputs belong to the user) |

The tutorial videos bundled in `dist/tutorials/` were produced with:

| Component | Use | Licence |
|---|---|---|
| Kokoro-82M text-to-speech model and voices (voice `bm_lewis`), via `kokoro-onnx` | Narration audio | Apache License 2.0 |
| DejaVu Sans fonts | Caption text rendered into video frames | Bitstream Vera / DejaVu font licence (free, commercial use permitted) |
| FFmpeg | Video encoding (tool only, not shipped) | LGPL/GPL tool, output not covered |

Rules references linked from the app: WPA and WPBSA rulebooks (links only, no content copied).

Before publishing: keep this list up to date when adding ad or billing SDKs (AdMob, Play Billing) — their licences and privacy disclosures must be added here and in the privacy policy.
