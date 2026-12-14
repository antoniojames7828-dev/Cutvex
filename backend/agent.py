import os
import uuid
import asyncio
import json
from dotenv import load_dotenv
from openai import AsyncOpenAI
import fal_client
from schemas import CutVexTimeline, VideoClip, AudioTrack, CaptionWord, Transition

load_dotenv()

MOCK_MODE = os.getenv("MOCK_MODE", "true").lower() == "true"
client = AsyncOpenAI(api_key=os.getenv("OPENAI_API_KEY", "mock-key"))

MOCK_VIDEOS = [
    "https://googleapis.com",
    "https://googleapis.com",
    "https://googleapis.com",
]
MOCK_AUDIO = "https://soundhelix.com"

async def generate_visual_asset(prompt: str, asset_type: str, idx: int) -> str:
    """Generates an AI video or image via Fal.ai (or returns a free sample in MOCK_MODE)."""
    if MOCK_MODE:
        await asyncio.sleep(0.5)
        return MOCK_VIDEOS[idx % len(MOCK_VIDEOS)]

    if asset_type == "ai_video":
        handler = await fal_client.submit_async(
            "fal-ai/kling-video/v1.6/standard/text-to-video",
            arguments={"prompt": prompt, "duration": "5", "aspect_ratio": "9:16"}
        )
        result = await handler.get()
        return result["video"]["url"]
    else:
        handler = await fal_client.submit_async(
            "fal-ai/flux/schnell",
            arguments={"prompt": prompt, "image_size": "portrait_16_9"}
        )
        result = await handler.get()
        return result["images"][0]["url"]

async def generate_voice_asset(text: str) -> str:
    """Generates AI voiceover via Fal.ai TTS (or returns sample audio in MOCK_MODE)."""
    if MOCK_MODE:
        await asyncio.sleep(0.3)
        return MOCK_AUDIO

    handler = await fal_client.submit_async(
        "fal-ai/f5-tts",
        arguments={"gen_text": text, "ref_audio_url": "https://fal.media"}
    )
    result = await handler.get()
    return result["audio_url"]["url"]

def build_captions_from_script(script: str, total_duration: float) -> list[CaptionWord]:
    """Splits the voiceover script into timed word-by-word captions."""
    words = script.split()
    if not words:
        return []
    step = total_duration / len(words)
    captions = []
    for i, w in enumerate(words):
        captions.append(
            CaptionWord(
                word=w,
                start=round(i * step, 2),
                end=round((i + 1) * step, 2),
                style="bold_pop"
            )
        )
    return captions

