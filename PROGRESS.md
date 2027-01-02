# Cutvex progress

To continue in a new session: read this file, PLAN.md and `engine/README.md`, then go on with "Next step".
After changing a status, edit `tools/status.txt` and run `python3 tools/progress.py`.

- **Branches:** one per phase, `phase-1` to `phase-6`; each contains the ones before it. Nothing is merged into `main`.
- **Next step:** the user tests cutvex-243-32bit on the ZTE A7040 and sends the Speed report, listens to the sound tools, and adds the free keys one at a time (`backend/README.md`: Cloudflare, Pixabay, Backblaze B2). Before publishing: `STORE.md`. Photos still needed: city skylines at dusk and portraits of people who agreed, then `python3 scripts/build_preview_thumbnails.py` (needs opencv, moderngl, ai-edge-litert). The reference videos for the captions never arrived

## MONEY AND AI, decided by Antonio on 1 January 2027

- **Ads and subscription later, after Partita IVA.** Until then the app is completely free: no ads, no subscription, no paid buttons, no ad code in the APK. All editing tools are free.
- **AI only for the owner** (hidden Owner setup). Signing in with Google stays off (`AppState.signIn`; a build with `CUTVEX_SIGN_IN=yes` opens it again). Phones without the setup show "Coming soon" and never ask the server.
- **Real AI video** stays "Coming soon"; every paid model is locked on the server.

## KNOWN ISSUES

0. **Test APKs up to 229 cannot be updated.** Each was signed with another key, because the build tools ignored the kept one; found on 30 December when 229 did not install over 209 on the ZTE. Those keys are lost. The test app since then (first called "Cutvex Test", since 30 December "Cutvex Editor") has its own app ID (`com.cutvex.editor.test`) and stands beside the old app, whose projects stay. Tried with the real 32-bit APKs on an emulated Android 11 phone: 232 installs over 231, 209 stays beside it, the files of both stay. The build now checks the signature inside every APK and stops if it is not the usual one. That key lies only in GitHub's build cache, which is emptied after a week without builds. The ZTE A7040 runs 32-bit Android and always needs the 32-bit APK

1. **Freezing on the ZTE A7040 is not proven fixed (parked by Antonio on 30 December; timeline and video engine stay as they are).** On an emulated phone with 3 GB, Android 11 and a video chip that serves one video at a time the cause was found and repaired: light copies were never made (0 of 3 after 151 s), now 3 of 3 in 17 to 34 s although a finger keeps moving. Playing with them: no stop over 0.2 s, 358 to 414 new pictures in 22 s. Right after opening, before the copies are ready, stops of 0.2 to 0.6 s are left. Only the real phone can confirm it.
2. **Caption times:** a word at the end of a sentence can light up up to 0.4 s late.
3. **2K and 4K export** is not tested: the emulated phones cannot write such files.
4. **The free server sleeps:** the first request after 15 minutes takes about a minute.
5. **The AI tools, B-roll, cloud backup and signing in** were tested with stand-ins, never with the real companies.
6. **"Polish the whole video" froze the timeline on the Redmi 14C** (Antonio, 2 January 2027). The button and its code are gone; why it froze was not looked into, and a project that was polished before keeps what was added.

- **Update of 26 December, section by section:**

   | Section | State |
   |---|---|
   | 1 Fix first | Built and tested on the emulated phone. After the user's recording of 26 December: the next clip is opened on another thread two seconds ahead, and the timeline has a clock of its own, so a slow picture no longer stops it. The user must confirm it on his phone |
   | 2 Bigger timeline | Built and tested: 40% of the height, grip to drag, remembered, clips 66 dp, rows 40 dp, handles 24 dp |
   | 3 Audio and delete | Built and tested: full length, Delete all for 11 kinds of clips with a question and Undo, extract audio from a clip or from any video or sound file, volume points on the clip |
   | 4 Effects | 263 in 18 groups, `tools/effects_check.py` finds no two alike, none black; all compile and draw on the emulated phone |
   | 5 Captions | 36 looks (22 one line, 14 that stack up), 38 packed fonts, 8 word animations, 7 text effects, 6 backgrounds. Built from the written description: the reference videos did not arrive |
   | 6 Transitions | 92 in 9 groups, `tools/transitions_check.py` |
   | 7 Filters | 91 in 12 groups, `tools/filters_check.py`, own looks can be saved, hold to compare |
   | 8 Templates | 45 in 6 groups (all free) |
   | 9 AI | Built and tested with a stand-in service; not yet tried with a real Google key |

