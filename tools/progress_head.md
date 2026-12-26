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
