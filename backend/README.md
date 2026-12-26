# Set up your Cutvex server, step by step

The app works without this. You need the server only for the AI Agent and for AI pictures, videos and scripts.
Your keys stay on the server. Never type them into the app, into this repository or into a chat.

**Cost:** nothing. Checked on 26 December 2026.

1. **Key.** Open <https://aistudio.google.com/apikey> and copy your key. Do not turn on billing.
2. **Password.** Make one up: at least 10 letters and numbers. Write it down.
3. **Server.** Open <https://render.com/deploy?repo=https://github.com/antoniojames7828-dev/Cutvex/tree/phase-6> and sign in with GitHub.
   Render shows two empty boxes. Paste your Google key at `GEMINI_API_KEY` and your password at `APP_TOKEN`. Then press the button to deploy.
4. **Address.** After a few minutes the service is *Live*. Copy its address, which ends with `onrender.com`.
5. **App.** Open a project, tap **AI**, then **Server**. Type the address and the password, tap **Connect**, then **Test connection**.

The free server falls asleep after 15 minutes without use. The next request then takes about a minute.

## More free models (optional)

In Render open your service, then **Environment**, **Add Environment Variable**. One account for each company.

| Setting | Where to get it | Free today | Good to know |
|---|---|---|---|
| `GROQ_API_KEY` | <https://console.groq.com/keys> | 100 requests a day | only short projects fit; its terms say not for consumer use |
| `SAMBANOVA_API_KEY` | <https://cloud.sambanova.ai/apis> | 20 requests a day | for trying out |
| `OPENROUTER_API_KEY` | <https://openrouter.ai/keys> | 50 requests a day | the model changes; some may keep what is sent |
| `CLOUDFLARE_ACCOUNT_ID`, `CLOUDFLARE_API_TOKEN` | <https://dash.cloudflare.com>, Workers AI, Use REST API | about 170 pictures a day | AI pictures |

The server asks Google first. When its free limit is used up, it goes to the next one and tells you which one answered.
After the reset it asks Google again.

**Before other people use your app:** Google allows its free plan in Europe only for your own use, and Groq's plan is not for consumer use.
For a public app you need Google's paid plan or other models.

## Change the models

Edit `models.json`: names, prices, order, and `"locked"`. The app reads the list from the server, so it needs no new APK.
Paid models are locked there, and the server refuses them whatever the app sends.

To test: `pip install -r requirements.txt pytest && python -m pytest -q`.
