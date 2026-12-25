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
