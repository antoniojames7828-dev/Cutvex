# Cutvex progress

To continue in a new session: read this file, PLAN.md and `engine/README.md`, then go on with "Next step".
After changing a status, edit `tools/status.txt` and run `python3 tools/progress.py`.

- **Branches:** one per phase, `phase-1` to `phase-6`; each contains the ones before it. Nothing is merged into `main`.
- **Next step (order of 26 December, PLAN.md section 10):** section 1 is built; section 9 (AI) is built and waits for the user, who sets up his server one step at a time; then sections 2 to 8. The user has cutvex-133 and is at step 1 of the server setup (open the Render link). Steps: 1 Render link and sign in, 2 paste GEMINI_API_KEY and APP_TOKEN, 3 copy the address, 4 connect in the app and Test connection, 5 try the Agent
- **Update of 26 December, section by section:**

   | Section | State |
   |---|---|
   | 1 Fix first | Built and tested on the emulated phone; the user must confirm the speed on his phone (All 100 tools, Speed report) |
   | 9 AI | Built and tested with a stand-in service; not yet tried with a real Google key |
   | 2 Bigger timeline, 3 Audio and delete, 4 Effects, 5 Captions, 6 Transitions, 7 Filters, 8 Templates | Not started. Today the app has 38 effects, 28 transitions, 16 filters and 20 templates |

- **Speed, 3-minute project with 90 captions, music, voice and overlays (tools/speed_test.py), before and after, slowest tenth of the frames, computing time in the app:** scrolling 17.2 to 5.1 ms, trimming 21.3 to 7.4 ms, playing 33.0 to 18.8 ms, zooming 7.4 to 5.9 ms. The emulator has no graphics chip, so its drawing time says nothing about a phone
- **Tests:** `tools/new_test.py` (templates, copy and paste, AI Agent, video from an idea; the AI companies are replaced by `tools/fake_ai.py`), `tools/tools_test.py` (recognition and sound tools measured on real footage), `tools/panels_test.py` (typing, captions from real speech, subtitle file, effects, filters, masks, keyframes, remove background, export); `tools/phone_test.py` (every tool once) and `tools/feature_test.py` (the user's list of 24 December, with four videos, preview against export); `tools/check_shaders.py` checks every shader strictly
- **Newest APK:** [cutvex-133](https://github.com/antoniojames7828-dev/Cutvex/actions/runs/51985977803/artifacts/17926697613) for nearly every phone, [cutvex-133-32bit](https://github.com/antoniojames7828-dev/Cutvex/actions/runs/51985977803/artifacts/17926128962) for old ones. Update of 26 December, sections 1 and 9: all eight emulated-phone tests, 37 screen tests and 14 server tests passed. Before it: [cutvex-124](https://github.com/antoniojames7828-dev/Cutvex/actions/runs/51918117549/artifacts/17900373812)
- **Older APKs** (need a GitHub sign-in, kept until March 2027): Phase 1 [cutvex-11](https://github.com/antoniojames7828-dev/Cutvex/actions/runs/51427840106/artifacts/17703705837), Phase 2 [cutvex-68](https://github.com/antoniojames7828-dev/Cutvex/actions/runs/51490484027/artifacts/17728353538), Phase 3 [cutvex-64](https://github.com/antoniojames7828-dev/Cutvex/actions/runs/51483420013/artifacts/17724899528), Phase 4 [cutvex-66](https://github.com/antoniojames7828-dev/Cutvex/actions/runs/51483421033/artifacts/17726940717), Phase 5 [cutvex-72](https://github.com/antoniojames7828-dev/Cutvex/actions/runs/51503705259/artifacts/17733879418), Phase 6 [cutvex-98](https://github.com/antoniojames7828-dev/Cutvex/actions/runs/51728711616/artifacts/17826632097) for nearly every phone, and [cutvex-98-32bit](https://github.com/antoniojames7828-dev/Cutvex/actions/runs/51728711616/artifacts/17826632103) for old ones that refuse the first. Phase 6 contains everything. The APKs of phases 1 to 5 can stay black on phones with a Mali graphics chip (blur.frag); only Phase 6 has the fix
- **Rules:** never merge into main, no placeholder shown as working, no invented API keys

**What the words mean.** *Done*: works in automated tests or on the emulated phone, or its picture was checked. *Partly done*:
something is missing, or it has not been checked with real footage. The preview was confirmed on the user's phone on 25 December.

## What you need to set up

1. **The screen design images** from PLAN.md section 7. They never arrived; the screens follow the written description.
2. **A server for the AI tools.** Steps for beginners: `backend/README.md`, and in the app under AI, Server. Everything there is free:

   | Setting on the server | What for | Free today (checked 26 December 2026) |
   |---|---|---|
   | `APP_TOKEN` | A password you make up, at least 10 letters and numbers | - |
   | `GEMINI_API_KEY` | AI Agent, scripts, scene lists (16, 20) | yes, daily limit set by Google; in Europe for own use only |
   | `GROQ_API_KEY`, `SAMBANOVA_API_KEY`, `OPENROUTER_API_KEY` | Stand in when Google's limit is used up | 100, 20 and 50 requests a day |
   | `CLOUDFLARE_ACCOUNT_ID`, `CLOUDFLARE_API_TOKEN` | AI pictures and stickers (15, 80), moving pictures (94) | about 170 pictures a day |

3. **Paid models and services are locked** (13, 14, 22, 23, 25). The list is in `backend/models.json`. Tools 24 (Pexels, free key) and 96 (Cloudflare R2, free up to 10 GB) wait for your yes.
4. **A permanent signing key** before the app goes into a shop. Test APKs from now on share one signature, so they install over each other.
