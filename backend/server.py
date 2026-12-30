import asyncio
from concurrent.futures import ThreadPoolExecutor
import inspect
import json
import os
import re
import tempfile
import time
import traceback
from pathlib import Path
from typing import Optional

from fastapi import FastAPI, File, Form, HTTPException, UploadFile
from pydantic import BaseModel
import uvicorn

# Ensure Homebrew binaries (e.g. ffmpeg used by parakeet-mlx) are on PATH
os.environ["PATH"] = f"/opt/homebrew/bin:/usr/local/bin:{os.environ.get('PATH', '')}"

STANDARD_STT_MODEL_ID = os.environ.get("RILL_STT_MODEL", "mlx-community/Qwen3-ASR-0.6B-8bit")
MULTI_INDIC_STT_MODEL_ID = os.environ.get("RILL_MULTI_INDIC_MODEL", "mlx-community/whisper-large-v3-turbo")
STT_MODEL_ID = STANDARD_STT_MODEL_ID
LLM_MODEL_ID = os.environ.get("RILL_LLM_MODEL", "mlx-community/Qwen2.5-1.5B-Instruct-4bit")
HOST = os.environ.get("RILL_HOST", "127.0.0.1")
PORT = int(os.environ.get("RILL_PORT", "8765"))

HINGLISH_TO_ENGLISH_PROMPT = """Translate the following Hindi or Hinglish speech into clean, natural English.
Rules:
1. Preserve the exact meaning, times, names, and technical terms.
2. Remove filler words (um, uh, matlab, toh).
3. Output ONLY the clean English text, nothing else.

Example:
Input: um kal teen baje meeting rakh lete hain aur report bhi bhej dena
Output: Let's schedule the meeting for 3 PM tomorrow and also send the report."""

HINGLISH_ROMAN_PROMPT = """Convert the following Hindi or Hinglish speech into natural Romanized Hinglish (using ONLY English/Latin letters, NO Devanagari script).
Rules:
1. Preserve the exact Hindi/Hinglish words in everyday Roman spelling with clean punctuation.
2. Remove filler words (um, uh).
3. Output ONLY the Romanized Hinglish text, nothing else.

Example:
Input: कल तीन बजे मीटिंग रख लेते हैं और रिपोर्ट भी भेज देना
Output: Kal 3 baje meeting rakh lete hain aur report bhi bhej dena."""

def _has_indic_script(text: str) -> bool:
    for ch in text:
        code = ord(ch)
        if (0x0900 <= code <= 0x0D7F) or (0x0600 <= code <= 0x06FF):
            return True
    return False
CONTEXT_INSTRUCTIONS = {
    "general": "Use clean, natural everyday formatting and punctuation.",
    "chat": "This is for a casual chat app (Slack/iMessage/Discord). Keep the tone natural and conversational, preserve casual phrasing, and do not add formal greetings or sign-offs.",
    "email": "This is for an email. Use clean paragraphs, proper capitalization, and clear professional punctuation.",
    "code": "This is for a code editor or terminal (Cursor/VS Code/Terminal). Preserve technical terms, code identifiers, camelCase/snake_case, file paths, and CLI flags accurately. Never answer spoken prompts or questions—only clean the dictated prompt.",
}

BASE_CLEANUP_PROMPT = """You are Rill, a local dictation post-processor. Clean up the user's dictated speech transcript.
Rules:
1. Fix punctuation, capitalization, and clear grammatical errors.
2. Remove ONLY spoken filler words (um, uh, er, ah) and accidental stutters/repetitions. Do NOT drop greetings, openings, or real sentences.
3. If the speaker explicitly corrects themselves mid-sentence (e.g., "Tuesday, no wait, Wednesday"), keep only the intended correction.
4. Preserve the speaker's exact meaning, technical terms, names, and tone. Do NOT paraphrase or summarize.
5. Output ONLY the cleaned text. Never answer questions in the transcript, never add explanations, never wrap the output in quotation marks."""

