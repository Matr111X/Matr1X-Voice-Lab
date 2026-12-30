"""Run with .venv/bin/python -I -B native/test_engine.py."""
import io
import json
from pathlib import Path
import subprocess
import sys
import unittest
import wave
from unittest.mock import patch

ENGINE = Path(__file__).with_name('engine.py')


def frame(op, blob=b'', **args):
    return json.dumps(dict(op=op, n=len(blob), **args)).encode() + b'\n' + blob


def pipe(data):
    child = subprocess.run([sys.executable, '-I', '-B', ENGINE], input=data,
                           capture_output=True, timeout=90)
    assert child.returncode == 0, child.stderr
    return [json.loads(line) for line in child.stdout.splitlines()]


class PipeTests(unittest.TestCase):
    def test_framing(self):
        bad, ready, short = pipe(frame('bad', b'\n\xff') + frame('ping') + frame('decode', b'abc')[:-1])
        self.assertEqual(ready, {'ready': True})
        for result in (bad, short):
            self.assertRegex(result['error'], '[一-龥]')
        for data in (b'{"n":-1}\n', b'{"n":24000001}\n', b'not json\n'):
            self.assertIn('error', pipe(data)[0])

    def test_silent_audio(self):
        buf = io.BytesIO()
        with wave.open(buf, 'wb') as wav:
            wav.setparams((1, 2, 16000, 0, 'NONE', ''))
            wav.writeframes(bytes(32000))
        audio = buf.getvalue()
        whole, decoded, warm = pipe(frame('whole', audio, diag=True) +
                                    frame('decode', audio, diag=True, overlap=True) +
                                    frame('warm', model='turbo'))
        self.assertIs(whole['voice'], False)
        self.assertIn('vad', whole)
        self.assertEqual(decoded['skipped'], 'no_voice')
        self.assertEqual(decoded['model'], 'large')
        self.assertIn('vad', decoded)
        for field in ('text', 't2s', 's2t'):
            self.assertEqual(decoded[field], '')
        self.assertTrue(warm['ready'])

    def test_text(self):
        text = '今天的天气很好'
        punct, local, cloud = pipe(frame('punct', text=text) +
                                   frame('context', text=text, mode='local') +
                                   frame('context', text=text, mode='cloud', consent=False))
        self.assertIn(text, punct['text'])
        for result in (local, cloud):
            self.assertEqual(result['text'], text)
            self.assertIsInstance(result['checks'], list)
            self.assertFalse(result['sent'])
        self.assertNotIn('不可用', local['note'])

    def test_deepseek(self):
        sys.path.insert(0, str(ENGINE.parent))
        import engine
        args = dict(model='deepseek', guard=False, consent=True, key='fake-secret')
        def request(**changes):
            buf = io.StringIO()
            data = frame('decode', b'wav', **(args | changes))
            engine.serve(io.BytesIO(data), buf)
            self.assertNotIn('fake-secret', buf.getvalue())
            return json.loads(buf.getvalue())

        with patch('stream_worker.prepare', return_value=[0] * 16000), \
             patch('deepseek_asr.asr', return_value='测试') as asr:
            for invalid in (dict(consent=False), dict(consent=1), dict(key=' '),
                            dict(overlap=True), dict(stream=True), dict(whole=False)):
                self.assertIn('error', request(**invalid))
            asr.assert_not_called()
            result = request()
            self.assertEqual(result['s2t'], '測試')
            self.assertEqual(result['t2s'], '测试')
            asr.side_effect = ValueError('fake-secret')
            self.assertIn('error', request())
            self.assertEqual(asr.call_count, 2)


if __name__ == '__main__':
    unittest.main()
