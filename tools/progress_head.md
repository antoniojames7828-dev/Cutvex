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
