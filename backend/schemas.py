from pydantic import BaseModel, Field
from typing import List, Optional, Literal

class Transition(BaseModel):
    type: Literal["none", "crossfade", "whip_pan", "zoom_in", "glitch"] = "crossfade"
    duration: float = 0.3

class VideoClip(BaseModel):
    id: str
    type: Literal["ai_video", "ai_image"]
    prompt: str
    asset_url: str
    start: float
    duration: float
    transition_out: Transition = Field(default_factory=Transition)

class AudioTrack(BaseModel):
    id: str
    type: Literal["voiceover", "sfx", "music"]
    text: Optional[str] = None
    voice_id: Optional[str] = "narrator_energetic"
    asset_url: str
    start: float
    duration: float
    volume: float = 1.0

class CaptionWord(BaseModel):
    word: str
    start: float
    end: float
    style: Literal["bold_pop", "clean_minimal", "neon_highlight"] = "bold_pop"

class CutVexTimeline(BaseModel):
    project_id: str
    version: int = 1
    title: str
    aspect_ratio: Literal["9:16", "16:9", "1:1"] = "9:16"
    video_tracks: List[VideoClip]
    audio_tracks: List[AudioTrack]
    captions: List[CaptionWord]

class GenerateRequest(BaseModel):
    prompt: str
    aspect_ratio: Literal["9:16", "16:9", "1:1"] = "9:16"
    duration_seconds: int = 15

class ReviseRequest(BaseModel):
    current_timeline: CutVexTimeline
    feedback: str
