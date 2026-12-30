"""DeepSeek ASR: upload 16k mono 16-bit PCM WAV, return transcript.

No streaming, no model/language param; <=120 s, <=8 MiB. Whole file -> whole text.
"""
import ssl, http.client, json, io, wave, uuid
import numpy as np
import certifi

def asr(audio, key):
    """audio: float32 numpy array, 16 kHz mono. Returns transcript string."""
    if not audio.size or not np.isfinite(audio).all():
        raise ValueError('音频为空或无效')
    dur = len(audio) / 16000
    if dur > 120:
        raise ValueError('DeepSeek ASR 单次最长 120 秒')
    # float32 -> 16-bit PCM WAV (little-endian int16)
    pcm = (np.clip(audio, -1.0, 1.0) * 32767).astype('<i2')
    buf = io.BytesIO()
    w = wave.open(buf, 'wb')
    w.setnchannels(1); w.setsampwidth(2); w.setframerate(16000)
    w.writeframes(pcm.tobytes()); w.close()
    wav = buf.getvalue()
    if len(wav) > 8 * 1024 * 1024:
        raise ValueError('音频超过 8 MiB')
    boundary = uuid.uuid4().hex
    body = (f'--{boundary}\r\n'
            f'Content-Disposition: form-data; name="file"; filename="audio.wav"\r\n'
            f'Content-Type: audio/wav\r\n\r\n').encode() + wav + f'\r\n--{boundary}--\r\n'.encode()
    h = http.client.HTTPSConnection('api.deepseek.com', timeout=60,
                                    context=ssl.create_default_context(cafile=certifi.where()))
    try:
        h.request('POST', '/v1/tools/asr', body, {
            'Authorization': 'Bearer ' + key,
            'Content-Type': 'multipart/form-data; boundary=' + boundary,
            'Content-Length': str(len(body)),
        })
        r = h.getresponse()
        data = r.read(2 ** 20)
        if r.status != 200:
            raise ValueError('DeepSeek ASR HTTP %d' % r.status)
        return (json.loads(data).get('text') or '').strip()
    finally:
        h.close()
