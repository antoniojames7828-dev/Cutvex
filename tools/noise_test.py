"""The switch "Reduce noise" and the two tools under "More": what they do to real speech, and that switching off brings the old sound back.
Everything is measured in the exported files."""
import math
from phone import *
sh(sys.executable, "-m", "pip", "install", "-q", "numpy")
import site; sys.path.append(site.getusersitepackages())
import numpy as np
here = os.path.dirname(os.path.abspath(__file__))
speech = f"{here}/english.m4a"
ffmpeg("-i", speech, "-t", "8", "-ar", "48000", "-ac", "2", "speech.wav")
ffmpeg("-loop", "1", "-i", f"{here}/person.jpg", "-i", "speech.wav", "-f", "lavfi", "-i", "anoisesrc=color=pink:amplitude=0.10:d=8:seed=4", "-filter_complex", "[1][2]amix=inputs=2:normalize=0[a]", "-map", "0", "-map", "[a]", "-t", "8", "-vf", "scale=720:720", "-pix_fmt", "yuv420p", "-c:v", "libx264", "-c:a", "aac", "-b:a", "256k", "speak.mp4")
ffmpeg("-loop", "1", "-i", f"{here}/person.jpg", "-i", "speech.wav", "-f", "lavfi", "-i", "sine=440:d=8", "-f", "lavfi", "-i", "sine=660:d=8", "-filter_complex", "[2]volume=.5[l];[3]volume=.5[r];[l][r]join=inputs=2:channel_layout=stereo[m];[1][m]amix=inputs=2:normalize=0[a]", "-map", "0", "-map", "[a]", "-t", "8", "-vf", "scale=720:720", "-pix_fmt", "yuv420p", "-c:v", "libx264", "-c:a", "aac", "-b:a", "256k", "song.mp4")
begin("speak.mp4", "song.mp4")
adb("shell", f"am start -W -n {APP}/com.example.kineo_studio.MainActivity"); wait("New Video", 90); tap("New Video"); choose("speak.mp4", "song.mp4"); line_up("^Clip 2"); time.sleep(4)
def verdict(name, before, after, good): print(f"gap MEASURED {name}: {before} -> {after} {'GOOD' if good else 'BAD'}", flush=True); (None if good else failures.append(name))
def sound(f, start, length, rate=16000): return np.frombuffer(sh("ffmpeg", "-v", "error", "-ss", str(start), "-t", str(length), "-i", f, "-ac", "1", "-ar", str(rate), "-f", "f32le", "-", binary=True), "f4")
quiet = lambda x: 20 * math.log10(np.percentile([np.sqrt((x[i:i + 800] ** 2).mean()) for i in range(0, len(x) - 800, 800)], 8) + 1e-7); loud = lambda x: 20 * math.log10(np.percentile([np.sqrt((x[i:i + 800] ** 2).mean()) for i in range(0, len(x) - 800, 800)], 90) + 1e-7)
def voice(x): s = np.abs(np.fft.rfft(x)) ** 2; f_ = np.fft.rfftfreq(len(x), 1 / 16000); keep = (f_ > 150) & (f_ < 3500) & (abs(f_ - 440) > 12) & (abs(f_ - 660) > 12); return s[keep].sum() / s.sum()
apart = lambda f: round(loud(sound(f, .3, 7)) - quiet(sound(f, .3, 7)), 1)   # dB between the voice and the pauses


def switch(done):
    press(reach("^Reduce noise")); (wait("^Reduce noise[^~]*Done", 180) if done else time.sleep(3)); time.sleep(1)


def close(): tap("^Done$"); time.sleep(1.5)


go(3); tool("Volume"); time.sleep(1); shot("off"); switch(True); shot("on"); close(); on = export("on")
go(3); tool("Volume"); time.sleep(1); switch(False); shot("off-again"); close()
go(11); tool("Volume"); time.sleep(1); press(reach("^More$")); time.sleep(1); shot("more"); press(reach("^Keep only the voice")); wait("^Turn off$", 180); time.sleep(1); shot("only-voice"); close(); off = export("off")
go(3); tool("Volume"); time.sleep(1); switch(True); began = time.time(); switch(False); switch(True); print("gap off and on again took", round(time.time() - began), "s"); close()
go(11); tool("Volume"); time.sleep(1); press(reach("^Turn off$")); time.sleep(3); close(); last = export("on-again")
old = apart("speak.mp4")
verdict("noise with the switch ON (dB between voice and pauses)", old, apart(on), apart(on) > old + 6)
verdict("switched OFF: the old sound is back", old, apart(off), abs(apart(off) - old) < 2)
verdict("switched ON again", old, apart(last), apart(last) > old + 6)
a, b, c = (round(float(voice(sound(f, t, 6.5))), 3) for f, t in (("song.mp4", .5), (off, 8.5), (last, 8.5)))
verdict("keep only the voice (share of the voice)", a, b, b > a + (1 - a) * .3 or b > .97)
verdict("keep only the voice switched off: the old sound is back", a, c, abs(a - c) < .06)
crashed = crashes(); print("crashes:", crashed)
assert not crashed and not failures, failures
print("PHONE TEST PASSED")
