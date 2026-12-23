from dotenv import load_dotenv
from fastapi import FastAPI
load_dotenv()
from studio import router as studio  # noqa: E402  (reads the settings loaded above)

app = FastAPI(title="Cutvex Studio", version="2.0.0")
app.include_router(studio)

@app.get("/")
def health_check():
    return {"status": "online", "app": "Cutvex Studio"}
