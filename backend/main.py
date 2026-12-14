from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from schemas import GenerateRequest, ReviseRequest, CutVexTimeline
from agent import create_initial_timeline, revise_timeline

app = FastAPI(title="CutVex AI Director API", version="1.0.0")

app.add_middleware(
    CORSMiddleware,
    allow_origins=["*"],
    allow_methods=["*"],
    allow_headers=["*"],
)

@app.get("/")
def health_check():
    return {"status": "online", "app": "CutVex AI Editor"}

@app.post("/api/v1/generate", response_model=CutVexTimeline)
async def generate_video_project(req: GenerateRequest):
    """Generates a complete multi-track video timeline from a single prompt."""
    return await create_initial_timeline(
        prompt=req.prompt,
        aspect_ratio=req.aspect_ratio,
        duration=req.duration_seconds
    )

@app.post("/api/v1/revise", response_model=CutVexTimeline)
async def revise_video_project(req: ReviseRequest):
    """Modifies specific clips, voiceover, or captions based on user feedback."""
    return await revise_timeline(
        timeline=req.current_timeline,
        feedback=req.feedback
    )