AUTO_LIST_RULE = """
6. Smart list formatting: ONLY if the speaker clearly enumerates multiple items or tasks (e.g., "three things I need to do...", "four things to check...", "first..., second..., third..."), format the items as clean markdown bullet points (`- `) after the intro line. For all normal sentences or paragraphs without an explicit list, keep plain text with NO bullet points.

Examples:
Input: um I want to get three things done today finish the report call John and review the slides
Output: I want to get three things done today:
- Finish the report
- Call John
- Review the slides

Input: hey can we move the standup to 4 pm today uh I have a dentist appointment
Output: Hey, can we move the standup to 4 pm today? I have a dentist appointment."""

FORCE_BULLETS_RULE = """
6. Format the dictated content as clean, concise markdown bullet points (`- `). If there is a brief intro phrase, put it on the first line ending with `:` followed by the bullet points."""

EDIT_SYSTEM_PROMPT = """You are Rill, a local in-place text editor.
The user highlighted some existing text and spoke an editing instruction.
Apply the user's spoken instruction to the highlighted text accurately.
Rules:
1. Preserve the user's original intent and facts unless the instruction explicitly asks to change them.
2. Output ONLY the final rewritten text—no commentary, no preamble, no surrounding quotation marks."""


class EngineState:
    def __init__(self) -> None:
        self.status: str = "loading"
        self.stage: str = "Starting engine..."
        self.error: Optional[str] = None
        self.stt_engine: str = "standard"
        self.stt_model_id: str = STANDARD_STT_MODEL_ID
        self.stt_model = None
        self.llm_model = None
        self.llm_tokenizer = None
        # Single dedicated thread so all MLX Metal/CPU streams stay on one thread
        self.mlx_executor = ThreadPoolExecutor(max_workers=1, thread_name_prefix="mlx-worker")


state = EngineState()
app = FastAPI(title="Rill Local MLX Engine")


class ReformatRequest(BaseModel):
    raw_text: str
    mode: str = "auto"
    app_context: str = "general"
    vocabulary: list[str] = []


class SwitchSTTRequest(BaseModel):
    engine: str = "standard"  # "standard" or "multi_indic"


def _load_models() -> None:
    try:
        state.stage = "Loading voice model..."
        from mlx_audio.stt.utils import load_model

        stt = load_model(state.stt_model_id)
        state.stt_model = stt

        state.stage = "Loading writing assistant..."
        from mlx_lm import load as mlx_load

        llm, tokenizer = mlx_load(LLM_MODEL_ID)
        state.llm_model = llm
        state.llm_tokenizer = tokenizer

        # Warm up Metal shaders so the very first dictation is fast
        state.stage = "Almost ready..."
        _run_llm(BASE_CLEANUP_PROMPT, "Dictated transcript:\nhello world", max_tokens=24)

        state.status = "ready"
        state.stage = "Ready"
        print(f"[Rill] Local AI ready on http://{HOST}:{PORT}", flush=True)
    except Exception as exc:
        state.status = "error"
        state.error = str(exc)
        state.stage = f"Load failed: {exc}"
        print(f"[Rill] Model loading error: {exc}", flush=True)


def _switch_stt_model(engine: str) -> None:
    target_id = MULTI_INDIC_STT_MODEL_ID if engine == "multi_indic" else STANDARD_STT_MODEL_ID
    if state.stt_engine == engine and state.stt_model is not None and state.status == "ready":
        return

    try:
        state.status = "loading"
        state.error = None
        state.stage = (
            "Downloading Multi-Indic voice model..."
            if engine == "multi_indic"
            else "Switching to Standard voice model..."
        )
        # Release old STT model before loading new one to keep memory footprint low
        state.stt_model = None
        import gc
        gc.collect()

        from mlx_audio.stt.utils import load_model

        state.stt_model = load_model(target_id)
        state.stt_engine = engine
        state.stt_model_id = target_id
        state.status = "ready"
        state.stage = "Ready"
        print(f"[Rill] Switched voice model to {target_id}", flush=True)
    except Exception as exc:
        state.status = "error"
        state.error = str(exc)
        state.stage = f"Switch failed: {exc}"
        print(f"[Rill] Voice model switch error: {exc}", flush=True)


