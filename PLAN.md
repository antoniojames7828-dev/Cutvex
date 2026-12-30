# MASTER NATIVE ARCHITECTURE & DEVELOPMENT PROMPT: CUTVEX EDITOR APP

## 1. PROJECT OVERVIEW & HIGH-PERFORMANCE TECH STACK
Build **Cutvex Ai Pro Editor**, a mobile video editor (iOS & Android) engineered with the exact low-level performance architecture used by CapCut so multi-track 4K timelines, shaders, and AI edits run smoothly at 60fps without lag.

- **Core Multimedia Engine (Shared Across Platforms):** **C++17/C++20** handling the timeline render graph, keyframe interpolation math, audio mixing, and JSON state mutations.
- **Media Decoding, Encoding & Muxing:** Native **FFmpeg (`libavcodec`, `libavformat`, `libavfilter`, `libswresample`)** compiled via **CMake & Ninja** into `.so` (Android) and `.xcframework` (iOS).
- **Zero-Copy Hardware Acceleration & GPU Shaders:**
  - **Android:** **Android NDK / JNI**, **OpenGL ES 3.0 / Vulkan** (custom GLSL shaders), **MediaCodec** (hardware encode/decode), and **AAudio**.
  - **iOS:** **Objective-C++ (`.mm`)**, **Metal & Core Image** (custom MSL shaders), **AVFoundation**, **VideoToolbox**, and **Core Audio**.
- **User Interface (UI):** Native **Kotlin** (Android) & **Swift** (iOS), or **Flutter (Dart)** bridged directly to the C++ engine via `dart:ffi` / MethodChannels for fast cross-platform UI rendering.
- **On-Device AI Inference:** **Core ML** (iOS) and **TensorFlow Lite / MNN** (Android) for low-latency segmentation, face tracking, and stabilization.
- **Cloud AI Agent & Generative Media:** LLM Function/Tool Calling (**OpenAI / Gemini / Claude**) + **Runway / Kling / Flux** (video/image generation) + **ElevenLabs** (voiceovers) + **Deepgram / Whisper** (word-level captions).
- **Local Persistence & Zero-Install Cloud CI/CD:** **SQLite / MMKV** for instant auto-save; **GitHub Codespaces + GitHub Actions** for cloud C++/NDK/Xcode compilation.

---

## 2. APP STARTUP & DUAL-ENTRY NAVIGATION FLOW
1. **3-Second Brand Splash & Engine Warm-Up (0s – 3s):** Display the **Cutvex** splash screen for 3 seconds while background threads initialize the SQLite/MMKV draft database, probe device GPU/MediaCodec/Metal capabilities, and pre-warm the C++ render engine so the UI never freezes.
2. **Front Page Display (Dual-Entry Hub):**
   - **Action Card 1 — AI Agent Studio:** Opens the editor timeline directly with an active **AI Agent Command Bar/Drawer** at the bottom. Users can generate AI videos/images from prompts OR import their own clips from the gallery for the AI Agent to edit automatically.
   - **Action Card 2 — Manual Editor (+ New Project):** Opens the native multi-select gallery picker (`PhotoKit` on iOS / `MediaStore` on Android) to batch-import videos and images directly onto the timeline.
   - **Saved Drafts Grid:** Loads saved projects from local storage (thumbnails, duration, last-edited timestamp) so users can tap any project to resume from the exact saved timestamp.
3. **Real-Time Auto-Save & Crash Recovery:** Every timeline mutation (manual or AI-driven) and OS background event (`onPause` / `applicationDidEnterBackground`) serializes the C++ timeline state to a local JSON file (`< 10ms`) so users never lose progress when leaving and returning to the app.

---

## 3. CUSTOM CUTVEX TIMELINE & INTERACTION RULES
1. **Seamless `clip|clip` Joins:** Render adjacent clips flush against each other separated by a crisp `2px` vertical divider line (`clip|clip`)—never use bulky `+` buttons between clips. Give each `|` seam an invisible `36px` touch target.
2. **Interactive Seam Transitions:** Tapping the `|` seam between two clips snaps the playhead 1 second before the cut, loops a live 2-second GPU-shader preview across the transition, and slides up a Transition Picker drawer (with category tabs, duration slider `0.1s–3.0s`, and "Apply to All"). Once applied, the `|` line displays a sleek active transition badge.
3. **Auto-Tail Append & Scroll:** Whenever a new clip is added (from gallery or AI generation), automatically insert it at the back of the last clip (`lastClip.endTime`) and smoothly animate the timeline scroll and playhead to the end of the newly added clip.
4. **Native-Ratio Overlay Track:** When adding clips/images to any overlay track (`trackIndex > 0`), read intrinsic `width` and `height` metadata and lock the original aspect ratio (`width / height`) so overlays never stretch or crop to the main canvas.
5. **Canvas Aspect Ratio Control:** Support instant project canvas switching (`9:16`, `16:9`, `1:1`, `4:5`, `2.35:1`) with custom blurred, solid, gradient, or image backgrounds.

