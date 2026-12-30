from dotenv import load_dotenv
from fastapi import FastAPI
load_dotenv()
from accounts import router as accounts  # noqa: E402  (reads the settings loaded above)
from extras import router as extras  # noqa: E402
from pages import router as pages  # noqa: E402
from studio import router as studio  # noqa: E402

app = FastAPI(title="Cutvex Studio", version="3.0.0")
for r in (studio, extras, accounts, pages):
    app.include_router(r)

@app.get("/")
def health_check():
    return {"status": "online", "app": "Cutvex Studio"}
