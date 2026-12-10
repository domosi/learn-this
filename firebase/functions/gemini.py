"""Gemini calls for Learn this: quick translation, the deep section and spoken audio.

Nothing here knows about Firebase.
"""
import base64, hashlib, io, json, os, shutil, subprocess, tempfile, time, urllib.error, urllib.request, wave


def env_list(name, default):
    return [m.strip() for m in os.environ.get(name, "").split(",") if m.strip()] or default


def target_lang():
    return os.environ.get("TARGET_LANG", "Hungarian")


def provider():
    """gemini | mock | off. 'off' when Gemini is wanted but no key is set."""
    p = os.environ.get("ENRICH_PROVIDER", "gemini")
    if p == "gemini" and not os.environ.get("GEMINI_API_KEY"):
        return "off"
    return p


def text_models():
    return env_list("GEMINI_MODELS", ["gemini-3.5-flash", "gemini-3.5-flash-lite", "gemini-3.1-flash-lite"])


def deep_models():
    return env_list("DEEP_MODELS", text_models())


def tts_models():
    return env_list("TTS_MODELS", ["gemini-3.8-flash-tts", "gemini-3.8-flash-lite-tts", "gemini-3.1-flash-tts-preview"])


GEMINI_TIMEOUT = float(os.environ.get("GEMINI_TIMEOUT", "20"))
DEEP_TIMEOUT = float(os.environ.get("DEEP_TIMEOUT", "60"))
RETRY_CODES = {429, 500, 502, 503, 504}
SPEAKERS = ["Anna", "Ben"]
VOICES = {"narrator": "Kore", "Anna": "Aoede", "Ben": "Puck"}
AUDIO_PARTS = ("word", "explanation", "examples", "dialogue", "notes")


class AllModelsFailed(Exception):
    pass


def is_overload(e):
    return isinstance(e, AllModelsFailed) or (isinstance(e, urllib.error.HTTPError) and e.code in RETRY_CODES)


def describe(e):
    if isinstance(e, urllib.error.HTTPError):
        try:                                     # Gemini says why in the body, e.g. "API key not valid"
            why = json.loads(e.read()).get("error", {}).get("message", "")
        except Exception:
            why = ""
        return f"HTTP {e.code}" + (f": {why[:200]}" if why else "")
    return f"{type(e).__name__}: {e}"


def with_models(models, label, call):
    """Try call(model) for each model in order; move on when one is overloaded, rate-limited or slow."""
    errors = []
    for model in models:
        try:
            return call(model)
        except urllib.error.HTTPError as e:
            if e.code not in RETRY_CODES and e.code != 404:
                raise
            errors.append(f"{model}: HTTP {e.code}")
        except (urllib.error.URLError, TimeoutError, OSError) as e:
            errors.append(f"{model}: {type(e).__name__}")
        print(f"[fallback] {label!r}: {errors[-1]}")
    raise AllModelsFailed("; ".join(errors))


def call_with_retry(fn, it, waits=(5, 15)):
    """Gemini answers 503 'high demand' or 429 now and then; those pass in seconds."""
    for wait in tuple(waits) + (None,):
        try:
            return fn(it)
        except urllib.error.HTTPError as e:
            if wait is None or e.code not in RETRY_CODES:
                raise
            print(f"[retry] {it['text']!r}: HTTP {e.code}, again in {wait}s")
        except (urllib.error.URLError, TimeoutError, AllModelsFailed) as e:
            if wait is None:
                raise
            print(f"[retry] {it['text']!r}: {e}, again in {wait}s")
        time.sleep(wait)


def generate(model, body, timeout):
    url = f"https://generativelanguage.googleapis.com/v1beta/models/{model}:generateContent"
    req = urllib.request.Request(url, data=json.dumps(body).encode(), method="POST",
                                 headers={"Content-Type": "application/json",
                                          "x-goog-api-key": os.environ.get("GEMINI_API_KEY", "")})
    with urllib.request.urlopen(req, timeout=timeout) as resp:
        return json.loads(resp.read())


