import uuid
import subprocess
import httpx
import imageio_ffmpeg
from pathlib import Path
from schemas import CutVexTimeline

FFMPEG_BIN = imageio_ffmpeg.get_ffmpeg_exe()
RENDER_DIR = Path("renders")
RENDER_DIR.mkdir(exist_ok=True)

async def download_asset(url: str, dest_path: Path):
    """Downloads a remote video or audio asset locally for FFmpeg processing."""
    async with httpx.AsyncClient(follow_redirects=True, timeout=60.0) as client:
        resp = await client.get(url)
        resp.raise_for_status()
        dest_path.write_bytes(resp.content)

def generate_srt_subtitles(captions, srt_path: Path):
    """Creates a timed .srt subtitle file for word-by-word pop captions."""
    lines = []
    for i, cap in enumerate(captions, start=1):
        s_sec = int(cap.start)
        s_ms = int((cap.start - s_sec) * 1000)
        e_sec = int(cap.end)
        e_ms = int((cap.end - e_sec) * 1000)
        lines.append(
            f"{i}\n"
            f"00:{s_sec // 60:02d}:{s_sec % 60:02d},{s_ms:03d} --> "
            f"00:{e_sec // 60:02d}:{e_sec % 60:02d},{e_ms:03d}\n"
            f"{cap.word.upper()}\n"
        )
    srt_path.write_text("\n".join(lines), encoding="utf-8")

async def render_timeline_to_mp4(timeline: CutVexTimeline) -> str:
    """Compiles clips, burns dynamic captions, mixes voiceover audio, and exports MP4."""
    job_id = f"{timeline.project_id}_v{timeline.version}_{uuid.uuid4().hex[:6]}"
    work_dir = RENDER_DIR / job_id
    work_dir.mkdir(parents=True, exist_ok=True)

    res_map = {"9:16": "720:1280", "16:9": "1280:720", "1:1": "1080:1080"}
    w, h = res_map.get(timeline.aspect_ratio, "720:1280").split(":")

    normalized_clips = []

    for idx, clip in enumerate(timeline.video_tracks):
        raw_path = work_dir / f"raw_{idx}.mp4"
        norm_path = work_dir / f"norm_{idx}.mp4"
        await download_asset(clip.asset_url, raw_path)

        cmd = [
            FFMPEG_BIN, "-y", "-i", str(raw_path),
            "-t", str(clip.duration),
            "-vf", f"scale={w}:{h}:force_original_aspect_ratio=increase,crop={w}:{h},fps=30",
            "-c:v", "libx264", "-preset", "fast", "-an",
            str(norm_path)
        ]
        subprocess.run(cmd, check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)
        normalized_clips.append(norm_path)

    concat_list = work_dir / "concat.txt"
    concat_list.write_text("\n".join([f"file '{p.name}'" for p in normalized_clips]))
    stitched_video = work_dir / "stitched.mp4"

    subprocess.run(
        [FFMPEG_BIN, "-y", "-f", "concat", "-safe", "0", "-i", str(concat_list), "-c", "copy", str(stitched_video)],
        check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL
    )

    # Burn dynamic yellow/white bold captions onto the video if captions exist
    video_with_subs = stitched_video
    if timeline.captions:
        srt_path = work_dir / "captions.srt"
        generate_srt_subtitles(timeline.captions, srt_path)
        captioned_path = work_dir / "captioned.mp4"
        subprocess.run(
            [
                FFMPEG_BIN, "-y", "-i", str(stitched_video),
                "-vf", f"subtitles={srt_path}:force_style='Alignment=10,FontSize=24,PrimaryColour=&H0000FFFF,OutlineColour=&H00000000,BorderStyle=1,Outline=2,Bold=1'",
                "-c:a", "copy", str(captioned_path)
            ],
            check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL
        )
        video_with_subs = captioned_path

    # Mix voiceover audio track
    final_output = RENDER_DIR / f"{job_id}_final.mp4"
    if timeline.audio_tracks:
        vo_track = timeline.audio_tracks[0]
        audio_path = work_dir / "voiceover.mp3"
        await download_asset(vo_track.asset_url, audio_path)

        subprocess.run(
            [
                FFMPEG_BIN, "-y",
                "-i", str(video_with_subs),
                "-i", str(audio_path),
                "-c:v", "copy", "-c:a", "aac", "-shortest",
                str(final_output)
            ],
            check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL
        )
    else:
        video_with_subs.replace(final_output)

    return str(final_output)