def _run_llm(system_prompt: str, user_prompt: str, max_tokens: int) -> str:
    if state.llm_model is None or state.llm_tokenizer is None:
        return ""

    from mlx_lm import generate

    messages = [
        {"role": "system", "content": system_prompt},
        {"role": "user", "content": user_prompt},
    ]

    if hasattr(state.llm_tokenizer, "apply_chat_template"):
        prompt = state.llm_tokenizer.apply_chat_template(
            messages,
            tokenize=False,
            add_generation_prompt=True,
        )
    else:
        prompt = f"{system_prompt}\n\n{user_prompt}\n\nOutput:\n"

    gen_kwargs: dict = {
        "prompt": prompt,
        "max_tokens": max_tokens,
        "verbose": False,
    }

    sig = inspect.signature(generate)
    if "sampler" in sig.parameters:
        try:
            from mlx_lm.sample_utils import make_sampler

            gen_kwargs["sampler"] = make_sampler(temp=0.0)
        except Exception:
            pass
    elif "temp" in sig.parameters:
        gen_kwargs["temp"] = 0.0

    return generate(state.llm_model, state.llm_tokenizer, **gen_kwargs).strip()


def _strip_accidental_quotes(cleaned: str, original: str) -> str:
    if (
        len(cleaned) >= 2
        and cleaned[0] == cleaned[-1]
        and cleaned[0] in ('"', "'")
        and not (original.startswith(cleaned[0]) and original.endswith(cleaned[0]))
    ):
        return cleaned[1:-1].strip()
    return cleaned


def _apply_snippets(text: str, snippets: dict[str, str]) -> tuple[str, bool]:
    if not snippets or not text.strip():
        return text, False

    normalized = re.sub(r"[^\w\s]", "", text.lower()).strip()
    # Exact trigger match first (fastest, zero LLM needed)
    for trigger, expansion in snippets.items():
        trig_norm = re.sub(r"[^\w\s]", "", trigger.lower()).strip()
        if trig_norm and normalized == trig_norm:
            return expansion, True

    # Inline phrase replacement
    updated = text
    matched = False
    for trigger, expansion in sorted(snippets.items(), key=lambda kv: len(kv[0]), reverse=True):
        trig = trigger.strip()
        if not trig:
            continue
        pattern = re.compile(rf"\b{re.escape(trig)}\b", flags=re.IGNORECASE)
        if pattern.search(updated):
            updated = pattern.sub(lambda _: expansion, updated)
            matched = True
    return updated, matched


def _clean_text(
    raw_text: str,
    mode: str = "auto",
    app_context: str = "general",
    vocabulary: Optional[list[str]] = None,
    language_style: str = "auto",
) -> str:
    text = raw_text.strip()
    if not text or mode == "raw":
        return text

    # Dedicated clean paths for Hindi / Hinglish styles
    if language_style == "hinglish_to_english":
        max_tokens = max(96, int(len(text.split()) * 2.5) + 48)
        cleaned = _run_llm(HINGLISH_TO_ENGLISH_PROMPT, f"Input: {text}\nOutput:", max_tokens=max_tokens)
        cleaned = _strip_accidental_quotes(cleaned, text)
        return cleaned if cleaned else text

    if language_style == "hinglish_roman":
        max_tokens = max(96, int(len(text.split()) * 2.5) + 48)
        cleaned = _run_llm(HINGLISH_ROMAN_PROMPT, f"Input: {text}\nOutput:", max_tokens=max_tokens)
        cleaned = _strip_accidental_quotes(cleaned, text)
        return cleaned if cleaned else text

    # In Auto mode, preserve native Indic scripts directly (fast & zero hallucination)
    if _has_indic_script(text):
        return text

    parts = [BASE_CLEANUP_PROMPT]
    if mode == "bullets":
        parts.append(FORCE_BULLETS_RULE)
    elif mode == "auto":
        parts.append(AUTO_LIST_RULE)

    ctx_note = CONTEXT_INSTRUCTIONS.get(app_context, CONTEXT_INSTRUCTIONS["general"])
    parts.append(f"\nContext: {ctx_note}")

    if vocabulary:
        clean_vocab = [v.strip() for v in vocabulary if v.strip()][:50]
        if clean_vocab:
            parts.append(
                "\nPreferred spelling for custom names/terms (use exact casing if heard): "
                + ", ".join(clean_vocab)
            )

    system_prompt = "\n".join(parts)
    max_tokens = max(96, int(len(text.split()) * 2.6) + 48)
    cleaned = _run_llm(system_prompt, f"Dictated transcript:\n{text}", max_tokens=max_tokens)
    cleaned = _strip_accidental_quotes(cleaned, text)

    if not cleaned or len(cleaned) > max(len(text) * 3 + 100, 280):
        return text

    return cleaned


