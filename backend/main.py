from fastapi import FastAPI
from fastapi.middleware.cors import CORSMiddleware
from fastapi.responses import FileResponse
from schemas import GenerateRequest, ReviseRequest, CutVexTimeline
from agent import create_initial_timeline, revise_timeline
from renderer import render_timeline_to_mp4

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

@app.post("/api/v1/export")
async def export_video_project(timeline: CutVexTimeline):
    """Compiles the timeline into a downloadable MP4 video when the user is happy."""
    mp4_path = await render_timeline_to_mp4(timeline)
    return FileResponse(
        path=mp4_path,
        media_type="video/mp4",
        filename=f"{timeline.project_id}_cutvex.mp4"
    )