---

## 4. HARDWARE EXPORT ENGINE & GLOWING PERIMETER PROGRESS UI
1. **Export Settings:** Support resolution scaling from **720p / 750p up to 1080p, 2K, and 4K**, selectable frame rates (`24fps`, `30fps`, `60fps`), H.264/HEVC codecs, and custom bitrates with live file size estimation.
2. **Zero-Copy Hardware Pipeline:** During export, decode frames via hardware, composite layers/shaders on the GPU (`Metal` / `OpenGL ES`), and pass textures directly into `VideoToolbox` / `MediaCodec` without copying raw frames back to the CPU. Write to a temp file first, mux audio (`AAC`) and video with `movflags +faststart`, and commit to the public gallery upon completion.
3. **Glowing Rounded-Box Progress Display:** Display a rounded-rectangle preview card (`border-radius: 24px`) showing the video cover thumbnail inside. A glowing, multi-color gradient progress stroke traces clockwise around the rounded perimeter of the box from `0%` to `100%` driven by `currentEncodedTimeMs / totalDurationMs`, showing live percentage and status labels.

---

## 5. ARCHITECTURE RULE: UNIFIED C++/JSON COMMAND INTERFACE
- **Single Source of Truth:** Maintain the entire project state in a unified C++ Timeline Graph serialized as JSON.
- **Dual Controllers:** Both the mobile UI gestures and the **AI Agent (via LLM Tool Calling)** dispatch structured commands to `CutvexEngine::executeCommand(json)`. Anything a user can edit manually, the AI Agent can execute autonomously (generating clips, reordering clips, cutting silences, adding `clip|clip` transitions, inserting voiceovers, applying color/effects, and running a one-click full polish).

---

## 6. COMPLETE 100-TOOL FEATURE MATRIX

### Category 1: Core Timeline & Clip Management (12)
1. Seamless `clip|clip` timeline
2. Auto-tail append & playhead scroll to back
3. Multi-select native gallery importer (video & image)
4. Native-ratio overlay track
5. Frame-accurate trim & split
6. Drag-and-drop clip reordering
7. Unlimited multi-track layering (video, overlay, text, sticker, audio)
8. Ripple delete & gap closer
9. Freeze frame generator
10. Reverse playback
11. Duplicate/copy clip with effects & keyframes
12. Multi-step Undo/Redo command history stack

### Category 2: Autonomous AI Agent Studio (14)

13. AI Text-to-Video generator (inserts directly to timeline)
14. AI Image-to-Video animator
15. AI Text-to-Image generator
16. AI Auto-Sequencer & story arranger
17. AI Smart Rough-Cut (auto-silence & bad-take remover)
18. AI Auto-Transition placer on `clip|clip` seams
19. AI Auto-Effect & color matcher
20. AI Scriptwriter
21. AI Voiceover & Text-to-Speech (TTS) inserter
22. AI Voice cloning
23. AI Background music composer
24. AI Auto-B-Roll overlay inserter
25. AI Digital Avatar presenter
26. AI One-Click "Make It Viral" full-timeline polish

### Category 3: Transitions & `clip|clip` Seam Controls (8)

27. Tappable `clip|clip` seam trigger
28. 2-second auto-loop GPU seam preview on tap
29. Transition duration slider (`0.1s`–`3.0s`)
30. "Apply to All" seam sync
31. Basic & dissolve transitions
32. Camera & movement transitions (whip pan, zoom, spin, shake)
33. Glitch & RGB distortion transitions
34. Light leak & blur transitions

### Category 4: Speed, Motion & Keyframe Animation (10)

35. Uniform speed controller (`0.1x`–`100x`)
36. Custom Bezier speed curves / velocity presets
37. Optical flow AI slow-motion frame interpolation
38. Keyframe transform engine (`X/Y` position, scale, rotation, opacity)
39. Keyframe easing curves (ease-in, ease-out, bounce)
40. Auto-Zoom / Ken Burns motion for images
41. On-device AI Motion tracking (pin text/stickers to moving objects)
42. AI Camera stabilization
43. Auto-Reframe (smart subject tracking across aspect ratios)
44. Pitch-locked audio time-stretching (`libswresample` / SoundTouch)

### Category 5: AI Smart Visual & Cutout Tools (10)

45. On-device AI Auto-background removal (`Core ML` / `TFLite` segmentation)
46. Custom brush & smart lasso cutout
47. GPU Chroma key shader (green/blue screen with spill suppression)
48. AI Video upscaler & detail enhancer
49. AI Low-light & video denoiser
50. On-device AI Face & skin retouching
51. AI Body & posture reshape
52. AI Relight studio (virtual 3D directional lighting)
53. AI Motion blur generator
54. AI Flicker remover

