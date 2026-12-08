import subprocess
import numpy as np
import soundfile as sf
from kokoro_onnx import Kokoro

CUES = {
  "opening": "Now, what did you notice? Share if you'd like, ask a question, or listen.",
  "dawnSafe": "The village wakes... and everyone survived the night.",
  "dawnLoss": "The village wakes... but someone was eliminated overnight.",
  "floorOpen": "The floor is open. Share what you noticed, ask a question, or listen.",
  "speakerInvitation": "The floor is yours, if you want it. Share, ask a question, or pass.",
  "privateChoice": "Read your private instructions. Choose on your phone, then lock in.",
  "ballot": "Cast your private banishment vote. The player with the most votes is banished. A tie goes to a runoff.",
  "runoff": "The vote tied. Vote among the tied players. If it ties again, nobody is banished.",
  "banishedWerewolf": "The banished player was a Werewolf.",
  "banishedLoyalist": "The banished player was a Loyalist.",
  "noBanishment": "Nobody was banished.",
  "werewolvesWin": "The Werewolves win.",
  "loyalistsWin": "The Loyalists win."
}
FILTER = 'adeclick=w=44:o=75:t=4,highpass=f=80,lowpass=f=9500,equalizer=f=6800:t=o:w=1.1:g=-3,deesser=i=0.30:m=0.35:f=0.54,loudnorm=I=-19:TP=-2:LRA=8'

def clean_pauses(data, sr):
    data = data.copy()
    hop = round(sr * 0.02)
    windowed = data[:len(data)//hop*hop].reshape(-1,hop)
    quiet = np.sqrt(np.mean(windowed ** 2, axis=1)) < 10 ** (-45/20)
    edges = np.flatnonzero(np.diff(np.r_[False,quiet,False]))
    for a,b in zip(edges[::2],edges[1::2]):
        if b-a < 9:
            continue
        start,end = (a+3)*hop,(b-3)*hop
        fade = min(round(sr*.025),(end-start)//2)
        curve = .5+.5*np.cos(np.linspace(0,np.pi,fade))
        data[start:start+fade] *= curve
        data[start+fade:end-fade] = 0
        data[end-fade:end] *= curve[::-1]
    return data

if __name__ == "__main__":
    import pathlib
    pathlib.Path("release").mkdir(exist_ok=True)
    k = Kokoro("kokoro-v1.0.int8.onnx","voices-v1.0.bin")
    voice = .78*k.get_voice_style("bm_fable")+.22*k.get_voice_style("bm_george")
    for cue, words in CUES.items():
        a, sr = k.create(words, voice=voice, speed=.94, lang="en-gb")
        wav = "release/clip.wav"
        sf.write(wav, clean_pauses(a,sr), sr, subtype="PCM_24")
        opus = f"release/{cue}.mp3"
        subprocess.run(["ffmpeg","-v","error","-y","-i",wav,"-af",FILTER,"-ar","24000","-ac","1","-c:a","libmp3lame","-b:a","64k",opus], check=True)
        subprocess.run(["ffmpeg","-v","error","-xerror","-i",opus,"-f","null","-"],check=True)
        print(cue, round(len(a)/sr,2), flush=True)
    pathlib.Path(wav).unlink()
