# Cutvex progress

To continue in a new session: read this file, PLAN.md and `engine/README.md`, then go on with "Next step".
After changing a status, edit `tools/status.txt` and run `python3 tools/progress.py`.

- **Branches:** one per phase, `phase-1` to `phase-6`; each contains the ones before it. Nothing is merged into `main`.
- **Next step:** the user tries cutvex-124 on his phone, sets up the server if he wants the AI tools, and says yes or no to tools 23, 24, 25 and 96 (cost below). Then fix what he finds, then iOS
- **Tests:** `tools/new_test.py` (templates, copy and paste, AI Agent, video from an idea; the AI companies are replaced by `tools/fake_ai.py`), `tools/tools_test.py` (recognition and sound tools measured on real footage), `tools/panels_test.py` (typing, captions from real speech, subtitle file, effects, filters, masks, keyframes, remove background, export); `tools/phone_test.py` (every tool once) and `tools/feature_test.py` (the user's list of 24 December, with four videos, preview against export); `tools/check_shaders.py` checks every shader strictly
- **Newest APK:** [cutvex-124](https://github.com/antoniojames7828-dev/Cutvex/actions/runs/51918117549/artifacts/17900373812) for nearly every phone, [cutvex-124-32bit](https://github.com/antoniojames7828-dev/Cutvex/actions/runs/51918117549/artifacts/17900751766) for old ones. Update of 25 December; all seven emulated-phone tests, 35 screen tests, 9 server tests and 34,891 engine checks passed
- **Older APKs** (need a GitHub sign-in, kept until March 2027): Phase 1 [cutvex-11](https://github.com/antoniojames7828-dev/Cutvex/actions/runs/51427840106/artifacts/17703705837), Phase 2 [cutvex-68](https://github.com/antoniojames7828-dev/Cutvex/actions/runs/51490484027/artifacts/17728353538), Phase 3 [cutvex-64](https://github.com/antoniojames7828-dev/Cutvex/actions/runs/51483420013/artifacts/17724899528), Phase 4 [cutvex-66](https://github.com/antoniojames7828-dev/Cutvex/actions/runs/51483421033/artifacts/17726940717), Phase 5 [cutvex-72](https://github.com/antoniojames7828-dev/Cutvex/actions/runs/51503705259/artifacts/17733879418), Phase 6 [cutvex-98](https://github.com/antoniojames7828-dev/Cutvex/actions/runs/51728711616/artifacts/17826632097) for nearly every phone, and [cutvex-98-32bit](https://github.com/antoniojames7828-dev/Cutvex/actions/runs/51728711616/artifacts/17826632103) for old ones that refuse the first. Phase 6 contains everything. The APKs of phases 1 to 5 can stay black on phones with a Mali graphics chip (blur.frag); only Phase 6 has the fix
- **Rules:** never merge into main, no placeholder shown as working, no invented API keys

**What the words mean.** *Done*: works in automated tests or on the emulated phone, or its picture was checked. *Partly done*:
something is missing, or it has not been checked with real footage. The preview was confirmed on the user's phone on 25 December.

## What you need to set up

1. **The screen design images** from PLAN.md section 7. They never arrived; the screens follow the written description.
2. **A server for the AI tools.** Steps for beginners: `backend/README.md`, and in the app under AI button, Server. You can start for free:

   | Setting on the server | What for | Free or paid (25 December 2026) |
   |---|---|---|
   | `APP_TOKEN` | A long password you make up; type the same one in the app | - |
   | `GEMINI_API_KEY` | AI Agent, scripts, scene lists (16, 20) | Free daily allowance at Google |
   | `CLOUDFLARE_ACCOUNT_ID`, `CLOUDFLARE_API_TOKEN` | AI pictures and stickers (15, 80), moving pictures | Free, about 170 pictures a day |
   | `FAL_KEY` | AI videos (13, 14) | Paid: $0.04 a second, $0.08 with the same character |
   | `OPENAI_API_KEY` | Another model for the Agent | Paid: from $5 credit |
   | `ELEVENLABS_API_KEY` | Voice cloning (22), server part only | Paid |

3. **Four tools that wait for your yes**, with service and cost:

   | Tool | Service | Cost |
   |---|---|---|
   | 23 Music composer | Google Lyria 3.5 | about $0.08 a song, or ElevenLabs Music at $0.15 a minute |
   | 24 Automatic B-roll | Pexels stock footage | Free key, 200 searches an hour |
   | 25 Avatar presenter | HeyGen | from about $1 a minute, best quality about $7; at least $5 credit |
   | 96 Cloud backup | Cloudflare R2 | Free up to 10 GB, then $0.015 per GB a month |
4. **A permanent signing key** in the GitHub secrets. Until then every new APK needs the old app uninstalled first, which deletes its projects.

**Totals:** Done: 70, Not done (waiting for you): 12, Partly done: 18

| # | Feature | Phase | Status | Notes |
|---|---|---|---|---|
| 1 | Seamless `clip|clip` timeline | 1 | Done |  |
| 2 | Auto-tail append & playhead scroll to back | 1 | Done |  |
| 3 | Multi-select native gallery importer (video & image) | 1 | Done | Some phones return files in their own order, not the tapped order |
| 4 | Native-ratio overlay track | 2 | Done |  |
| 5 | Frame-accurate trim & split | 1 | Done |  |
| 6 | Drag-and-drop clip reordering | 2 | Done | Hold a clip, then drag |
| 7 | Unlimited multi-track layering (video, overlay, text, sticker, audio) | 2 | Done |  |
| 8 | Ripple delete & gap closer | 2 | Done | The main track closes by itself; Close gaps for layers |
| 9 | Freeze frame generator | 2 | Done |  |
| 10 | Reverse playback | 2 | Done | Preview of reversed clips can be slow on weak phones |
| 11 | Duplicate/copy clip with effects & keyframes | 2 | Done | Also copy, paste at the playhead and choose several clips; one undo takes a paste back |
| 12 | Multi-step Undo/Redo command history stack | 2 | Done | 100 steps, until the project is closed |
| 13 | AI Text-to-Video generator (inserts directly to timeline) | 5 | Not done (waiting for you) | Works in tests with a stand-in service. Your server needs FAL_KEY (paid). Free instead: moving pictures |
| 14 | AI Image-to-Video animator | 5 | Not done (waiting for you) | Works in tests with a stand-in service. Your server needs FAL_KEY (paid) |
| 15 | AI Text-to-Image generator | 5 | Not done (waiting for you) | Works in tests with a stand-in service. Your server needs the free Cloudflare keys |
| 16 | AI Auto-Sequencer & story arranger | 5 | Not done (waiting for you) | The agent changes the order on request; needs your server and the free GEMINI_API_KEY. It cannot see what is in the pictures |
| 17 | AI Smart Rough-Cut (auto-silence & bad-take remover) | 5 | Done | Silence, repeated sentences and shaky or dark parts are found on the phone |
| 18 | AI Auto-Transition placer on `clip|clip` seams | 5 | Partly done | Looks at movement, light and colour on both sides of a cut. Rules, not an AI model |
| 19 | AI Auto-Effect & color matcher | 5 | Partly done | Matches light, warmth and colour, and picks a filter from the picture. Rules, not an AI model |
| 20 | AI Scriptwriter | 5 | Not done (waiting for you) | Works in tests with a stand-in service. Needs your server and the free GEMINI_API_KEY |
| 21 | AI Voiceover & Text-to-Speech (TTS) inserter | 5 | Done | Uses the phone's own voices; quality depends on the phone |
| 22 | AI Voice cloning | 5 | Not done (waiting for you) | Only the server part is built, with a consent check. Needs ELEVENLABS_API_KEY and an app screen |
| 23 | AI Background music composer | 5 | Not done (waiting for you) | Waiting for your yes: Google Lyria, about $0.08 a song |
| 24 | AI Auto-B-Roll overlay inserter | 5 | Not done (waiting for you) | Waiting for your yes: Pexels, free key |
| 25 | AI Digital Avatar presenter | 5 | Not done (waiting for you) | Waiting for your yes: HeyGen, from about $1 a minute |
| 26 | AI One-Click "Make It Viral" full-timeline polish | 5 | Done | Cuts silence, matches colours, adds transitions, a filter, captions and music |
| 27 | Tappable `clip|clip` seam trigger | 2 | Done |  |
| 28 | 2-second auto-loop GPU seam preview on tap | 2 | Done |  |
| 29 | Transition duration slider (`0.1s`–`3.0s`) | 2 | Done | 0.1 to 3 seconds, plus a strength slider |
| 30 | "Apply to All" seam sync | 2 | Done |  |
| 31 | Basic & dissolve transitions | 2 | Done | 28 styles in all, with search, categories and moving previews made from the two clips |
| 32 | Camera & movement transitions (whip pan, zoom, spin, shake) | 2 | Done |  |
| 33 | Glitch & RGB distortion transitions | 2 | Done |  |
| 34 | Light leak & blur transitions | 2 | Done |  |
| 35 | Uniform speed controller (`0.1x`–`100x`) | 4 | Done |  |
| 36 | Custom Bezier speed curves / velocity presets | 4 | Done | Six presets and a curve editor |
| 37 | Optical flow AI slow-motion frame interpolation | 5 | Done | Measured on a real driving video: repeated frames 83% before, 0% after. Seen when paused and in the export |
| 38 | Keyframe transform engine (`X/Y` position, scale, rotation, opacity) | 4 | Done | Keyframe panel and button; also for masks |
| 39 | Keyframe easing curves (ease-in, ease-out, bounce) | 4 | Done | Six kinds with pictures of the curve; can be changed afterwards |
| 40 | Auto-Zoom / Ken Burns motion for images | 4 | Done | Zoom and drift, chosen per clip |
| 41 | On-device AI Motion tracking (pin text/stickers to moving objects) | 5 | Partly done | Position, size and turn. Tried on a moving car; it can slip when the thing leaves the picture or is covered |
| 42 | AI Camera stabilization | 5 | Done | Measured on a real shaky video: jumps 8.5 pixels before, 1.6 after; also corrects tilt |
| 43 | Auto-Reframe (smart subject tracking across aspect ratios) | 5 | Partly done | Built, not checked on real footage. Follows faces only |
| 44 | Pitch-locked audio time-stretching (`libswresample` / SoundTouch) | 4 | Done |  |
| 45 | On-device AI Auto-background removal (`Core ML` / `TFLite` segmentation) | 5 | Done | Around people, in photos and videos. Checked on one photo and one video of a person. While playing, the cut can trail a fast movement by a moment; the export is exact |
| 46 | Custom brush & smart lasso cutout | 4 | Done | Brush, lasso, pen and eraser. The lasso can snap to edges |
| 47 | GPU Chroma key shader (green/blue screen with spill suppression) | 4 | Done |  |
| 48 | AI Video upscaler & detail enhancer | 5 | Partly done | Sharper enlarging on the phone, not an AI model: an AI upscaler needs many seconds for each frame, hours for a video |
| 49 | AI Low-light & video denoiser | 5 | Partly done | Noise filter, not an AI model. Measured on a real video: 27.7 dB before, 29.9 after |
| 50 | On-device AI Face & skin retouching | 5 | Done | Measured on a real face; keeps eyes, brows and lips |
| 51 | AI Body & posture reshape | 5 | Done | Waist, shoulders, legs and height for one person whose shoulders and hips are in the picture. Lines right behind the person can bend a little |
| 52 | AI Relight studio (virtual 3D directional lighting) | 5 | Partly done | One virtual lamp that follows brightness, not true 3D |
| 53 | AI Motion blur generator | 5 | Partly done | Built on the phone and measured on test pictures; not checked on real footage. Seen when paused and in the export |
| 54 | AI Flicker remover | 5 | Partly done | Measured on a real video: change of light 26.7 before, 0.25 after. Evens out the whole picture, not rolling bands |
| 55 | Curated GPU shader filter library | 4 | Done | 16 filters with moving previews, strength and Apply to all; 38 video effects in the same kind of panel |
| 56 | Basic exposure suite (brightness, contrast, saturation, vibrance, highlights, shadows) | 4 | Done |  |
| 57 | Temperature & tint white balance | 4 | Done |  |
| 58 | 8-channel HSL color mixer | 4 | Done |  |
| 59 | RGB & Luma tone curves | 4 | Done |  |
| 60 | 3-Way color wheels (Shadows, Midtones, Highlights) | 4 | Done |  |
| 61 | Custom `.cube` 3D LUT shader importer | 4 | Done | Tried with a real .cube file chosen on the phone |
| 62 | Sharpen, clarity & texture | 4 | Done |  |
| 63 | Vignette & organic film grain | 4 | Done |  |
| 64 | Adjustment layers | 4 | Done |  |
| 65 | Canvas aspect ratio switcher (`9:16`, `16:9`, `1:1`, `4:5`, `2.35:1`) | 4 | Done | Called Aspect ratio in the app |
| 66 | Custom canvas backgrounds (blurred video mirror, solid, gradient, image) | 4 | Done |  |
| 67 | Crop, rotate (`90°`), mirror & flip | 4 | Done |  |
| 68 | GPU Blend modes (Overlay, Screen, Multiply, Lighten, Darken, Soft Light) | 4 | Done |  |
| 69 | Geometric & split masks with feathering | 4 | Done | Linear, mirror, circle, rectangle, heart, star; dragged on the video; feather, invert |
| 70 | Custom Pen/Bezier keyframeable masking | 4 | Done | Pen outline; position, size and turn can be animated |
| 71 | Picture-in-Picture (PiP) presets with rounded borders & drop shadows | 4 | Done |  |
| 72 | Opacity & fade-in/out controls | 4 | Done |  |
| 73 | AI Auto-Captions with word-level karaoke highlighting | 5 | Done | On the phone, no server: 27 languages, corrections, 10 looks, 5 kinds of word highlight, position. Checked with English and Italian speech |
| 74 | Bilingual subtitle translator | 5 | Partly done | Built, on the phone; not checked yet |
| 75 | `.srt` / `.vtt` subtitle import & export | 3 | Done | Captions panel, File |
| 76 | Rich text renderer (Skia / Core Text / FreeType) & custom .ttf/.otf font importer | 3 | Partly done | 21 fonts, 14 of them packed inside the app; adding your own font is not tried on a phone |
| 77 | Dynamic text animations (In, Out, Loop) | 3 | Done |  |
| 78 | Text templates & social lower-thirds | 3 | Done | 10 text templates, and 20 whole-video templates with your own clips |
| 79 | Animated stickers & emojis | 3 | Done | About 120 emoji stickers |
| 80 | AI Custom sticker generator | 5 | Not done (waiting for you) | Works in tests with a stand-in service. Your server needs the free Cloudflare keys |
| 81 | Doodle & animated freehand brush | 3 | Done |  |
| 82 | Auto-tracking privacy mosaic & Gaussian face blur | 5 | Done | Mosaic and blur that follow every face; a face finder found no face any more. Look the export through: a face seen from the side or half hidden can be missed |
| 83 | Royalty-free music & SFX library | 3 | Done | 6 songs and 10 effects made for Cutvex |
| 84 | Demux & extract audio from video | 3 | Done |  |
| 85 | In-app low-latency voiceover recorder with live waveform | 3 | Partly done | Built, not checked with a real microphone |
| 86 | AI Vocal isolation (separate voice from music) | 5 | Partly done | Splits by stereo position: 92% of the voice before, 13% after in a test song. Mono songs cannot be split |
| 87 | AI Audio denoise & dialogue enhancer | 5 | Partly done | Noise filter, not an AI model. Measured on real speech: voice stands 24 dB above the noise before, 42 dB after |
| 88 | Auto beat-sync & timeline beat markers | 3 | Done |  |
| 89 | Volume keyframes & auto-ducking under speech | 3 | Partly done | Built, automatic lowering not checked by ear |
| 90 | Logarithmic audio fade-in / fade-out | 3 | Done |  |
| 91 | Real-time DSP voice changers & mic filters | 3 | Partly done | Eight effects built, not checked by ear |
| 92 | 5-Band parametric audio equalizer (EQ) | 3 | Partly done | Built, not checked by ear |
| 93 | 3-second brand splash & background C++/GPU warm-up | 1 | Done |  |
| 94 | Dual-entry front page (AI Agent Studio + Manual Gallery Edit + Saved Drafts) | 1 | Not done (waiting for you) | Whole flow works in tests with a stand-in service. Needs your server; moving pictures are free, real videos cost $0.04 a second |
| 95 | Real-time auto-save & crash recovery | 2 | Done | Saved after every edit, with a backup copy |
| 96 | Optional cloud draft backup & sync (Cloudflare R2 / AWS S3) | 6 | Not done (waiting for you) | Waiting for your yes: Cloudflare R2, free up to 10 GB |
| 97 | Custom video cover & thumbnail designer | 6 | Done |  |
| 98 | Hardware-accelerated export (720p/750p up to 1080p, 2K, 4K at 24/30/60fps) | 1 | Partly done | Sharper since cutvex-98: more data per second and High profile. 2K and 4K depend on the phone and are not tested; 1080p is |
| 99 | Bitrate, H.264/HEVC codec, MP3 audio-only & GIF export | 6 | Done | GIF up to 30 seconds |
| 100 | Glowing rounded-box perimeter progress display & direct gallery/social sharing | 6 | Done |  |
