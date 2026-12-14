import os
import uuid
import subprocess
import httpx
from pathlib import Path
from schemas import CutVexTimeline

RENDER_DIR = Path("renders")
RENDER_DIR.mkdir(exist_ok=True)

async def download_asset(url: str, dest_path: Path):
    """Downloads a remote video or audio asset locally for FFmpeg processing."""
    async with httpx.AsyncClient(follow_redirects=True, timeout=60.0) as client:
        resp = await client.get(url)
        resp.raise_for_status()
        dest_path.write_bytes(resp.content)

async def render_timeline_to_mp4(timeline: CutVexTimeline) -> str:
    """Stitches video clips, trims durations, mixes voiceover audio, and exports an MP4."""
    job_id = f"{timeline.project_id}_v{timeline.version}_{uuid.uuid4().hex[:6]}"
    work_dir = RENDER_DIR / job_id
    work_dir.mkdir(parents=True, exist_ok=True)

    # Set target resolution based on aspect ratio
    res_map = {"9:16": "720:1280", "16:9": "1280:720", "1:1": "1080:1080"}
    scale = res_map.get(timeline.aspect_ratio, "720:1280")
    w, h = scale.split(":")

    normalized_clips = []

    # 1. Download & normalize every video clip to matching resolution, fps, and duration
    for idx, clip in enumerate(timeline.video_tracks):
        raw_path = work_dir / f"raw_{idx}.mp4"
        norm_path = work_dir / f"norm_{idx}.mp4"
        await download_asset(clip.asset_url, raw_path)

        cmd = [
            "ffmpeg", "-y", "-i", str(raw_path),
            "-t", str(clip.duration),
            "-vf", f"scale={w}:{h}:force_original_aspect_ratio=increase,crop={w}:{h},fps=30",
            "-c:v", "libx264", "-preset", "fast", "-an",
            str(norm_path)
        ]
        subprocess.run(cmd, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        normalized_clips.append(norm_path)

    # 2. Concatenate normalized clips into a single silent video track
    concat_list = work_dir / "concat.txt"
    concat_list.write_text("\n".join([f"file '{p.name}'" for p in normalized_clips]))
    stitched_video = work_dir / "stitched.mp4"

    subprocess.run(
        ["ffmpeg", "-y", "-f", "concat", "-safe", "0", "-i", str(concat_list), "-c", "copy", str(stitched_video)],
        check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL
    )

    # 3. Download Voiceover / Audio track and merge with stitched video
    final_output = RENDER_DIR / f"{job_id}_final.mp4"
    if timeline.audio_tracks:
        vo_track = timeline.audio_tracks[0]
        audio_path = work_dir / "voiceover.mp3"
        await download_asset(vo_track.asset_url, audio_path)

        subprocess.run(
            [
                "ffmpeg", "-y",
                "-i", str(stitched_video),
                "-i", str(audio_path),
                "-c:v", "copy", "-c:a", "aac", "-shortest",
                str(final_output)
            ],
            check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL
        )
    else:
        stitched_video.replace(final_output)

    return str(final_output)
