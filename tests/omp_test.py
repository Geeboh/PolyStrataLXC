import runpy, tempfile, os, sys, io, json, urllib.error, subprocess
from pathlib import Path
from unittest.mock import patch
import yaml
mod=runpy.run_path('scripts/connect-omp.py')
old='# unrelated settings\nproviders:\n  other:\n    api: keep\n'
assert old.splitlines()[-1] in mod['merged'](old,{'api':'new'})
class Api:
    def open(self,req,timeout):
        if not req.get_header('Authorization'):
            raise urllib.error.HTTPError(req.full_url,401,'denied',{},None)
        data={'data':[{'id':'q4'}]} if not req.data else {'choices':[{'message':{'content':'PSX_OK'}}]}
        return io.BytesIO(json.dumps(data).encode())
with tempfile.TemporaryDirectory() as d, patch.dict(os.environ,HOME=d,POLYSTRATA_API_KEY='local-test-only'),patch('urllib.request.build_opener',return_value=Api()):
    path=Path(d)/'.omp/agent/models.yml'
    path.parent.mkdir(parents=True)
    path.write_text(old)
    args=['connect-omp.py','connect','--url','https://guest.example/v1','--model','q4']
    with patch.object(sys,'argv',args),patch('subprocess.run',side_effect=subprocess.TimeoutExpired('omp',240)):
        try:
            mod['main']()
        except subprocess.TimeoutExpired:
            pass
        assert path.read_text()==old
    with patch.object(sys,'argv',args),patch('subprocess.run',return_value=subprocess.CompletedProcess([],0,'PSX_OK')):
        mod['main']()
    assert 'local-test-only' not in path.read_text()
    assert list(yaml.safe_load(path.read_text())['providers'])==['polystrata-lxc','other']
    with patch.object(sys,'argv',['connect-omp.py','remove']):
        mod['main']()
    assert path.read_text()==old