def generate_json(model, prompt, schema, timeout, temperature=0.2):
    body = {
        "contents": [{"role": "user", "parts": [{"text": prompt}]}],
        "generationConfig": {"responseMimeType": "application/json", "responseSchema": schema, "temperature": temperature},
    }
    data = generate(model, body, timeout)
    parts = data["candidates"][0]["content"]["parts"]
    out = json.loads(next(p["text"] for p in parts if "text" in p))
    out["provider"] = f"gemini:{model}"
    return out


# ----------------------------------------------------------------- quick translation
def schema():
    lang = target_lang()
    return {
        "type": "object",
        "properties": {
            "lemma": {"type": "string", "description": "dictionary form of the word or phrase"},
            "part_of_speech": {"type": "string"},
            "translation": {"type": "string", "description": f"translation into {lang}, matching the meaning used in the context"},
            "explanation": {"type": "string", "description": "simple English explanation, one or two sentences"},
            "examples": {"type": "array", "items": {"type": "string"}, "description": "two short natural example sentences"},
            "pronunciation": {"type": "string", "description": "IPA"},
            "notes": {"type": "string", "description": "register, collocations, common mistakes; empty if none"},
        },
        "required": ["lemma", "part_of_speech", "translation", "explanation", "examples"],
    }


def build_prompt(it):
    ctx = it.get("context") or ""
    para = it.get("paragraph") or ""
    src = it.get("source_title") or it.get("source_app") or ""
    return (
        "You help an English learner whose native language is "
        f"{target_lang()}. The learner marked this word or phrase as new to them.\n\n"
        f"Word/phrase: {it['text']}\n"
        + (f"Sentence it appeared in: {ctx}\n" if ctx else "")
        + (f"Surrounding paragraph: {para[:1200]}\n" if para else "")
        + (f"Source: {src}\n" if src else "")
        + "\nExplain the meaning AS USED in that context. Keep the explanation simple. "
        "Give exactly two example sentences. Return JSON only."
    )


def enrich_gemini(it):
    return with_models(text_models(), it["text"], lambda m: generate_json(m, build_prompt(it), schema(), GEMINI_TIMEOUT))


def enrich_mock(it):
    if "fail-translate" in it["text"]:          # tests: behave like an overloaded API
        raise AllModelsFailed("mock: HTTP 503")
    return {"lemma": it["text"].lower(), "part_of_speech": "noun",
            "translation": f"[{target_lang()} translation of '{it['text']}']",
            "explanation": f"Mock explanation of '{it['text']}' as used in: {it.get('context') or 'no context'}",
            "examples": [f"Here is '{it['text']}' in a sentence.", f"Another sentence with '{it['text']}'."],
            "pronunciation": "", "notes": "", "provider": "mock"}


# ----------------------------------------------------------------- deep section
def deep_schema():
    lang = target_lang()
    return {
        "type": "object",
        "properties": {
            "meaning": {"type": "string", "description": "3-5 sentences of simple English: what it means in the learner's sentence, and the core idea behind it"},
            "other_meanings": {"type": "array", "items": {"type": "object", "properties": {
                "meaning": {"type": "string"}, "example": {"type": "string"}}, "required": ["meaning", "example"]},
                "description": "other common meanings, 0-3, each with a short example; empty if none"},
            "examples": {"type": "array", "items": {"type": "object", "properties": {
                "sentence": {"type": "string", "description": "natural English sentence using the word"},
                "explanation": {"type": "string", "description": "1-2 simple English sentences: what the word does in this sentence and why it fits"},
                "translation": {"type": "string", "description": f"the sentence translated into {lang}"}},
                "required": ["sentence", "explanation", "translation"]}, "description": "exactly 4 examples, everyday to more formal"},
            "dialogue": {"type": "array", "items": {"type": "object", "properties": {
                "speaker": {"type": "string", "enum": SPEAKERS}, "text": {"type": "string"}}, "required": ["speaker", "text"]},
                "description": "a natural 4-6 line conversation between Anna and Ben that uses the word at least twice"},
            "collocations": {"type": "array", "items": {"type": "string"}, "description": "3-6 typical word combinations"},
            "similar_words": {"type": "array", "items": {"type": "object", "properties": {
                "word": {"type": "string"}, "difference": {"type": "string"}}, "required": ["word", "difference"]},
                "description": "1-3 similar words and how they differ"},
            "common_mistakes": {"type": "string", "description": f"mistakes {lang} speakers often make with it; empty if none"},
        },
        "required": ["meaning", "examples", "dialogue", "collocations", "similar_words"],
    }