async def create_initial_timeline(prompt: str, aspect_ratio: str, duration: int) -> CutVexTimeline:
    """Step 1: AI Director plans scenes, generates all media in parallel, and assembles timeline."""
    project_id = f"cvx_{uuid.uuid4().hex[:8]}"

    if MOCK_MODE:
        scenes_plan = [
            {"type": "ai_video", "prompt": f"Hook shot: {prompt}, dynamic lighting, 4k", "duration": 5.0, "transition": "whip_pan"},
            {"type": "ai_video", "prompt": f"Product close-up: {prompt}, cinematic slow motion", "duration": 5.0, "transition": "zoom_in"},
            {"type": "ai_video", "prompt": f"Call to action ending: {prompt}, bold energetic vibe", "duration": 5.0, "transition": "none"},
        ]
        voice_script = f"Stop scrolling! Experience {prompt} like never before. Tap below to get yours today."
        title = f"CutVex Ad: {prompt[:25]}"
    else:
        system_msg = (
            "You are CutVex AI Director. Break the user's video idea into 3 high-converting scenes "
            "and write a punchy 15-second voiceover script. Return valid JSON with keys: "
            "'title', 'voice_script', and 'scenes' (list of objects with 'type' ['ai_video' or 'ai_image'], "
            "'prompt', 'duration', 'transition' ['whip_pan', 'zoom_in', 'crossfade'])."
        )
        response = await client.chat.completions.create(
            model="gpt-4o",
            response_format={"type": "json_object"},
            messages=[
                {"role": "system", "content": system_msg},
                {"role": "user", "content": f"Prompt: {prompt}. Aspect ratio: {aspect_ratio}. Total duration: {duration}s."}
            ]
        )
        plan = json.loads(response.choices[0].message.content)
        scenes_plan = plan["scenes"]
        voice_script = plan["voice_script"]
        title = plan["title"]

    visual_tasks = [
        generate_visual_asset(scene["prompt"], scene["type"], i)
        for i, scene in enumerate(scenes_plan)
    ]
    voice_task = generate_voice_asset(voice_script)

    results = await asyncio.gather(*visual_tasks, voice_task)
    visual_urls = results[:-1]
    voice_url = results[-1]

    video_tracks = []
    current_time = 0.0
    for i, scene in enumerate(scenes_plan):
        clip_dur = float(scene["duration"])
        video_tracks.append(
            VideoClip(
                id=f"clip_{i+1}",
                type=scene["type"],
                prompt=scene["prompt"],
                asset_url=visual_urls[i],
                start=current_time,
                duration=clip_dur,
                transition_out=Transition(type=scene.get("transition", "crossfade"), duration=0.3)
            )
        )
        current_time += clip_dur

    audio_tracks = [
        AudioTrack(
            id="vo_main",
            type="voiceover",
            text=voice_script,
            asset_url=voice_url,
            start=0.0,
            duration=current_time,
            volume=1.0
        )
    ]

    captions = build_captions_from_script(voice_script, current_time)

    return CutVexTimeline(
        project_id=project_id,
        version=1,
        title=title,
        aspect_ratio=aspect_ratio,
        video_tracks=video_tracks,
        audio_tracks=audio_tracks,
        captions=captions
    )

async def revise_timeline(timeline: CutVexTimeline, feedback: str) -> CutVexTimeline:
    """Step 2: Conversational revision—only regenerates the specific clip or voice the user disliked."""
    updated = timeline.model_copy(deep=True)
    updated.version += 1

    if MOCK_MODE:
        target_idx = 1 if "2" in feedback or "second" in feedback.lower() else 0
        if target_idx < len(updated.video_tracks):
            new_prompt = f"{updated.video_tracks[target_idx].prompt} — Revised: {feedback}"
            updated.video_tracks[target_idx].prompt = new_prompt
            updated.video_tracks[target_idx].asset_url = await generate_visual_asset(new_prompt, "ai_video", target_idx + 1)
        return updated

    system_msg = (
        "You are CutVex AI Director. The user wants to revise an existing timeline. "
        "Decide what needs changing based on their feedback. Return JSON with: "
        "'regenerate_clip_index' (int or null), 'new_clip_prompt' (str or null), "
        "and 'new_voice_script' (str or null)."
    )
    response = await client.chat.completions.create(
        model="gpt-4o",
        response_format={"type": "json_object"},
        messages=[
            {"role": "system", "content": system_msg},
            {"role": "user", "content": f"Current timeline: {updated.model_dump_json()}\nUser feedback: {feedback}"}
        ]
    )
    decision = json.loads(response.choices[0].message.content)

    idx = decision.get("regenerate_clip_index")
    if idx is not None and 0 <= idx < len(updated.video_tracks):
        new_prompt = decision["new_clip_prompt"]
        updated.video_tracks[idx].prompt = new_prompt
        updated.video_tracks[idx].asset_url = await generate_visual_asset(
            new_prompt, updated.video_tracks[idx].type, idx
        )

    if decision.get("new_voice_script"):
        new_script = decision["new_voice_script"]
        new_vo_url = await generate_voice_asset(new_script)
        for track in updated.audio_tracks:
            if track.type == "voiceover":
                track.text = new_script
                track.asset_url = new_vo_url
        total_dur = sum(c.duration for c in updated.video_tracks)
        updated.captions = build_captions_from_script(new_script, total_dur)

    return updated