### Category 6: GPU Color Grading, Filters & Adjustments (10)

55. Curated GPU shader filter library
56. Basic exposure suite (brightness, contrast, saturation, vibrance, highlights, shadows)
57. Temperature & tint white balance
58. 8-channel HSL color mixer
59. RGB & Luma tone curves
60. 3-Way color wheels (Shadows, Midtones, Highlights)
61. Custom `.cube` 3D LUT shader importer
62. Sharpen, clarity & texture
63. Vignette & organic film grain
64. Adjustment layers

### Category 7: Compositing, Masks & Canvas Framing (8)

65. Canvas aspect ratio switcher (`9:16`, `16:9`, `1:1`, `4:5`, `2.35:1`)
66. Custom canvas backgrounds (blurred video mirror, solid, gradient, image)
67. Crop, rotate (`90°`), mirror & flip
68. GPU Blend modes (Overlay, Screen, Multiply, Lighten, Darken, Soft Light)
69. Geometric & split masks with feathering
70. Custom Pen/Bezier keyframeable masking
71. Picture-in-Picture (PiP) presets with rounded borders & drop shadows
72. Opacity & fade-in/out controls

### Category 8: Captions, Text & Graphics (10)

73. AI Auto-Captions with word-level karaoke highlighting
74. Bilingual subtitle translator
75. `.srt` / `.vtt` subtitle import & export
76. Rich text renderer (Skia / Core Text / FreeType) & custom .ttf/.otf font importer
77. Dynamic text animations (In, Out, Loop)
78. Text templates & social lower-thirds
79. Animated stickers & emojis
80. AI Custom sticker generator
81. Doodle & animated freehand brush
82. Auto-tracking privacy mosaic & Gaussian face blur

Category 9: Audio & Sound Engineering (10)

83. Royalty-free music & SFX library
84. Demux & extract audio from video
85. In-app low-latency voiceover recorder with live waveform
86. AI Vocal isolation (separate voice from music)
87. AI Audio denoise & dialogue enhancer
88. Auto beat-sync & timeline beat markers
89. Volume keyframes & auto-ducking under speech
90. Logarithmic audio fade-in / fade-out
91. Real-time DSP voice changers & mic filters
92. 5-Band parametric audio equalizer (EQ)

Category 10: App Shell, Cloud & Export (8)

93. 3-second brand splash & background C++/GPU warm-up
94. Dual-entry front page (AI Agent Studio + Manual Gallery Edit + Saved Drafts)
95. Real-time auto-save & crash recovery
96. Optional cloud draft backup & sync (Cloudflare R2 / AWS S3)
97. Custom video cover & thumbnail designer
98. Hardware-accelerated export (720p/750p up to 1080p, 2K, 4K at 24/30/60fps)
99. Bitrate, H.264/HEVC codec, MP3 audio-only & GIF export
100. Glowing rounded-box perimeter progress display & direct gallery/social sharing

---

## 7. SCREEN DESIGN
Match the attached design images. Where they differ from the text above, follow the images.
- Splash: dark background, Cutvex scissors logo and loading bar.
- Home: black background, Black/White theme switch, New Video and AI Agent cards, six quick tools, recent projects, bottom menu (Studio, Assets, Projects).
- Editor: opens after picking a photo or video. Empty black preview until media loads, playback and undo/redo controls, timeline with Add audio and Add text rows, bottom toolbar.
- Export: resolution and frame rate choices, glowing rounded progress box.

## 8. BUILD PLAN (all 100 features)
Build all 100 features in section 6, one phase at a time. Android first, using Flutter for the screens with the native engine from section 1; iOS comes after phase 6. Set up GitHub Actions to build a test APK. After each phase, stop, list each feature number as done, partly done or not done, and wait for my test. Never show a feature as working if it is only a placeholder. Keep API keys on a secure server, never in the app or the repository.

- **Phase 1: basic editor:** features 1-3, 5, 93, 94, 98 (1080p first; 2K and 4K in phase 6)
- **Phase 2: timeline and transitions:** features 4, 6-12, 27-34, 95
- **Phase 3: text, stickers and audio:** features 75-79, 81, 83-85, 88-92
- **Phase 4: speed, color and compositing:** features 35, 36, 38-40, 44, 46, 47, 55-72
- **Phase 5: AI tools:** features 13-26, 37, 41-43, 45, 48-54, 73, 74, 80, 82, 86, 87
- **Phase 6: cloud, export and finish:** features 96, 97, 99, 100


## 9. Update of 25 December 2026

Built on the phase-6 branch in this order. Everything that already works stays, especially captions and export. Not merged into main.

### 1. Logo
- Use the attached "Cutvex app icon.png" (scissors on a blue, purple and pink gradient) as the ONLY logo: app icon, splash screen and home header. Replace the old C play logo everywhere. Run tools/make_icon.py with it.
- If the image is not attached, tell me before doing anything with the logo.