def build_deep_prompt(it):
    e = it.get("enrichment") or {}
    ctx = it.get("context") or ""
    lang = target_lang()
    return (
        f"You are a friendly English teacher. Your student's native language is {lang}. "
        "They marked this word or phrase as new while reading.\n\n"
        f"Word/phrase: {it['text']}\n"
        + (f"Sentence they saw it in: {ctx}\n" if ctx else "")
        + (f"Translation already given: {e.get('translation')}\n" if e.get("translation") else "")
        + (f"Part of speech: {e.get('part_of_speech')}\n" if e.get("part_of_speech") else "")
        + "\nWrite a deeper explanation for them. Use simple, clear English (B1 level) except where "
        f"{lang} is asked for. Make the examples varied and realistic, and explain each one. "
        "The dialogue should sound like real people talking, not a textbook. Return JSON only."
    )


def deep_gemini(it):
    return with_models(deep_models(), it["text"],
                       lambda m: generate_json(m, build_deep_prompt(it), deep_schema(), DEEP_TIMEOUT, 0.7))


def deep_mock(it):
    w = it["text"]
    if "fail-deep" in w:                        # tests: behave like an overloaded API
        raise AllModelsFailed("mock: HTTP 503")
    return {"meaning": f"Mock meaning of '{w}'.", "other_meanings": [],
            "examples": [{"sentence": f"Example {n} with {w}.", "explanation": f"Why '{w}' fits example {n}.",
                          "translation": f"[{target_lang()} {n}]"} for n in range(1, 5)],
            "dialogue": [{"speaker": "Anna", "text": f"Did you {w} it?"}, {"speaker": "Ben", "text": f"Yes, I did {w} it."}],
            "collocations": [f"{w} something"], "similar_words": [{"word": "other", "difference": "mock"}],
            "common_mistakes": "", "provider": "mock"}


PROVIDERS = {"gemini": enrich_gemini, "mock": enrich_mock}
DEEP_PROVIDERS = {"gemini": deep_gemini, "mock": deep_mock}


# ----------------------------------------------------------------- audio
def audio_script(it, part):
    """[(speaker or None, text)] for one part of a card, or None when the card has nothing for it."""
    e, d = it.get("enrichment") or {}, it.get("deep") or {}
    w = it["text"]
    if part == "word":
        ctx = (it.get("context") or "").strip()
        return [(None, f"{w}.\n\n{w}." + (f"\n\n{ctx[:300]}" if ctx else ""))]
    if part == "explanation":
        text = d.get("meaning") or e.get("explanation")
        if not text:
            return None
        for m in d.get("other_meanings") or []:
            text += f"\n\nIt can also mean: {m['meaning']} For example: {m['example']}"
        return [(None, text)]
    if part == "examples":
        if d.get("examples"):
            return [(None, "\n\n".join(f"{x['sentence']}\n{x['explanation']}" for x in d["examples"]))]
        return [(None, "\n\n".join(e["examples"]))] if e.get("examples") else None
    if part == "dialogue":
        lines = [(l["speaker"], l["text"]) for l in d.get("dialogue") or [] if l.get("text")]
        return lines or None
    if part == "notes":                       # word partners, similar words, watch out
        chunks = []
        if d.get("collocations"):
            chunks.append("Word partners.\n" + ".\n".join(d["collocations"]) + ".")
        if d.get("similar_words"):
            chunks.append("Similar words.\n" + "\n".join(f"{x['word']}. {x['difference']}" for x in d["similar_words"]))
        if (d.get("common_mistakes") or "").strip():
            chunks.append("Watch out.\n" + d["common_mistakes"].strip())
        return [(None, "\n\n".join(chunks))] if chunks else None
    return None


def audio_name(it, part):
    """File name of this part's recording, e.g. 'word-620fa7c586e9.m4a'; a changed text gets a new name.
    None when the card has no text for the part."""
    script = audio_script(it, part)
    if not script:
        return None
    digest = hashlib.sha1(json.dumps([script, VOICES]).encode()).hexdigest()[:12]
    return f"{part}-{digest}{AUDIO_EXT}"


