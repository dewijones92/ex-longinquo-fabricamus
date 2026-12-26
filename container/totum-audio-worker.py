import json
import os
import shutil
import subprocess
import sys
import time
import urllib.error
import urllib.request

TOTUM = os.environ.get("TOTUM_URL", "http://127.0.0.1:8770")
WAIT_S = float(os.environ.get("TOTUM_AUDIO_WAIT_S", "300"))
PAUSE_S = float(os.environ.get("TOTUM_AUDIO_PAUSE_S", "2"))


def say(message):
    print(message, file=sys.stderr, flush=True)


def ask(method, path, body=None):
    data = None if body is None else json.dumps(body).encode()
    request = urllib.request.Request(TOTUM + path, data=data, method=method)
    request.add_header("Content-Type", "application/json")
    return urllib.request.urlopen(request, timeout=60)


def job_for(video):
    with ask("GET", "/jobs") as answer:
        return next((j for j in json.load(answer)["jobs"] if j["item"]["itemId"] == video), None)


def start(video):
    link = f"https://www.youtube.com/watch?v={video}"
    item = {
        "itemId": video,
        "sourceId": "shared",
        "title": f"🤖 Sound for T3 ({video})",
        "mediaUrl": link,
        "handle": link,
        "contentKind": "STANDARD",
        "playbackType": "VIDEO",
    }
    ask("POST", "/jobs", {"item": item, "audioOnly": True}).close()


def wait_until_done(video):
    deadline = time.monotonic() + WAIT_S
    while time.monotonic() < deadline:
        job = job_for(video)
        state = job["state"] if job else "gone"
        if state == "done":
            return
        if state == "failed" or job is None:
            raise RuntimeError(f"Totum could not fetch it: {(job or {}).get('error') or state}")
        time.sleep(PAUSE_S)
    raise RuntimeError(f"Totum was not done after {WAIT_S:.0f} seconds")


def send(video):
    with ask("GET", f"/files?id={video}") as answer:
        shutil.copyfileobj(answer, sys.stdout.buffer)
    sys.stdout.buffer.flush()


def send_sound_of(video):
    command = ["ffmpeg", "-nostdin", "-v", "error", "-i", f"{TOTUM}/files?id={video}", "-map", "0:a:0", "-c", "copy", "-f", "matroska", "pipe:1"]
    if subprocess.run(command, stdout=sys.stdout.buffer).returncode != 0:
        raise RuntimeError("the sound could not be taken out of the video that Totum has")


def main(video):
    there = job_for(video)
    if there and there["state"] != "done":
        raise RuntimeError(f"the owner has a download of this video that is {there['state']}, so it was left alone")
    if there:
        say("📦 Totum has it already, so it stays there")
        if there["audioOnly"]:
            send(video)
        else:
            send_sound_of(video)
        return
    start(video)
    try:
        wait_until_done(video)
        send(video)
    finally:
        ask("DELETE", f"/jobs?id={video}").close()
        say("🧹 The copy on the Pi is removed")


if __name__ == "__main__":
    try:
        main(sys.argv[1])
    except urllib.error.HTTPError as refused:
        say(f"❌ Totum answered {refused.code}: {refused.read().decode(errors='replace')[:300]}")
        sys.exit(1)
    except (RuntimeError, OSError) as problem:
        say(f"❌ {problem}")
        sys.exit(1)