### 2. Fixes
- Show the first frame or a thumbnail immediately when a project opens and on the export screen, with no black or blank box.
- The AI and Unmute all buttons must never cover clips, captions or audio. Put them in their own space on the left.
- All timeline rows must be fully visible above the toolbar, or scrollable.

### 3. Keyframe button (second attached screenshot)
- Draw it in Cutvex's own style: a white outline diamond with a second faded edge behind it on the right.
- "+" at the top-left when there is no keyframe at the playhead; tapping adds one.
- "-" when the playhead is on a keyframe; tapping removes it.
- Grey when no clip is selected. Large tap area, in the row with play and undo/redo.
- Show small diamonds on the clip and highlight the current one.

### 4. Copy and paste on the timeline
- Tap or long-press a clip to show Copy, Paste and Duplicate.
- Paste places the clip at the playhead on a suitable track, without overwriting other clips.
- Copies keep trim, speed, effects, filters, transforms, keyframes and volume.
- Works for video, photo, overlay, text, caption, sticker and audio clips.
- Select several clips and copy them together, keeping their spacing.
- One Undo reverses a paste.

### 5. Finish the 100 tools
- Finish the Partly done tools that need no server, and test them with real footage.
- Build 48 (upscaler) and 51 (body reshape) if they can run well on the phone. If not, tell me why.
- For 23, 24, 25 and 96, tell me what service or account each needs and the cost before building.
- Add a modular feature registry for all 100 tools with isLocked: false.

### 6. AI Agent
- A chat panel in the editor that works with or without a template.
- It controls the real timeline: import order, trim, split, delete, copy, paste, speed, text, captions, music, voice over, transitions, effects, filters, overlay, keyframes, aspect ratio and export settings.
- It works through CutvexEngine::executeCommand(json), using only supported commands.
- Before applying, it shows a short plan with Apply and Cancel. One Undo reverses the whole AI change.
- I can keep chatting to change the result.
- If it can't do something, it says so and never pretends it worked.

### 7. AI video creation
- Example: "Make a 1 minute video of a boy who loves to dance."
- It writes a scene list, generates 5-10 second clips, keeps the character consistent where the model allows, adds sound, voice over, captions and transitions, and places everything on the timeline as editable items.
- Before generating, show the model, number of clips and estimated cost, and wait for my approval.
- Show progress. Retry a failed clip without redoing the others.

### 8. Free and paid models
- A model switch with Free and Paid clearly labelled.
- Only mark a model Free if its provider currently offers a free tier. Check this.
- API keys stay on my server, never in the app, repo or logs.
- Without a server, show "Connect your server first" and keep manual editing fully working.
- Give me beginner steps to set up the server.

### 9. Templates
- 20 original templates, each with its own layout, animation, fonts, colors, transitions and animated preview: Birthday, Wedding, Travel, Dance, Gym, Food, Fashion, Business Promo, Product Showcase, Quote, Motivation, Gospel, News Style, Vlog Intro, Music Lyrics, Before and After, Photo Slideshow, Gaming, Real Estate, Holiday.
- Flow: pick a template, add my videos or photos, preview, edit anything, export.
- The AI can suggest, fill and change a template, but templates are always optional.
- Mark some as Premium. Don't add real payments yet.
- Use only music, fonts and graphics licensed for commercial use.

### Testing and report
- No lag or black preview. Load templates only when needed.
- Run the automated tests and the emulator phone test in GitHub Actions.
- After each section, update PROGRESS.md.
- At the end, give me the APK name and list what works, what doesn't and what needs my server.


## 10. Update of 26 December 2026

Order asked for: 10.1 first, then 10.9 (AI, guided one step at a time), then the rest in order. Keep everything that works, no merge into main. Cutvex's own design, names and artwork; music, fonts and graphics original or licensed for commercial use.

### 10.1. Fix first
- The timeline freezes on my phone. Measure frame times, find the cause, fix it and report before and after. Test a 3-minute project: play, scroll, zoom, trim, split, copy, paste.
- Copy then Paste must show the new clip, scroll to it, highlight it and say "Pasted".
- Show the first frame and thumbnails immediately: no black or blank boxes.
- The + button must not cover clips or transition icons. The Copy/Paste bar must not hide the ruler. The bottom toolbar shows whole icons and words.
- Only logo: the scissors icon "Cutvex app icon.png". If you don't have it, ask me.

### 10.2. Bigger timeline
- Make the timeline much taller: about 40% of the screen, preview about 45%, the rest for bars and toolbar. Adjust for small and large phones.
- Taller clip thumbnails (at least 64 dp) and rows for audio, text, captions, overlay and effects (at least 40 dp), with large trim handles.
- A drag handle between preview and timeline so I can resize them; remember my choice.
- Pinch to zoom the timeline. All tracks scroll up and down. Nothing overlaps.

