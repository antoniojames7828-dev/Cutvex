# Set up your Cutvex server, step by step

The app works without this. You need the server only for the AI Agent and for AI pictures, videos and scripts.
Your keys stay on the server. Never type them into the app, into this repository or into a chat.
The app shows the same steps: open a project, tap the round AI button, then **Server**.

**Cost:** nothing for steps 1 to 4. Prices were checked on 25 December 2026.

1. **Make up a password.** At least 20 letters and numbers. Save it in a note. The app can make one for you.
2. **Free key for the Agent (Google).** Open <https://aistudio.google.com/apikey>, sign in, choose *Create API key*, copy it into your note.
   Do not turn on billing. This is for your own use: once you give the app to other people in Europe, Google's terms ask for the paid tier.
3. **Free key for pictures (Cloudflare).** Open <https://dash.cloudflare.com>, then *Workers AI*, *Use REST API*, *Create a Workers AI API Token*.
   Copy the token and the Account ID into your note.
4. **The server (Render).** Open <https://dashboard.render.com>, sign in with GitHub, choose *New*, *Web Service*, and pick this project.
   - Branch: `phase-6`
   - Root Directory: `backend`
   - Instance Type: *Free*
   - Environment Variables: `APP_TOKEN` (your password), `GEMINI_API_KEY`, `CLOUDFLARE_ACCOUNT_ID`, `CLOUDFLARE_API_TOKEN`

   Choose *Deploy Web Service* and wait for *Live*. Copy the address that ends with `onrender.com`.
5. **Connect the app.** AI button, Server, type the address and your password, tap Connect.

The free server falls asleep after 15 minutes. The first request then takes about a minute.

**Later, only if you want it (paid):**

| What for | Where | Setting on the server | Price |
|---|---|---|---|
| Real AI videos | <https://fal.ai> | `FAL_KEY` | $0.04 a second; $0.08 with the same character |
| Another model for the Agent | <https://platform.openai.com> | `OPENAI_API_KEY` | from $5 credit, about 1 cent a request |

To change a model or a price, edit `models.py`. To test: `pip install -r requirements.txt pytest && python -m pytest -q`.
