# Host narration

The narrator is an original synthetic character. Prerecorded public game cues are bundled in both Apple targets; the phone browser does not play them. Dynamic player names remain in the host text. The host replaces stale clips on phase changes; playback and missing audio do not control gameplay. There is no downloadable voice, service, or runtime model dependency.

The clips were rendered offline with [Kokoro 82M v1.0](https://huggingface.co/hexgrad/Kokoro-82M), published under Apache-2.0, using [kokoro-onnx](https://github.com/thewh1teagle/kokoro-onnx) with the v1.1 model files release. No model weights, third-party recordings, or celebrity voice replicas are included. Voice mix: 78% bm_fable and 22% bm_george, en-GB, speed 0.94. Original PCM was cleaned with quiet-gap fades, de-click, de-ess and soft high-frequency attenuation before MP3 encoding. The optional `scripts/render_narration.py` expects `kokoro-onnx==0.6.1`, `soundfile`, the two named model files, and FFmpeg in a separate working directory. Copy reviewed exports from `release/` to `Assets/Narration/`; normal app builds use the checked-in assets.

## Check on a real host

Start a match on Apple TV and iPad with audio on. Play through opening, dawn, discussion and vote; ensure no two cues overlap after a phase transition. Check that the names still display when a spoken result is generic, and that the ending clip can finish on the final screen. Do the test without internet (the room still requires local Wi-Fi for browser controllers).