### 10.3. Audio, delete
- Added or recorded voice over, music and audio keep their FULL length, even if the video is 10 seconds. The timeline grows. Black picture where there is no video. Trim only when I do it.
- Every item has Delete and Delete all (all of the same type, ask me to confirm). Undo restores.
- Every video has Extract audio: same position and length, video muted so it doesn't play twice.

### 10.4. EFFECTS (most important)
Build as many high-quality effects as possible: target 250 or more. EVERY effect must look clearly different and have its own animated preview showing its real look, colors and background style. No recolored copies counted as new effects, no placeholder icons.

Panel: video stays visible; search; tabs for Saved, Popular, New and each category; 3-column grid with None first; name under each; apply to one or all; sliders for strength, speed, size and color; its own block on the timeline that I can move and trim; several effects can be stacked.

Categories (add more variations where they are truly different):
- Zoom: slow cinema, pulse, punch, bounce, push in, pull out, snap, double, heartbeat, spiral.
- Camera: handheld, small shake, hard shake, earthquake, sway, pan, tilt, swerve, wobble, orbit, roll, drift up, drift down.
- Blur: blur in, blur out, pulse, focus switch, slow shutter, tunnel, radial, motion, tilt-shift, frosted glass, smudge.
- Light: flash, double flash, flare, anamorphic streak, light leak (warm, cool, pink), sun rays, light beam, spotlight, flicker, exposure pulse, halo, bloom, laser.
- Color: black and white fade, hue shift, rainbow, color wipe, duotone, neon tint, thermal, negative, color splash, sunset wash.
- Retro: film grain, dust and scratches, washed out, VHS, old TV, 8mm, sepia projector, film burn, date stamp, halftone, comic.
- Glitch: digital glitch, scanlines, RGB split, pixel, low resolution, chroma blur, echo, static, datamosh look, hologram.
- Distort: fisheye, bulge, pinch, ripple, water, heat wave, swirl, kaleidoscope, mirror left, mirror top, prism, lens drop.
- Split screen: 2, 3, 4 and 9 grid, stack, stack collapse, film strip, collage, clones, popups, mirror frames.
- Frames: white, black, gold, neon, polaroid, film, cinema bars, tilted card, torn paper, rounded, floral, phone screen.
- Motion: spin, spin in, flip, roll, swipe, bounce in, stretch, infinite zoom, infinite grid, cube, page curl.
- Sky: moving clouds, stars, starry night, galaxy, milky way, moon glow, aurora, lightning, comet, meteor shower.
- Weather: snow, heavy snow, rain, rain on glass, frost, fog, smoke, wind leaves, falling petals, sand.
- Particles: hearts, bubbles, sparkles, glitter, confetti, fireworks, gold dust, fireflies, feathers, butterflies, doves, balloons.
- Holiday: Christmas lights, snow globe, ornaments, New Year countdown, fireworks text, birthday confetti.
- Faith and inspiration: heavenly light, golden rays, soft glory glow, doves of peace, rising particles, gentle cross light.
- Openings and endings: curtain, gold doors, sliding doors, circle open and close, split, film countdown, fade, smoke clear, burn away, "The End".
- Body effects (using on-device person detection): outline glow, neon outline, aura, wings, sparkle trail, light trail, shadow clones, lightning outline, hearts around, speed lines.

How to build without mistakes:
- Make reusable shader and particle building blocks, with each effect defined as data, so the app stays small and fast.
- Add them in batches of 25. For each batch: check every shader strictly, render every effect on a test video, compare the pictures automatically so none are identical or black, check preview matches export, and measure frame rate.
- Test batch 1 and give me an APK before building the rest.
- An effect that is slow, black or broken is not shipped. List it instead.
- Previews load only when visible, so scrolling stays smooth.

### 10.5. Captions
- "Generating captions" with progress ring and Cancel.
- Default: bold white text, thick black outline, spoken word red, centered. Option where words appear one at a time and stack up to 4 lines.
- Drag and pinch on the video. Caption blocks on the timeline with trim handles; Style, Edit, Move, Delete, Delete all.
- Style tabs: Presets (All, One line, Multi-line), at least 30 licensed fonts (Simple, Bold, Retro, Playful), Colors, Animation (typewriter, pop, fade, slide, bounce), Text effects (neon, glow, halo, shimmer, glitch, rainbow, retro), Background (none, outline, box, reverse). Apply to all, Save my style.

### 10.6. Transitions
- 4-column moving previews, None first, Apply to all, length and strength, search, Saved, Popular, New, categories.
- At least 80 distinct: mix and fades; ripple, wave, splash, liquid; zooms; push, wipes, doors, split; page fold, card turn, cube, tile flip; snow, confetti, bokeh, glow; glitch; blur and whip pan; photo card, brush, ink, finger swipe.

