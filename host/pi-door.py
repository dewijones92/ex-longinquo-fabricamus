#!/usr/bin/python3 -I
import base64
import contextlib
import fcntl
import hashlib
import hmac
import json
import os
import secrets
import struct
import subprocess
import sys
import syslog
import time
from pathlib import Path

FOLDER = Path(os.environ.get("PI_DOOR_FOLDER", Path.home() / ".local/state/pi-door"))
OPEN_SECONDS = int(os.environ.get("PI_DOOR_OPEN_SECONDS", "86400"))
NOTIFY = os.environ.get("PI_DOOR_NOTIFY")
STEP_SECONDS = 30
FREE_TRIES = 5
FIRST_WAIT_SECONDS = 15 * 60
LONGEST_WAIT_SECONDS = 24 * 60 * 60
LOG_LINE = 800
LOCKED = 77
LOCKED_MESSAGE = """🔒 The Pi is locked. Tell the owner what you want to run on it and why, and ask them to open the terminal in T3 and type: unlock-pi
It asks for a code from their authenticator app, which goes in that terminal, never in a chat. Once they say it is open, run this again."""


syslog.openlog("pi-door")


def log(message):
    syslog.syslog(f"dewidebug pi-door: {message}")


def log_command(what, command):
    parts = [command[at:at + LOG_LINE] for at in range(0, len(command), LOG_LINE)]
    for number, part in enumerate(parts, 1):
        log(f"{what} [{number}/{len(parts)}]: {part!r}")


def tell_owner(message):
    if not NOTIFY:
        return
    quiet = subprocess.DEVNULL
    try:
        subprocess.Popen([NOTIFY, message], stdin=quiet, stdout=quiet, stderr=quiet, start_new_session=True)
    except OSError as error:
        log(f"could not tell the owner: {error}")
        print(f"⚠️ Your phone could not be told about this: {error}", file=sys.stderr)


def stop(message, status=1):
    print(message, file=sys.stderr)
    sys.exit(status)


def save(name, text):
    new = FOLDER / f"{name}.new"
    new.unlink(missing_ok=True)
    with os.fdopen(os.open(new, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600), "w") as file:
        file.write(text)
    new.replace(FOLDER / name)


@contextlib.contextmanager
def state():
    with os.fdopen(os.open(FOLDER / "lock", os.O_WRONLY | os.O_CREAT, 0o600), "w") as guard:
        fcntl.flock(guard, fcntl.LOCK_EX)
        try:
            now = json.loads((FOLDER / "state.json").read_text())
        except FileNotFoundError:
            now = {"last_step": 0, "wrong": 0, "wait_until": 0, "open": None}
        yield now
        save("state.json", json.dumps(now))


def this_boot():
    return Path("/proc/sys/kernel/random/boot_id").read_text().strip()


def since_boot():
    return time.clock_gettime(time.CLOCK_BOOTTIME)


def code_at(secret, step):
    digest = hmac.new(base64.b32decode(secret), struct.pack(">Q", step), hashlib.sha1).digest()
    offset = digest[-1] & 15
    return f"{(struct.unpack('>I', digest[offset:offset + 4])[0] & 0x7FFFFFFF) % 1_000_000:06d}"


def minutes(seconds):
    return max(1, round(seconds / 60))


def how_long(seconds):
    return f"{round(seconds / 3600)} hours" if seconds >= 2 * 3600 else f"{minutes(seconds)} minutes"


def unlock():
    try:
        secret = (FOLDER / "secret").read_text().strip()
    except FileNotFoundError:
        stop("❌ The Pi has no authenticator code set up yet")
    code = sys.stdin.readline(40).strip().replace(" ", "")
    if len(code) != 6 or not (code.isascii() and code.isdigit()):
        stop("❌ That is not a code. It is the 6 digits that your authenticator app shows")
    alert = None
    with state() as now:
        if time.time() < now["wait_until"]:
            answer = f"⛔ Too many wrong codes. Try again in {minutes(now['wait_until'] - time.time())} minutes"
        else:
            step = int(time.time() // STEP_SECONDS)
            fresh = [near for near in (step - 1, step, step + 1) if near > now["last_step"]]
            used = next((near for near in fresh if hmac.compare_digest(code_at(secret, near), code)), None)
            if used is not None:
                now.update(last_step=used, wrong=0, open={"boot": this_boot(), "until": since_boot() + OPEN_SECONDS})
                answer = None
            else:
                now["wrong"] += 1
                answer = "❌ Wrong code, or one that was used before. Wait for the next one and try again"
                if now["wrong"] >= FREE_TRIES:
                    wait = min(FIRST_WAIT_SECONDS * 2 ** (now["wrong"] - FREE_TRIES), LONGEST_WAIT_SECONDS)
                    now["wait_until"] = time.time() + wait
                    answer = f"⛔ {now['wrong']} wrong codes in a row. No code works for the next {minutes(wait)} minutes"
                    alert = f"⛔ Raspberry Pi: {now['wrong']} wrong codes in a row from T3. If that was not you, look at what the agents are doing"
    if answer:
        log(f"not opened: {answer}")
        if alert:
            tell_owner(alert)
        stop(answer)
    log(f"opened for {OPEN_SECONDS}s")
    tell_owner(f"🔓 Raspberry Pi: open to the agents in T3 for {how_long(OPEN_SECONDS)}. Not you? Restart the Pi, which locks it")
    print(f"🔓 The Pi is open for {how_long(OPEN_SECONDS)}. To lock it sooner: unlock-pi --lock")


def lock():
    with state() as now:
        now["open"] = None
    log("locked by hand")
    print("🔒 The Pi is locked")


def run(command):
    with state() as now:
        still_open = now["open"]
    if not still_open or still_open["boot"] != this_boot() or since_boot() >= still_open["until"]:
        log_command("locked, so not run", command)
        stop(LOCKED_MESSAGE, LOCKED)
    log_command("run", command)
    os.execv("/bin/bash", ["bash", "-c", command])


def set_up(replace):
    if (FOLDER / "secret").exists() and not replace:
        stop("❌ There is a code already. To make a new one, which stops the old one: pi-door setup --replace")
    with state() as now:
        now.update(last_step=0, wrong=0, wait_until=0, open=None)
        secret = base64.b32encode(secrets.token_bytes(20)).decode()
        save("secret", secret + "\n")
    log("made a new secret for the authenticator app")
    tell_owner("🔑 Raspberry Pi: a new authenticator code was set up for T3")
    print(f"otpauth://totp/Raspberry%20Pi:T3?secret={secret}&issuer=Raspberry%20Pi")


def main():
    FOLDER.mkdir(mode=0o700, parents=True, exist_ok=True)
    if sys.argv[1:] in (["setup"], ["setup", "--replace"]):
        return set_up(replace="--replace" in sys.argv)
    if len(sys.argv) > 1:
        stop("usage: pi-door setup [--replace]", 2)
    command = os.environ.get("SSH_ORIGINAL_COMMAND", "").strip()
    if command == "pi-door unlock":
        return unlock()
    if command == "pi-door lock":
        return lock()
    if not command:
        stop("❌ Give a command to run", 2)
    return run(command)


main()