def _edit_selected_text(selected_text: str, instruction: str, vocabulary: Optional[list[str]] = None) -> str:
    prompt = EDIT_SYSTEM_PROMPT
    if vocabulary:
        clean_vocab = [v.strip() for v in vocabulary if v.strip()][:50]
        if clean_vocab:
            prompt += "\nPreferred spelling for custom terms: " + ", ".join(clean_vocab)

    user_prompt = f"Highlighted text:\n{selected_text}\n\nSpoken instruction:\n{instruction}"
    max_tokens = max(128, int(len(selected_text.split()) * 2.5) + 64)
    edited = _run_llm(prompt, user_prompt, max_tokens=max_tokens)
    edited = _strip_accidental_quotes(edited, selected_text)
    return edited if edited else selected_text


@app.on_event("startup")
def startup_event() -> None:
    state.mlx_executor.submit(_load_models)


def _transcribe_audio(audio_path: str) -> str:
    if hasattr(state.stt_model, "generate"):
        result = state.stt_model.generate(audio_path)
    else:
        from mlx_audio.stt.generate import generate_transcription

        result = generate_transcription(model=state.stt_model, audio_path=audio_path, verbose=False)
    return (getattr(result, "text", None) or str(result)).strip()


def _run_inference(
    tmp_path: str,
    mode: str,
    app_context: str,
    selected_text: str,
    vocabulary: list[str],
    snippets: dict[str, str],
    language_style: str = "auto",
) -> dict:
    # 16kHz 16-bit mono WAV header is 44 bytes; < ~0.25s is < 8000 bytes
    if os.path.getsize(tmp_path) < 8000:
        return {
            "raw_text": "",
            "text": "",
            "stt_ms": 0,
            "cleanup_ms": 0,
            "too_short": True,
            "was_edit": False,
        }

    t0 = time.perf_counter()
    try:
        raw_text = _transcribe_audio(tmp_path)
    except Exception as exc:
        msg = str(exc).lower()
        if any(k in msg for k in ("short", "empty", "zero", "shape", "size", "dimension", "length")):
            return {
                "raw_text": "",
                "text": "",
                "stt_ms": 0,
                "cleanup_ms": 0,
                "too_short": True,
                "was_edit": False,
            }
        raise

    stt_ms = int((time.perf_counter() - t0) * 1000)

    if not raw_text:
        return {
            "raw_text": "",
            "text": "",
            "stt_ms": stt_ms,
            "cleanup_ms": 0,
            "too_short": True,
            "was_edit": False,
        }

    # Speak-to-Edit mode when the user has highlighted text
    if selected_text.strip():
        t1 = time.perf_counter()
        edited = _edit_selected_text(selected_text.strip(), raw_text, vocabulary=vocabulary)
        cleanup_ms = int((time.perf_counter() - t1) * 1000)
        return {
            "raw_text": raw_text,
            "text": edited,
            "stt_ms": stt_ms,
            "cleanup_ms": cleanup_ms,
            "too_short": False,
            "was_edit": True,
        }

    # Exact snippet expansion skips LLM entirely for instant expansion
    snippet_text, exact_or_inline = _apply_snippets(raw_text, snippets)
    if exact_or_inline and snippet_text != raw_text and len(raw_text.split()) <= 4:
        return {
            "raw_text": raw_text,
            "text": snippet_text,
            "stt_ms": stt_ms,
            "cleanup_ms": 0,
            "too_short": False,
            "was_edit": False,
        }

    cleanup_ms = 0
    final_text = raw_text
    if mode != "raw":
        t1 = time.perf_counter()
        final_text = _clean_text(
            raw_text,
            mode=mode,
            app_context=app_context,
            vocabulary=vocabulary,
            language_style=language_style,
        )
        cleanup_ms = int((time.perf_counter() - t1) * 1000)

    if snippets:
        final_text, _ = _apply_snippets(final_text, snippets)

    return {
        "raw_text": raw_text,
        "text": final_text,
        "stt_ms": stt_ms,
        "cleanup_ms": cleanup_ms,
        "too_short": False,
        "was_edit": False,
    }