### 10.7. Filters
- Tabs: Presets, Filters, Adjust, Video quality. Categories: Featured, Sunset, Sea and Sky, Nature, Portrait, Night, Winter, Christmas, New Year, Vintage, Black and White, Cinema.
- At least 80 distinct original filters, 4-column grid with sample photo and colored name label. Strength, hold to compare, Apply to all, save my presets.

### 10.8. Templates
- Templates tab: search, categories, 2-column staggered moving previews, Free or Premium badge. No fake usage numbers or creators.
- At least 40 original templates with their own layout: Bible verse, morning prayer, thank you God, gospel, motivation, New Year countdown, memories collage, photo calendar, Christmas, birthday, wedding, travel, vlog, film strip, giant word cut-out, logo intro, business, food, fashion, gym.
- Tap for full preview, Use template, add media, edit all text including the year, export.

### 10.9. AI: make it really work

Start here: Google AI Studio
- I already have a Google AI Studio API key. Don't ask me to send it to you.
- Make the agent and scripts work with Google Gemini's free tier first, using the server setting GEMINI_API_KEY. The other free providers come later as fallbacks.
- Guide me one step at a time to put the server online for free, if a suitable free host exists (for example Render). Wait for me after each step.
- Tell me exactly where to paste the key and my APP_TOKEN password, then help me press Test connection and try the agent on my phone.

Keys
- API keys go ONLY in my server's settings, never in the app, repo, chat or logs. Give me click-by-click beginner steps to deploy the server and add each key, then a "Test connection" button that shows which models work.

Free models (open)
- Text to text and the agent: Google Gemini free tier, then Groq, then SambaNova, then OpenRouter ":free" models.
- Text to image: Cloudflare Workers AI (FLUX or similar). Image to image: only if a model that really works on a free tier exists; otherwise show it as locked.
- When one provider's free limit is used up or it fails, switch automatically to the next, tell me which model is in use, and try the first again after its reset. One account per provider; never make extra accounts to get around limits.
- Check each provider's current free limits and terms before connecting it, including whether it allows use inside a public app.
- Limit requests per user so one person can't use up everything.
- Tell users before their photos or text are sent to a provider.
- If all free limits are used, say so and keep manual editing working.

Video without paying
- Text to video and image to video have no dependable free API. For Free users, make a video from generated or own images with motion, transitions, the phone's voice and captions, and label it honestly.

Paid models (LOCKED for now)
- Show them with a lock and "Coming soon". The server must refuse them even if the app is changed. No payments yet. I will decide later.
- Keep the model list in a server file so it can be changed without a new APK. Check current names, prices and availability before adding:
  - Image and image-to-image: Nano Banana 3, GPT Image 2.6, MAI-Image 2.6.
  - Text to video and image to video: Muse Video 2, PixVerse V7, HappyWan, Seedance 2.5, Gemini Omni 1.2 Flash, MAGI-2.

Agent
- Controls the real timeline, shows a plan with Apply and Cancel, one Undo, works with or without templates, shows cost before anything paid.

### 10.Report
After each section update PROGRESS.md, run the GitHub Actions tests including the emulator phone test, and give me the APK name. Say exactly what works, what doesn't, how many effects, transitions, filters and templates really work, and what needs my server. Never call something done if it isn't tested.

### 10.10. Order of 26 December, 22:15 (after a screen recording)
All in one run, without waiting: 1 timeline freezing first; 2 bigger timeline with a divider to drag; 3 voice and music keep their full length; 4 Delete and Delete all everywhere; 5 extract audio from a clip and from any video or sound file in the gallery; 6 volume keys (diamond) on voice, music and video sound, shown on the clip and draggable; 7 effects 250 or more; 8 caption styles and animations; 9 transitions 80 or more; 10 filters 80 or more; 11 templates 40 or more. Every one really different, with its own preview. No copies with a new name and no placeholders. Test each part and save it to GitHub.

### 10.11. Order of 27 December: smooth timeline, new editor screen, cards for looks, real photos
- **First:** nothing may stop the timeline, also with the Transitions panel open; `tools/speed_test.py` runs the version before and the new one on the same machine.
- **Second:** video about 49% of the height, timeline 25% (the bar still makes it bigger), thin control row, Copy, Paste and Select clips only for a tapped or held clip, toolbar Edit, Split, Audio, Text, Effects, Overlay; for a clip Split, Volume, Animations, Effects, Delete; small messages that never cover the video; volume to 1000% with a limiter, same loudness for all clips; transitions to 4 seconds.
- **Part A:** every choice of a look is a card with a photo and its name, moving where it moves in the video (`screens/cards.dart`; letters are drawn by the phone with the code of the video, once, when the card is seen first).
- **Part B:** `python3 scripts/build_preview_thumbnails.py` makes all previews from `assets/raw_preview_photos/` (4 folders, licences in `LICENSES.txt`). `tools/preview_photos.py` says which photo lies under which preview. Only photos of the user or with a licence for an app that may be sold; no recognisable people without clear consent.

