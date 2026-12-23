# Cutvex progress

To continue in a new session: read this file, PLAN.md and `engine/README.md`, then go on with "Next step".

- **Current phase:** 3 (branch `phase-3`)
- **Next step:** features 75-79, 81, 83-85, 88-92 (engine part and sound files are ready)
- **APKs:** Phase 1: [cutvex-11](https://github.com/antoniojames7828-dev/Cutvex/actions/runs/51427840106/artifacts/17703705837), Phase 2: [cutvex-18](https://github.com/antoniojames7828-dev/Cutvex/actions/runs/51449162190/artifacts/17711991869)
- **Rules:** one branch per phase, never merge into main, no placeholder shown as working, no invented API keys
- **Waiting for you:** the screen design images mentioned in PLAN.md section 7

"Done" means built and checked by automated tests or on the emulated phone, not on a real phone.

**Totals:** Done: 20, Partly done: 4, Not done: 76

| # | Feature | Phase | Status | Notes |
|---|---|---|---|---|
| 1 | Seamless `clip|clip` timeline | 1 | Done |  |
| 2 | Auto-tail append & playhead scroll to back | 1 | Done |  |
| 3 | Multi-select native gallery importer (video & image) | 1 | Done | Some phones return files in their own order, not the tapped order |
| 4 | Native-ratio overlay track | 2 | Done |  |
| 5 | Frame-accurate trim & split | 1 | Done |  |
| 6 | Drag-and-drop clip reordering | 2 | Done | Hold a clip, then drag |
| 7 | Unlimited multi-track layering (video, overlay, text, sticker, audio) | 2 | Partly done | Video and photo layers; text, stickers and audio come in Phase 3 |
| 8 | Ripple delete & gap closer | 2 | Done | Main track closes by itself; Close gaps for layers |
| 9 | Freeze frame generator | 2 | Done |  |
| 10 | Reverse playback | 2 | Done | Preview of reversed clips can be slow on weak phones |
| 11 | Duplicate/copy clip with effects & keyframes | 2 | Done |  |
| 12 | Multi-step Undo/Redo command history stack | 2 | Done | 100 steps, until the project is closed |
| 13 | AI Text-to-Video generator (inserts directly to timeline) | 5 | Not done |  |
| 14 | AI Image-to-Video animator | 5 | Not done |  |
| 15 | AI Text-to-Image generator | 5 | Not done |  |
| 16 | AI Auto-Sequencer & story arranger | 5 | Not done |  |
| 17 | AI Smart Rough-Cut (auto-silence & bad-take remover) | 5 | Not done |  |
| 18 | AI Auto-Transition placer on `clip|clip` seams | 5 | Not done |  |
| 19 | AI Auto-Effect & color matcher | 5 | Not done |  |
| 20 | AI Scriptwriter | 5 | Not done |  |
| 21 | AI Voiceover & Text-to-Speech (TTS) inserter | 5 | Not done |  |
| 22 | AI Voice cloning | 5 | Not done |  |
| 23 | AI Background music composer | 5 | Not done |  |
| 24 | AI Auto-B-Roll overlay inserter | 5 | Not done |  |
| 25 | AI Digital Avatar presenter | 5 | Not done |  |
| 26 | AI One-Click "Make It Viral" full-timeline polish | 5 | Not done |  |
| 27 | Tappable `clip|clip` seam trigger | 2 | Done |  |
| 28 | 2-second auto-loop GPU seam preview on tap | 2 | Done |  |
| 29 | Transition duration slider (`0.1s`–`3.0s`) | 2 | Done |  |
| 30 | "Apply to All" seam sync | 2 | Done |  |
| 31 | Basic & dissolve transitions | 2 | Done | Dissolve, fade black/white, slide, push, wipe |
| 32 | Camera & movement transitions (whip pan, zoom, spin, shake) | 2 | Done |  |
| 33 | Glitch & RGB distortion transitions | 2 | Done |  |
| 34 | Light leak & blur transitions | 2 | Done |  |
| 35 | Uniform speed controller (`0.1x`–`100x`) | 4 | Not done |  |
| 36 | Custom Bezier speed curves / velocity presets | 4 | Not done |  |
| 37 | Optical flow AI slow-motion frame interpolation | 5 | Not done |  |
| 38 | Keyframe transform engine (`X/Y` position, scale, rotation, opacity) | 4 | Not done |  |
| 39 | Keyframe easing curves (ease-in, ease-out, bounce) | 4 | Not done |  |
| 40 | Auto-Zoom / Ken Burns motion for images | 4 | Not done |  |
| 41 | On-device AI Motion tracking (pin text/stickers to moving objects) | 5 | Not done |  |
| 42 | AI Camera stabilization | 5 | Not done |  |
| 43 | Auto-Reframe (smart subject tracking across aspect ratios) | 5 | Not done |  |
| 44 | Pitch-locked audio time-stretching (`libswresample` / SoundTouch) | 4 | Not done |  |
| 45 | On-device AI Auto-background removal (`Core ML` / `TFLite` segmentation) | 5 | Not done |  |
| 46 | Custom brush & smart lasso cutout | 4 | Not done |  |
| 47 | GPU Chroma key shader (green/blue screen with spill suppression) | 4 | Not done |  |
| 48 | AI Video upscaler & detail enhancer | 5 | Not done |  |
| 49 | AI Low-light & video denoiser | 5 | Not done |  |
| 50 | On-device AI Face & skin retouching | 5 | Not done |  |
| 51 | AI Body & posture reshape | 5 | Not done |  |
| 52 | AI Relight studio (virtual 3D directional lighting) | 5 | Not done |  |
| 53 | AI Motion blur generator | 5 | Not done |  |
| 54 | AI Flicker remover | 5 | Not done |  |
| 55 | Curated GPU shader filter library | 4 | Not done |  |
| 56 | Basic exposure suite (brightness, contrast, saturation, vibrance, highlights, shadows) | 4 | Not done |  |
| 57 | Temperature & tint white balance | 4 | Not done |  |
| 58 | 8-channel HSL color mixer | 4 | Not done |  |
| 59 | RGB & Luma tone curves | 4 | Not done |  |
| 60 | 3-Way color wheels (Shadows, Midtones, Highlights) | 4 | Not done |  |
| 61 | Custom `.cube` 3D LUT shader importer | 4 | Not done |  |
| 62 | Sharpen, clarity & texture | 4 | Not done |  |
| 63 | Vignette & organic film grain | 4 | Not done |  |
| 64 | Adjustment layers | 4 | Not done |  |
| 65 | Canvas aspect ratio switcher (`9:16`, `16:9`, `1:1`, `4:5`, `2.35:1`) | 4 | Not done |  |
| 66 | Custom canvas backgrounds (blurred video mirror, solid, gradient, image) | 4 | Not done |  |
| 67 | Crop, rotate (`90°`), mirror & flip | 4 | Not done |  |
| 68 | GPU Blend modes (Overlay, Screen, Multiply, Lighten, Darken, Soft Light) | 4 | Not done |  |
| 69 | Geometric & split masks with feathering | 4 | Not done |  |
| 70 | Custom Pen/Bezier keyframeable masking | 4 | Not done |  |
| 71 | Picture-in-Picture (PiP) presets with rounded borders & drop shadows | 4 | Not done |  |
| 72 | Opacity & fade-in/out controls | 4 | Not done |  |
| 73 | AI Auto-Captions with word-level karaoke highlighting | 5 | Not done |  |
| 74 | Bilingual subtitle translator | 5 | Not done |  |
| 75 | `.srt` / `.vtt` subtitle import & export | 3 | Not done |  |
| 76 | Rich text renderer (Skia / Core Text / FreeType) & custom .ttf/.otf font importer | 3 | Not done |  |
| 77 | Dynamic text animations (In, Out, Loop) | 3 | Not done |  |
| 78 | Text templates & social lower-thirds | 3 | Not done |  |
| 79 | Animated stickers & emojis | 3 | Not done |  |
| 80 | AI Custom sticker generator | 5 | Not done |  |
| 81 | Doodle & animated freehand brush | 3 | Not done |  |
| 82 | Auto-tracking privacy mosaic & Gaussian face blur | 5 | Not done |  |
| 83 | Royalty-free music & SFX library | 3 | Not done |  |
| 84 | Demux & extract audio from video | 3 | Not done |  |
| 85 | In-app low-latency voiceover recorder with live waveform | 3 | Not done |  |
| 86 | AI Vocal isolation (separate voice from music) | 5 | Not done |  |
| 87 | AI Audio denoise & dialogue enhancer | 5 | Not done |  |
| 88 | Auto beat-sync & timeline beat markers | 3 | Not done |  |
| 89 | Volume keyframes & auto-ducking under speech | 3 | Not done |  |
| 90 | Logarithmic audio fade-in / fade-out | 3 | Not done |  |
| 91 | Real-time DSP voice changers & mic filters | 3 | Not done |  |
| 92 | 5-Band parametric audio equalizer (EQ) | 3 | Not done |  |
| 93 | 3-second brand splash & background C++/GPU warm-up | 1 | Partly done | Loads the engine and checks the encoder; no graphics warm-up |
| 94 | Dual-entry front page (AI Agent Studio + Manual Gallery Edit + Saved Drafts) | 1 | Partly done | AI Agent card waits for Phase 5 |
| 95 | Real-time auto-save & crash recovery | 2 | Done | Saved after every edit, with a backup copy |
| 96 | Optional cloud draft backup & sync (Cloudflare R2 / AWS S3) | 6 | Not done |  |
| 97 | Custom video cover & thumbnail designer | 6 | Not done |  |
| 98 | Hardware-accelerated export (720p/750p up to 1080p, 2K, 4K at 24/30/60fps) | 1 | Partly done | 720p, 750p, 1080p; 2K and 4K in Phase 6 |
| 99 | Bitrate, H.264/HEVC codec, MP3 audio-only & GIF export | 6 | Not done |  |
| 100 | Glowing rounded-box perimeter progress display & direct gallery/social sharing | 6 | Not done |  |