def tts_body(model, script):
    multi = any(sp for sp, _ in script)
    if not multi:
        return {"contents": [{"role": "user", "parts": [{"text": script[0][1]}]}],
                "generationConfig": {"responseModalities": ["AUDIO"], "speechConfig": {
                    "voiceConfig": {"prebuiltVoiceConfig": {"voiceName": VOICES["narrator"]}}}}}
    speakers = list(dict.fromkeys(sp for sp, _ in script))
    cfg = {"multiSpeakerVoiceConfig": {"speakerVoiceConfigs": [
        {"speaker": sp, "voiceConfig": {"prebuiltVoiceConfig": {"voiceName": VOICES.get(sp, VOICES["narrator"])}}} for sp in speakers]}}
    if model.startswith("gemini-3.1"):   # older model: one text with "Name: line" rows
        parts = [{"text": "Read this conversation naturally.\n" + "\n".join(f"{sp}: {t}" for sp, t in script)}]
    else:                                # 3.8 models: each line tagged with its speaker
        parts = [{"text": t, "speechMetadata": {"speaker": sp}} for sp, t in script]
    return {"contents": [{"role": "user", "parts": parts}],
            "generationConfig": {"responseModalities": ["AUDIO"], "speechConfig": cfg}}


def wav_bytes(pcm):
    buf = io.BytesIO()
    with wave.open(buf, "wb") as w:
        w.setnchannels(1); w.setsampwidth(2); w.setframerate(24000); w.writeframes(pcm)
    return buf.getvalue()


# Recordings are kept as AAC in an .m4a file: every browser and Apple's players read it, and for
# speech it is about a twelfth of the size of the WAV that Gemini returns (48 KB a second -> 4 KB).
AUDIO_EXT = ".m4a"
AUDIO_TYPE = "audio/mp4"
AUDIO_BITRATE = os.environ.get("AUDIO_BITRATE", "32k")


def ffmpeg():
    """The ffmpeg program: the one the imageio-ffmpeg package brings, else one installed on the machine."""
    try:
        import imageio_ffmpeg
        return imageio_ffmpeg.get_ffmpeg_exe()
    except Exception:
        exe = shutil.which("ffmpeg")
        if not exe:
            raise RuntimeError("no ffmpeg: pip install imageio-ffmpeg")
        return exe


def compress(wav_path, out_path):
    """Write the WAV file as AAC (.m4a) to out_path."""
    r = subprocess.run([ffmpeg(), "-hide_banner", "-loglevel", "error", "-y", "-i", wav_path, "-vn",
                        "-c:a", "aac", "-b:a", AUDIO_BITRATE, "-movflags", "+faststart", "-f", "mp4", out_path],
                       capture_output=True, text=True, timeout=120)
    if r.returncode != 0 or not os.path.getsize(out_path):
        raise RuntimeError(f"ffmpeg failed: {r.stderr.strip()[:200]}")


def compressed(wav):
    """WAV bytes -> the bytes of the .m4a file."""
    with tempfile.TemporaryDirectory() as tmp:
        src, dst = os.path.join(tmp, "in.wav"), os.path.join(tmp, "out.m4a")
        with open(src, "wb") as f:
            f.write(wav)
        compress(src, dst)
        with open(dst, "rb") as f:
            return f.read()


def record(it, part):
    """One part spoken by Gemini, as (bytes of the .m4a file, seconds). Raises when it cannot be made."""
    script = audio_script(it, part)
    p = provider()
    if p == "mock":                              # tests: half a second of silence
        return compressed(wav_bytes(b"\0\0" * 12000)), 0.5
    if p != "gemini":
        raise AllModelsFailed("audio needs Gemini (ENRICH_PROVIDER=gemini and a key)")

    def call(model):
        data = generate(model, tts_body(model, script), 90)
        pcm = b"".join(base64.b64decode(x["inlineData"]["data"])
                       for x in data["candidates"][0]["content"]["parts"] if "inlineData" in x)
        if not pcm:
            raise AllModelsFailed(f"{model}: no audio returned")
        return pcm
    pcm = with_models(tts_models(), f"{it['text']}/{part}", call)
    return compressed(wav_bytes(pcm)), len(pcm) / 48000