**What there was before (audit, commit a884c5c):** 263 effects (15 of them need a person), 92 transitions, 91 filters, 45 templates. Effects and transitions: moving WebP strips of 12 pictures, 136 px; filters: still WebP, 200 px; templates: drawn by the phone when first seen. Drawn sources: `tools/scenes/*.jpg`, 20 pictures of 480x480 (1:1) with 6 masks `.who.png`, used by the previews and by the checks of effects, transitions and filters; `mobile/assets/samples/`, 19 of 480x480 (1:1) and 9 of 600x800 (3:4), used by the templates only.

**Now:** 248 effects, 92 transitions, 91 filters and 45 templates have photos. The 15 effects for a person keep their drawing until portraits arrive; `tools/scenes` stays for them and for the checks. The 28 drawn samples of the templates are gone.

**Photos still needed from the user:** city skylines at dusk (now one evening lake stands in), portraits of people who agreed.

### 10.12. Order of 28 December, 00:20 (after a 9-minute recording; the recording itself did not arrive, only its times)
Where this order differs from an earlier one, this one counts.
1. **Playback first.** While playing, the drawing thread never waits: a clip, a style or a sound that is not ready is prepared on another thread and the picture from before stays. Weak phones (`Phone.weak` in `Gl.kt`) start with a 540p preview, fewer open files and slower cards; exports stay the same. `Speed.stall` notes every stop over 0.2 s with its cause; All 100 tools, Speed report shows the list.
2. **Any touch on the timeline pauses** the video at once.
3. **One Copy button** (the former Duplicate): the copy goes right after the clip, on another row when there is no room. No Copy with Paste any more.
4. **One volume for a clip.** No volume keys, line or points; the diamond is grey for sounds. Old projects get the average of their points when they are opened (`clipFromJson`).
5. **Captions** find the speech by themselves: a voice detector (Silero, MIT, `speech/vad.bin`) looks at the videos and at added voices first; only parts with speech are written down, progress goes by the steps of the model, Cancel works at once.
6. **AI:** one chat with a text box and large examples. Server, password and models are behind the settings icon. Changes are made at once, told in plain words, with Undo. Code in an answer is carried out or left out, never shown (`plainly` in `agent.dart`). A busy model (503) is passed over without a word.
7. **Effects, Filters, Transitions:** four in a row, about three rows, the panel can be pulled up. Only cards on the screen move.

### 10.13. Order of 28 December, 14:07 (still freezes at 0:04 to 0:08 and in Transitions; the text of his speed report did not arrive)
1. **Cause.** All videos were decoded on the drawing thread. The second decoder opened about two seconds before the seam and two ran during it; whenever one waited, the picture stood still. Now every preview video has a thread of its own that works ahead (`Reel.kt`); while playing, the drawing thread only takes frames that are ready.
2. **Light copies** (`LightCopies.kt`): 540p on weak phones, 720p on others, a key frame every half second, made in the background in pieces, never while playing, at most 700 MB in the cache, not for videos over 20 minutes. Exports read the original.
3. **Seams.** The next clip is opened and its first frames are laid ready before play gets there. When one of two clips is late the other is shown alone; the preview never waits for it.
4. **Transitions panel.** Frames of the first round are kept and used for the next ones.
5. **Smooth slow motion** built one very large graphics program that kept everything else from drawing; now several small ones, same pictures.
6. **Test:** `tools/seam_test.py` rebuilds his project and compares with cutvex-167, also with a simulated phone whose video chip stops while another video opens.

### 10.14. Order of 28 December, 21:55 (his recording of cutvex-179 was measured frame by frame)
1. **Play** moves at once: the picture no longer waits for the sound card; the sound joins at the place the picture has reached. The button changes when it is touched. The exact picture of a paused video is found without holding up the drawing thread.
2. **Transitions panel:** a loop from 0.5 s before to 0.5 s after the middle of the cut; a transition longer than 0.5 s gets 0.25 s before and after it. A choice is one step for the player (`setProject` with a range), so nothing stops in between. Late frames were kept under the wrong time and played back wrong: fixed. From the second round on the decoders fill the gaps.
3. **News from the player carries a number** (`turn`): older news never changes the play button.
4. **A video that gives no picture once** is asked again and not read in the slow way for good.
5. **Test:** `tools/seam_test.py` with the same video twice and with two different videos, against cutvex-179.