- **How styles work:** `assets/shaders/effects.txt`, `transitions.txt` and `filters.txt` are data; `effect.glsl` and `transition.glsl` are the building blocks. After a change run the three checks and `python3 tools/make_styles.py`, which draws the previews and writes `styles.g.dart` and `styles.g.hpp`. The preview pictures come from `tools/make_scenes.py`
- **Speed, 3-minute project with 90 captions, music, voice and overlays (tools/speed_test.py), before and after, slowest tenth of the frames, computing time in the app:** scrolling 17.2 to 5.1 ms, trimming 21.3 to 7.4 ms, playing 33.0 to 18.8 ms, zooming 7.4 to 5.9 ms. The emulator has no graphics chip, so its drawing time says nothing about a phone
- **Tests:** `tools/styles_test.py` (every effect and transition once on the emulated phone, effect blocks, Delete all, volume points, timeline size), `tools/new_test.py` (templates, copy and paste, AI Agent, video from an idea; the AI companies are replaced by `tools/fake_ai.py`), `tools/tools_test.py` (recognition and sound tools measured on real footage), `tools/panels_test.py` (typing, captions from real speech, subtitle file, effects, filters, masks, keyframes, remove background, export); `tools/phone_test.py` (every tool once) and `tools/feature_test.py` (the user's list of 24 December, with four videos, preview against export); `tools/check_shaders.py` checks every shader strictly
- **Newest APK:** [cutvex-243](https://github.com/antoniojames7828-dev/Cutvex/actions/runs/53208580727/artifacts/18429169057) for 64-bit phones, [cutvex-243-32bit](https://github.com/antoniojames7828-dev/Cutvex/actions/runs/53208580727/artifacts/18429328404) for 32-bit ones like the ZTE A7040, for old ones. Order of 30 December (PLAN.md 10.17), all five stages. The stages before: stage 1 [cutvex-217](https://github.com/antoniojames7828-dev/Cutvex/actions/runs/52765705984/artifacts/18248155384), stage 2 [cutvex-222](https://github.com/antoniojames7828-dev/Cutvex/actions/runs/52771337474/artifacts/18250167049). The version for Google Play was built and tried on an emulated Android 16 phone with a key that was thrown away
- **Speed of 30 December, stage 1, an emulated phone with 3 GB, Android 11 and a video chip that serves one video, three videos of 720 by 1280:** light copies 0 of 3 after 151 s before, 3 of 3 after 17 to 34 s now; playing right after opening 36 new pictures and a stop of 14.3 s before, 130 to 232 pictures and at most 0.62 s now; playing with light copies 358 to 414 pictures, longest stop 0.19 s. Not confirmed on a real phone
- **Speed of 30 December, cutvex-200 and cutvex-206 on an emulated phone with 3 GB and Android 11, play pressed right after opening:** longest stop around a 2 s Mix 1.0 and 2.3 s in two runs before, 0.52 s now; at a plain cut 1.1 to 2.0 s before, 0.57 to 0.80 s now. With light copies about the same as before. Not confirmed on a real phone
- **Speed of 29 December, cutvex-190 and cutvex-200 on an emulated phone with 3 GB and Android 11, four projects:** new pictures in two plays of 16 s 52 to 65 before, 419 to 433 now; longest stop while playing 13.9 to 14.1 s with two of them and 6.7 s with a third before (the fourth stood too, but the old app does not note it), now 0.22 to 0.49 s; Transitions panel 0.95 to 1.94 s before, 0.46 to 0.49 s now. Play right after opening moved after 0.12 to 0.76 s, otherwise 0.02 to 0.06 s. Right after opening, before light copies exist, one stop of 1.5 to 2.9 s at the cut is left on the emulator (before 4.3 to 7.2 s). Memory of the app about the same, 108 to 116 and 107 to 119 MB; graphics memory cannot be measured there. Not confirmed on a real phone
- **Speed of 29 December, cutvex-179 and cutvex-190 on the same emulator:** picture moves after pressing play right after opening 931, 762, 927 to 592, 229, 284 ms, right after copying 369, 214 to 193, 25 ms, otherwise 36 to 127 to 16 to 54 ms; after choosing a transition 81 to 323 to 31 to 143 ms; the play button flickered 4 times in the panel, now never. Longest stop while playing is about the same (417 to 542 and 443 to 561 ms). A phone that can only open one video at a time (simulated) once needed 1.2 s right after opening. Not confirmed on a real phone
- **Speed of 28 December, cutvex-167 and cutvex-179 on the same emulator with the user's project (8 s clip copied once, 2 s Mix), longest time without a new picture:** playing 866 to 484 and 1004 to 494 ms; Transitions panel 3058 to 713 and 5702 to 388 ms; pressing play at once 1052 to 567 and 844 to 825 ms. New pictures shown: 86 to 226 while playing, 154 to 471 in the panel. Not confirmed on a real phone
- **Speed of 28 December, cutvex-157 and the new app on the same emulator, two runs, longest stop:** Transitions panel open 2225 to 1307 ms and 1509 to 1093 ms; playing a 3-minute project 1750 to 565 ms (the other run did not measure the old app; the new one had 976 ms); end of the video with longer music 2236 to 609 ms and 101 to 285 ms. Not confirmed on a real phone
- **Speed of 27 December, cutvex-142 and the new app on the same emulator, two runs:** pictures of the video a second with the Transitions panel open 1.5 to 13.2 and 1.9 to 11.4; playing a 3-minute project 0.7 to 2.2 and 0.8 to 1.1 (the emulator has no video or graphics chip). Not confirmed on a real phone
- **Older APKs** (need a GitHub sign-in, kept until March 2027): Phase 1 [cutvex-11](https://github.com/antoniojames7828-dev/Cutvex/actions/runs/51427840106/artifacts/17703705837), Phase 2 [cutvex-68](https://github.com/antoniojames7828-dev/Cutvex/actions/runs/51490484027/artifacts/17728353538), Phase 3 [cutvex-64](https://github.com/antoniojames7828-dev/Cutvex/actions/runs/51483420013/artifacts/17724899528), Phase 4 [cutvex-66](https://github.com/antoniojames7828-dev/Cutvex/actions/runs/51483421033/artifacts/17726940717), Phase 5 [cutvex-72](https://github.com/antoniojames7828-dev/Cutvex/actions/runs/51503705259/artifacts/17733879418), Phase 6 [cutvex-98](https://github.com/antoniojames7828-dev/Cutvex/actions/runs/51728711616/artifacts/17826632097) for nearly every phone, and [cutvex-98-32bit](https://github.com/antoniojames7828-dev/Cutvex/actions/runs/51728711616/artifacts/17826632103) for old ones that refuse the first. Phase 6 contains everything. The APKs of phases 1 to 5 can stay black on phones with a Mali graphics chip (blur.frag); only Phase 6 has the fix
- **Rules:** never merge into main, no placeholder shown as working, no invented API keys

**What the words mean.** *Done*: works in automated tests or on the emulated phone, or its picture was checked. *Partly done*:
something is missing, or it has not been checked with real footage. The preview was confirmed on the user's phone on 25 December.

## What you need to set up

1. **The screen design images** from PLAN.md section 7. They never arrived; the screens follow the written description.
2. **A server for the AI tools.** Steps for beginners: `backend/README.md`, and in the app on the hidden owner page (seven quick taps on the logo of the first screen). Everything there is free:

   | Setting on the server | What for | Free today (checked 26 December 2026) |
   |---|---|---|
   | `APP_TOKEN` | A password you make up, at least 10 letters and numbers | - |
   | `GEMINI_API_KEY` | AI Agent, scripts, scene lists (16, 20) | yes, daily limit set by Google; in Europe for own use only |
   | `GROQ_API_KEY`, `SAMBANOVA_API_KEY`, `OPENROUTER_API_KEY` | Stand in when Google's limit is used up | 100, 20 and 50 requests a day |
   | `CLOUDFLARE_ACCOUNT_ID`, `CLOUDFLARE_API_TOKEN` | AI pictures and stickers (15, 80), moving pictures (94) | about 170 pictures a day |
   | `PIXABAY_API_KEY` | B-roll (24) | 100 searches a minute |
   | `CLOUD_ENDPOINT`, `CLOUD_BUCKET`, `CLOUD_KEY_ID`, `CLOUD_KEY` | Cloud backup (96), Backblaze B2 | 10 GB |
   | `GOOGLE_CLIENT_ID`, `GOOGLE_CLIENT_SECRET`, `SESSION_SECRET`, `TESTERS` | Signing in, before other people use the app | yes |

3. **Paid models and services are locked** (13, 14, 22, 23, 25). The list is in `backend/models.json`.
4. **A permanent signing key** before the app goes into a shop: open `/signing-key` on your server. The rest is in `STORE.md`. The test APKs have a key of their own, see known issues.

**Totals:** Done: 78, Not done (waiting for you): 12, Not done: 1, Partly done: 9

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
| 11 | Duplicate/copy clip with effects & keyframes | 2 | Done | One Copy button: the copy goes right after the clip; also for several clips |
| 12 | Multi-step Undo/Redo command history stack | 2 | Done | 100 steps, until the project is closed |
| 13 | AI Text-to-Video generator (inserts directly to timeline) | 5 | Not done (waiting for you) | Paid models are locked for now (coming soon). Free instead: moving pictures |
| 14 | AI Image-to-Video animator | 5 | Not done (waiting for you) | Paid models are locked for now (coming soon) |
| 15 | AI Text-to-Image generator | 5 | Not done (waiting for you) | Built and tested with a stand-in service. Your server needs the two free Cloudflare keys, no bank card |
| 16 | AI Auto-Sequencer & story arranger | 5 | Not done (waiting for you) | Built and tested with a stand-in service. Your Google key is on the server; press Test connection in the app to confirm it. It cannot see what is in the pictures |
| 17 | AI Smart Rough-Cut (auto-silence & bad-take remover) | 5 | Done | Silence, repeated sentences and shaky or dark parts are found on the phone |
| 18 | AI Auto-Transition placer on `clip|clip` seams | 5 | Done | Works by rules, not an AI model: movement, light and colour on both sides of a cut. Tested with four different videos |
| 19 | AI Auto-Effect & color matcher | 5 | Done | Works by rules, not an AI model: light, warmth and colour are matched, a filter is picked. Measured: clips lie 10 instead of 25 steps from the first one |
| 20 | AI Scriptwriter | 5 | Not done (waiting for you) | Built and tested with a stand-in service. Your Google key is on the server; press Test connection in the app to confirm it |
| 21 | AI Voiceover & Text-to-Speech (TTS) inserter | 5 | Done | Uses the phone's own voices; quality depends on the phone |
| 22 | AI Voice cloning | 5 | Not done (waiting for you) | Locked for now: a paid service |
| 23 | AI Background music composer | 5 | Not done (waiting for you) | Locked for now: a paid service |
| 24 | AI Auto-B-Roll overlay inserter | 5 | Not done (waiting for you) | Built and tested with a stand-in service: reads the captions, you choose, clips lie silent under the captions. Your server needs a free Pixabay key, no bank card |
| 25 | AI Digital Avatar presenter | 5 | Not done (waiting for you) | Locked for now: a paid service |
| 26 | AI One-Click "Make It Viral" full-timeline polish | 5 | Not done | Taken out on 2 January 2027: on a Redmi 14C the timeline froze after it. Its single steps (cut silence, match colours, transitions, captions) are still there as tools |
| 27 | Tappable `clip|clip` seam trigger | 2 | Done |  |
| 28 | 2-second auto-loop GPU seam preview on tap | 2 | Done |  |
| 29 | Transition duration slider (`0.1s`–`3.0s`) | 2 | Done | 0.1 to 3 seconds, plus a strength slider |
| 30 | "Apply to All" seam sync | 2 | Done |  |
| 31 | Basic & dissolve transitions | 2 | Done | 92 styles in 9 groups, as data in transitions.txt, with search, Popular, New, Saved and moving previews. Each is checked against all others |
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
| 43 | Auto-Reframe (smart subject tracking across aspect ratios) | 5 | Done | Measured on a real face that wanders through the picture: seen in 27 of 27 moments, a fixed middle keeps it in 14. Follows faces only |
| 44 | Pitch-locked audio time-stretching (`libswresample` / SoundTouch) | 4 | Done |  |
| 45 | On-device AI Auto-background removal (`Core ML` / `TFLite` segmentation) | 5 | Done | Around people, in photos and videos. Checked on one photo and one video of a person. While playing, the cut can trail a fast movement by a moment; the export is exact |
| 46 | Custom brush & smart lasso cutout | 4 | Done | Brush, lasso, pen and eraser. The lasso can snap to edges |
| 47 | GPU Chroma key shader (green/blue screen with spill suppression) | 4 | Done |  |
| 48 | AI Video upscaler & detail enhancer | 5 | Partly done | Clearer edges, not an AI model. Measured on a photo made small: more detail, but not closer to the real large picture. An AI upscaler needs many seconds for each frame |
| 49 | AI Low-light & video denoiser | 5 | Partly done | Noise filter, not an AI model. Measured on a real video: 27.7 dB before, 29.9 after |
| 50 | On-device AI Face & skin retouching | 5 | Done | Measured on a real face; keeps eyes, brows and lips |
| 51 | AI Body & posture reshape | 5 | Done | Waist, shoulders, legs and height for one person whose shoulders and hips are in the picture. Lines right behind the person can bend a little |
| 52 | AI Relight studio (virtual 3D directional lighting) | 5 | Partly done | One virtual lamp that follows brightness, not true 3D. Measured; bright places no longer burn out to white |
| 53 | AI Motion blur generator | 5 | Done | Measured on real driving cars: softer where they drive, the same where nothing moves. Seen when paused and in the export |
| 54 | AI Flicker remover | 5 | Done | Measured on a real video: change of light 26.7 before, 0.25 after. Evens out the whole picture, not rolling bands |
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
| 73 | AI Auto-Captions with word-level karaoke highlighting | 5 | Done | On the phone, no server: finds the speech by itself in videos and added voices, 27 languages, corrections, 36 looks. Measured against speech with known word times: half of the words within 0.07 s, nine of ten within about 0.3 s |
| 74 | Bilingual subtitle translator | 5 | Done | On the phone; each language is downloaded once. Tried from English to Italian |
| 75 | `.srt` / `.vtt` subtitle import & export | 3 | Done | Captions panel, File |
| 76 | Rich text renderer (Skia / Core Text / FreeType) & custom .ttf/.otf font importer | 3 | Done | 45 fonts, 38 of them packed inside the app in four groups; your own .ttf file was added on the emulated phone |
| 77 | Dynamic text animations (In, Out, Loop) | 3 | Done |  |
| 78 | Text templates & social lower-thirds | 3 | Done | 10 text templates, and 45 whole-video templates in 6 groups with your own clips |
| 79 | Animated stickers & emojis | 3 | Done | About 120 emoji stickers |
| 80 | AI Custom sticker generator | 5 | Not done (waiting for you) | Built and tested with a stand-in service. Your server needs the two free Cloudflare keys, no bank card |
| 81 | Doodle & animated freehand brush | 3 | Done |  |
| 82 | Auto-tracking privacy mosaic & Gaussian face blur | 5 | Done | Mosaic and blur that follow every face; a face finder found no face any more. Look the export through: a face seen from the side or half hidden can be missed |
| 83 | Royalty-free music & SFX library | 3 | Done | 6 songs and 10 effects made for Cutvex |
| 84 | Demux & extract audio from video | 3 | Done |  |
| 85 | In-app low-latency voiceover recorder with live waveform | 3 | Partly done | Recording, stopping and adding work on the emulated phone. Its microphone is silent: please try it with your voice |
| 86 | AI Vocal isolation (separate voice from music) | 5 | Partly done | Splits by stereo position: 92% of the voice before, 13% after in a test song. Mono songs cannot be split |
| 87 | AI Audio denoise & dialogue enhancer | 5 | Partly done | Noise filter, not an AI model. Measured on real speech: voice stands 24 dB above the noise before, 42 dB after |
| 88 | Auto beat-sync & timeline beat markers | 3 | Done |  |
| 89 | Volume keyframes & auto-ducking under speech | 3 | Done | Measured: music is 11 dB quieter while somebody speaks. One volume for a clip |
| 90 | Logarithmic audio fade-in / fade-out | 3 | Done |  |
| 91 | Real-time DSP voice changers & mic filters | 3 | Partly done | Eight effects, each measured. Hall grew louder without end and Radio was too loud: repaired. Please listen to them once |
| 92 | 5-Band parametric audio equalizer (EQ) | 3 | Done | Measured at all five sliders: what is asked is reached within 2 dB |
| 93 | 3-second brand splash & background C++/GPU warm-up | 1 | Done |  |
| 94 | Dual-entry front page (AI Agent Studio + Manual Gallery Edit + Saved Drafts) | 1 | Not done (waiting for you) | Built and tested with a stand-in service. Your server needs the two free Cloudflare keys; makes moving pictures, not real video |
| 95 | Real-time auto-save & crash recovery | 2 | Done | Saved after every edit, with a backup copy |
| 96 | Optional cloud draft backup & sync (Cloudflare R2 / AWS S3) | 6 | Not done (waiting for you) | Built and tested with a stand-in storage: project and all its files go up, come back as a new project. Your server needs a free Backblaze B2 bucket (10 GB, no bank card) |
| 97 | Custom video cover & thumbnail designer | 6 | Done |  |
| 98 | Hardware-accelerated export (720p/750p up to 1080p, 2K, 4K at 24/30/60fps) | 1 | Partly done | 1080p from a 4K video tested on 3 GB of memory. 2K and 4K are offered only where the phone can do them; the test phone cannot, so they are not tested |
| 99 | Bitrate, H.264/HEVC codec, MP3 audio-only & GIF export | 6 | Done | GIF up to 30 seconds |
| 100 | Glowing rounded-box perimeter progress display & direct gallery/social sharing | 6 | Done |  |