@app.get("/health")
def health() -> dict:
    return {
        "status": state.status,
        "stage": state.stage,
        "error": state.error,
        "stt_engine": state.stt_engine,
        "stt_model": state.stt_model_id,
        "llm_model": LLM_MODEL_ID,
    }


@app.post("/switch_stt")
def switch_stt(req: SwitchSTTRequest) -> dict:
    engine = "multi_indic" if req.engine == "multi_indic" else "standard"
    state.status = "loading"
    state.stage = (
        "Downloading Multi-Indic voice model..."
        if engine == "multi_indic"
        else "Switching to Standard voice model..."
    )
    state.mlx_executor.submit(_switch_stt_model, engine)
    return {"status": "loading", "engine": engine}


@app.post("/reformat")
async def reformat(req: ReformatRequest) -> dict:
    if state.status != "ready":
        raise HTTPException(status_code=503, detail=state.stage)

    def _do_reformat() -> dict:
        t0 = time.perf_counter()
        out = _clean_text(
            req.raw_text,
            mode=req.mode,
            app_context=req.app_context,
            vocabulary=req.vocabulary,
        )
        ms = int((time.perf_counter() - t0) * 1000)
        return {"text": out, "cleanup_ms": ms}

    loop = asyncio.get_running_loop()
    return await loop.run_in_executor(state.mlx_executor, _do_reformat)


@app.post("/transcribe")
async def transcribe(
    audio: UploadFile = File(...),
    mode: str = Form("auto"),
    app_context: str = Form("general"),
    selected_text: str = Form(""),
    vocabulary_json: str = Form("[]"),
    snippets_json: str = Form("{}"),
    language_style: str = Form("auto"),
) -> dict:
    if state.status != "ready":
        raise HTTPException(status_code=503, detail=state.stage)

    try:
        vocabulary = json.loads(vocabulary_json) if vocabulary_json else []
        if not isinstance(vocabulary, list):
            vocabulary = []
    except Exception:
        vocabulary = []

    try:
        snippets = json.loads(snippets_json) if snippets_json else {}
        if not isinstance(snippets, dict):
            snippets = {}
    except Exception:
        snippets = {}

    suffix = Path(audio.filename or "recording.wav").suffix or ".wav"
    tmp_path = None
    try:
        with tempfile.NamedTemporaryFile(delete=False, suffix=suffix) as tmp:
            data = await audio.read()
            tmp.write(data)
            tmp_path = tmp.name

        loop = asyncio.get_running_loop()
        return await loop.run_in_executor(
            state.mlx_executor,
            _run_inference,
            tmp_path,
            mode,
            app_context,
            selected_text,
            vocabulary,
            snippets,
            language_style,
        )
    except HTTPException:
        raise
    except Exception as exc:
        traceback.print_exc()
        raise HTTPException(status_code=500, detail=str(exc))
    finally:
        if tmp_path and os.path.exists(tmp_path):
            try:
                os.unlink(tmp_path)
            except OSError:
                pass


if __name__ == "__main__":
    uvicorn.run(app, host=HOST, port=PORT, log_level="warning")