### 10.15. Order of 29 December, 17:32 (freezing on a ZTE A7040 with Android 11 and 3 GB; new captions)
1. **Cause found on an emulated Android 11 phone with 3 GB:** some video decoders need all their picture places back. The app held one of them while it waited for the next picture, so both waited for ever: the video stood for good, and videos with few key frames never got a light copy. Now the held picture is painted aside and its place given back (`VideoPicture.layAside`).
2. **Light mode** (`Phone.lean`: less than 3.3 GB, or a processor under 1.7 GHz): 360p preview and light copies, light copies read and written by the processor instead of the video chip, one full video open at a time (two for half a second when the first is behind at a cut), the last picture of a clip stands during a transition until there are light copies, smaller rows of pictures, fewer thumbnails and kept pictures, memory given back when Android asks. Exports and stronger phones keep their settings.
3. **Captions:** look "Story" (Nunito Black, OFL) is first and the default; whole sentences in up to 4 lines; line breaks are fixed so preview and export agree. Dragging, pinching or turning one on the video changes all while Apply to all is on: they all take its place, size and angle. A caption is always seen while the panel is open. Style, Position, Edit words first, the rest under More.
4. **Letters** are drawn beside the video; the word before stays until the next is ready.
5. **Tests:** `tools/caption_test.py` (new) and `tools/seam_test.py`, both also with 3 GB and Android 11.

### 10.16. Order of 29 December, 23:31 (after cutvex-200 on the ZTE; screenshot and Speed report did not arrive)
1. **Frame:** measured by the code that draws the letters (`Drawn.box`, method `textBox`), for every style, size and angle, and for each group of lines.
2. **At most four lines:** longer captions are shown in groups (`Lettering.pages`), also in old projects. The caption stays one block on the timeline.
3. **Cards:** all steps of a moving card are drawn first and scaled together, so that every word stays inside. The cut came from the painter of the cards (`_Strip`), which took every picture for a square and left out the top and bottom.
4. **No blinking:** the engine closes holes of up to 0.3 s between two captions, new captions stay until the next one, and while letters are being drawn the caption before stays.
5. **Stop before a transition:** seen again on the emulated Android 11 phone. When play was pressed at once, the next clip was opened only half a second before its transition and the clip that ended stood still meanwhile. Now it is opened up to six seconds before, on its own thread, and both clips move. One full video at a time only remains for phones that failed to open a second one. Transitions are drawn once while the video stands still.
6. **Test:** `tools/frame_test.py` (new, 720 by 1600), a 6 + 6 second project with 2 seconds of Mix in `tools/seam_test.py`.

### 10.17. Order of 30 December, 13:53: finish everything that is left, in five stages
1. **Freezing (Speed report of cutvex-209: 1545 ms at 0:16, 1555 ms at 0:21, 216 ms while scrolling, always the original 720 by 1280 video and 0 frames ready).** Cause found on an emulated Android 11 phone whose video chip serves one full video at a time: the paused preview held the chip, so the maker of the light copies waited for a decoder for ever, without a word. Any touch also threw away what was done. Now light copies are made with the processor on small phones, start as soon as a video is added, are kept up to the last key frame when a finger interrupts, give up and try another decoder after 5 s without a picture, and report percent ("Preparing video 33%") and reasons to the Speed report. Preview, transitions and the pictures of the timeline use them; exports read the originals. Until a copy is ready a second full video is read by the processor. Test: `tools/copy_test.py`.
2. **Captions:** `tools/known_speech.py` makes speech whose word times are known; `tools/words_test.py` compares the captions with it and the playback with and without captions. The model reported most English words a little late; 0.04 s is taken off (0.08 s made Italian words early).
3. **Partly done tools:** `tools/partly_test.py` measures voices, equaliser, music under speech, following a face, motion blur, lamp, enlarging, polish, own font, two languages and the recorder; `tools/export_test.py` exports a 4K and a full HD video on 3 GB. Found and repaired: the Hall voice grew louder without end; Radio was twice as loud as the voice; the lamp burnt bright places to white.
4. **Free AI and cloud:** `backend/extras.py` (B-roll from Pixabay, or Pexels with an old key; backups), `backend/cloud.py` (signs S3 addresses itself, so that files go straight between phone and storage), `mobile/lib/core/broll.dart`, `backup.dart`, `screens/backup_screen.dart`. B-roll lies under captions and other layers (`addClip` with `underTexts`), muted, with the names of the makers. A backup counts only when every file has arrived; restoring makes a new project. Paid models stay locked on the server.
5. **Before publishing:** signing in with Google in the browser (`backend/accounts.py`: one-time code bound to a secret on the phone, signed sessions, only people in `TESTERS`), limits for each account and for all together that survive a restart (`backend/limits.py`), deleting an account, reporting bad AI results, privacy page, `/signing-key` that makes the permanent key inside the browser, a shop version (`CUTVEX_STORE=1`, `com.cutvex.editor`, Android 16, libraries for 16 KB pages) and `STORE.md`. Test: `tools/net_test.py`.
