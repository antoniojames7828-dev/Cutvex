# Cutvex progress

To continue in a new session: read this file, PLAN.md and `engine/README.md`, then go on with "Next step".
After changing a status, edit `tools/status.txt` and run `python3 tools/progress.py`.

- **Branches:** one per phase, `phase-1` to `phase-6`; each contains the ones before it. Nothing is merged into `main`.
- **Next step:** get the phone tests of phases 4, 5 and 6 green, then build what is still marked *Not done*
- **APKs:** Phase 1 [cutvex-11](https://github.com/antoniojames7828-dev/Cutvex/actions/runs/51427840106/artifacts/17703705837), Phase 2 [cutvex-18](https://github.com/antoniojames7828-dev/Cutvex/actions/runs/51449162190/artifacts/17711991869), Phase 3 [cutvex-41](https://github.com/antoniojames7828-dev/Cutvex/actions/runs/51465752661/artifacts/17717074862), Phases 4 to 6: being tested
- **Rules:** never merge into main, no placeholder shown as working, no invented API keys

**What the words mean.** *Done*: works in automated tests or on the emulated phone, or its picture was checked. *Partly done*:
something is missing, or it has not been checked with real footage. Nothing has been tried on a real phone yet.

## What you need to set up

1. **The screen design images** from PLAN.md section 7. They never arrived; the screens follow the written description.
2. **A server for the paid AI tools** (folder `backend/`). Any host that runs a Dockerfile works, for example Render, Railway or Fly.io.
   Enter these settings there, never in the app or in this repository:

   | Setting | What for | Where to get it |
   |---|---|---|
   | `APP_TOKEN` | A long password you make up; type the same one in the app | - |
   | `OPENAI_API_KEY` | AI Agent, scripts, automatic captions (16, 20, 73) | platform.openai.com |
   | `FAL_KEY` | AI pictures and videos (13, 14, 15) | fal.ai |
   | `ELEVENLABS_API_KEY` | Voice cloning (22) | elevenlabs.io |

   Then open a project, tap AI Agent > Server, and enter the server's https address and the password. Set a spending limit with each service.
3. **Choices only you can make:** a music service (23), an avatar service (25), and a storage bucket for backups (96: Cloudflare R2 or AWS S3).
4. **A permanent signing key** in the GitHub secrets. Until then every new APK needs the old app uninstalled first, which deletes its projects.
